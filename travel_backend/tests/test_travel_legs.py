"""Offline tests for DECISIONS 074 part A: travel between a day's stops.
Run from travel_backend: python -m unittest tests.test_travel_legs -v
"""
import asyncio
import sys
import types
import unittest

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

from models.itinerary import ItineraryActivity
from models.legs import LegsRequest
from routers import lemon
from services import travel_legs

GION = (35.0037, 135.7788)
KIYOMIZU = (34.9949, 135.7850)
ARASHIYAMA = (35.0094, 135.6668)


def placed(name, point):
    return ItineraryActivity(time='09:00', activity=name, location=name, place_status='verified',
                             place_id=name, lat=point[0], lon=point[1])


def unconfirmed(name):
    return ItineraryActivity(time='12:00', activity=name, location=name, place_status='unverified')


def meal(name='Lunch nearby'):
    return ItineraryActivity(time='13:00', activity=name)


class FakeRouter:
    """Stands in for Geoapify: metres = 1000 per call, time by mode."""
    def __init__(self, fail_modes=(), no_route=(), delay=0.0):
        self.calls = []
        self.fail_modes, self.no_route, self.delay = set(fail_modes), set(no_route), delay

    async def __call__(self, a, b, mode):
        self.calls.append((a, b, mode))
        if self.delay:
            await asyncio.sleep(self.delay)
        if mode in self.fail_modes:
            raise RuntimeError('quota')
        if mode in self.no_route:
            return None
        seconds = {'walk': 720, 'drive': 300, 'approximated_transit': 540}[mode]
        return {'metres': 900.0, 'seconds': float(seconds)}


