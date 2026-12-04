"""Offline tests for DECISIONS 074 part B: can each stop be reached in time?
Run from travel_backend: python -m unittest tests.test_reachability -v
"""
import asyncio
import json
import re
import sys
import types
import unittest
from unittest.mock import patch

# Same isolation as test_auto_provider: no SDKs, no config, no network.
for module_name, class_name, name in [
    ('groq_provider', 'GroqProvider', 'groq'),
    ('gemini_provider', 'GeminiProvider', 'gemini'),
    ('openrouter_provider', 'OpenRouterProvider', 'openrouter'),
]:
    module = types.ModuleType('services.llm_providers.' + module_name)
    async def unavailable(self, *args):
        raise RuntimeError('offline')
    setattr(module, class_name, type(class_name, (), {'name': name, 'generate_json': unavailable}))
    sys.modules.setdefault(module.__name__, module)
for module_name, function_name in [('weather', 'get_forecast'), ('places', 'get_attractions')]:
    module = types.ModuleType('routers.' + module_name)
    async def context(**kwargs):
        return {}
    setattr(module, function_name, context)
    sys.modules.setdefault(module.__name__, module)

from models.itinerary import ItineraryActivity, ItineraryDay, MustVisit, PlanEditRequest, TripRequest
from models.legs import Leg, LegMode, LegsResponse
from services import itinerary_builder as builder, reachability as reach, travel_legs

LOUVRE = (48.8606, 2.3376)
ORSAY = (48.8600, 2.3266)      # under 1 km from the Louvre
VERSAILLES = (48.8049, 2.1204)  # about 17 km from the Louvre
TOKYO = (35.6812, 139.7671)
KYOTO = (34.9858, 135.7588)
PLACES = {'Louvre': LOUVRE, 'Orsay': ORSAY, 'Versailles': VERSAILLES}


def stop(time, name=None, point=None, status=None):
    if point is not None:
        status = 'verified'
    return ItineraryActivity(time=time, activity=f'Visit {name}' if name else 'Lunch', location=name,
                             place_status=status, lat=point[0] if point else None,
                             lon=point[1] if point else None, place_id=name if point else None)


def mode(minutes):
    return LegMode(minutes=minutes, metres=minutes * 80)


class TimeTests(unittest.TestCase):
    def test_reads_clock_times(self):
        cases = {'09:00': 540, '9:00': 540, '9.30': 570, '14:30': 870, '9 am': 540, '9:30 pm': 1290,
                 '12 pm': 720, '12 am': 0, '2PM': 840, '09:00-11:00': 540, '9:00 am – 11:00': 540,
                 'noon': 720, '18h30': 1110}
        for text, minutes in cases.items():
            self.assertEqual(reach.parse_time(text), minutes, text)

    def test_words_and_nonsense_are_not_times(self):
        for text in ['Morning', 'Afternoon', '', None, '9', '25:00', '13 pm', '09:75', 'TBD']:
            self.assertIsNone(reach.parse_time(text), text)

    def test_time_clashes(self):
        stops = [stop('09:00', 'Louvre', LOUVRE), stop('Morning', 'Orsay', ORSAY),
                 stop('09:00', 'Versailles', VERSAILLES), stop('08:00'), stop('12:00')]
        clashes = reach.time_clashes(stops)
        self.assertEqual([(w.clash, w.from_stop, w.to_stop) for w in clashes],
                         [('unreadable', 2, 2), ('same', 1, 3), ('order', 3, 4)])
        self.assertEqual(clashes[0].from_time, 'Morning')
        self.assertEqual(clashes[1].to_name, 'Versailles')
        self.assertEqual(reach.time_clashes([stop('09:00'), stop('10:00')]), [])


