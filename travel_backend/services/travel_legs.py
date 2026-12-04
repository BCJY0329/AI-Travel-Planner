"""
Travel between a day's stops (DECISIONS 074 part A; Geoapify only, 075).

For each pair of consecutive stops that have a place, the time and distance on
foot (`walk`), by taxi (`drive`) and by public transport (`approximated_transit`,
an estimate built from OpenStreetMap routes, without timetables or lines).

- Stops with no set place (meals, free time: no coordinates and no
  place_status) are bridged over: the leg runs from the stop before to the stop
  after, and lists them in `via`.
- A stop Lemon couldn't confirm ('unverified') has no coordinates, so legs to and
  from it are 'unconfirmed' and cost nothing.
- Each mode is one Geoapify routing request (1 credit per waypoint pair), through
  poi_lookup's shared limiter (5 per second for all Geoapify calls). Routes are
  cached for a day by coordinates and mode; errors are not cached.
- Never raises: whatever isn't done when the budget runs out is 'unavailable'.
  The lookups keep running and fill the cache, so a reload gets them at once.
- With the day's hotel (DECISIONS 078), two more legs: from the hotel to the
  first stop with a place, and from the last one back. They never raise
  warnings, since a day has no fixed start or end.
- A pair where every mode answered "no route" is 'no_route'. The answer also
  carries the day's reachability warnings with these real times
  (services/reachability.py, DECISIONS 076).

The HTTP client and settings are imported lazily; tests replace `_route`.
"""
import asyncio
import logging
from typing import List, Optional

from models.itinerary import ItineraryActivity, TripHotel
from models.legs import Leg, LegMode, LegsResponse
from services import poi_lookup, reachability
from services.ttl_cache import TTLCache

logger = logging.getLogger("lemon_ai")

MODES = {"walk": "walk", "drive": "drive", "transit": "approximated_transit"}
REQUEST_TIMEOUT_SECONDS = 8.0
# The backend's answer for one day (the app waits 25 s; DECISIONS 074).
BUDGET_SECONDS = 20.0
SAME_PLACE_METRES = 40
_cache = TTLCache(ttl_seconds=24 * 3600, max_entries=5000)


async def _route(a: tuple, b: tuple, mode: str) -> Optional[dict]:
    """One Geoapify routing request: {metres, seconds}, or None when there is no
    route for this mode (e.g. no transit data). Raises when the call fails."""
    import httpx
    from config import settings
    await poi_lookup._limiter().wait()
    async with httpx.AsyncClient(timeout=REQUEST_TIMEOUT_SECONDS) as client:
        resp = await client.get(f"{settings.GEOAPIFY_BASE_URL}/v1/routing", params={
            "waypoints": f"{a[0]},{a[1]}|{b[0]},{b[1]}",
            "mode": mode, "format": "json", "apiKey": settings.GEOAPIFY_API_KEY})
        if resp.status_code in (400, 404):
            return None  # Geoapify found no route for this mode
        resp.raise_for_status()
        data = resp.json()
    return _parse(data)


def _parse(data) -> Optional[dict]:
    """Distance (m) and time (s) from either response format."""
    route = None
    if isinstance(data, dict):
        if isinstance(data.get("results"), list) and data["results"]:
            route = data["results"][0]
        elif isinstance(data.get("features"), list) and data["features"]:
            route = (data["features"][0] or {}).get("properties")
    if not isinstance(route, dict):
        return None
    metres, seconds = route.get("distance"), route.get("time")
    if not isinstance(metres, (int, float)) or not isinstance(seconds, (int, float)):
        return None
    return {"metres": float(metres), "seconds": float(seconds)}



_FAILED = object()  # a lookup that failed, as opposed to "no route"


async def _mode(a: tuple, b: tuple, mode: str):
    """A LegMode, None when Geoapify has no route for this mode, or _FAILED."""
    key = (round(a[0], 5), round(a[1], 5), round(b[0], 5), round(b[1], 5), mode)
    try:
        found = await _cache.get_or_fetch(key, lambda: _wrap(a, b, mode))
    except Exception as e:  # a failed call is not cached; the next load retries
        logger.warning("Route lookup failed (%s, %s)", mode, type(e).__name__)
        return _FAILED
    if not found:
        return None
    return LegMode(minutes=max(1, round(found["seconds"] / 60)), metres=round(found["metres"]))


async def _wrap(a: tuple, b: tuple, mode: str) -> dict:
    # {} caches "no route" so it isn't asked again today.
    return await _route(a, b, mode) or {}


def _status(a: Optional[tuple], b: Optional[tuple]) -> str:
    if a is None or b is None:
        return "unconfirmed"
    if poi_lookup.metres_between(*a, *b) <= SAME_PLACE_METRES:
        return "same_place"
    return "unavailable"  # until routed


def plan_legs(stops: List[ItineraryActivity]) -> List[Leg]:
    """The legs a day needs, before any routing: consecutive placed stops,
    with the no-place stops between them in `via`."""
    legs = []
    for start, end, via in reachability.hops(stops):
        a, b = reachability.point(stops[start - 1]), reachability.point(stops[end - 1])
        legs.append(Leg(from_stop=start, to_stop=end, via=via, status=_status(a, b)))
    return legs


def hotel_legs(stops: List[ItineraryActivity], hotel: Optional[TripHotel]) -> tuple:
    """(from_hotel, to_hotel) before routing; (None, None) without a hotel or
    a stop with a place. Stop 0 is the hotel."""
    placed = [n for n, s in enumerate(stops, start=1) if reachability.has_place(s)]
    if hotel is None or not placed:
        return None, None
    home = (hotel.lat, hotel.lon)
    first, last = placed[0], placed[-1]
    out = Leg(from_stop=0, to_stop=first, via=list(range(1, first)),
              status=_status(home, reachability.point(stops[first - 1])))
    back = Leg(from_stop=last, to_stop=0, via=list(range(last + 1, len(stops) + 1)),
               status=_status(reachability.point(stops[last - 1]), home))
    return out, back


async def _fill(leg: Leg, a: tuple, b: tuple) -> None:
    found = await asyncio.gather(*(_mode(a, b, mode) for mode in MODES.values()))
    leg.walk, leg.drive, leg.transit = (None if f is _FAILED else f for f in found)
    if leg.walk or leg.drive or leg.transit:
        leg.status = "ready"
    elif not any(f is _FAILED for f in found):
        leg.status = "no_route"  # every mode answered: there is no way there


async def day_legs(stops: List[ItineraryActivity], budget: float = BUDGET_SECONDS,
                   hotel: Optional[TripHotel] = None) -> LegsResponse:
    legs = plan_legs(stops)
    out, back = hotel_legs(stops, hotel)

    def where(n):
        return (hotel.lat, hotel.lon) if n == 0 else reachability.point(stops[n - 1])

    tasks = []
    for leg in legs + [x for x in (out, back) if x is not None]:
        if leg.status == "unavailable":
            tasks.append(asyncio.ensure_future(_fill(leg, where(leg.from_stop), where(leg.to_stop))))
    if tasks:
        # Unfinished legs stay 'unavailable'; their lookups carry on into the
        # cache (shielded there), but these tasks are cancelled.
        _, pending = await asyncio.wait(tasks, timeout=budget)
        for task in pending:
            task.cancel()
        if pending:
            logger.warning("Travel legs: %d of %d still routing after %.0fs",
                           len(pending), len(tasks), budget)
    return LegsResponse(legs=legs, warnings=reachability.legs_warnings(stops, legs),
                        from_hotel=out, to_hotel=back)
