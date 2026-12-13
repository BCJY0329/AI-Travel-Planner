import asyncio
import logging
from typing import List
from fastapi import APIRouter, HTTPException, Query
from models.itinerary import TripRequest, ItineraryResponse, PlanEditRequest, PlanEditResponse
from models.chat import HotelCheckRequest, HotelCheckResponse, LemonChatRequest, LemonChatResponse
from services.itinerary_builder import EditFailed, build_itinerary, edit_day
from services.chat_parser import parse_chat
from services import popular_spots as spots_service
from models.media import MediaRequest, MediaResponse
from services import media_finder
from models.legs import LegsRequest, LegsResponse
from services import hotel_check, reachability, travel_legs

logger = logging.getLogger("lemon_ai")

router = APIRouter(prefix="/lemon", tags=["lemon-ai"])

# Clients only ever see these. Exception details stay in the server log, since
# provider errors can echo prompts, trip details or upstream responses.
_PLAN_FAILED = "Lemon couldn't build this itinerary right now. Please try again."
_CHAT_FAILED = "Lemon had trouble understanding that. Please try again."
_EDIT_FAILED = "Lemon had issues editing your plan. Your original plan is unchanged."
# The spots lookup can take ~35 s for a big city (Wikidata); it keeps running
# and caching after this, so a later request gets it at once.
SPOTS_WAIT_SECONDS = 60.0
# Places from photos and links (DECISIONS 073); the app waits 50 s.
MEDIA_WAIT_SECONDS = 45.0
# Lemon's hotel fact check (DECISIONS 079); the app waits 20 s.
HOTEL_WAIT_SECONDS = 15.0


@router.post("/plan", response_model=ItineraryResponse)
async def plan_trip(trip: TripRequest):
    """
    Generate a full itinerary in a single AI call, using real weather/attraction
    data as context. `provider` in the request body picks which LLM answers:
    'auto', 'groq', 'gemini', 'openrouter', or 'mock' (local demo output).
    Auto may attempt multiple providers before falling back to mock.
    """
    try:
        return await build_itinerary(trip)
    except Exception:
        logger.exception(f"Itinerary generation failed for provider '{trip.provider}' in /lemon/plan")
        raise HTTPException(status_code=502, detail=_PLAN_FAILED)


@router.post("/edit", response_model=PlanEditResponse)
async def edit_plan(payload: PlanEditRequest):
    """
    Change one day of an existing plan (DECISIONS 069): 'regenerate_day',
    'swap_activity' (one stop) or 'adjust_day' (from the traveller's words).
    Returns only the new day, for the app to preview before it replaces the old
    one. A real plan never gets a demo day: if every provider fails, this is a
    502 and the plan stays as it was.
    """
    try:
        return await edit_day(payload)
    except EditFailed:
        logger.warning("Day %d edit failed on every provider", payload.day)
        raise HTTPException(status_code=502, detail=_EDIT_FAILED)
    except Exception:
        logger.exception(f"Day edit failed for provider '{payload.trip.provider}' in /lemon/edit")
        raise HTTPException(status_code=502, detail=_EDIT_FAILED)


@router.get("/spots")
async def popular_spots(destination: str = Query(..., min_length=1, max_length=120),
                        interests: List[str] = Query(default_factory=list, max_length=12)):
    """
    Popular spots for Lemon's must-visit buttons (DECISIONS 069), most popular
    first: {status, destination, spots: [{name, place_id, lat, lon, popularity, kind}],
    picks: [names]}. `picks` are Lemon's choice for "surprise me", suited to
    `interests`. status: 'ready', 'none' (nothing found), 'too_broad' (a whole
    country: Lemon asks for a city or area) or 'unavailable' (a service failed
    or was slow).
    """
    try:
        result = await asyncio.wait_for(asyncio.shield(spots_service.popular_spots(destination)),
                                        SPOTS_WAIT_SECONDS)
        picks = spots_service.lemon_picks(result.get("spots", []), [i[:120] for i in interests])
        return {**result, "picks": [p["name"] for p in picks]}
    except asyncio.TimeoutError:
        logger.warning("Popular spots still loading after %.0fs", SPOTS_WAIT_SECONDS)
    except Exception as e:
        logger.warning("Popular spots unavailable (%s)", type(e).__name__)
    return {"status": "unavailable", "destination": destination, "spots": [], "picks": []}


