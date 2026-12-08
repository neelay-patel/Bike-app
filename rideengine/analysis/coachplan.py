"""The coach plans the week; the engine referees (docs/train-method.md, principle 6; Neelay, 7 Dec 2026).

When the AI coach is on, it chooses this week's open sessions: which workout from the library, how big (`level`),
how long, and the watts every target starts from. It sees the rides, how they felt, what was ridden against the
targets, recovery's one word, the goal and the date. This module is the engine's half:

    library()                    the workouts the coach may choose from, with what each level asks
    limits(ctx)                  the limits for this week, in numbers, so the coach can stay inside them
    check(plan, ctx)             [] if the plan keeps within every limit, else what it broke, in a few words
    apply(session, entry)        the session as the coach sized it

A plan that breaks a limit goes back to the coach once with what it broke; if it still breaks one, the rules'
week stands (rideengine/analysis/plan.py). Standard library only.
"""
from __future__ import annotations

from datetime import date, timedelta

from .plan import JOB_OF, job_minutes, workout
from .today import hard, schedule

# What the coach may plan. Strength stays a reminder off the bike; the group ride is the rules' to place.
KINDS = ["surges", "thirty_fifteens", "sprint", "vo2", "steady", "threshold", "over_unders", "long", "endurance",
         "easy", "group"]
TIMED = ("long", "endurance", "easy", "group")      # sized by their minutes alone
LEVELS = [0.0, 0.25, 0.5, 0.75, 1.0]
JOB_MORE = 0.20               # a job's hard minutes grow at most 20% beyond the most ridden in full lately
AIM_STEP = 0.05               # the watts move at most 5% a week ...
AIM_ABOVE = 0.15              # ... and never more than 15% above the estimate from the best 20 minutes
WEEK_ABOVE = 0.10             # the week's hours at most 10% over the plan's
LONG_MORE_MIN = 30            # a long ride at most 30 min longer than the longest of the last 8 weeks
LONG_MAX_MIN = 300
SESSION_MIN, SESSION_MAX = 30, 120


def main_set(w: dict) -> str | None:
    """The main set in words ("3 × (12 × 30 s hard / 15 s easy), 3 min easy between"), else the ride's length."""
    sets = [s["set"] for s in w.get("steps") or [] if "set" in s and not s["set"].startswith("Added")]
    if sets:
        return sets[0]
    return f"{round((w.get('seconds') or 0) / 60)} min" if w.get("seconds") else None


def library() -> list[dict]:
    """Every workout the coach may choose: its job, and the main set at each level (an hour's session)."""
    out = []
    for k in KINDS:
        w = workout(k, 0.0, 60, True)
        row = {"kind": k, "title": w["title"], "job": JOB_OF[k], "what_for": w["purpose"]}
        if k in TIMED:
            row["size"] = "its minutes" + (" (a group ride stays a group ride: only its minutes may change)"
                                           if k == "group" else "")
        else:
            row["levels"] = {f"{lv:g}": f"{main_set(workout(k, lv, 60, True))} "
                                        f"({job_minutes(workout(k, lv, 60, True)).get(JOB_OF[k], 0):g} min of {JOB_OF[k]})"
                             for lv in LEVELS}
        out.append(row)
    return out


def limits(ctx: dict) -> dict:
    """ctx (from the backend): phase, weekly_hours, week_minutes_done (planned minutes of sessions already done or
    started), open (the rules' open sessions), job_ridden_min {job: the most minutes of its hard work ridden in one ride
    lately}, longest_min (the
    longest ride of the last 8 weeks), easy_week, hold (no step up: recovery low, or the last ride wrecked or hurt),
    aim_ref, estimate_w."""
    rules_hard = sum(1 for s in ctx["open"] if hard(s["kind"]))
    rules_long = max((round((s.get("seconds") or 0) / 60) for s in ctx["open"] if s["kind"] == "long"), default=0)
    cap = ctx["weekly_hours"] * 60 * (1 + WEEK_ABOVE)
    if ctx.get("easy_week"):
        cap = sum(round((s.get("seconds") or 0) / 60) for s in ctx["open"]) + ctx.get("week_minutes_done", 0)
    out = {"week_minutes_max": round(cap), "hard_sessions_max": rules_hard,
           "long_ride_max_min": min(LONG_MAX_MIN, max(rules_long, (ctx.get("longest_min") or 0) + LONG_MORE_MIN)),
           "session_min": SESSION_MIN, "session_max_min": SESSION_MAX,
           "job_minutes_max": {job: round(m * (1 if ctx.get("hold") else 1 + JOB_MORE), 1)
                               for job, m in (ctx.get("job_ridden_min") or {}).items() if m},
           "level_0_always_allowed": True,
           "no_hard_days_back_to_back": True, "no_more_hard_sessions_than_the_rules": True}
    if ctx.get("easy_week"):
        out["easy_week"] = "an easier week: no step up, and no more hard sessions or minutes than the rules"
    ref, est = ctx.get("aim_ref"), ctx.get("estimate_w")
    if ref and est:
        lo = round(max(est * (1 - AIM_STEP), ref * (1 - AIM_STEP)))
        hi = round(min(est * (1 + AIM_ABOVE), ref * (1 if ctx.get("hold") else 1 + AIM_STEP)))
        out["aim_watts"] = [lo, max(lo, hi)]
    return out


