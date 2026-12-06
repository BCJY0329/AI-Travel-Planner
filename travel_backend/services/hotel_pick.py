"""
Lemon's hotel pick for a plan (DECISIONS 078, 079).

Where she looks: around the traveller's must-visit places when they gave any
(day trips far outside the destination left out), otherwise around the middle
of all the plan's confirmed places. Geoapify gives each hotel's name, address
and location, and sometimes OpenStreetMap tags (stars, brand, a Wikidata link).
There are no prices or review scores.

How she picks (DECISIONS 079): the nearest MAX_CANDIDATES real hotels go to
the AI, which chooses ONE by its ref and says why in one short sentence. The
AI can only choose from the list, never add a hotel; an unknown ref, bad
output, a failure or running out of time means the nearest hotel, with a plain
reason. The chosen hotel comes first in the options, the rest nearest first.

- The search widens until it finds hotels: SEARCH_RADII_METRES around the
  centre. Each search is one Geoapify Places request (1 credit) through
  poi_lookup's shared limiter, cached for a day; errors are not cached.
- `suggest` never raises: no centre, no hotels, a failed lookup or running out
  of its budget give [] and the plan keeps going without a hotel.

The HTTP client and settings are imported lazily; tests replace `_search` and
`_ask_model`.
"""
import asyncio
import json
import logging
import time
from typing import List, Optional, Sequence, Tuple

from models.itinerary import ItineraryDay, TripHotel, TripRequest
from services import poi_lookup, reachability
from services.text_sanitize import strip_markdown
from services.ttl_cache import TTLCache

logger = logging.getLogger("lemon_ai")

SEARCH_RADII_METRES = (2000, 5000, 10000)
MAX_OPTIONS = 6
MAX_CANDIDATES = 12
REQUEST_TIMEOUT_SECONDS = 8.0
BUDGET_SECONDS = 20.0
MODEL_SECONDS = 12.0          # the AI's share of the budget, at most
MIN_MODEL_SECONDS = 3.0       # less than this left: nearest, no AI call
_cache = TTLCache(ttl_seconds=24 * 3600, max_entries=2000)

PICK_SYSTEM_PROMPT = """You are Lemon.ai, a travel planner choosing ONE hotel for a traveller from a \
list of real hotels found on the map near the places they want to see.

Pick the best hotel for this trip. Weigh:
- how close it is to their must-visit places (or the plan's places), from the distances given;
- how well known and established it is, from your own general knowledge (a hotel you don't \
recognise is not a bad hotel, just less known);
- whether it suits their budget level and group.

Rules:
- Choose ONLY from the list, by its ref (like "H3"). Never invent a hotel.
- Never state prices, star ratings, review scores or amenities unless the list gives them.
- The reason is ONE short sentence (under 25 words) for the traveller, about why it suits this \
trip. Plain text, no markdown.

Respond with ONLY a JSON object, no commentary and no code fences:
{"pick": "H1", "reason": "..."}"""


async def _search(lat: float, lon: float, radius_m: int) -> List[dict]:
    """One Geoapify Places search for hotels in a circle: [{name, address,
    lat, lon, place_id, stars, brand, wikidata}]. Raises when the call fails."""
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
        raw = (props.get("datasource") or {}).get("raw") or {}
        raw = raw if isinstance(raw, dict) else {}
        found.append({"name": name[:200], "address": (props.get("formatted") or None),
                      "lat": float(lat_), "lon": float(lon_), "place_id": props.get("place_id"),
                      "stars": _stars(raw.get("stars")), "brand": _short(raw.get("brand") or props.get("brand")),
                      "wikidata": bool(raw.get("wikidata"))})
    return found


def _stars(value) -> Optional[float]:
    try:
        stars = float(str(value).strip().rstrip("S").strip())
    except (TypeError, ValueError):
        return None
    return stars if 1 <= stars <= 7 else None


def _short(value) -> Optional[str]:
    text = str(value or "").strip()[:80]
    return text or None


def middle(days: List[ItineraryDay]) -> Optional[Tuple[float, float]]:
    """The average position of every confirmed place in the plan."""
    points = [p for d in days for a in d.activities if (p := reachability.point(a)) is not None]
    return _average(points)


def _average(points: Sequence[Tuple[float, float]]) -> Optional[Tuple[float, float]]:
    if not points:
        return None
    return (sum(p[0] for p in points) / len(points), sum(p[1] for p in points) / len(points))


async def _nearby(lat: float, lon: float, radius_m: int) -> List[dict]:
    key = (round(lat, 3), round(lon, 3), radius_m)
    return await _cache.get_or_fetch(key, lambda: _search(lat, lon, radius_m))


async def _candidates(centre: Tuple[float, float]) -> List[dict]:
    """Unique hotels near `centre`, nearest first, each with `metres`."""
    for radius in SEARCH_RADII_METRES:
        found = await _nearby(centre[0], centre[1], radius)
        if found:
            break
    else:
        return []
    seen, hotels = set(), []
    for h in found:
        h = dict(h, metres=poi_lookup.metres_between(centre[0], centre[1], h["lat"], h["lon"]))
        hotels.append(h)
    hotels.sort(key=lambda h: h["metres"])
    unique = []
    for h in hotels:
        key = h["name"].casefold()
        if key not in seen:
            seen.add(key)
            unique.append(h)
    return unique[:MAX_CANDIDATES]


def _trip_hotel(h: dict, reason: Optional[str] = None) -> TripHotel:
    address = h.get("address")
    return TripHotel(name=h["name"], address=str(address)[:300] if address else None,
                     lat=h["lat"], lon=h["lon"], place_id=h.get("place_id"),
                     source="suggested", reason=reason)


