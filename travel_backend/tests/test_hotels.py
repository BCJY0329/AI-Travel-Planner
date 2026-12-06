"""Offline tests for DECISIONS 078: a hotel at the start and end of every day.
Run from travel_backend: python -m unittest tests.test_hotels -v
"""
import unittest
from unittest.mock import patch

# test_reachability sets up the same isolation (no SDKs, no config, no network).
import test_reachability as R
from models.chat import HotelCheckResponse, LemonChatRequest, LemonChatResponse, PlanEdit
from models.itinerary import ItineraryDay, PlanEditRequest, TripHotel
from services import chat_parser, hotel_pick, itinerary_builder as builder, travel_legs

NEAR = {'name': 'Hotel Near', 'address': '1 Rue Near', 'lat': 48.8604, 'lon': 2.3320, 'place_id': 'h1'}
FAR = {'name': 'Hotel Far', 'address': None, 'lat': 48.8700, 'lon': 2.3600, 'place_id': 'h2'}
HOTEL = TripHotel(name='Hotel Near', lat=48.8604, lon=2.3320)


class FakeSearch:
    """Hotels only from `from_radius` metres up; records each search."""

    def __init__(self, hotels, from_radius=0, fail=False):
        self.hotels, self.from_radius, self.fail = hotels, from_radius, fail
        self.calls = []

    async def __call__(self, lat, lon, radius_m):
        self.calls.append(radius_m)
        if self.fail:
            raise RuntimeError('offline')
        return list(self.hotels) if radius_m >= self.from_radius else []


class _Search(unittest.IsolatedAsyncioTestCase):
    def use(self, search):
        p = patch.object(hotel_pick, '_nearby', lambda lat, lon, r: search(lat, lon, r))
        p.start()
        self.addCleanup(p.stop)
        return search


def placed_day(n=1, hotel=None):
    return ItineraryDay(day=n, date='2026-11-10', hotel=hotel, activities=[
        R.stop('10:00', 'Louvre', R.LOUVRE), R.stop('12:00'), R.stop('14:00', 'Orsay', R.ORSAY)])


class SuggestTests(_Search):
    async def test_nearest_to_the_middle_first_widening_until_found(self):
        search = self.use(FakeSearch([FAR, NEAR, dict(NEAR, place_id='dup')], from_radius=5000))
        hotels = await hotel_pick.suggest([placed_day()])
        self.assertEqual(search.calls, [2000, 5000])
        self.assertEqual([h.name for h in hotels], ['Hotel Near', 'Hotel Far'])  # duplicate name dropped
        self.assertEqual((hotels[0].source, hotels[0].address), ('suggested', '1 Rue Near'))

    async def test_middle_counts_only_confirmed_places(self):
        lat, lon = hotel_pick.middle([placed_day()])
        self.assertAlmostEqual(lat, (R.LOUVRE[0] + R.ORSAY[0]) / 2)
        self.assertAlmostEqual(lon, (R.LOUVRE[1] + R.ORSAY[1]) / 2)
        self.assertIsNone(hotel_pick.middle([ItineraryDay(day=1, activities=[R.stop('09:00')])]))

    async def test_never_raises(self):
        search = self.use(FakeSearch([NEAR], fail=True))
        self.assertEqual(await hotel_pick.suggest([placed_day()]), [])
        nothing = self.use(FakeSearch([]))
        self.assertEqual(await hotel_pick.suggest([placed_day()]), [])
        self.assertEqual(nothing.calls, list(hotel_pick.SEARCH_RADII_METRES))
        unplaced = self.use(FakeSearch([NEAR]))
        self.assertEqual(await hotel_pick.suggest([ItineraryDay(day=1, activities=[R.stop('09:00')])]), [])
        self.assertEqual(unplaced.calls, [])
        self.assertEqual(search.calls, [2000])

    async def test_at_most_six(self):
        many = [dict(NEAR, name=f'Hotel {i}', lat=48.86 + i / 1000) for i in range(10)]
        self.use(FakeSearch(many))
        self.assertEqual(len(await hotel_pick.suggest([placed_day()])), hotel_pick.MAX_OPTIONS)


