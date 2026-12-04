"""
Can the traveller really get from one stop to the next in time? (DECISIONS 074 B)

There is no fixed distance limit. A hop (two consecutive stops with a place;
meals and free time between them are bridged over) is a problem when the
fastest way between them takes longer than the gap between their times:

- During planning there are no extra calls: the straight-line distance at a
  generous CAR_KMH (about 2-3 times a real city taxi) is the estimate, so only
  hops that are impossible even in the best case are caught.
- With real routes (/lemon/legs), the fastest of walking, taxi and bus/subway is
  used, and a pair with no route at all is a problem too.

Times are read from the plan ("09:00", "9:30 am", "2 pm", "09:00-11:00" takes the
start). Stops whose times can't be compared (words like "Morning", the same
time twice, out of order) are reported as time clashes and their hops are not
checked. All of this is pure: no network, no models.
"""
import math
import re
from typing import List, Optional, Tuple

from models.itinerary import ItineraryActivity, ReachWarning
from services.poi_lookup import metres_between

CAR_KMH = 60.0
_TIME_RE = re.compile(r"^\s*(\d{1,2})(?:\s*[:.h]\s*(\d{2}))?\s*(a\.?\s?m\.?|p\.?\s?m\.?)?", re.IGNORECASE)


def parse_time(text: Optional[str]) -> Optional[int]:
    """Minutes after midnight for a slot's start time, or None when it isn't a
    clock time."""
    t = (text or "").strip().lower()
    if t.startswith("noon"):
        return 12 * 60
    if t.startswith("midnight"):
        return 0
    m = _TIME_RE.match(t)
    if not m:
        return None
    hours, minutes, half = int(m.group(1)), m.group(2), m.group(3)
    if minutes is None and half is None:
        return None  # a bare number ("9") says too little
    minutes = int(minutes or 0)
    if minutes > 59:
        return None
    if half:
        if not 1 <= hours <= 12:
            return None
        hours = hours % 12 + (12 if half.startswith("p") else 0)
    elif hours > 23:
        return None
    return hours * 60 + minutes


def point(stop: ItineraryActivity) -> Optional[Tuple[float, float]]:
    """(lat, lon) of a stop matched on the map."""
    if stop.place_status == "verified" and isinstance(stop.lat, (int, float)) \
            and isinstance(stop.lon, (int, float)):
        return (float(stop.lat), float(stop.lon))
    return None


def has_place(stop: ItineraryActivity) -> bool:
    """A stop at a named place, confirmed or not. Others (meals, free time)
    are bridged over."""
    return point(stop) is not None or stop.place_status == "unverified"


def hops(stops: List[ItineraryActivity]) -> List[Tuple[int, int, List[int]]]:
    """(from_stop, to_stop, via) for consecutive stops with a place, 1-based;
    `via` are the stops without one in between."""
    found, previous, between = [], None, []
    for number, stop in enumerate(stops, start=1):
        if not has_place(stop):
            if previous is not None:
                between.append(number)
            continue
        if previous is not None:
            found.append((previous, number, between))
        previous, between = number, []
    return found


def name_of(stop: ItineraryActivity) -> str:
    return (stop.location or "").strip() or stop.activity.strip()


def gap_minutes(stops: List[ItineraryActivity], a: int, b: int) -> Optional[int]:
    """Minutes between two stops' times; None when they can't be compared."""
    start, end = parse_time(stops[a - 1].time), parse_time(stops[b - 1].time)
    if start is None or end is None or end <= start:
        return None
    return end - start


def estimate_minutes(a: Tuple[float, float], b: Tuple[float, float]) -> int:
    """The best case by car: straight line at CAR_KMH."""
    return max(1, math.ceil(metres_between(*a, *b) / 1000 / CAR_KMH * 60))


def _warning(stops, kind, a, b, **fields) -> ReachWarning:
    return ReachWarning(kind=kind, from_stop=a, to_stop=b,
                        from_name=name_of(stops[a - 1])[:120], to_name=name_of(stops[b - 1])[:120],
                        from_time=(stops[a - 1].time or "")[:40], to_time=(stops[b - 1].time or "")[:40],
                        **fields)