def _km(metres: float) -> str:
    return f"{metres / 1000:.1f} km"


def pick_prompt(candidates: List[dict], trip: TripRequest, musts: List[dict]) -> str:
    target = ("the middle of their must-visit places" if musts else "the middle of their planned places")
    lines = [f"Trip: {trip.destination}, {trip.start_date} to {trip.end_date}, {trip.travelers} "
             f"traveller{'s' if trip.travelers != 1 else ''}, budget level {trip.budget_level}"
             + (f", interests: {', '.join(trip.interests)}" if trip.interests else "") + "."]
    if musts:
        lines.append("Must-visit places: " + ", ".join(m["name"] for m in musts) + ".")
    lines.append(f"\nHotels (ref | name | address | distance from {target} | map details):")
    for i, h in enumerate(candidates, 1):
        extra = []
        if h.get("stars"):
            extra.append(f"{h['stars']:g} stars on the map")
        if h.get("brand"):
            extra.append(f"brand {h['brand']}")
        if h.get("wikidata"):
            extra.append("has a Wikidata entry")
        near = ""
        if musts:
            dists = sorted((poi_lookup.metres_between(h["lat"], h["lon"], m["lat"], m["lon"]), m["name"])
                           for m in musts)
            near = "; nearest must-visits: " + ", ".join(f"{n} {_km(d)}" for d, n in dists[:3])
        lines.append(f"H{i} | {h['name']} | {h.get('address') or 'address unknown'} | {_km(h['metres'])}"
                     f"{near} | {', '.join(extra) or 'none'}")
    return "\n".join(lines) + "\n\nChoose the best one for this trip."


def read_pick(raw: str, count: int) -> Tuple[int, str]:
    """(index, reason) from the model's JSON; raises ValueError when it names a
    hotel that isn't on the list or gives no reason."""
    data = json.loads(raw)
    if not isinstance(data, dict):
        raise ValueError("not an object")
    ref = str(data.get("pick") or "").strip().upper()
    if not ref.startswith("H") or not ref[1:].isdigit() or not 1 <= int(ref[1:]) <= count:
        raise ValueError("pick is not on the list")
    reason = " ".join(strip_markdown(str(data.get("reason") or "")).split())[:240]
    if not reason:
        raise ValueError("no reason")
    return int(ref[1:]) - 1, reason


async def _ask_model(provider_name: str, system: str, user: str, seconds: float,
                     validate) -> str:
    """The pick from one provider (auto tries Groq, Gemini, OpenRouter)."""
    from services.llm_providers.auto_provider import AutoProvider
    from services.llm_providers.factory import get_provider
    provider = get_provider(provider_name)
    if isinstance(provider, AutoProvider):
        return await provider.generate_json(system, user, validate=validate,
                                            attempt_timeout=min(8.0, seconds), total_timeout=seconds)
    return await asyncio.wait_for(provider.generate_json(system, user), seconds)


def _fallback_reason(musts: List[dict]) -> str:
    return ("The closest hotel to your must-visit spots." if musts
            else "The closest hotel to the places in your plan.")


async def _choose(candidates: List[dict], trip: Optional[TripRequest], musts: List[dict],
                  deadline: float) -> List[TripHotel]:
    index, reason = 0, _fallback_reason(musts)
    seconds = min(MODEL_SECONDS, deadline - time.monotonic())
    if trip is not None and trip.provider.lower() != "mock" and len(candidates) > 1 \
            and seconds >= MIN_MODEL_SECONDS:
        try:
            raw = await asyncio.wait_for(
                _ask_model(trip.provider, PICK_SYSTEM_PROMPT, pick_prompt(candidates, trip, musts),
                           seconds, lambda value: read_pick(value, len(candidates))),
                seconds + 1.0)
            index, reason = read_pick(raw, len(candidates))
        except Exception as e:  # nearest it is
            logger.info("Hotel pick by AI unavailable (%s); using the nearest", type(e).__name__)
            index, reason = 0, _fallback_reason(musts)
    chosen = candidates[index]
    rest = [h for i, h in enumerate(candidates) if i != index]
    return [_trip_hotel(chosen, reason)] + [_trip_hotel(h) for h in rest[:MAX_OPTIONS - 1]]


async def suggest(days: List[ItineraryDay], budget: float = BUDGET_SECONDS,
                  musts: Optional[List[dict]] = None, trip: Optional[TripRequest] = None,
                  rank: bool = True, near: Optional[Tuple[float, float]] = None) -> List[TripHotel]:
    """Hotels for the plan, Lemon's pick first. `musts` are must-visit places
    with coordinates ({name, lat, lon}); `trip` lets the AI weigh budget and
    group (no trip, or rank=False: nearest first, no AI). `near` overrides the
    centre (the traveller's own hotel, for alternatives near it)."""
    musts = [m for m in (musts or []) if isinstance(m.get("lat"), (int, float))
             and isinstance(m.get("lon"), (int, float))]
    centre = near or _average([(m["lat"], m["lon"]) for m in musts]) or middle(days)
    if centre is None:
        return []
    deadline = time.monotonic() + budget
    try:
        candidates = await asyncio.wait_for(_candidates(centre), budget)
        if not candidates:
            return []
        if not rank:
            return [_trip_hotel(h) for h in candidates[:MAX_OPTIONS]]
        return await _choose(candidates, trip, musts, deadline)  # bounds its own AI call
    except Exception as e:  # a plan never fails for want of a hotel
        logger.info("Hotel suggestion unavailable (%s)", type(e).__name__)
        return []
