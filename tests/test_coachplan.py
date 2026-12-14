"""The coach plans the week, the engine referees (rideengine/analysis/coachplan.py, backend/coach.py). Synthetic: a
fake Claude, no network, no key, no personal data."""
import json
import time
from datetime import date, datetime, timedelta
from types import SimpleNamespace

from rideengine.analysis import coachplan as cp
from rideengine.analysis import plan as p
from rideengine.analysis import train
from test_backend import env  # noqa: F401  (pytest fixture)
from test_coach import ride_with_note

MON = date(2026, 12, 7)


def sess(kind, day, level=0.0, minutes=60):
    d = MON + timedelta(days=day)
    return {"id": f"{d.isoformat()}-{kind}", "date": d.isoformat(), "time": "07:00", "level": level,
            **p.workout(kind, level, minutes, True)}


def ctx(**kw):
    base = {"phase": "base", "weekly_hours": 4.5, "week_minutes_done": 0,
            "open": [sess("surges", 1), sess("steady", 3), sess("endurance", 4), sess("group", 5, minutes=85)],
            "job_ridden_min": {"punch": 9.0, "hold": 28.0}, "longest_min": 120, "easy_week": False, "hold": False,
            "aim_ref": 159, "estimate_w": 159, "week_start": MON, "today": MON, "rode": set(), "hard_days": set(),
            "rode_today": False, "rode_today_hard": False}
    return base | kw


def test_the_30_15s_are_punch_the_engine_can_see():
    w = p.workout("thirty_fifteens", 0.0, 60, True)
    assert w["title"] == "30/15s" and p.JOB_OF["thirty_fifteens"] == "punch"
    assert p.job_minutes(w) == {"punch": 10.0}
    assert p.job_minutes(p.workout("thirty_fifteens", 1.0, 60, True)) == {"punch": 19.5}   # Rønnestad's 3 × 13
    # Ridden at the target (121-150% of the hour's power) the engine reads them as punch work.
    import sys
    sys.path.insert(0, "tests")
    from test_effort import T0, trainer
    parts = [(12 * 60, 120, 85, 10)]
    for _ in range(2):
        parts += [(30, 270, 100, 8), (15, 100, 85, 8)] * 10 + [(180, 100, 85, 8)]
    parts += [(10 * 60, 110, 85, 8)]
    j = train.jobs_done(train.work(trainer(T0, parts)), 200)
    assert j["jobs"][0]["job"] == "punch" and j["jobs"][0]["have_min"] >= 9


def test_the_referee_passes_a_plan_inside_the_limits():
    plan = {"sessions": [{"id": "2026-12-08-surges", "kind": "thirty_fifteens", "level": 0.0, "minutes": 60,
                          "why": "Same punch, a new shape."},
                         {"id": "2026-12-11-endurance", "kind": "long", "level": 0.0, "minutes": 75,
                          "why": "A little longer."}],
            "aim_watts": 166}
    assert cp.check(plan, ctx()) == []
    assert cp.limits(ctx())["aim_watts"] == [151, 167]


def test_the_referee_says_what_a_plan_breaks():
    def broke(entries, aim=159, **kw):
        return cp.check({"sessions": entries, "aim_watts": aim}, ctx(**kw))
    e = {"id": "2026-12-08-surges", "kind": "thirty_fifteens", "level": 1.0, "minutes": 60, "why": "More."}
    assert "more than the 10.8 min allowed" in broke([e])[0]                  # 19.5 min of punch, from 9
    assert "more than the 9 min allowed" in broke([{**e, "level": 0.25}], hold=True)[0]   # wrecked: no step up
    assert broke([{**e, "level": 0.0}], aim=180) == ["aim_watts 180 is outside 151 to 167 W"]
    assert "not one of this week's open sessions" in broke([{**e, "id": "nope"}])[0]
    # A third hard session: more than the week has room for, and no rest between them.
    hard3 = {"id": "2026-12-11-endurance", "kind": "vo2", "level": 0.0, "minutes": 60, "why": "x"}
    out = broke([hard3])
    assert any("more hard sessions" in x for x in out)
    long_ = {"id": "2026-12-11-endurance", "kind": "long", "level": 0.0, "minutes": 200, "why": "Long."}
    assert "outside 30 to 150 min" in broke([long_])[0]                       # 30 min past the longest lately
    assert any("the week comes to" in x for x in broke([{**long_, "minutes": 150}], weekly_hours=3.5))
    assert "no reason given" in broke([{**e, "level": 0.0, "why": " "}])[0]
    # A group ride stays one (only its minutes may grow), and nothing else becomes one.
    grp = {"id": "2026-12-12-group", "kind": "thirty_fifteens", "level": 0.0, "minutes": 60, "why": "x"}
    assert "stays a group ride" in broke([grp])[0]
    assert broke([{**grp, "kind": "group", "minutes": 100}]) == []
    assert "stays a group ride" in broke([{**e, "kind": "group", "level": 0.0}])[0]


