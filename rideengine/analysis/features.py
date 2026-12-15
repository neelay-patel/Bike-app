"""What each ride contributes to insights, worked out once when the ride arrives.

extract(ride) reads the ride's samples once (the slow part) and keeps a small JSON-able summary:
totals for tallies and bests, the ~300 m grid cells the route visits (route matching), where it
starts and ends (home), and the climbs detected in it (climb discovery). Everything after that
(routes, climbs, notes, tallies) works from these, without loading samples again, except timing
a ride on a newly found climb.

Bump VERSION when what's extracted changes; stored features with an older version are redone.
"""
from __future__ import annotations

from ..model import Ride
from .basics import summary
from .climbs import find_climbs
from .fitness import efficiency
from .goals import power_curve
from .train import work as train_work
from .headline import hold, watts_per_beat
from .repeats import Track
from . import zone2

VERSION = 14  # 2 HR recovery; 3 route shape; 4 indoor time; 5 power curve; 6 max HR; 7 avg power while pedalling;
              # 8 efficiency and durability (headline.py); 9 indoor trace, virtual route and world (mini cards);
              # 10 what the ride contained, for counting it against the plan (train.py); 11 cadence, pushes and
              # heart-rate drift in it, for the coach's one thing to try; 12 interval sets (effort.find_sets); 13 time at
              # each heart rate and a steady ride's drift (zone2.py); 14 flat, steady minutes at each heart rate
              # outdoors (zone2.flat_hist: the base without power)


def extract(ride: Ride) -> dict:
    s = summary(ride)
    f = {"v": VERSION, "ride_id": str(int(ride.start)), "start": ride.start, "end": ride.end,
         "indoor": ride.indoor, "km": s["km"] or 0.0,
         # The workout followed (a Kova session started on the Watch). No version bump: rides before 28 Nov 2026
         # never carried one, so older features are right without it.
         "workout": ride.workout or None, "moving_s": round((s["moving_h"] or 0) * 3600),
         "ascent_m": s["ascent_m"], "kmh": s["avg_kmh"], "avg_hr": s["avg_hr"],
         # Only measured power reaches a Ride (simulated power never does).
         "power": s["avg_power"] if ride.provenance.get("channel:power") else None,
         "hr_drop_60s": s["hr_drop_60s"], "max_hr": s["max_hr"],
         "power_curve": power_curve(ride.samples) if ride.provenance.get("channel:power") else {},
         "w_per_beat": watts_per_beat(ride) if ride.provenance.get("channel:power") else None,
         "m_per_beat": None, "hold": hold(ride),
         "cells": [], "first": None, "last": None, "bbox": None, "track_km": 0.0, "climbs": [],
         "work": train_work(ride), "hr_hist": zone2.hist(ride), "z2_drift": zone2.steady(ride),
         "z2_flat": zone2.flat_hist(ride)}
    if ride.indoor:
        # The indoor mini card's picture: the ride game's virtual route when there is one (Zwift sends its
        # made-up GPS), else the session's shape over time (power, else heart rate).
        f["trace"], f["trace_kind"] = trace(ride)
        t = Track.of(ride)
        if len(t.lat) >= 10:
            f["shape"] = shape(t)
            f["world"] = virtual_world(t.lat[0], t.lon[0])
        return f
    t = Track.of(ride)
    if len(t.lat) < 10:
        return f
    f["m_per_beat"] = None if f["w_per_beat"] else efficiency(ride)
    f.update(cells=sorted([list(c) for c in t.cells]), first=[t.lat[0], t.lon[0]], last=[t.lat[-1], t.lon[-1]],
             bbox=[min(t.lat), min(t.lon), max(t.lat), max(t.lon)], track_km=round(t.km, 2),
             climbs=[{"start": list(c["start"]), "end": list(c["end"]), "gain_m": c["gain_m"],
                      "length_m": c["length_m"]} for c in find_climbs(ride)],
             shape=shape(t))
    return f


def shape(t: Track, points: int = 48) -> list[list[float]]:
    """The route's outline for thumbnails: ~`points` points evenly along it, x east and y south,
    scaled into a unit square (aspect kept, centred). Only ever shown to the rider."""
    import math
    if len(t.lat) < 2 or t.d[-1] <= 0:
        return []
    k = math.cos(math.radians(sum(t.lat) / len(t.lat)))
    picks, j = [], 0
    for i in range(points + 1):
        target = t.d[-1] * i / points
        while j < len(t.d) - 1 and t.d[j] < target:
            j += 1
        picks.append((t.lon[j] * k, -t.lat[j]))
    xs, ys = [p[0] for p in picks], [p[1] for p in picks]
    span = max(max(xs) - min(xs), max(ys) - min(ys)) or 1e-9
    ox = (span - (max(xs) - min(xs))) / 2
    oy = (span - (max(ys) - min(ys))) / 2
    return [[round((x - min(xs) + ox) / span, 3), round((y - min(ys) + oy) / span, 3)] for x, y in picks]


def trace(ride: Ride, points: int = 48) -> tuple[list[float], str | None]:
    """The session over time in `points` steps, scaled 0..1: measured power if any, else heart rate."""
    for kind in ("power", "hr"):
        if kind == "power" and not ride.provenance.get("channel:power"):
            continue
        xs = [(s.t, getattr(s, kind)) for s in ride.samples if getattr(s, kind) is not None]
        if len(xs) < points:
            continue
        t0, span = xs[0][0], (xs[-1][0] - xs[0][0]) or 1
        bins: list[list[float]] = [[] for _ in range(points)]
        for t, v in xs:
            bins[min(points - 1, int((t - t0) / span * points))].append(v)
        avg, last = [], None
        for b in bins:
            last = sum(b) / len(b) if b else last
            avg.append(last)
        avg = [a if a is not None else next(x for x in avg if x is not None) for a in avg]
        lo, hi = min(avg), max(avg)
        return [round((a - lo) / ((hi - lo) or 1), 3) for a in avg], kind
    return [], None


def virtual_world(lat: float, lon: float) -> str | None:
    """The ride game's world a virtual track is in (rideengine/worlds.py): Zwift's made-up worlds sit on
    coordinates in the Pacific, the others on real cities' maps (New York on Central Park)."""
    from ..worlds import world_at
    w = world_at(lat, lon)
    return w[1] if w else None


class Brief:
    """Just enough of a ride for clean.hidden_reasons(), from its features."""

    def __init__(self, f: dict):
        self.start, self.end, self.indoor = f["start"], f["end"], f["indoor"]
        self.totals = {"distance_m": f["km"] * 1000, "moving_s": f["moving_s"]}
        self.samples: list = []


def visible_ids(feats: list[dict]) -> set[str]:
    """Rides that count: not false starts or empty recordings (clean.hidden_reasons)."""
    from ..clean import hidden_reasons
    hide = hidden_reasons([Brief(f) for f in feats])
    return {f["ride_id"] for i, f in enumerate(feats) if i not in hide}
