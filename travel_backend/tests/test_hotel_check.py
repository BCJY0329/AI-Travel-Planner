"""Offline tests for DECISIONS 079: Lemon asks about the hotel first, fact-checks
a named hotel, and reasons over real hotels when she picks.
Run from travel_backend: python -m unittest tests.test_hotel_check -v
"""
import json
import unittest
from unittest.mock import patch

# test_reachability sets up the same isolation (no SDKs, no config, no network).
import test_reachability as R
from models.chat import HotelCheckRequest, LemonChatResponse
from models.itinerary import TripHotel
from routers import lemon as lemon_router
from services import hotel_check, hotel_pick, itinerary_builder as builder
from services.chat_parser import _finalize, _mock_parse

SEOUL = {'lat': 37.5665, 'lon': 126.9780, 'radius_m': 40000}


def geo(name, category=None, result_type='amenity', lat=37.5651, lon=126.9810, formatted='30 Eulji-ro, Seoul'):
    item = {'name': name, 'lat': lat, 'lon': lon, 'result_type': result_type,
            'place_id': name.lower().replace(' ', '-'), 'formatted': formatted}
    if category:
        item['category'] = category
    return item


class FakeMap:
    """The geocoder and the places-to-stay search, recording each call."""

    def __init__(self, results=(), lodging=(), fail=False, centre=SEOUL):
        self.results, self.lodging, self.fail, self.centre = list(results), list(lodging), fail, centre
        self.geocodes, self.lodging_calls = [], []

    async def geocode(self, params):
        self.geocodes.append(params)
        if self.fail:
            raise RuntimeError('offline')
        return list(self.results)

    async def lodging_near(self, lat, lon):
        self.lodging_calls.append((lat, lon))
        return list(self.lodging)

    async def destination_centre(self, destination):
        return self.centre