class FakePlanner:
    """Answers each call with the next reply."""
    def __init__(self, replies):
        self.replies = list(replies)
        self.calls = []
        self.beta = SimpleNamespace(messages=SimpleNamespace(create=self.create))

    def create(self, **kw):
        self.calls.append(kw)
        reply = self.replies.pop(0) if len(self.replies) > 1 else self.replies[0]
        return SimpleNamespace(stop_reason="end_turn", model=kw["model"],
                               content=[SimpleNamespace(type="text", text=json.dumps(reply))],
                               usage=SimpleNamespace(input_tokens=6000, output_tokens=900, cache_read_input_tokens=0,
                                                     cache_creation_input_tokens=0))


def _wait_for(be, uid, key, s=5.0):
    end = time.time() + s
    while time.time() < end:
        row = be.db.execute("SELECT output FROM coach_texts WHERE user_id = ? AND key = ?", (uid, key)).fetchone()
        if row:
            return json.loads(row[0])
        time.sleep(0.05)
    return None


class _Monday(datetime):
    """Monday of this week, 7 am: from Thursday on a synthetic week can have no session left the coach may reshape."""
    @classmethod
    def now(cls, tz=None):
        real = datetime.now(tz)
        return real.replace(hour=7, minute=0) - timedelta(days=real.weekday())


def test_the_coach_plans_the_week_and_the_plan_shows_it(env, monkeypatch):
    import backend.service
    monkeypatch.setattr(backend.service, "datetime", _Monday)
    be, uid, client, _ = env
    ride_with_note(be, uid, client)
    view = be.plan_view(uid)                                   # the coach off: the rules' week
    week = be._this_week(view, be._plan_context(uid)["today"])
    open_ = [s for s in week["sessions"] if not s.get("off_bike") and s["status"] == "upcoming"
             and s["kind"] in ("surges", "endurance", "long", "steady")]
    assert open_, "the test needs an open session this week"
    target = open_[0]
    kind = "thirty_fifteens" if target["kind"] == "surges" else "long" if target["kind"] == "long" else target["kind"]
    reply = {"sessions": [{"id": target["id"], "kind": kind, "level": 0.0,
                           "minutes": max(30, round(target["seconds"] / 60) + (10 if kind == "long" else 0)),
                           "why": "A new shape for the same job keeps it fresh."}],
             "aim_watts": 0, "week_note": "Same jobs, one new shape."}
    bad = {**reply, "sessions": [{**reply["sessions"][0], "id": "nope"}]}
    fake = FakePlanner([bad, reply])                           # the first breaks a limit and goes back once
    be.coach._client = fake
    be.coach.set_allowed(uid, True)
    be.plan_view(uid)
    ws = week["week_start"]
    out = _wait_for(be, uid, f"plan:{ws}")
    assert out and out["ok"] and out["tries"] == 2, out
    assert "breaks these limits" in fake.calls[1]["messages"][-1]["content"]
    assert fake.calls[0]["thinking"] == {"type": "adaptive"}
    assert "thirty_fifteens" in fake.calls[0]["system"][0]["text"]
    facts = json.loads(fake.calls[0]["messages"][0]["content"].split("\n", 1)[1])
    flat = json.dumps(facts).lower()
    for banned in ('"lat":', '"lon":', "hrv", "resting", "bbox", "track"):
        assert banned not in flat
    assert facts["limits"]["hard_sessions_max"] >= 1
    time.sleep(0.2)
    view = be.plan_view(uid)
    s = next(x for x in be._this_week(view, be._plan_context(uid)["today"])["sessions"] if x["id"] == target["id"])
    assert s["by"] == "coach" and s["coach_why"] == "A new shape for the same job keeps it fresh."
    if kind != target["kind"] or kind == "long":
        assert s["grew"].startswith(("A step", "Something new")) and s["grew"].endswith("keeps it fresh.")
    # The same facts don't call again; two calls in the cost log.
    n = len(fake.calls)
    be.plan_view(uid)
    time.sleep(0.2)
    assert len(fake.calls) == n
    assert be.coach.spend(uid)["calls"] == 2
    # Turned off: the rules' week again, and nothing sent.
    be.coach.set_allowed(uid, False)
    view = be.plan_view(uid)
    s = next(x for x in be._this_week(view, be._plan_context(uid)["today"])["sessions"] if x["id"] == target["id"])
    assert s.get("by") != "coach" and len(fake.calls) == n


