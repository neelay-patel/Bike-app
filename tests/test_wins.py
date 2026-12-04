"""Training wins (4 Dec 2026): a job done, the week's riding done, a goal marker reached, the goal reached, each on
the ride that made it, for the new-ride moment's confetti."""
import json
from datetime import date, timezone

from rideengine.analysis import headline as hl
from test_backend import env  # noqa: F401  (pytest fixture)

WEEK = {"week_start": "2026-11-30", "rides": [{"ride_id": "a", "start": 1}, {"ride_id": "b", "start": 2},
                                                {"ride_id": "c", "start": 3}],
        "sessions": [{"id": "p", "job": "punch", "title": "Surges", "status": "done", "counted": {"rides": ["a", "b"]}},
                     {"id": "h", "job": "hold", "title": "Sweet spot", "status": "done", "counted": {"rides": ["c"]}},
                     {"id": "s", "job": None, "title": "Strength", "status": "open", "off_bike": True}]}
LATER = {**WEEK, "week_start": "2026-12-07", "rides": [], "sessions": [{**WEEK["sessions"][0], "status": "upcoming",
                                                                       "counted": None}]}


def setup(be, uid, monkeypatch, week=WEEK):
    monkeypatch.setattr(be, "plan_view", lambda u: {"weeks": [week, LATER]})
    feats = [{"ride_id": r, "start": t} for r, t in (("a", 1), ("b", 2), ("c", 3))]
    monkeypatch.setattr(be, "_plan_context", lambda u: {"today": date(2026, 12, 4), "feats": feats,
                                                        "tz": timezone.utc})
    monkeypatch.setattr(be, "_goal_markers", lambda u, c: {"title": "Keep up with the fast group", "markers": [
        {"id": "punch", "name": "Punch", "unit": "W", "current": 273, "target": 223, "reached": True}]})
    with be.lock:
        be.db.execute("INSERT INTO goals (user_id, data, created_at) VALUES (?, ?, 0)", (uid, json.dumps({})))
    calls = []

    def four(upto, day, goal, ftp):   # punch passes its target from ride b on
        calls.append(len(upto))
        return {"metrics": [{"id": "punch", "current": 273 if len(upto) >= 2 else 210, "target": 223}]}
    monkeypatch.setattr(hl, "four", four)
    return calls


def test_each_win_is_on_the_ride_that_made_it(env, monkeypatch):
    be, uid, client, _ = env
    calls = setup(be, uid, monkeypatch)
    wins = client.get("/v1/collection").json()["wins"]
    assert [(w["ride_id"], w["kind"], w["title"]) for w in wins] == [
        ("b", "job", "Punch"),                       # done once b added to a's part
        ("b", "marker", "Punch"),                    # the first ride since the goal began at 223 W or more
        ("b", "goal", "Keep up with the fast group"),  # its only marker
        ("c", "job", "Steady power"),
        ("c", "week", "Week done")]                  # the last ride job; strength is off the bike
    assert next(w for w in wins if w["kind"] == "week")["jobs"] == 2
    # Worked out once and kept: no replaying the rides again.
    n = len(calls)
    be.training_wins(uid)
    assert len(calls) == n


def test_no_week_win_while_a_ride_job_is_open_or_ticked_by_hand(env, monkeypatch):
    be, uid, _, _ = env
    week = {**WEEK, "sessions": [WEEK["sessions"][0], {**WEEK["sessions"][1], "counted": None}]}   # ticked by hand
    setup(be, uid, monkeypatch, week)
    kinds = [(w["ride_id"], w["kind"]) for w in be.training_wins(uid)]
    assert ("b", "job") in kinds and not any(k == "week" for _, k in kinds)
    assert not any(r == "c" for r, _ in kinds)
