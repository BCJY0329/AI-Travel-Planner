"""Travel between a day's stops (DECISIONS 074 part A, 075)."""
from typing import List, Literal, Optional
from pydantic import BaseModel, Field

from models.itinerary import ItineraryActivity, ReachWarning, TripHotel


class LegsRequest(BaseModel):
    """One day's stops, in order, as the plan has them."""
    activities: List[ItineraryActivity] = Field(..., min_length=1, max_length=20)
    # The day's hotel (DECISIONS 078): adds the trips out to the first place
    # and back from the last.
    hotel: Optional[TripHotel] = None


class LegMode(BaseModel):
    minutes: int
    metres: int


class Leg(BaseModel):
    """Getting from one placed stop to the next.

    `from_stop` and `to_stop` are 1-based stop numbers; 0 is the day's hotel
    (DECISIONS 078), in `from_hotel` and `to_hotel` only. `via` lists the stops in
    between that have no set place (a meal, free time), so the app can show the
    leg bridging over them. status:
      'ready'       at least one mode was worked out;
      'same_place'  both stops are at the same spot (no travel);
      'unconfirmed' one end is a place Lemon couldn't confirm on the map;
      'no_route'    Geoapify has no route on foot, by car or by public transport;
      'unavailable' routing failed or ran out of time.
    A mode is null when Geoapify had no route for it. Public transport is an
    estimate (Geoapify's approximated_transit); no fares are given.
    """
    from_stop: int
    to_stop: int
    via: List[int] = Field(default_factory=list)
    status: Literal['ready', 'same_place', 'unconfirmed', 'no_route', 'unavailable']
    walk: Optional[LegMode] = None
    drive: Optional[LegMode] = None
    transit: Optional[LegMode] = None


class LegsResponse(BaseModel):
    legs: List[Leg] = Field(default_factory=list)
    # The day's warnings with real route times (DECISIONS 074 B): they replace
    # the ones the plan came with, which were straight-line estimates.
    warnings: List[ReachWarning] = Field(default_factory=list)
    # With a hotel (DECISIONS 078): out to the first stop with a place (stops
    # before it in `via`) and back from the last one. They are shown only:
    # a day has no fixed start, so they never raise warnings.
    from_hotel: Optional[Leg] = None
    to_hotel: Optional[Leg] = None
