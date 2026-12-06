"""
Lemon's fact check for a hotel the traveller names (DECISIONS 079).

Before Lemon accepts a hotel, she looks it up herself, and it must pass three
checks:
  1. it exists: the map has a place whose name matches what was typed;
  2. it is somewhere to stay: that place is in an accommodation category
     (hotel, guest house, hostel...), not a restaurant or shop of the same name;
  3. it is in the destination: the search only looks inside the destination's
     circle (40 km for a city, 80 km for a region), so a same-name hotel in
     another city is never found.

How:
- One Geoapify geocoding request for the name inside the destination's circle.
  A matching result whose `category` is accommodation passes at once.
- When the geocoder gives no category for a match, one Geoapify Places request
  for accommodation within CONFIRM_METRES of it settles it (1 more credit, at
  most two matches are confirmed this way).
- The result, including "not found" and "not a hotel", is cached for a day per
  name and destination. A failed lookup is never cached and is reported as
  'unavailable': a hotel that could not be checked is never accepted.

Network edges (`_geocode`, `_lodging_near`) import settings and the HTTP client
lazily, so offline tests never load `config`; tests replace them.
"""
import logging
from typing import List, Optional

from models.chat import HotelCheckResponse
from models.itinerary import TripHotel
from services import poi_lookup
from services.geo_results import norm
from services.ttl_cache import TTLCache

logger = logging.getLogger("lemon_ai")

REQUEST_TIMEOUT_SECONDS = 8.0
CONFIRM_METRES = 150
MAX_CONFIRMS = 2
_AREAS = {"city", "state", "country", "county", "postcode", "suburb", "district", "street"}
_cache = TTLCache(ttl_seconds=24 * 3600, max_entries=2000)

# What a geocoder category starting with these words is called in a reply.
_KINDS = {
    "catering": "a place to eat or drink",
    "commercial": "a shop",
    "entertainment": "an attraction",
    "tourism": "an attraction",
    "leisure": "a park or leisure spot",
    "building": "a building",
    "public_transport": "a station or stop",
    "office": "an office",
    "education": "a school or college",
    "healthcare": "a clinic or hospital",
}


async def _geocode(params: dict) -> list:
    """One Geoapify geocoding request (lazy imports: see module docstring)."""
    import httpx
    from config import settings
    await poi_lookup._limiter().wait()
    async with httpx.AsyncClient(timeout=REQUEST_TIMEOUT_SECONDS) as client:
        resp = await client.get(f"{settings.GEOAPIFY_BASE_URL}/v1/geocode/search",
                                params={**params, "apiKey": settings.GEOAPIFY_API_KEY})
        resp.raise_for_status()
        data = resp.json()
    results = data.get("results") if isinstance(data, dict) else None
    return results if isinstance(results, list) else []