class EstimateTests(unittest.TestCase):
    def test_absurd_hop_is_caught(self):
        warnings = reach.estimate_warnings([stop('09:00', 'Kyoto Station', KYOTO),
                                            stop('10:00', 'Tokyo Station', TOKYO)])
        self.assertEqual(len(warnings), 1)
        w = warnings[0]
        self.assertEqual((w.kind, w.mode, w.estimate, w.from_name, w.to_time),
                         ('too_far', 'drive', True, 'Kyoto Station', '10:00'))
        self.assertGreater(w.needed_minutes, 300)  # ~365 km at 60 km/h

    def test_realistic_hops_pass(self):
        self.assertEqual(reach.estimate_warnings([stop('09:00', 'Louvre', LOUVRE),
                                                  stop('09:30', 'Versailles', VERSAILLES)]), [])

    def test_meals_are_bridged(self):
        stops = [stop('09:00', 'Louvre', LOUVRE), stop('09:05'), stop('09:10', 'Versailles', VERSAILLES)]
        warnings = reach.estimate_warnings(stops)
        self.assertEqual([(w.from_stop, w.to_stop) for w in warnings], [(1, 3)])

    def test_unclear_times_and_unconfirmed_places_are_skipped(self):
        far = [stop('Morning', 'Louvre', LOUVRE), stop('09:10', 'Versailles', VERSAILLES)]
        self.assertEqual(reach.estimate_warnings(far), [])
        same = [stop('09:10', 'Louvre', LOUVRE), stop('09:10', 'Versailles', VERSAILLES)]
        self.assertEqual(reach.estimate_warnings(same), [])
        unconfirmed = [stop('09:00', 'Louvre', LOUVRE), stop('09:01', 'Nowhere', status='unverified')]
        self.assertEqual(reach.estimate_warnings(unconfirmed), [])

    def test_day_warnings_lists_clashes_first(self):
        stops = [stop('09:00', 'Louvre', LOUVRE), stop('09:10', 'Versailles', VERSAILLES), stop('Evening')]
        self.assertEqual([w.kind for w in reach.day_warnings(stops)], ['time_clash', 'too_far'])


class RealRouteTests(unittest.TestCase):
    stops = [stop('09:00', 'Louvre', LOUVRE), stop('09:10', 'Orsay', ORSAY)]

    def warnings(self, leg):
        return reach.legs_warnings(self.stops, [leg])

    def test_fastest_mode_counts_walking_too(self):
        leg = Leg(from_stop=1, to_stop=2, status='ready', walk=mode(12), drive=mode(15), transit=mode(14))
        [w] = self.warnings(leg)
        self.assertEqual((w.kind, w.mode, w.needed_minutes, w.estimate), ('too_far', 'walk', 12, False))

    def test_fits_when_one_mode_is_quick_enough(self):
        leg = Leg(from_stop=1, to_stop=2, status='ready', walk=mode(25), drive=mode(8))
        self.assertEqual(self.warnings(leg), [])

    def test_no_route_is_a_problem(self):
        [w] = self.warnings(Leg(from_stop=1, to_stop=2, status='no_route'))
        self.assertEqual((w.kind, w.from_name, w.to_name), ('no_route', 'Louvre', 'Orsay'))
        self.assertTrue(reach.is_travel_problem(w))

    def test_unrouted_leg_falls_back_to_the_estimate(self):
        stops = [stop('09:00', 'Louvre', LOUVRE), stop('09:05', 'Versailles', VERSAILLES)]
        [w] = reach.legs_warnings(stops, [Leg(from_stop=1, to_stop=2, status='unavailable')])
        self.assertTrue(w.estimate)
        self.assertEqual(reach.legs_warnings(stops, [Leg(from_stop=1, to_stop=2, status='unconfirmed')]), [])

    def test_fix_request_names_every_problem(self):
        stops = [stop('09:00', 'Louvre', LOUVRE), stop('09:05', 'Versailles', VERSAILLES),
                 stop('09:05', 'Hanamiya Kissa', status='unverified'), stop('Evening')]
        text = reach.fix_request(stops, reach.day_warnings(stops))
        self.assertIn('Louvre (09:00) to Versailles (09:05) takes about', text)
        self.assertIn('only 5 min between them', text)
        self.assertIn('Versailles and Hanamiya Kissa are both at 09:05', text)
        self.assertIn('Lunch has no clock time ("Evening")', text)
        self.assertIn('replace them with real places nearby: Hanamiya Kissa', text)