class PlanHotelTests(R._Patched, _Search):
    async def test_every_day_gets_the_nearest_hotel(self):
        self.use(FakeSearch([FAR, NEAR]))
        provider = R.FakeProvider([R.act('10:00', 'Louvre'), R.act('14:00', 'Orsay')])
        result = await self.plan(provider, end_date='2026-11-11')
        self.assertEqual([d.hotel.name for d in result.days], ['Hotel Near', 'Hotel Near'])
        self.assertEqual([h.name for h in result.hotel_options], ['Hotel Near', 'Hotel Far'])

    async def test_a_models_hotel_is_never_kept(self):
        self.use(FakeSearch([], fail=True))
        provider = R.FakeProvider([R.act('10:00', 'Louvre')],
                                  extra={'hotel': {'name': 'Made Up Inn', 'lat': 1, 'lon': 2}})
        result = await self.plan(provider)
        self.assertIsNone(result.days[0].hotel)
        self.assertEqual(result.hotel_options, [])

    async def test_an_edited_day_keeps_its_hotel(self):
        provider = R.FakeProvider([R.act('10:00', 'Orsay')],
                                  extra={'hotel': {'name': 'Made Up Inn', 'lat': 1, 'lon': 2}})
        mine = TripHotel(name='My Hotel', lat=48.86, lon=2.33, source='user')
        req = PlanEditRequest(trip=R.trip(), days=[placed_day(hotel=mine)], action='regenerate_day', day=1)
        with patch.object(builder, 'get_provider', return_value=provider):
            result = await builder.edit_day(req)
        self.assertEqual((result.day.hotel.name, result.day.hotel.source), ('My Hotel', 'user'))


async def _route(a, b, mode):
    return {'metres': 3000.0, 'seconds': 900.0}