async def _lodging_near(lat: float, lon: float) -> List[dict]:
    """Places to stay within CONFIRM_METRES of a point: [{name, address, lat,
    lon, place_id}]. One Geoapify Places request; raises when it fails."""
    import httpx
    from config import settings
    await poi_lookup._limiter().wait()
    async with httpx.AsyncClient(timeout=REQUEST_TIMEOUT_SECONDS) as client:
        resp = await client.get(f"{settings.GEOAPIFY_BASE_URL}/v2/places", params={
            "categories": "accommodation",
            "filter": f"circle:{lon},{lat},{CONFIRM_METRES}",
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
        if name and isinstance(lat_, (int, float)) and isinstance(lon_, (int, float)):
            found.append({"name": name[:200], "address": props.get("formatted") or None,
                          "lat": float(lat_), "lon": float(lon_), "place_id": props.get("place_id")})
    return found


def _categories(result: dict) -> List[str]:
    value = result.get("category") or result.get("categories") or []
    if isinstance(value, str):
        value = [value]
    return [str(c) for c in value if c] if isinstance(value, list) else []


def _is_lodging(categories: List[str]) -> bool:
    return any(c == "accommodation" or c.startswith("accommodation.") for c in categories)


def _kind(categories: List[str]) -> Optional[str]:
    for c in categories:
        head = c.split(".")[0]
        if head in _KINDS:
            return _KINDS[head]
    return None


def _hotel(found: dict, fallback_name: str) -> dict:
    return {"status": "verified", "hotel": {
        "name": str(found.get("name") or fallback_name)[:200],
        "address": (str(found["address"])[:300] if found.get("address") else None),
        "lat": float(found["lat"]), "lon": float(found["lon"]),
        "place_id": found.get("place_id"), "source": "user"}}


async def _check(name: str, centre: dict) -> dict:
    """{'status', 'hotel'?, 'found_name'?, 'kind'?} for a name inside the
    destination's circle. Raises when a lookup fails."""
    lat, lon = centre["lat"], centre["lon"]
    results = await _geocode({
        "text": name, "format": "json", "limit": 5, "lang": "en",
        "bias": f"proximity:{lon},{lat}",
        "filter": f"circle:{lon},{lat},{int(centre['radius_m'])}",
    })
    matches = []
    for r in results:
        if not isinstance(r, dict) or r.get("result_type") in _AREAS:
            continue
        rlat, rlon = r.get("lat"), r.get("lon")
        shown = r.get("name") or ""
        if isinstance(rlat, (int, float)) and isinstance(rlon, (int, float)) and shown \
                and poi_lookup.same_place(name, shown):
            matches.append({"name": shown, "address": r.get("formatted") or r.get("address_line2"),
                            "lat": float(rlat), "lon": float(rlon), "place_id": r.get("place_id"),
                            "categories": _categories(r)})
    if not matches:
        return {"status": "not_found"}
    for m in matches:
        if _is_lodging(m["categories"]):
            return _hotel(m, name)
    # No category from the geocoder: a place to stay must be listed right there.
    confirms = 0
    for m in matches:
        if m["categories"] or confirms >= MAX_CONFIRMS:
            continue
        confirms += 1
        for h in await _lodging_near(m["lat"], m["lon"]):
            if poi_lookup.same_place(name, h["name"]) or poi_lookup.same_place(m["name"], h["name"]):
                return _hotel(h, name)
    first = matches[0]
    return {"status": "not_a_hotel", "found_name": first["name"], "kind": _kind(first["categories"])}


def _place(destination: str) -> str:
    return destination.split(",")[0].strip() or destination


def reply_for(status: str, name: str, destination: str, hotel: Optional[TripHotel] = None,
              found_name: Optional[str] = None, kind: Optional[str] = None) -> str:
    place = _place(destination)
    if status == "verified" and hotel is not None:
        where = f" ({hotel.address})" if hotel.address else ""
        return (f"Found it! 🏨 {hotel.name}{where} is a real place to stay in {place}, "
                "so I've added it to your trip.")
    if status == "not_found":
        return (f"I couldn't find a hotel called \"{name}\" in {place}. 🏨 It may not exist, or it may "
                "be listed under another name. Would you like to choose another hotel, or shall I "
                "pick one for you?")
    if status == "not_a_hotel":
        what = f"is {kind}" if kind else "isn't a hotel"
        return (f"I found {found_name or name} in {place}, but it {what}, not a place to stay. 🏨 "
                "Would you like to choose another hotel, or shall I pick one for you?")
    return ("I can't check hotels on the map right now. 🏨 Please try again in a moment, "
            "or let me pick one for you.")


async def check_hotel(name: str, destination: str) -> HotelCheckResponse:
    """Lemon's fact check for `name` in `destination`. Never raises: a lookup
    that fails is 'unavailable'."""
    name = " ".join(str(name or "").split())[:200]
    destination = str(destination or "").strip()[:120]
    if not name or not destination:
        return HotelCheckResponse(status="not_found", reply=reply_for("not_found", name, destination))
    try:
        centre = await poi_lookup.destination_centre(destination)
        if centre is None:
            raise LookupError("destination centre unavailable")
        key = (norm(name), round(centre["lat"], 3), round(centre["lon"], 3), int(centre["radius_m"]))
        found = await _cache.get_or_fetch(key, lambda: _check(name, centre))
    except Exception as e:
        logger.info("Hotel check unavailable (%s)", type(e).__name__)
        return HotelCheckResponse(status="unavailable", reply=reply_for("unavailable", name, destination))
    status = found.get("status")
    hotel = TripHotel(**found["hotel"]) if status == "verified" else None
    return HotelCheckResponse(
        status=status, hotel=hotel, found_name=found.get("found_name"),
        reply=reply_for(status, name, destination, hotel, found.get("found_name"), found.get("kind")))
