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


def steps_setup(be, uid, monkeypatch, values):
    """Sustained power, from 147 W when the goal began, standing at `values` after rides a, b and c."""
    monkeypatch.setattr(be, "plan_view", lambda u: {"weeks": []})
    feats = [{"ride_id": r, "start": t} for r, t in (("a", 1), ("b", 2), ("c", 3))]
    monkeypatch.setattr(be, "_plan_context", lambda u: {"today": date(2026, 12, 10), "feats": feats,
                                                        "tz": timezone.utc})
    monkeypatch.setattr(be, "_goal_markers", lambda u, c: {"title": "Keep up with the fast group", "markers": [
        {"id": "sustained", "name": "Sustained power", "unit": "W", "current": values[-1], "target": 162,
         "baseline": 147, "reached": False}]})
    goal = {"targets": {"sustained": {"baseline": 147, "target": 162, "unit": "W"},
                        "punch": {"baseline": 203, "target": 223, "unit": "W"}}}
    with be.lock:
        be.db.execute("INSERT INTO goals (user_id, data, created_at) VALUES (?, ?, 0)", (uid, json.dumps(goal)))
    monkeypatch.setattr(hl, "four", lambda upto, day, goal, ftp: {"metrics": [
        {"id": "sustained", "current": values[len(upto) - 1], "target": 162}]})


def test_a_goal_number_rising_to_a_new_high_is_a_win(env, monkeypatch):
    """10 Dec 2026: sustained power 147 -> 154 W showed only as "+7 W so far" on a bar. Each ride that lifts a goal
    number past its best since the goal began is a step; small wobbles (under 1%) and repeats aren't."""
    be, uid, _, _ = env
    steps_setup(be, uid, monkeypatch, [150, 150.5, 154])
    steps = [w for w in be.training_wins(uid) if w["kind"] == "step"]
    assert [(w["ride_id"], w["before"], w["value"]) for w in steps] == [("a", 147, 150), ("c", 150.5, 154)]
    m = be._goal_moment(uid, be._plan_context(uid), "c", {"kmh": {"from_kmh": 25.8}})
    assert m["kind"] == "step" and m["line"].startswith("Sustained power up 4 W to 154 W. 8 W to your aim. About 0.")
    assert m["line"].endswith("km/h faster on your own.")
    # The ride page's goal row: where the goal began, and km/h since then (13 Dec 2026).
    m = be._goal_moment(uid, be._plan_context(uid), "c", {"kmh": {"from_kmh": 25.8},
                                                          "markers": [{"id": "sustained", "baseline": 147}]})
    assert m["start"] == 147 and m["kmh"]["from_kmh"] == 25.8 and m["kmh"]["gain_kmh"] > 0
    assert be._goal_moment(uid, be._plan_context(uid), "b", {"kmh": None}) is None


def test_speed_from_power_on_your_own():
    from rideengine.analysis import goals
    g = goals.speed_gain(25.8, 147, 154)
    assert g["from_kmh"] == 25.8 and 0.3 <= g["gain_kmh"] <= 0.6
    assert goals.speed_gain(25.8, 147, 147)["gain_kmh"] == 0
    assert goals.speed_gain(None, 147, 154) is None
    assert abs(goals.speed_for_power(goals.power_watts(30)) - 30) < 0.01


def test_a_passed_aim_can_be_raised(env, monkeypatch):
    """Punch passed 223 W on 21 Nov and the goal stopped pulling. Two next aims are offered; the rider's pick
    becomes the target, the baseline stays where the goal began, and the marker can be reached again; the aim it
    passed stays in the ride's story."""
    be, uid, client, _ = env
    steps_setup(be, uid, monkeypatch, [150, 150, 150])
    assert be._next_aims({"current": 273, "target": 223, "unit": "W"}) == [285.0, 305.0]
    assert be._next_aims({"current": 200, "target": 223, "unit": "W"}) == []
    monkeypatch.setattr(be, "_goal_markers", lambda u, c: {"markers": [
        {"id": "punch", "name": "Punch", "unit": "W", "current": 273, "target": 223, "reached": True}]})
    with be.lock:
        gid = be.db.execute("SELECT goal_id FROM goals WHERE user_id = ?", (uid,)).fetchone()[0]
        be.db.execute("INSERT INTO goal_wins (user_id, goal_id, marker, ride_id, at) VALUES (?, ?, 'punch', 'b', 0)",
                      (uid, gid))
    for bad in (270, 500, "lots"):
        assert client.put("/v1/goals/current/aims/punch", json={"target": bad}).status_code == 400
    assert client.put("/v1/goals/current/aims/nope", json={"target": 285}).status_code == 400
    assert client.put("/v1/goals/current/aims/punch", json={"target": 285}).status_code == 200
    with be.lock:
        data = json.loads(be.db.execute("SELECT data FROM goals WHERE goal_id = ?", (gid,)).fetchone()[0])
        left = be.db.execute("SELECT COUNT(*) FROM goal_wins WHERE goal_id = ?", (gid,)).fetchone()[0]
    assert data["targets"]["punch"] == {"baseline": 203, "target": 285.0, "unit": "W",
                                        "met": [{"target": 223, "ride_id": "b", "value": 273}]} and left == 0
    monkeypatch.setattr(be, "_goal_markers", lambda u, c: {"markers": [
        {"id": "punch", "name": "Punch", "unit": "W", "current": 273, "target": 285.0, "reached": False}]})
    assert [(w["ride_id"], w["kind"], w["target"]) for w in be._goal_wins(uid, be._plan_context(uid))] == \
        [("b", "marker", 223)]