class LegsNoRouteTests(unittest.TestCase):
    def setUp(self):
        travel_legs._cache.clear()
        self._real = travel_legs._route

    def tearDown(self):
        travel_legs._route = self._real
        travel_legs._cache.clear()

    def test_every_mode_without_a_route_is_no_route(self):
        async def none(a, b, m):
            return None
        travel_legs._route = none
        stops = [stop('09:00', 'Louvre', LOUVRE), stop('10:00', 'Versailles', VERSAILLES)]
        result = asyncio.run(travel_legs.day_legs(stops))
        self.assertEqual(result.legs[0].status, 'no_route')
        self.assertEqual([w.kind for w in result.warnings], ['no_route'])

    def test_a_failure_among_no_routes_stays_unavailable(self):
        async def mixed(a, b, m):
            if m == 'walk':
                raise RuntimeError('quota')
            return None
        travel_legs._route = mixed
        stops = [stop('09:00', 'Louvre', LOUVRE), stop('10:00', 'Versailles', VERSAILLES)]
        self.assertEqual(asyncio.run(travel_legs.day_legs(stops)).legs[0].status, 'unavailable')

    def test_legs_carry_real_time_warnings(self):
        async def slow(a, b, m):
            return {'metres': 900.0, 'seconds': 1200.0}
        travel_legs._route = slow
        result = asyncio.run(travel_legs.day_legs([stop('09:00', 'Louvre', LOUVRE), stop('09:10', 'Orsay', ORSAY)]))
        self.assertEqual([(w.kind, w.needed_minutes) for w in result.warnings], [('too_far', 20)])


# --- Planning: warnings and the one corrective rewrite ---------------------------------

async def _offline(*args, **kwargs):
    raise RuntimeError('offline')


async def _find(name, centre):
    point = PLACES.get(name)
    return {'place_id': name, 'lat': point[0], 'lon': point[1], 'name': name} if point else None


async def _centre(destination):
    return {'lat': 48.85, 'lon': 2.35, 'radius_m': 40000}


def trip(**extra):
    base = dict(destination='Paris, France', start_date='2026-11-10', end_date='2026-11-10', provider='fake')
    return TripRequest(**{**base, **extra})


class FakeProvider:
    """Answers the plan with `first` and a fix ("Rework day") with `fixed`."""
    name = 'fake'

    def __init__(self, first, fixed=None, extra=None):
        self.first, self.fixed, self.extra = first, fixed, extra or {}
        self.prompts = []

    async def generate_json(self, system, prompt):
        self.prompts.append(prompt)
        acts = self.fixed if 'Rework day' in prompt and self.fixed is not None else self.first
        days = re.findall(r'(\d+): (\d{4}-\d{2}-\d{2})', prompt.split('Generate ONLY')[1])
        return json.dumps({'summary': 'Yay!', 'days': [
            dict({'day': int(n), 'date': d, 'activities': acts}, **self.extra) for n, d in days]})


def act(time, name, ref=None):
    return {'time': time, 'activity': f'Visit {name}', 'location': name, 'place_ref': ref}


TOO_FAST = [act('10:00', 'Louvre'), act('10:10', 'Versailles')]
FIXED = [act('10:00', 'Louvre'), act('12:00', 'Versailles')]


class _Patched(unittest.IsolatedAsyncioTestCase):
    """Place lookups answered from PLACES; no other network."""
    def setUp(self):
        self.patches = [patch.object(builder, '_spots_for', _offline),
                        patch.object(builder, '_centre_for', _centre),
                        patch.object(builder, '_find_place', _find)]
        for p in self.patches:
            p.start()

    def tearDown(self):
        for p in self.patches:
            p.stop()

    async def plan(self, provider, **extra):
        with patch.object(builder, 'get_provider', return_value=provider):
            return await builder.build_itinerary(trip(**extra))


