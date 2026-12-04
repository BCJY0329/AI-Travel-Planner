"""
Lemon's hotel suggestion for a plan (DECISIONS 078).

The hotel nearest the middle of all the plan's confirmed places, so each day's
trips out and back stay short. Geoapify gives a hotel's name, address and
location only: there are no prices, stars or ratings, so Lemon picks by
location alone and the app says to check prices and reviews before booking.

- The search widens until it finds hotels: SEARCH_RADII_METRES around the
  middle. Each search is one Geoapify Places request (1 credit) through
  poi_lookup's shared limiter, cached for a day; errors are not cached.
- `suggest` returns up to MAX_OPTIONS hotels, nearest first. Never raises:
  no confirmed places, no hotels, a failed lookup or running out of
  BUDGET_SECONDS all give [] and the plan keeps going without a hotel.

The HTTP client and settings are imported lazily; tests replace `_search`.
"""
import asyncio
import logging
from typing import List, Optional, Tuple

from models.itinerary import ItineraryDay, TripHotel
from services import poi_lookup, reachability
from services.ttl_cache import TTLCache

logger = logging.getLogger("lemon_ai")

SEARCH_RADII_METRES = (2000, 5000, 10000)
MAX_OPTIONS = 6
REQUEST_TIMEOUT_SECONDS = 8.0
BUDGET_SECONDS = 12.0
_cache = TTLCache(ttl_seconds=24 * 3600, max_entries=2000)


async def _search(lat: float, lon: float, radius_m: int) -> List[dict]:
    """One Geoapify Places search for hotels in a circle:
    [{name, address, lat, lon, place_id}]. Raises when the call fails."""
    import httpx
    from config import settings
    await poi_lookup._limiter().wait()
    async with httpx.AsyncClient(timeout=REQUEST_TIMEOUT_SECONDS) as client:
        resp = await client.get(f"{settings.GEOAPIFY_BASE_URL}/v2/places", params={
            "categories": "accommodation.hotel",
            "filter": f"circle:{lon},{lat},{int(radius_m)}",
            "bias": f"proximity:{lon},{lat}",
            "limit": 20, "lang": "en", "apiKey": settings.GEOAPIFY_API_KEY})
        resp.raise_for_status()
        data = resp.json()
    found = []
    for feature in (data.get("features") or []) if isinstance(data, dict) else []:
        try:
            props = feature["properties"]
            lon_, lat_ = feature["geometry"]["coordinates"][:2]
        except (KeyError, IndexError, TypeError, ValueError):
            continue
        name = str(props.get("name") or "").strip()
        if not name or not isinstance(lat_, (int, float)) or not isinstance(lon_, (int, float)):
            continue
        found.append({"name": name[:200], "address": (props.get("formatted") or None),
                      "lat": float(lat_), "lon": float(lon_), "place_id": props.get("place_id")})
    return found


def middle(days: List[ItineraryDay]) -> Optional[Tuple[float, float]]:
    """The average position of every confirmed place in the plan."""
    points = [p for d in days for a in d.activities if (p := reachability.point(a)) is not None]
    if not points:
        return None
    return (sum(p[0] for p in points) / len(points), sum(p[1] for p in points) / len(points))


async def _nearby(lat: float, lon: float, radius_m: int) -> List[dict]:
    key = (round(lat, 3), round(lon, 3), radius_m)
    return await _cache.get_or_fetch(key, lambda: _search(lat, lon, radius_m))


async def _pick(centre: Tuple[float, float]) -> List[TripHotel]:
    for radius in SEARCH_RADII_METRES:
        found = await _nearby(centre[0], centre[1], radius)
        if found:
            break
    else:
        return []
    seen, hotels = set(), []
    for h in sorted(found, key=lambda h: poi_lookup.metres_between(centre[0], centre[1], h["lat"], h["lon"])):
        key = h["name"].casefold()
        if key in seen:
            continue
        seen.add(key)
        address = h.get("address")
        hotels.append(TripHotel(name=h["name"], address=str(address)[:300] if address else None,
                                lat=h["lat"], lon=h["lon"], place_id=h.get("place_id"),
                                source="suggested"))
        if len(hotels) == MAX_OPTIONS:
            break
    return hotels


async def suggest(days: List[ItineraryDay], budget: float = BUDGET_SECONDS) -> List[TripHotel]:
    centre = middle(days)
    if centre is None:
        return []
    try:
        return await asyncio.wait_for(_pick(centre), budget)
    except Exception as e:  # a plan never fails for want of a hotel
        logger.info("Hotel suggestion unavailable (%s)", type(e).__name__)
        return []