def check(plan: dict, ctx: dict) -> list[str]:
    """What the plan breaks, in a few words each (an empty list: it may apply). ctx as for limits(), plus
    week_start, today, rode (dates ridden this week before today), hard_days (dates ridden hard), rode_today."""
    lim = limits(ctx)
    bad: list[str] = []
    by_id = {s["id"]: s for s in ctx["open"]}
    seen = set()
    sessions = {}
    for e in plan.get("sessions") or []:
        sid = e.get("id")
        if sid not in by_id:
            bad.append(f"{sid}: not one of this week's open sessions")
            continue
        if sid in seen:
            bad.append(f"{sid}: planned twice")
            continue
        seen.add(sid)
        k, lv, m = e.get("kind"), e.get("level"), e.get("minutes")
        if (by_id[sid]["kind"] == "group") != (k == "group"):
            bad.append(f"{sid}: a group ride stays a group ride, and nothing else becomes one (only its minutes "
                       f"may change)")
            continue
        if k not in KINDS:
            bad.append(f"{sid}: {k} isn't in the library")
            continue
        if lv not in LEVELS:
            bad.append(f"{sid}: level must be one of {LEVELS}")
            continue
        longest = max(SESSION_MAX, lim["long_ride_max_min"]) if k == "group" else lim["long_ride_max_min"]
        if not isinstance(m, int) or not (SESSION_MIN <= m <= (longest if k in ("long", "group") else SESSION_MAX)):
            most = longest if k in ("long", "group") else SESSION_MAX
            bad.append(f"{sid}: {m} min is outside {SESSION_MIN} to {most} min")
            continue
        if k not in TIMED and lv > 0:
            job = JOB_OF[k]
            asks = job_minutes(workout(k, lv, m, True)).get(job, 0)
            most = lim["job_minutes_max"].get(job)
            if most is None or asks > most + 1e-9:
                bad.append(f"{sid}: {asks:g} min of {job} is more than "
                           + (f"the {most:g} min allowed" if most is not None else "level 0 before any has been ridden"))
        if not (e.get("why") or "").strip():
            bad.append(f"{sid}: no reason given")
        sessions[sid] = {**by_id[sid], "kind": k, "level": lv, "minutes": m}
    week = [sessions.get(s["id"], {**s, "minutes": round((s.get("seconds") or 0) / 60)}) for s in ctx["open"]]
    total = sum(s["minutes"] for s in week) + ctx.get("week_minutes_done", 0)
    if total > lim["week_minutes_max"]:
        bad.append(f"the week comes to {total} min; at most {lim['week_minutes_max']}")
    if sum(1 for s in week if hard(s["kind"])) > lim["hard_sessions_max"]:
        bad.append(f"more hard sessions than the {lim['hard_sessions_max']} the week has room for")
    if ctx.get("easy_week") and any(s["id"] in sessions and s["level"] > 0 for s in week if hard(s["kind"])):
        bad.append("an easier week: hard sessions stay at level 0")
    # Every open session must still fit the days left, with no hard days back to back.
    today = ctx["today"]
    end = ctx["week_start"] + timedelta(days=7)
    first = today + timedelta(days=1) if ctx.get("rode_today") else today
    rode, harder = set(ctx.get("rode") or set()), set(ctx.get("hard_days") or set())
    if ctx.get("rode_today"):
        rode.add(today)
        if ctx.get("rode_today_hard"):
            harder.add(today)
    if week and first < end and schedule([{**s, "date": max(s["date"], first.isoformat())} for s in week],
                                         first, end, rode, harder) is None:
        bad.append("the open sessions don't fit the days left with rest between hard days")
    aim = plan.get("aim_watts")
    if "aim_watts" in lim and aim is not None:
        lo, hi = lim["aim_watts"]
        if not isinstance(aim, int) or not (lo <= aim <= hi):
            bad.append(f"aim_watts {aim} is outside {lo} to {hi} W")
    return bad


def apply(session: dict, entry: dict) -> dict:
    """The session as the coach sized it (keeps its id, day and time), with the coach's reason."""
    w = workout(entry["kind"], entry["level"], entry["minutes"], session.get("indoor", True))
    return {**session, **w, "level": entry["level"], "by": "coach", "coach_why": entry["why"].strip()}


def step_words(before: dict, after: dict) -> str:
    """"Something new" (another workout), "A step up" or "A step back": the coach's session against the rules'
    (the app's mark follows it)."""
    if before["kind"] != after["kind"]:
        return "Something new"
    job_b, job_a = JOB_OF.get(before["kind"]), JOB_OF.get(after["kind"])
    mb = job_minutes(before).get(job_b) or round((before.get("seconds") or 0) / 60)
    ma = job_minutes(after).get(job_a) or round((after.get("seconds") or 0) / 60)
    return "A step back" if ma < mb else "A step up"


def week_start(d: date) -> date:
    return d - timedelta(days=d.weekday())