class TravelLegsTests(unittest.TestCase):
    def setUp(self):
        travel_legs._cache.clear()
        self._real = travel_legs._route
        self.router = FakeRouter()
        travel_legs._route = self.router

    def tearDown(self):
        travel_legs._route = self._real
        travel_legs._cache.clear()

    def legs(self, stops, **kwargs):
        return asyncio.run(travel_legs.day_legs(stops, **kwargs)).legs

    def test_consecutive_places_get_three_modes(self):
        legs = self.legs([placed('Gion', GION), placed('Kiyomizu', KIYOMIZU)])
        self.assertEqual(len(legs), 1)
        leg = legs[0]
        self.assertEqual((leg.from_stop, leg.to_stop, leg.status), (1, 2, 'ready'))
        self.assertEqual((leg.walk.minutes, leg.walk.metres), (12, 900))
        self.assertEqual(leg.drive.minutes, 5)
        self.assertEqual(leg.transit.minutes, 9)
        self.assertEqual(sorted(c[2] for c in self.router.calls),
                         ['approximated_transit', 'drive', 'walk'])
        # Geoapify wants latitude first.
        self.assertEqual(self.router.calls[0][0], GION)

    def test_meal_without_a_place_is_bridged(self):
        legs = self.legs([placed('Gion', GION), meal(), meal('Free time'), placed('Kiyomizu', KIYOMIZU)])
        self.assertEqual(len(legs), 1)
        self.assertEqual((legs[0].from_stop, legs[0].to_stop, legs[0].via), (1, 4, [2, 3]))

    def test_leading_and_trailing_meals_make_no_leg(self):
        legs = self.legs([meal('Breakfast'), placed('Gion', GION), meal('Dinner')])
        self.assertEqual(legs, [])
        self.assertEqual(self.router.calls, [])

    def test_unconfirmed_stop_is_not_routed(self):
        legs = self.legs([placed('Gion', GION), unconfirmed('Hanamiya Kissa'),
                          placed('Kiyomizu', KIYOMIZU)])
        self.assertEqual([(l.from_stop, l.to_stop, l.status) for l in legs],
                         [(1, 2, 'unconfirmed'), (2, 3, 'unconfirmed')])
        self.assertEqual(self.router.calls, [])

    def test_same_spot_needs_no_travel(self):
        legs = self.legs([placed('Gion', GION), placed('Gion corner', (35.0038, 135.7789))])
        self.assertEqual(legs[0].status, 'same_place')
        self.assertEqual(self.router.calls, [])

    def test_one_failed_mode_keeps_the_others(self):
        travel_legs._route = FakeRouter(fail_modes={'approximated_transit'})
        leg = self.legs([placed('Gion', GION), placed('Kiyomizu', KIYOMIZU)])[0]
        self.assertEqual(leg.status, 'ready')
        self.assertIsNone(leg.transit)
        self.assertIsNotNone(leg.walk)

    def test_no_transit_route_is_null_not_an_error(self):
        travel_legs._route = FakeRouter(no_route={'approximated_transit'})
        leg = self.legs([placed('Gion', GION), placed('Kiyomizu', KIYOMIZU)])[0]
        self.assertEqual(leg.status, 'ready')
        self.assertIsNone(leg.transit)

    def test_every_mode_failing_is_unavailable(self):
        travel_legs._route = FakeRouter(fail_modes={'walk', 'drive', 'approximated_transit'})
        leg = self.legs([placed('Gion', GION), placed('Kiyomizu', KIYOMIZU)])[0]
        self.assertEqual(leg.status, 'unavailable')

    def test_failures_are_not_cached(self):
        travel_legs._route = FakeRouter(fail_modes={'walk', 'drive', 'approximated_transit'})
        stops = [placed('Gion', GION), placed('Kiyomizu', KIYOMIZU)]
        self.legs(stops)
        travel_legs._route = self.router
        self.assertEqual(self.legs(stops)[0].status, 'ready')

    def test_routes_are_cached(self):
        stops = [placed('Gion', GION), placed('Kiyomizu', KIYOMIZU)]
        self.legs(stops)
        self.legs(stops)
        self.assertEqual(len(self.router.calls), 3)

    def test_out_of_time_legs_are_unavailable(self):
        travel_legs._route = FakeRouter(delay=0.5)
        leg = self.legs([placed('Gion', GION), placed('Arashiyama', ARASHIYAMA)], budget=0.05)[0]
        self.assertEqual(leg.status, 'unavailable')
        self.assertIsNone(leg.walk)

    def test_parses_both_geoapify_formats(self):
        self.assertEqual(travel_legs._parse({'results': [{'distance': 900, 'time': 720}]}),
                         {'metres': 900.0, 'seconds': 720.0})
        self.assertEqual(travel_legs._parse({'features': [{'properties': {'distance': 5, 'time': 6}}]}),
                         {'metres': 5.0, 'seconds': 6.0})
        self.assertIsNone(travel_legs._parse({'results': []}))
        self.assertIsNone(travel_legs._parse('nonsense'))


class LegsEndpointTests(unittest.TestCase):
    def setUp(self):
        travel_legs._cache.clear()
        self._real_route, self._real_day = travel_legs._route, travel_legs.day_legs
        travel_legs._route = FakeRouter()

    def tearDown(self):
        travel_legs._route, travel_legs.day_legs = self._real_route, self._real_day
        travel_legs._cache.clear()

    def test_endpoint_returns_legs(self):
        body = LegsRequest(activities=[placed('Gion', GION), placed('Kiyomizu', KIYOMIZU)])
        result = asyncio.run(lemon.travel_between_stops(body))
        self.assertEqual(result.legs[0].status, 'ready')

    def test_endpoint_never_errors(self):
        async def broken(*args, **kwargs):
            raise RuntimeError('boom')
        travel_legs.day_legs = broken
        body = LegsRequest(activities=[placed('Gion', GION), placed('Kiyomizu', KIYOMIZU)])
        result = asyncio.run(lemon.travel_between_stops(body))
        self.assertEqual([(l.from_stop, l.to_stop, l.status) for l in result.legs],
                         [(1, 2, 'unavailable')])

    def test_request_limits(self):
        with self.assertRaises(Exception):
            LegsRequest(activities=[])
        with self.assertRaises(Exception):
            LegsRequest(activities=[meal()] * 21)


if __name__ == '__main__':
    unittest.main()