@router.post("/media", response_model=MediaResponse)
async def media_places(payload: MediaRequest):
    """
    Places in up to 3 photos (base64) and up to 2 links (DECISIONS 073):
    {status, reply, candidates: [{name, city, country, confidence, evidence,
    source, status, place_id, lat, lon, matched_name, in_destination,
    distance_km}], suggested_destination}. Nothing is added to the trip here;
    the traveller confirms in the app. Images are never stored. Invalid images
    are a 422; everything else answers with a status (never a 502).
    """
    if not payload.images and not payload.links:
        raise HTTPException(status_code=422, detail="Send at least one photo or link.")
    try:
        return await asyncio.wait_for(media_finder.find_places(payload), MEDIA_WAIT_SECONDS)
    except ValueError as e:
        raise HTTPException(status_code=422, detail=str(e))
    except asyncio.TimeoutError:
        logger.warning("Media check took over %.0fs", MEDIA_WAIT_SECONDS)
    except Exception as e:
        logger.warning("Media check failed (%s)", type(e).__name__)
    return MediaResponse(status="unavailable", reply=media_finder.REPLY_UNAVAILABLE)


@router.post("/legs", response_model=LegsResponse)
async def travel_between_stops(payload: LegsRequest):
    """
    Travel between one day's stops (DECISIONS 074 part A, 075): for each pair of
    consecutive stops with a place, {from_stop, to_stop, via, status, walk,
    drive, transit}, each mode {minutes, metres} or null, plus the day's
    `warnings` with real route times (074 B). With the day's `hotel`, also
    `from_hotel` and `to_hotel` (stop 0 is the hotel; DECISIONS 078). Geoapify only; public
    transport is an estimate. Answers within about 20 s (the app waits 25 s) and
    never errors: anything not worked out is 'unavailable'.
    """
    try:
        return await travel_legs.day_legs(payload.activities, hotel=payload.hotel)
    except Exception as e:
        logger.warning("Travel legs failed (%s)", type(e).__name__)
    try:
        return LegsResponse(legs=travel_legs.plan_legs(payload.activities),
                            warnings=reachability.day_warnings(payload.activities))
    except Exception:
        return LegsResponse()


@router.post("/hotel", response_model=HotelCheckResponse)
async def check_hotel(payload: HotelCheckRequest):
    """
    Lemon's fact check for a hotel the traveller named before planning
    (DECISIONS 079): {status, hotel, found_name, reply}. It must exist, be a
    place to stay and be in the destination. status: 'verified' (`hotel` set,
    source 'user'), 'not_found', 'not_a_hotel' or 'unavailable'. Results are
    cached for a day. Never errors: anything that goes wrong is 'unavailable',
    and an unchecked hotel is never accepted.
    """
    try:
        return await asyncio.wait_for(hotel_check.check_hotel(payload.name, payload.destination),
                                      HOTEL_WAIT_SECONDS)
    except asyncio.TimeoutError:
        logger.warning("Hotel check took over %.0fs", HOTEL_WAIT_SECONDS)
    except Exception as e:
        logger.warning("Hotel check failed (%s)", type(e).__name__)
    return HotelCheckResponse(status="unavailable",
                              reply=hotel_check.reply_for("unavailable", payload.name, payload.destination))


@router.post("/chat", response_model=LemonChatResponse)
async def chat_intake(payload: LemonChatRequest):
    """
    One turn of the freeform trip-planning conversation. Send the full message
    history each time; get back Lemon's next reply plus whatever trip fields
    have been extracted so far. When `ready` is true and destination/start/end
    date are all present, the client follows up with POST /lemon/plan.
    """
    try:
        result = await parse_chat(payload)
    except Exception:
        logger.exception(f"Chat parsing failed for provider '{payload.provider}' in /lemon/chat")
        raise HTTPException(status_code=502, detail=_CHAT_FAILED)
    if result.destination_status == "verified":
        # Warm the cache so Lemon's popular spots are ready when the app asks.
        spots_service.prefetch(result.destination_label or result.destination)
    return result
