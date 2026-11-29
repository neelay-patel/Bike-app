"""Recovery and fitness: heart-rate recovery after each ride, and HRV, resting heart rate and VO2 max
trends from Apple Health (docs/recovery.md).

Rule-based, worked out against the rider's own usual range, never against population norms, and
always framed as training guidance, not medical advice. Recovery data is never shown to other people.

Metrics arrive as plain dicts: {"kind": ..., "t": unix seconds, "value": number, "source": ...}.
"""
from __future__ import annotations

import statistics
from datetime import date, datetime, timedelta, tzinfo

from ..model import Recording

# kind: (unit, lowest believable, highest believable, higher is better, label)
KINDS = {
    "hrv_sdnn": ("ms", 5, 300, True, "HRV"),
    "resting_hr": ("bpm", 25, 130, False, "Resting heart rate"),
    "vo2max": ("ml/kg/min", 10, 95, True, "VO2 max"),
    "hr_recovery_1min": ("bpm", 0, 120, True, "Cardio Recovery"),  # Apple's own one-minute drop
}

END_WINDOW_S = 30        # heart rate "at the end" = average of the workout's last 30 s
AFTER_TOL_S = 15         # the reading nearest 60 s (120 s) after the end, within this
RECENT_DAYS = 7          # "lately": the last 7 days with a reading
BASELINE_DAYS = 60       # "usual": the 60 days before that
MIN_BASELINE = 14        # days of readings needed before saying what's usual
DISCLAIMER = "Training guidance from your own data, not medical advice."


# --- after each ride -------------------------------------------------------------------------
def ride_recovery(rec: Recording) -> dict:
    """How far heart rate fell in the first one and two minutes after the workout ended.
    Empty when the watch didn't keep measuring."""
    if not rec.after:
        return {}
    end = [s.hr for s in rec.samples if s.hr is not None and s.t >= rec.end - END_WINDOW_S]
    if not end:
        return {}
    hr_end = sum(end) / len(end)
    out = {"hr_end": round(hr_end)}
    for secs in (60, 120):
        near = [s for s in rec.after if abs(s.t - (rec.end + secs)) <= AFTER_TOL_S and s.hr is not None]
        if near:
            hr = min(near, key=lambda s: abs(s.t - (rec.end + secs))).hr
            out[f"hr_drop_{secs}s"] = round(hr_end - hr)
    return out if "hr_drop_60s" in out else {}


# --- metrics ---------------------------------------------------------------------------------
def valid(m: dict) -> bool:
    k = KINDS.get(m.get("kind"))
    v = m.get("value")
    return bool(k) and isinstance(v, (int, float)) and k[1] <= v <= k[2] and isinstance(m.get("t"), (int, float))


def daily(metrics: list[dict], kind: str, tz: tzinfo | None = None) -> list[tuple[date, float]]:
    """One value per day (the day's average), oldest first."""
    days: dict[date, list[float]] = {}
    for m in metrics:
        if m["kind"] == kind:
            days.setdefault(datetime.fromtimestamp(m["t"], tz).astimezone(tz).date(), []).append(m["value"])
    return [(d, sum(v) / len(v)) for d, v in sorted(days.items())]


def trend(series: list[tuple[date, float]], today: date, higher_is_better: bool) -> dict:
    """Lately (last RECENT_DAYS) against usual (the BASELINE_DAYS before), in the rider's own range.
    status: "usual" | "better" | "worse" | "unknown" (not enough readings yet)."""
    recent = [v for d, v in series if today - timedelta(days=RECENT_DAYS) < d <= today]
    base = [v for d, v in series
            if today - timedelta(days=RECENT_DAYS + BASELINE_DAYS) < d <= today - timedelta(days=RECENT_DAYS)]
    out = {"latest": round(series[-1][1], 1) if series else None,
           "latest_date": series[-1][0].isoformat() if series else None,
           "recent": round(sum(recent) / len(recent), 1) if recent else None,
           "usual": None, "low": None, "high": None, "status": "unknown"}
    if len(base) < MIN_BASELINE or not recent:
        return out
    mean = statistics.fmean(base)
    sd = max(statistics.pstdev(base), 0.03 * mean)  # a floor, so a very steady baseline isn't twitchy
    out.update(usual=round(mean, 1), low=round(mean - sd, 1), high=round(mean + sd, 1))
    r = out["recent"]
    if r < mean - sd:
        out["status"] = "worse" if higher_is_better else "better"
    elif r > mean + sd:
        out["status"] = "better" if higher_is_better else "worse"
    else:
        out["status"] = "usual"
    return out