def test_a_passed_aim_can_be_kept(env, monkeypatch):
    """13 Dec 2026: the goal card asks to raise a passed aim until you pick; keeping it stops the asking, until the
    aim changes."""
    from rideengine.analysis import headline as hl
    be, uid, client, _ = env
    steps_setup(be, uid, monkeypatch, [150, 150, 150])
    monkeypatch.setattr(be, "_goal_markers", type(be)._goal_markers.__get__(be))   # the real one, not the setup's
    monkeypatch.setattr(hl, "four", lambda upto, day, goal, ftp: {"metrics": [
        {"id": "punch", "label": "Punch", "plain": "Your best minute.", "unit": "W", "current": 273,
         "target": (goal["targets"]["punch"])["target"], "focus": True}]})
    aims = lambda: be._goal_markers(uid, be._plan_context(uid))["markers"][0]["next_aims"]
    assert aims() == [285.0, 305.0]
    assert client.post("/v1/goals/current/aims/nope/keep").status_code == 400
    assert client.post("/v1/goals/current/aims/punch/keep").status_code == 200
    assert aims() == []
    assert client.put("/v1/goals/current/aims/punch", json={"target": 280}).status_code == 200
    assert be._goal_markers(uid, be._plan_context(uid))["markers"][0]["target"] == 280

def test_the_review_says_what_you_gained_since_the_goal_began():
    from backend.service import Backend
    goal = {"targets": {"sustained": {"baseline": 147}, "punch": {"baseline": 203}, "efficiency": {"baseline": 1.05}}}
    markers = [{"id": "sustained", "name": "Sustained power", "unit": "W", "current": 154},
               {"id": "punch", "name": "Punch", "unit": "W", "current": 273},
               {"id": "efficiency", "name": "Efficiency", "unit": "W/beat", "current": 1.03}]
    assert Backend._gains_line(goal, markers) == "Since your goal began: punch up 70 W, sustained power up 7 W."
    assert Backend._gains_line(goal, markers[2:]) is None and Backend._gains_line(None, markers) is None


def test_the_review_ledger_lists_each_gain_with_its_aim_and_the_riding_since():
    from datetime import datetime
    from backend.service import Backend
    be = object.__new__(Backend)
    tz = timezone.utc
    began = datetime(2026, 11, 15, tzinfo=tz).timestamp()
    flat = [{"start": began - d * 86400, "km": 40, "moving_s": 5400, "ascent_m": 100} for d in (3, 5, 7)]
    after = [{"start": began + d * 86400, "km": 30, "moving_s": 3600, "ascent_m": 50, "indoor": d == 4}
             for d in (2, 4, 30)]
    c = {"tz": tz, "feats": flat + after}
    goal = {"targets": {"sustained": {"baseline": 147}, "punch": {"baseline": 203}}}
    markers = [{"id": "sustained", "name": "Sustained power", "unit": "W", "current": 154, "target": 162},
               {"id": "punch", "name": "Punch", "unit": "W", "current": 273, "target": 223}]
    g = be._gains({"created_at": began}, goal, markers, c, began + 10 * 86400, "line")
    assert [(i["id"], i["gain"], i["note"]) for i in g["items"]] == [
        ("punch", 70, "Aim passed."), ("sustained", 7, "8 W to 162.")]
    assert g["since"] == "2026-11-15" and g["rides"] == 2 and g["km"] == 60   # indoor counts; day 30 is after
    assert g["kmh"]["from_kmh"] == 26.7 and g["kmh"]["gain_kmh"] > 0