def test_a_30_15_ride_reads_as_sets_and_against_its_session():
    import sys
    sys.path.insert(0, "tests")
    from test_effort import T0, trainer
    parts = [(12 * 60, 120, 85, 10)]
    for _ in range(3):
        parts += [(30, 250, 100, 8), (15, 100, 85, 8)] * 13 + [(180, 100, 85, 8)]
    parts += [(10 * 60, 110, 85, 8)]
    w = train.work(trainer(T0, parts))
    assert [(x["repeat"], x["seconds"], x["rest_s"]) for x in w["sets"]] == [(13, 30, 15)] * 3
    c = train.classify(w, 200)
    assert c["kind"] == "surges" and "3 sets of 13 × 30 s at about 250 W" in c["reason"]
    j = train.jobs_done(w, 200, want={"punch": 19.5})["jobs"][0]
    assert (j["job"], j["status"], j["have_min"]) == ("punch", "done", 19.5) and "3 sets of 13 × 30 s" in j["line"]
    s = p.targets(p.workout("thirty_fifteens", 1.0, 60, True), 200, None)
    a = train.against(s, w, indoor=True)
    assert a["summary"] == "Ridden as planned." and [r["done"] for r in a["sets"]] == [13, 13, 13]
    # Over-unders, a set of sets too, no longer trip the grader.
    assert train.against(p.targets(p.workout("over_unders", 0.0, 60, True), 200, None), w) is not None


def test_a_session_ridden_as_the_coach_planned_it_is_never_planned_again(env, monkeypatch):
    """9 Dec 2026: the Watch had the coach's threshold 3 × 9; the ride counted only against the rules' sweet spot,
    so the session looked open and the coach re-planned it under the rider as sweet spot 3 × 14. Now the week is
    one week, as shown: the ride counts against what was shown, and that session keeps it."""
    import backend.service
    monkeypatch.setattr(backend.service, "datetime", _Monday)
    from backend import db
    from rideengine.analysis import coachplan as cp
    be, uid, client, _ = env
    ride_with_note(be, uid, client)
    view = be.plan_view(uid)                                   # the week is saved as shown
    today = be._plan_context(uid)["today"]
    week = be._this_week(view, today)
    target = next(s for s in week["sessions"] if not s.get("off_bike") and s["status"] in ("upcoming", "today")
                  and s["kind"] != "threshold")
    ws = week["week_start"]
    saved = be._shown_week(uid, ws)
    assert target["id"] in saved
    # The coach made it a threshold session, and that's what the app and the Watch showed.
    mine = {"id": target["id"], "kind": "threshold", "level": 0.25, "minutes": 60, "why": "Something new."}
    row = be.db.execute("SELECT plan_id, data FROM plans WHERE user_id = ? AND active = 1", (uid,)).fetchone()
    data = json.loads(row["data"])
    data["coach"] = {ws: {"sessions": {target["id"]: mine}, "aim_watts": 0, "week_note": "", "at": time.time()}}
    be.db.execute("UPDATE plans SET data = ? WHERE plan_id = ?", (json.dumps(data), row["plan_id"]))
    saved[target["id"]] = cp.apply(saved[target["id"]], mine)
    be.db.execute("UPDATE plan_weeks SET data = ? WHERE user_id = ? AND week_start = ?",
                  (db.pack(json.dumps(saved)), uid, ws))
    real = be._count_week

    def count(c, w, moved):   # the ride matches the threshold it was shown, not the rules' session
        out = real(c, w, moved)
        s = next((x for x in w["sessions"] if x["id"] == target["id"]), None)
        if s and s["kind"] == "threshold":
            out["counted"][target["id"]] = {"ride_id": "r-test", "rides": [], "date": today.isoformat(), "start": 0,
                                            "kind": "threshold", "kind_title": "Threshold", "reason": "3 × 9 min",
                                            "fit": None}
        return out
    monkeypatch.setattr(be, "_count_week", count)
    reply = {"sessions": [{**mine, "kind": "steady", "level": 0.5, "minutes": 75, "why": "Sweet spot instead."}],
             "aim_watts": 0, "week_note": "Re-planned."}
    fake = FakePlanner([reply, reply])
    be.coach._client = fake
    be.coach.set_allowed(uid, True)
    be.plan_view(uid)
    _wait_for(be, uid, f"plan:{ws}")
    time.sleep(0.2)
    facts = json.loads(fake.calls[0]["messages"][0]["content"].split("\n", 1)[1])
    assert target["id"] not in [s["id"] for s in facts["open_sessions_as_the_rules_have_them"]]
    assert target["id"] in [s["id"] for s in facts["this_week_done_or_started"]]
    # Whatever the coach says now, the ridden session stays as ridden, in the view and in the saved week.
    s = next(x for x in be._this_week(be.plan_view(uid), today)["sessions"] if x["id"] == target["id"])
    assert s["kind"] == "threshold" and s["status"] == "done"
    assert be._shown_week(uid, ws)[target["id"]]["kind"] == "threshold"