class PlanFixTests(_Patched):
    async def test_impossible_hop_gets_one_fix_that_is_kept_when_better(self):
        provider = FakeProvider(TOO_FAST, FIXED)
        result = await self.plan(provider)
        self.assertEqual(len(provider.prompts), 2)
        self.assertIn('Rework day 1', provider.prompts[1])
        self.assertIn('Louvre (10:00) to Versailles (10:10) takes about', provider.prompts[1])
        self.assertEqual([a.time for a in result.days[0].activities], ['10:00', '12:00'])
        self.assertEqual(result.days[0].warnings, [])
        self.assertEqual(result.days[0].activities[1].place_status, 'verified')

    async def test_a_fix_that_is_no_better_is_dropped(self):
        provider = FakeProvider(TOO_FAST, TOO_FAST)
        result = await self.plan(provider)
        self.assertEqual(len(provider.prompts), 2)
        [w] = result.days[0].warnings
        self.assertEqual((w.kind, w.estimate, w.from_name, w.to_name), ('too_far', True, 'Louvre', 'Versailles'))

    async def test_no_fix_without_enough_time_left(self):
        provider = FakeProvider(TOO_FAST, FIXED)
        with patch.object(builder, 'FIX_MIN_SECONDS', 10 ** 6):
            result = await self.plan(provider)
        self.assertEqual(len(provider.prompts), 1)
        self.assertEqual(len(result.days[0].warnings), 1)

    async def test_a_fix_that_drops_a_must_visit_is_dropped(self):
        must = MustVisit(name='Louvre', place_id='Louvre', lat=LOUVRE[0], lon=LOUVRE[1])
        first = [act('10:00', 'Louvre', 'P1'), act('10:10', 'Versailles')]
        provider = FakeProvider(first, [act('10:00', 'Orsay'), act('12:00', 'Versailles')])
        result = await self.plan(provider, must_visit=[must])
        self.assertIn('Keep these must-visit places', provider.prompts[1])
        self.assertEqual(result.days[0].activities[0].location, 'Louvre')
        self.assertEqual(result.days[0].activities[1].time, '10:10')

    async def test_time_clashes_are_reported_but_never_fixed(self):
        provider = FakeProvider([act('Morning', 'Louvre'), act('11:00', 'Orsay'), act('11:00', 'Versailles')])
        result = await self.plan(provider)
        self.assertEqual(len(provider.prompts), 1)
        self.assertEqual([w.clash for w in result.days[0].warnings], ['unreadable', 'same'])
        self.assertIn('24-hour start time', builder.SYSTEM_PROMPT)

    async def test_warnings_from_a_model_are_ignored(self):
        fake = {'kind': 'no_route', 'from_stop': 1, 'to_stop': 2}
        provider = FakeProvider([act('10:00', 'Louvre'), act('12:00', 'Orsay')], extra={'warnings': [fake]})
        result = await self.plan(provider)
        self.assertEqual(result.days[0].warnings, [])

    async def test_demo_plans_get_no_warnings(self):
        result = await builder.build_itinerary(trip(provider='mock'))
        self.assertTrue(all(d.warnings == [] for d in result.days))


class FixDayEditTests(_Patched):
    def current(self):
        return [ItineraryDay(day=1, date='2026-11-10', activities=[
            stop('10:00', 'Louvre', LOUVRE), stop('10:15', 'Orsay', ORSAY)])]

    async def test_fix_day_uses_real_route_times(self):
        legs = LegsResponse(legs=[], warnings=reach.legs_warnings(self.current()[0].activities, [
            Leg(from_stop=1, to_stop=2, status='ready', walk=mode(30), drive=mode(20))]))
        async def fake_legs(stops):
            return legs
        provider = FakeProvider(FIXED, FIXED)
        req = PlanEditRequest(trip=trip(), days=self.current(), action='fix_day', day=1)
        with patch.object(builder, 'get_provider', return_value=provider), \
                patch.object(builder, '_legs_for', fake_legs):
            result = await builder.edit_day(req)
        self.assertIn('Louvre (10:00) to Orsay (10:15) takes about 20 min by car', provider.prompts[0])
        self.assertEqual([a.time for a in result.day.activities], ['10:00', '12:00'])
        self.assertEqual(result.day.warnings, [])

    async def test_fix_day_without_routes_uses_the_estimate(self):
        async def no_legs(stops):
            return None
        days = [ItineraryDay(day=1, date='2026-11-10', activities=[
            stop('10:00', 'Louvre', LOUVRE), stop('10:05', 'Versailles', VERSAILLES)])]
        provider = FakeProvider(FIXED, FIXED)
        req = PlanEditRequest(trip=trip(), days=days, action='fix_day', day=1)
        with patch.object(builder, 'get_provider', return_value=provider), \
                patch.object(builder, '_legs_for', no_legs):
            await builder.edit_day(req)
        self.assertIn('Louvre (10:00) to Versailles (10:05) takes about', provider.prompts[0])

    async def test_edited_days_carry_fresh_warnings(self):
        provider = FakeProvider(TOO_FAST)
        req = PlanEditRequest(trip=trip(), days=self.current(), action='regenerate_day', day=1)
        with patch.object(builder, 'get_provider', return_value=provider):
            result = await builder.edit_day(req)
        self.assertEqual([w.kind for w in result.day.warnings], ['too_far'])


if __name__ == '__main__':
    unittest.main()