def readiness(hrv: dict, rhr: dict) -> dict:
    """One line on how recovered the rider looks, from HRV and resting heart rate together."""
    worse = [x for x in (hrv, rhr) if x["status"] == "worse"]
    known = [x for x in (hrv, rhr) if x["status"] != "unknown"]
    if not known:
        return {"status": "unknown",
                "text": "Wear your watch overnight for two weeks or so, and this will show how recovered you are."}
    if len(worse) == 2:
        return {"status": "strained", "text": "HRV is below your usual range and resting heart rate above it: "
                                              "your body may still be recovering. An easier day could pay off."}
    if hrv["status"] == "worse":
        return {"status": "watch", "text": "HRV has been below your usual range this week. "
                                           "Keep an eye on sleep and how hard you go."}
    if rhr["status"] == "worse":
        return {"status": "watch", "text": "Resting heart rate has been above your usual range this week. "
                                           "That can mean fatigue, stress or a cold coming on."}
    return {"status": "good", "text": "HRV and resting heart rate are in your usual range: recovery looks normal."}


# --- is it going the right way? (You's fitness card, Efforts' fitness card) -----------------------
WEEKS = 23               # columns: one per week, each the 4 weeks to that day
WINDOW_DAYS = 28
THEN_WEEKS = 13          # "then" is 13 weeks (about 90 days) back
STEADY = 0.10            # a change under a tenth of the range is steady
LITTLE = 0.20            # under a fifth is "a little"
ROWS = [  # kind, name, short name, decimals
    ("hrv_sdnn", "HRV", "HRV", 0),
    ("resting_hr", "Resting heart rate", "Resting", 1),
    ("vo2max", "VO2 max", "VO2 max", 1),
    ("hr_recovery_1min", "Cardio Recovery", "Recovery", 1),
]


PEAK = {"vo2max"}         # already a smoothed estimate: shown as Apple Health shows it (28 Nov 2026)


def weekly(points: list[tuple[date, float]], today: date, weeks: int = WEEKS, peak: bool = False) -> list[float | None]:
    """One value per week for the last `weeks` weeks, oldest first, ending today: the 4-week average. With
    `peak` (VO2 max), each week's highest reading instead, and this week the latest reading, so "now" and the
    best are the current and highest readings Apple Health shows; a week without one keeps the last reading
    of the 4 weeks before."""
    out = []
    for i in range(weeks - 1, -1, -1):
        end = today - timedelta(days=7 * i)
        v = [x for d, x in points if end - timedelta(days=WINDOW_DAYS) < d <= end]
        if not peak:
            out.append(round(sum(v) / len(v), 1) if v else None)
            continue
        week = [x for d, x in points if end - timedelta(days=7) < d <= end]
        if i == 0 or not week:
            out.append(round(v[-1], 1) if v else None)       # the latest reading (points are oldest first)
        else:
            out.append(round(max(week), 1))
    return out


def _num(v: float, decimals: int) -> str:
    return f"{v:.{decimals}f}" if decimals else str(int(round(v)))


def progress(points: list[tuple[date, float]], today: date, higher_is_better: bool, decimals: int,
             unit: str, peak: bool = False) -> dict | None:
    """Is this number going the right way? Now (the last 4 weeks) against then (13 weeks ago), sized
    against the rider's own range over the weeks shown. Arrows follow the number (direction); colour and
    words follow better or worse (status). None when there's nothing recent."""
    w = weekly(points, today, peak=peak)
    now = w[-1]
    known = [v for v in w if v is not None]
    if now is None or len(known) < 4:
        return None
    then = w[-1 - THEN_WEEKS]
    then_day = today - timedelta(days=7 * THEN_WEEKS)
    best = max(known) if higher_is_better else min(known)
    best_i = max(i for i, v in enumerate(w) if v == best)
    span = (max(known) - min(known)) or 1.0
    out = {"weeks": w, "now": now, "then": then, "then_month": then_day.strftime("%B"), "best": best,
           "best_index": best_i, "then_index": len(w) - 1 - THEN_WEEKS, "unit": unit, "decimals": decimals,
           "higher_is_better": higher_is_better}
    if then is None:
        out.update(status="unknown", direction="flat", word="New", text="Learning your trend")
        return out
    change = now - then
    size = abs(change) / span
    up = change > 0
    if size < STEADY:
        status, direction = "steady", "flat"
    else:
        status = "better" if up == higher_is_better else "worse"
        direction = "up" if up else "down"
    since = out["then_month"]
    amount = f"{_num(abs(change), 0 if abs(change) >= 2 else 1)}{' ' + unit if unit not in ('ml/kg/min',) else ''}"
    if status == "steady":
        word, text = "Steady", f"the same as {since}"
    else:
        word = ("A little better" if size < LITTLE else "Better") if status == "better" else "Worse"
        text = f"{'up' if up else 'down'} {amount} since {since}"
    best_month = (today - timedelta(days=7 * (len(w) - 1 - best_i))).strftime("%B")
    if best_i < len(w) - 4 and abs(best - now) / span > 0.25:
        text += f", off {best_month}'s best of {_num(best, decimals)}"
    elif status != "worse" and abs(best - now) / span <= 0.1:
        text += ", near your best"
    out.update(status=status, direction=direction, word=word, text=text, change=round(change, 1))
    return out