def time_clashes(stops: List[ItineraryActivity]) -> List[ReachWarning]:
    """Times that aren't clock times, repeat, or go backwards."""
    found, previous = [], None
    for number, stop in enumerate(stops, start=1):
        minutes = parse_time(stop.time)
        if minutes is None:
            found.append(_warning(stops, "time_clash", number, number, clash="unreadable"))
            continue
        if previous is not None:
            before, at = previous
            if minutes == at:
                found.append(_warning(stops, "time_clash", before, number, clash="same"))
            elif minutes < at:
                found.append(_warning(stops, "time_clash", before, number, clash="order"))
        previous = (number, minutes)
    return found


def _too_far(stops, a, b) -> Optional[ReachWarning]:
    pa, pb, gap = point(stops[a - 1]), point(stops[b - 1]), gap_minutes(stops, a, b)
    if pa is None or pb is None or gap is None:
        return None
    needed = estimate_minutes(pa, pb)
    if needed <= gap:
        return None
    return _warning(stops, "too_far", a, b, needed_minutes=needed, mode="drive", estimate=True)


def estimate_warnings(stops: List[ItineraryActivity]) -> List[ReachWarning]:
    """Hops that can't be made even at CAR_KMH in a straight line."""
    return [w for a, b, _ in hops(stops) if (w := _too_far(stops, a, b)) is not None]


def day_warnings(stops: List[ItineraryActivity]) -> List[ReachWarning]:
    """What a plan or an edited day carries: time clashes, then estimates."""
    return time_clashes(stops) + estimate_warnings(stops)


def legs_warnings(stops: List[ItineraryActivity], legs) -> List[ReachWarning]:
    """The same check with looked-up routes (models.legs.Leg). A leg that
    couldn't be routed falls back to the estimate."""
    found = time_clashes(stops)
    for leg in legs:
        a, b = leg.from_stop, leg.to_stop
        if leg.status == "no_route":
            found.append(_warning(stops, "no_route", a, b))
            continue
        if leg.status == "unavailable":
            if (w := _too_far(stops, a, b)) is not None:
                found.append(w)
            continue
        if leg.status != "ready":
            continue
        gap = gap_minutes(stops, a, b)
        modes = [(m.minutes, name) for name, m in
                 (("walk", leg.walk), ("drive", leg.drive), ("transit", leg.transit)) if m is not None]
        if gap is None or not modes:
            continue
        needed, mode = min(modes)
        if needed > gap:
            found.append(_warning(stops, "too_far", a, b, needed_minutes=needed, mode=mode))
    return found


def is_travel_problem(warning: ReachWarning) -> bool:
    return warning.kind in ("too_far", "no_route")


_MODE_WORDS = {"walk": "on foot", "drive": "by car", "transit": "by public transport"}


def fix_request(stops: List[ItineraryActivity], warnings: List[ReachWarning]) -> str:
    """What the corrective rewrite of a day is asked to fix: hops that don't
    fit, time clashes, and places that couldn't be found on the map."""
    lines = []
    for w in warnings:
        if w.kind == "too_far":
            gap = gap_minutes(stops, w.from_stop, w.to_stop)
            lines.append(f"- {w.from_name} ({w.from_time}) to {w.to_name} ({w.to_time}) takes about "
                         f"{w.needed_minutes} min {_MODE_WORDS.get(w.mode or 'drive')}, but there are only "
                         f"{gap} min between them.")
        elif w.kind == "no_route":
            lines.append(f"- There is no way to travel from {w.from_name} to {w.to_name}.")
        elif w.clash == "same":
            lines.append(f"- {w.from_name} and {w.to_name} are both at {w.to_time}.")
        elif w.clash == "order":
            lines.append(f"- {w.to_name} ({w.to_time}) is earlier than {w.from_name} ({w.from_time}), "
                         "the stop before it.")
        elif w.clash == "unreadable":
            lines.append(f"- {w.from_name} has no clock time (\"{w.from_time}\").")
    unfound = [name_of(s) for s in stops if s.place_status == "unverified"]
    if unfound:
        lines.append("- These places couldn't be found on the map; replace them with real places nearby: "
                     + "; ".join(unfound[:10]) + ".")
    return "\n".join(lines)