class HotelLegTests(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        p = patch.object(travel_legs, '_route', _route)
        p.start()
        self.addCleanup(p.stop)

    async def test_out_to_the_first_place_and_back_from_the_last(self):
        stops = [R.stop('08:00'), R.stop('10:00', 'Louvre', R.LOUVRE), R.stop('12:00'),
                 R.stop('14:00', 'Orsay', R.ORSAY), R.stop('19:00')]
        legs = await travel_legs.day_legs(stops, hotel=HOTEL)
        out, back = legs.from_hotel, legs.to_hotel
        self.assertEqual((out.from_stop, out.to_stop, out.via, out.status), (0, 2, [1], 'ready'))
        self.assertEqual((back.from_stop, back.to_stop, back.via, back.status), (4, 0, [5], 'ready'))
        self.assertEqual(out.drive.minutes, 15)
        self.assertEqual([(l.from_stop, l.to_stop) for l in legs.legs], [(2, 4)])

    async def test_hotel_legs_never_raise_warnings(self):
        far = TripHotel(name='Far Away', lat=R.VERSAILLES[0], lon=R.VERSAILLES[1])
        legs = await travel_legs.day_legs([R.stop('00:01', 'Louvre', R.LOUVRE)], hotel=far)
        self.assertEqual(legs.warnings, [])
        self.assertEqual(legs.from_hotel.status, 'ready')

    async def test_no_hotel_or_no_place_means_no_hotel_legs(self):
        legs = await travel_legs.day_legs([R.stop('10:00', 'Louvre', R.LOUVRE)])
        self.assertIsNone(legs.from_hotel)
        legs = await travel_legs.day_legs([R.stop('10:00')], hotel=HOTEL)
        self.assertIsNone(legs.to_hotel)

    async def test_unconfirmed_and_same_place(self):
        legs = await travel_legs.day_legs(
            [R.stop('10:00', 'Nowhere', status='unverified'), R.stop('12:00', 'Louvre', R.LOUVRE)],
            hotel=TripHotel(name='Louvre Hotel', lat=R.LOUVRE[0], lon=R.LOUVRE[1]))
        self.assertEqual((legs.from_hotel.to_stop, legs.from_hotel.status), (1, 'unconfirmed'))
        self.assertEqual((legs.to_hotel.from_stop, legs.to_hotel.status), (2, 'same_place'))


def chat(text, plan_days=4, destination='Busan, South Korea'):
    return LemonChatRequest(provider='mock', messages=[{'role': 'user', 'content': text}],
                            plan_summary='Day 1: Busan Harbor Bridge', plan_days=plan_days,
                            plan_destination=destination)


class SetHotelChatTests(unittest.IsolatedAsyncioTestCase):
    # Lemon's fact check (DECISIONS 079) stands in for the map.
    async def finder(self, name, destination):
        self.asked = (name, destination)
        if 'nowhere' in name.lower():
            return HotelCheckResponse(status='not_found')
        if 'cafe' in name.lower():
            return HotelCheckResponse(status='not_a_hotel', found_name='Lotte Cafe')
        if 'broken' in name.lower():
            raise RuntimeError('offline')
        if 'down' in name.lower():
            return HotelCheckResponse(status='unavailable')
        return HotelCheckResponse(status='verified', hotel=TripHotel(
            name='Lotte Hotel Busan', place_id='lotte', lat=35.157, lon=129.056, source='user'))

    async def send(self, text, **extra):
        return await chat_parser.parse_chat(chat(text, **extra), hotel_lookup=self.finder)

    async def test_staying_at_on_some_days(self):
        result = await self.send("We're staying at the Lotte Hotel Busan on days 3 and 4")
        self.assertEqual(result.intent, 'edit_plan')
        self.assertEqual(self.asked, ('Lotte Hotel Busan', 'Busan, South Korea'))
        edit = result.edit
        self.assertEqual((edit.action, edit.days, edit.hotel.source, edit.hotel.name),
                         ('set_hotel', [3, 4], 'user', 'Lotte Hotel Busan'))
        self.assertEqual(result.reply, 'On it! 🏨 Setting Lotte Hotel Busan as your hotel for days 3 and 4.')

    async def test_whole_trip_and_ranges(self):
        result = await self.send('change our hotel to Lotte Hotel')
        self.assertEqual(result.edit.days, [])
        self.assertIn('for the whole trip', result.reply)
        result = await self.send("I'm staying at Lotte Hotel for days 2-4")
        self.assertEqual(result.edit.days, [2, 3, 4])
        self.assertIn('days 2 to 4', result.reply)

    async def test_not_found_asks_for_details(self):
        result = await self.send("we're staying at Nowhere Inn")
        self.assertIsNone(result.edit)
        self.assertIn('couldn\'t find a hotel called "Nowhere Inn" in Busan', result.reply)
        self.assertIn('choose another hotel', result.reply)
        result = await self.send("we're staying at Lotte Cafe")
        self.assertIsNone(result.edit)
        self.assertIn("found Lotte Cafe in Busan, but it isn't a place to stay", result.reply)

    async def test_unchecked_changes_nothing(self):
        for name in ('Broken Hotel', 'Down Hotel'):
            result = await self.send(f"we're staying at {name}")
            self.assertIsNone(result.edit)
            self.assertEqual(result.reply, chat_parser.HOTEL_UNCHECKED_REPLY)
        no_place = await chat_parser.parse_chat(chat("we're staying at Lotte Hotel", destination=None),
                                                hotel_lookup=self.finder)
        self.assertIsNone(no_place.edit)

    async def test_days_past_the_plan_are_asked_about(self):
        result = await self.send("we're staying at Lotte Hotel on day 9", plan_days=4)
        self.assertIsNone(result.edit)
        self.assertIn('Your plan has 4 days', result.reply)

    async def test_a_models_hotel_is_never_trusted(self):
        edit = PlanEdit(action='set_hotel', hotel_name='Lotte', hotel={'name': 'Fake', 'lat': 0, 'lon': 0})
        kept, reply = chat_parser._edit_reply(edit, 4, '')
        self.assertIsNone(kept.hotel)
        self.assertEqual(reply, '')
        asked, reply = chat_parser._edit_reply(PlanEdit(action='set_hotel'), 4, '')
        self.assertIsNone(asked)
        self.assertIn('Which hotel', reply)

    def test_only_set_hotel_may_leave_out_the_day(self):
        self.assertIsNotNone(LemonChatResponse(reply='', edit={'action': 'set_hotel', 'hotel_name': 'X'}).edit)
        self.assertIsNone(LemonChatResponse(reply='', edit={'action': 'swap_activity', 'stop': 1}).edit)
        edit = PlanEdit(action='set_hotel', days=[4, 3, 3, 0, 40, True])
        self.assertEqual(edit.days, [3, 4])


if __name__ == '__main__':
    unittest.main()