def fitness(metrics: list[dict], rides: list[dict], today: date, tz: tzinfo | None = None) -> dict:
    """The rows for "is it going the right way": HRV, resting heart rate, VO2 max and Cardio Recovery,
    from whatever the rider's watch sends. Without Cardio Recovery, Kova's own 1-minute drop after rides
    stands in. Rows with nothing recent are left out."""
    rows = []
    for kind, name, short, decimals in ROWS:
        unit, _, _, better_up, _ = KINDS[kind]
        if kind in PEAK:   # every reading, oldest first: the highest and the latest are single readings
            pts = [(datetime.fromtimestamp(m["t"], tz).astimezone(tz).date(), m["value"])
                   for m in sorted(metrics, key=lambda m: m["t"]) if m["kind"] == kind]
        else:
            pts = daily(metrics, kind, tz)
        sub = {"hrv_sdnn": "4-week average", "resting_hr": "4-week average · lower is better",
               "vo2max": "Latest reading", "hr_recovery_1min": "1-minute drop, 4-week average"}[kind]
        p = progress(pts, today, better_up, decimals, unit, peak=kind in PEAK) if pts else None
        if p is None and kind == "hr_recovery_1min":
            pts = [(datetime.fromtimestamp(r["start"], tz).astimezone(tz).date(), float(r["hr_drop_60s"]))
                   for r in rides if r.get("hr_drop_60s") is not None]
            p = progress(sorted(pts), today, True, decimals, unit) if pts else None
            name, sub = "Heart rate recovery", "1-minute drop after rides"
        if p is None:
            continue
        rows.append({"kind": kind, "name": name, "short": short, "sub": sub, **p})
    counted = [r for r in rows if r["status"] != "unknown"]
    better = sum(r["status"] == "better" for r in counted)
    steady = sum(r["status"] == "steady" for r in counted)
    since = rows[0]["then_month"] if rows else None
    text = None
    if counted:
        text = f"{better} of {len(counted)} getting better since {since}"
        if steady:
            text += f", {steady} steady"
    return {"rows": rows, "better": better, "counted": len(counted), "since": since, "text": text}


def summary(metrics: list[dict], rides: list[dict], today: date | None = None, tz: tzinfo | None = None,
            days: int = 180) -> dict:
    """Everything for the Recovery screen. rides: [{"ride_id", "start", "hr_drop_60s"}] for rides with
    post-ride heart rate. Series are trimmed to the last `days` days."""
    today = today or datetime.now(tz).astimezone(tz).date()
    cut = today - timedelta(days=days)
    out = {"disclaimer": DISCLAIMER}
    for kind, (unit, _, _, better_up, label) in KINDS.items():
        s = daily(metrics, kind, tz)
        t = trend(s, today, better_up)
        t.update(kind=kind, label=label, unit=unit, higher_is_better=better_up,
                 series=[{"date": d.isoformat(), "value": round(v, 1)} for d, v in s if d > cut])
        out[kind] = t
    vo2 = daily(metrics, "vo2max", tz)
    if vo2:
        old = [v for d, v in vo2 if d <= today - timedelta(days=90)]
        out["vo2max"]["change_90d"] = round(vo2[-1][1] - old[-1], 1) if old else None
        out["vo2max"]["note"] = "Apple Watch estimates VO2 max from outdoor walks, runs and hikes, not rides."
    out["readiness"] = readiness(out["hrv_sdnn"], out["resting_hr"])
    drops = [r for r in sorted(rides, key=lambda r: r["start"]) if r.get("hr_drop_60s") is not None]
    rr = {"count": len(drops), "latest": drops[-1] if drops else None,
          "best": max(drops, key=lambda r: r["hr_drop_60s"]) if drops else None,
          "series": [{"ride_id": r["ride_id"], "start": r["start"], "value": r["hr_drop_60s"]} for r in drops[-60:]]}
    if len(drops) >= 6:
        a = statistics.fmean(r["hr_drop_60s"] for r in drops[-3:])
        b = statistics.fmean(r["hr_drop_60s"] for r in drops[-6:-3])
        rr["trend"] = "faster" if a > b + 2 else "slower" if a < b - 2 else "steady"
    out["ride_recovery"] = rr
    out["fitness"] = fitness(metrics, rides, today, tz)
    return out