def test_open_sessions_follow_the_proposals_and_ridden_ones_never_do(env, monkeypatch):
    """The coach off: open sessions are the rules'; its earlier entries stay only on what was ridden."""
    import backend.service
    monkeypatch.setattr(backend.service, "datetime", _Monday)
    be, uid, client, _ = env
    ride_with_note(be, uid, client)
    view = be.plan_view(uid)
    today = be._plan_context(uid)["today"]
    week = be._this_week(view, today)
    ws = week["week_start"]
    open_ = [s for s in week["sessions"] if not s.get("off_bike") and s["status"] == "upcoming"]
    assert open_
    # A session nobody rode, changed in the saved week (say by a coach since turned off): it follows the rules again.
    from backend import db
    saved = be._shown_week(uid, ws)
    saved[open_[0]["id"]] = {**saved[open_[0]["id"]], "title": "Something old"}
    # Today's session keeps the version shown, whatever the proposals say now (14 Dec 2026: it was in the morning's
    # notification and on the Watch).
    todays = [s for s in week["sessions"] if s["date"] == today.isoformat() and not s.get("off_bike")]
    for t in todays:
        saved[t["id"]] = {**saved[t["id"]], "title": "As shown this morning"}
    be.db.execute("UPDATE plan_weeks SET data = ? WHERE user_id = ? AND week_start = ?",
                  (db.pack(json.dumps(saved)), uid, ws))
    after = {x["id"]: x for x in be._this_week(be.plan_view(uid), today)["sessions"]}
    assert after[open_[0]["id"]]["title"] == open_[0]["title"]
    assert be._shown_week(uid, ws)[open_[0]["id"]]["title"] == open_[0]["title"]
    for t in todays:
        assert after[t["id"]]["title"] == "As shown this morning"


class _SundayEvening(datetime):
    """Sunday of this week, 7 pm: the review is out, and next week is planned with it."""
    @classmethod
    def now(cls, tz=None):
        real = datetime.now(tz)
        return real.replace(hour=19, minute=0) + timedelta(days=6 - real.weekday())


def test_next_week_is_planned_on_sunday_evening_and_the_review_shows_it(env, monkeypatch):
    import backend.service
    monkeypatch.setattr(backend.service, "datetime", _Monday)        # the plan starts this week
    be, uid, client, _ = env
    ride_with_note(be, uid, client)
    be.plan_view(uid)
    monkeypatch.setattr(backend.service, "datetime", _SundayEvening)
    today = be._plan_context(uid)["today"]
    nxt = (today + timedelta(days=1)).isoformat()
    view = be.plan_view(uid)
    week = next(w for w in view["weeks"] if w["week_start"] == nxt)
    assert be._shown_week(uid, nxt), "next week is saved as shown on Sunday evening"
    target = next(s for s in week["sessions"] if not s.get("off_bike") and s["kind"] in ("surges", "steady", "endurance"))
    kind = "thirty_fifteens" if target["kind"] == "surges" else target["kind"]
    reply = {"sessions": [{"id": target["id"], "kind": kind, "level": 0.0,
                           "minutes": max(30, round(target["seconds"] / 60)), "why": "Fresh legs for a new week."}],
             "aim_watts": 0, "week_note": "A new week."}
    be.coach._client = FakePlanner([reply])
    be.coach.set_allowed(uid, True)
    be.plan_view(uid)
    out = _wait_for(be, uid, f"plan:{nxt}")
    assert out and out["ok"], out
    time.sleep(0.2)
    s = next(x for x in next(w for w in be.plan_view(uid)["weeks"] if w["week_start"] == nxt)["sessions"]
             if x["id"] == target["id"])
    assert s["by"] == "coach"
    assert be._shown_week(uid, nxt)[target["id"]].get("by") == "coach"   # what Monday will keep
    r = be.train_review(uid)
    assert r["next_week"], (r["week_start"], nxt, [w["week_start"] for w in be.plan_view(uid)["weeks"]][:4])
    assert r["next_week"]["week_start"] == nxt and len(r["next_week"]["days"]) == 7
    assert any(d["title"] == s["title"] for d in r["next_week"]["days"])