class _Map(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        hotel_check._cache._entries.clear()

    def use(self, fake):
        for name, value in (('_geocode', fake.geocode), ('_lodging_near', fake.lodging_near)):
            p = patch.object(hotel_check, name, value)
            p.start()
            self.addCleanup(p.stop)
        p = patch.object(hotel_check.poi_lookup, 'destination_centre', fake.destination_centre)
        p.start()
        self.addCleanup(p.stop)
        return fake


class FactCheckTests(_Map):
    async def test_a_real_hotel_in_the_destination_is_verified(self):
        fake = self.use(FakeMap([geo('Lotte Hotel Seoul', 'accommodation.hotel')]))
        result = await hotel_check.check_hotel('Lotte Hotel', 'Seoul, South Korea')
        self.assertEqual(result.status, 'verified')
        self.assertEqual((result.hotel.name, result.hotel.source, result.hotel.address),
                         ('Lotte Hotel Seoul', 'user', '30 Eulji-ro, Seoul'))
        self.assertIn('Found it!', result.reply)
        # Searched only inside the destination's circle.
        self.assertEqual(fake.geocodes[0]['filter'], 'circle:126.978,37.5665,40000')
        self.assertEqual(fake.lodging_calls, [])

    async def test_no_category_is_settled_by_places_to_stay_right_there(self):
        fake = self.use(FakeMap([geo('Lotte Hotel Seoul')],
                                lodging=[{'name': 'Lotte Hotel Seoul', 'address': 'Eulji-ro', 'lat': 37.5652,
                                          'lon': 126.9811, 'place_id': 'osm-lotte'}]))
        result = await hotel_check.check_hotel('Lotte Hotel', 'Seoul')
        self.assertEqual((result.status, result.hotel.place_id), ('verified', 'osm-lotte'))
        self.assertEqual(len(fake.lodging_calls), 1)

    async def test_a_name_that_is_not_on_the_map_is_not_found(self):
        self.use(FakeMap([geo('Gyeongbokgung Palace', 'tourism.sights')]))
        result = await hotel_check.check_hotel('Hotel Moonbeam', 'Seoul, South Korea')
        self.assertEqual((result.status, result.hotel), ('not_found', None))
        self.assertIn('couldn\'t find a hotel called "Hotel Moonbeam" in Seoul', result.reply)
        self.assertIn('choose another hotel, or shall I pick one for you?', result.reply)

    async def test_a_place_that_is_not_somewhere_to_stay_is_refused(self):
        self.use(FakeMap([geo('Lotte World', 'entertainment.theme_park')]))
        result = await hotel_check.check_hotel('Lotte World', 'Seoul')
        self.assertEqual((result.status, result.found_name), ('not_a_hotel', 'Lotte World'))
        self.assertIn('Lotte World in Seoul, but it is an attraction, not a place to stay', result.reply)
        cafe = self.use(FakeMap([geo('Cafe Onion')], lodging=[]))
        result = await hotel_check.check_hotel('Cafe Onion', 'Seoul')
        self.assertEqual(result.status, 'not_a_hotel')
        self.assertEqual(len(cafe.lodging_calls), 1)

    async def test_areas_never_count(self):
        self.use(FakeMap([geo('Myeongdong', result_type='suburb')]))
        self.assertEqual((await hotel_check.check_hotel('Myeongdong', 'Seoul')).status, 'not_found')

    async def test_a_failed_lookup_is_unavailable_and_never_cached(self):
        fake = self.use(FakeMap(fail=True))
        result = await hotel_check.check_hotel('Lotte Hotel', 'Seoul')
        self.assertEqual((result.status, result.hotel), ('unavailable', None))
        self.assertIn("can't check hotels", result.reply)
        fake.fail, fake.results = False, [geo('Lotte Hotel Seoul', 'accommodation.hotel')]
        self.assertEqual((await hotel_check.check_hotel('Lotte Hotel', 'Seoul')).status, 'verified')
        self.use(FakeMap(centre=None))
        self.assertEqual((await hotel_check.check_hotel('Other Hotel', 'Atlantis')).status, 'unavailable')

    async def test_results_are_cached_per_name_and_destination(self):
        fake = self.use(FakeMap([geo('Lotte Hotel Seoul', 'accommodation.hotel')]))
        for _ in range(3):
            self.assertEqual((await hotel_check.check_hotel('lotte  hotel', 'Seoul')).status, 'verified')
        self.assertEqual(len(fake.geocodes), 1)

    async def test_endpoint_never_errors(self):
        async def boom(name, destination):
            raise RuntimeError('boom')
        with patch.object(hotel_check, 'check_hotel', boom):
            result = await lemon_router.check_hotel(HotelCheckRequest(name='Lotte', destination='Seoul'))
        self.assertEqual(result.status, 'unavailable')
        self.use(FakeMap([geo('Lotte Hotel Seoul', 'accommodation.hotel')]))
        result = await lemon_router.check_hotel(HotelCheckRequest(name='Lotte Hotel', destination='Seoul'))
        self.assertEqual(result.status, 'verified')


# --- Lemon's pick ---------------------------------------------------------------

def hotel(name, lat, lon, **extra):
    return {'name': name, 'address': f'{name} street', 'lat': lat, 'lon': lon, 'place_id': name, **extra}


NEAR = hotel('Hotel Near', 48.8604, 2.3320)
GRAND = hotel('Grand Hotel', 48.8640, 2.3290, stars=5.0, wikidata=True)
FAR = hotel('Hotel Far', 48.8700, 2.3600)


class FakeModel:
    def __init__(self, reply=None, fail=False):
        self.reply, self.fail, self.prompts = reply, fail, []

    async def __call__(self, provider_name, system, user, seconds, validate):
        self.prompts.append(user)
        if self.fail:
            raise RuntimeError('offline')
        if validate is not None:
            validate(self.reply)
        return self.reply


class _Pick(unittest.IsolatedAsyncioTestCase):
    def use(self, hotels, model=None):
        self.centres = []

        async def nearby(lat, lon, radius_m):
            self.centres.append((lat, lon))
            return list(hotels)
        for name, value in (('_nearby', nearby), ('_ask_model', model or FakeModel(fail=True))):
            p = patch.object(hotel_pick, name, value)
            p.start()
            self.addCleanup(p.stop)
        return model


def placed_day():
    return R.ItineraryDay(day=1, date='2026-11-10', activities=[
        R.stop('10:00', 'Louvre', R.LOUVRE), R.stop('14:00', 'Orsay', R.ORSAY)])


class PickTests(_Pick):
    async def test_the_ai_picks_from_the_list_and_says_why(self):
        model = self.use([FAR, GRAND, NEAR], FakeModel(json.dumps(
            {'pick': 'H2', 'reason': 'A well-known **grand** hotel a short walk from the Louvre.'})))
        hotels = await hotel_pick.suggest([placed_day()], trip=R.trip(provider='auto', budget_level='high'))
        self.assertEqual(hotels[0].name, 'Grand Hotel')
        self.assertEqual(hotels[0].reason, 'A well-known grand hotel a short walk from the Louvre.')
        self.assertEqual([h.name for h in hotels[1:]], ['Hotel Near', 'Hotel Far'])  # the rest nearest first
        self.assertTrue(all(h.reason is None for h in hotels[1:]))
        prompt = model.prompts[0]
        self.assertIn('budget level high', prompt)
        self.assertIn('H2 | Grand Hotel', prompt)
        self.assertIn('5 stars on the map, has a Wikidata entry', prompt)

    async def test_an_invented_hotel_or_failure_means_the_nearest(self):
        for model in (FakeModel(json.dumps({'pick': 'H9', 'reason': 'Made up.'})),
                      FakeModel(json.dumps({'pick': 'H1', 'reason': ''})),
                      FakeModel('not json'), FakeModel(fail=True)):
            with self.subTest(reply=model.reply):
                self.use([FAR, NEAR], model)
                hotels = await hotel_pick.suggest([placed_day()], trip=R.trip(provider='auto'))
                self.assertEqual(hotels[0].name, 'Hotel Near')
                self.assertEqual(hotels[0].reason, 'The closest hotel to the places in your plan.')

    async def test_must_visits_set_the_centre(self):
        model = self.use([NEAR], FakeModel(fail=True))
        musts = [{'name': 'Eiffel Tower', 'lat': 48.8584, 'lon': 2.2945},
                 {'name': 'Trocadero', 'lat': 48.8616, 'lon': 2.2893}]
        hotels = await hotel_pick.suggest([placed_day()], musts=musts, trip=R.trip(provider='auto'))
        self.assertAlmostEqual(self.centres[0][0], (48.8584 + 48.8616) / 2)
        self.assertAlmostEqual(self.centres[0][1], (2.2945 + 2.2893) / 2)
        self.assertEqual(hotels[0].reason, 'The closest hotel to your must-visit spots.')
        self.assertEqual(model.prompts, [])  # one hotel: nothing to choose between

    async def test_mock_plans_never_ask_the_ai(self):
        model = self.use([FAR, NEAR], FakeModel(json.dumps({'pick': 'H2', 'reason': 'x'})))
        hotels = await hotel_pick.suggest([placed_day()], trip=R.trip(provider='mock'))
        self.assertEqual((hotels[0].name, model.prompts), ('Hotel Near', []))

    def test_read_pick(self):
        self.assertEqual(hotel_pick.read_pick('{"pick": "h3", "reason": " Close by. "}', 3), (2, 'Close by.'))
        for raw in ('{"pick": "H4", "reason": "x"}', '{"pick": "3", "reason": "x"}', '[]'):
            with self.subTest(raw=raw), self.assertRaises(ValueError):
                hotel_pick.read_pick(raw, 3)


class PlanTests(R._Patched, _Pick):
    async def test_the_travellers_own_hotel_is_on_every_day_and_in_the_prompt(self):
        self.use([FAR, NEAR], FakeModel(json.dumps({'pick': 'H1', 'reason': 'x'})))
        mine = TripHotel(name='My Hotel', address='5 Rue Mine', lat=48.8650, lon=2.3400, source='suggested',
                         reason='forged')
        provider = R.FakeProvider([R.act('10:00', 'Louvre'), R.act('14:00', 'Orsay')])
        result = await self.plan(provider, end_date='2026-11-11', hotel=mine.model_dump())
        self.assertEqual([(d.hotel.name, d.hotel.source, d.hotel.reason) for d in result.days],
                         [('My Hotel', 'user', None)] * 2)
        self.assertEqual([h.name for h in result.hotel_options], ['My Hotel', 'Hotel Near', 'Hotel Far'])
        self.assertIn('- Staying at: My Hotel (5 Rue Mine; 48.8650, 2.3400). Where it fits, start or end '
                      'some days near the hotel', provider.prompts[0])
        self.assertAlmostEqual(self.centres[0][0], 48.8650)  # alternatives near the traveller's hotel

    async def test_lemon_picks_near_the_must_visits(self):
        model = self.use([FAR, GRAND, NEAR], FakeModel(json.dumps({'pick': 'H2', 'reason': 'Steps from both.'})))
        provider = R.FakeProvider([R.act('10:00', 'Louvre'), R.act('14:00', 'Orsay')])
        result = await self.plan(provider, must_visit=[{'name': 'Louvre', 'lat': R.LOUVRE[0], 'lon': R.LOUVRE[1]}])
        self.assertEqual((result.days[0].hotel.name, result.days[0].hotel.reason), ('Grand Hotel', 'Steps from both.'))
        self.assertAlmostEqual(self.centres[0][0], R.LOUVRE[0])
        self.assertIn('Must-visit places: Louvre.', model.prompts[0])
        self.assertNotIn('Staying at', provider.prompts[0])

    async def test_a_demo_plan_keeps_the_travellers_own_hotel(self):
        mine = TripHotel(name='My Hotel', lat=48.865, lon=2.34)
        from services.llm_providers.factory import get_provider
        with patch.object(builder, 'get_provider', return_value=get_provider('mock')):
            result = await builder.build_itinerary(R.trip(provider='mock', hotel=mine.model_dump()))
        self.assertEqual((result.provider_used, result.days[0].hotel.name), ('mock', 'My Hotel'))
        self.assertEqual([h.name for h in result.hotel_options], ['My Hotel'])


# --- The chat asks first --------------------------------------------------------

def turns(*texts):
    return [{'role': 'user', 'content': t} for t in texts]


class ChatHotelTests(unittest.IsolatedAsyncioTestCase):
    def mock(self, *texts, **extra):
        from datetime import date
        from models.chat import ChatTurn
        return _mock_parse([ChatTurn(**t) for t in turns(*texts)], today=date(2026, 11, 5), **extra)

    def test_the_hotel_is_asked_after_the_dates(self):
        r = self.mock('Seoul Dec 3-5')
        self.assertEqual(r.next_field, 'hotel')
        self.assertIn('Have you booked a hotel yet?', r.reply)

    def test_answers_to_the_hotel_question(self):
        for answer, name, choice in [('Lotte Hotel Seoul', 'Lotte Hotel Seoul', 'own'),
                                     ("we're staying at the Shilla", 'the Shilla', 'own'),
                                     ('our hotel is Four Seasons, Gwanghwamun', 'Four Seasons, Gwanghwamun', 'own'),
                                     ('you pick', None, 'lemon'), ('not yet', None, 'lemon'),
                                     ('no', None, 'lemon')]:
            with self.subTest(answer=answer):
                r = self.mock('Seoul Dec 3-5', answer)
                self.assertEqual((r.hotel_name, r.hotel_choice, r.next_field), (name, choice, 'confirm'))
                self.assertFalse(r.spots_to_lemon)

    def test_a_hotel_named_up_front_skips_the_question(self):
        r = self.mock("4 days in Seoul from Dec 3, we're staying at Lotte Hotel")
        self.assertEqual((r.hotel_name, r.hotel_choice, r.next_field), ('Lotte Hotel', 'own', 'confirm'))

    def test_no_hotel_fields_once_a_plan_exists(self):
        r = self.mock('Seoul Dec 3-5', 'Lotte Hotel', has_plan=True)
        self.assertEqual((r.hotel_name, r.hotel_choice), (None, None))

    async def test_finalize_owns_the_hotel_fields(self):
        from datetime import date

        async def final(**fields):
            data = dict(reply='model reply', destination='Seoul', start_date='2026-12-03', end_date='2026-12-05',
                        next_field='confirm')
            data.update(fields)
            return await _finalize(LemonChatResponse(**data), check_place=False, today=date(2026, 11, 5))
        r = await final(hotel_name='Lotte Hotel', must_visit=['Lotte Hotel', 'N Seoul Tower'])
        self.assertEqual((r.hotel_choice, r.next_field), ('own', 'confirm'))
        self.assertEqual([m.name for m in r.must_visit], ['N Seoul Tower'])  # a hotel is not a must-visit
        r = await final(hotel_choice='own')  # "own" without a name: ask again
        self.assertEqual((r.hotel_choice, r.next_field), (None, 'hotel'))
        self.assertIn('Have you booked a hotel yet?', r.reply)  # the model skipped the question
        r = await final(hotel_name='Seoul')
        self.assertEqual((r.hotel_name, r.next_field), (None, 'hotel'))
        r = await final(hotel_choice='lemon', hotel_name=None, ready=True)
        self.assertEqual((r.ready, r.next_field), (True, None))

    async def test_finalize_clears_hotel_fields_after_a_plan(self):
        from datetime import date
        r = await _finalize(LemonChatResponse(reply='r', hotel_name='Lotte Hotel', hotel_choice='own'),
                            check_place=False, today=date(2026, 11, 5), has_plan=True)
        self.assertEqual((r.hotel_name, r.hotel_choice), (None, None))


if __name__ == '__main__':
    unittest.main()
