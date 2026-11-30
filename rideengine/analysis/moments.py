"""Moments between the badges (30 Nov 2026): levels on the tallies, and PRs on the climbs you repeat.

Three sizes of win, one celebration per ride (docs/fun.md): a badge (rare, kept), a climb PR (earned, by a
clear margin), a level (often: every 500 km, 5,000 m, 25 hours, 25 rides). Levels count indoor riding, as
the tallies do; PRs are road climbs only, as bests are. A level that is also a badge (1,000 km, 100 rides)
is the badge's moment, never both.
"""
from __future__ import annotations

from .collection import BADGES

# (id, label, step, unit): a level every `step` of the tally.
LEVELS = [
    ("km", "Distance", 500, "km"),
    ("ascent", "Climbing", 5000, "m"),
    ("hours", "In the saddle", 25, "h"),
    ("rides", "Rides", 25, "rides"),
]

# The badges that are a tally's round number: that crossing is the badge's moment, not a level's.
_BADGE_KIND = {"km": "total_km", "rides": "rides"}

PR_EARLIER = 3          # times up the climb before a PR can count
PR_MARGIN = 0.02        # faster than your best by 2%...
PR_MIN_S = 5            # ...or 5 seconds, whichever is bigger


def _amount(e, tally: str) -> float:
    if tally == "rides":
        return 1
    if tally == "km":
        return e.km or 0
    if tally == "ascent":
        return e.ascent or 0
    return e.hours or 0


def levels(es: list) -> dict:
    """Each tally's level now and how far to the next, and every level a ride crossed (oldest first).
    es: records entries, every visible ride indoors or out."""
    es = sorted(es, key=lambda e: e.start)
    badge_at = {t: {target for _, _, _, _, kind, target in BADGES if kind == k} for t, k in _BADGE_KIND.items()}
    tallies, crossings = [], []
    for tid, label, step, unit in LEVELS:
        total = 0.0
        for e in es:
            before = total
            total += _amount(e, tid)
            for lv in range(int(before // step) + 1, int(total // step) + 1):
                crossings.append({"ride_id": e.ride_id, "tally": tid, "label": label, "unit": unit, "level": lv,
                                  "threshold": lv * step, "badge": lv * step in badge_at.get(tid, set())})
        lv = int(total // step)
        tallies.append({"id": tid, "label": label, "unit": unit, "step": step, "value": round(total, 1),
                        "level": lv, "next": (lv + 1) * step, "to_next": round((lv + 1) * step - total, 1),
                        "progress": round((total - lv * step) / step, 3)})
    return {"tallies": tallies, "crossings": crossings}


def climb_prs(found: dict, indoor: set[str] | None = None) -> list[dict]:
    """Every PR and near miss on the climbs you repeat (repeats.find), oldest first. A PR is faster than
    every earlier time up the climb, with at least PR_EARLIER of them, by PR_MARGIN or PR_MIN_S, whichever
    is bigger. Faster than ever but short of that margin is "close": said quietly, not celebrated."""
    indoor = indoor or set()
    out = []
    for c in found.get("climbs", []):
        at = sorted((a for a in c.get("attempts", []) if a["ride_id"] not in indoor and a.get("seconds")),
                    key=lambda a: (a["start"], a.get("at") or 0))
        best, n = None, 0
        for i, a in enumerate(at):
            if best is not None and i >= PR_EARLIER and a["seconds"] < best["seconds"]:
                gain = best["seconds"] - a["seconds"]
                need = max(PR_MIN_S, PR_MARGIN * best["seconds"])
                kind = "pr" if gain >= need else "close"
                n += kind == "pr"
                out.append({"kind": kind, "ride_id": a["ride_id"], "climb_id": c.get("id"), "name": c.get("name"),
                            "km": round((c.get("length_m") or 0) / 1000, 1), "grade": c.get("grade"),
                            "at": a.get("at"), "seconds": a["seconds"], "best_before": best["seconds"],
                            "best_before_start": best["start"], "faster_s": gain, "needed_s": round(need),
                            "nth": n if kind == "pr" else None, "times": i + 1})
            if best is None or a["seconds"] < best["seconds"]:
                best = a
    out.sort(key=lambda p: (p["at"] or 0))
    return out
