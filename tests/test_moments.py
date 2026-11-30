"""Levels on the tallies and PRs on repeated climbs (rideengine/analysis/moments.py). Synthetic data only."""
from rideengine.analysis import moments
from test_collection import entries, feat, weekly


def test_levels_now_and_how_far_to_the_next():
    es = entries(weekly(11, km=50, up=480, hours=2))          # 550 km, 5,280 m, 22 h, 11 rides
    t = {x["id"]: x for x in moments.levels(es)["tallies"]}
    assert (t["km"]["level"], t["km"]["next"], t["km"]["to_next"]) == (1, 1000, 450)
    assert t["km"]["progress"] == 0.1
    assert (t["ascent"]["level"], t["ascent"]["next"]) == (1, 10000)
    assert (t["hours"]["level"], t["hours"]["to_next"]) == (0, 3)
    assert (t["rides"]["level"], t["rides"]["to_next"]) == (0, 14)


def test_the_ride_that_crosses_a_level_gets_it_and_indoor_counts():
    rides = weekly(9, km=50) + [feat("2026-05-10", km=60, indoor=True)]   # the indoor ride takes it past 500
    es = entries(rides)
    km = [c for c in moments.levels(es)["crossings"] if c["tally"] == "km"]
    assert [(c["ride_id"], c["threshold"]) for c in km] == [(rides[-1]["ride_id"], 500)]
    assert km[0]["badge"] is False


def test_one_ride_can_cross_two_levels():
    rides = weekly(1, km=490) + [feat("2026-04-01", km=520)]
    km = [c for c in moments.levels(entries(rides))["crossings"] if c["tally"] == "km"]
    assert [(c["ride_id"], c["level"]) for c in km] == [(rides[1]["ride_id"], 1), (rides[1]["ride_id"], 2)]


def test_a_level_that_is_a_badge_is_marked_so_it_is_never_celebrated_twice():
    es = entries(weekly(20, km=50))                              # 1,000 km: the badge's moment
    km = [c for c in moments.levels(es)["crossings"] if c["tally"] == "km"]
    assert [(c["threshold"], c["badge"]) for c in km] == [(500, False), (1000, True)]
    rides = [c for c in moments.levels(entries(weekly(50, km=10)))["crossings"] if c["tally"] == "rides"]
    assert [(c["threshold"], c["badge"]) for c in rides] == [(25, False), (50, True)]


def _found(times, ride_ids=None):
    ride_ids = ride_ids or [f"r{i}" for i in range(len(times))]
    return {"climbs": [{"id": "c1", "name": "Test climb", "length_m": 5473, "grade": 1.3,
                        "attempts": [{"ride_id": r, "start": 1000 * i, "at": 1000 * i + 60, "seconds": s}
                                     for i, (r, s) in enumerate(zip(ride_ids, times))]}]}


def test_a_pr_needs_three_earlier_times_and_a_clear_margin():
    # 2% of 900 s is 18 s: 885 is faster than ever but only "close"; 860 is a PR off 885.
    prs = moments.climb_prs(_found([1000, 950, 900, 885, 860]))
    assert [(p["ride_id"], p["kind"]) for p in prs] == [("r3", "close"), ("r4", "pr")]
    pr = prs[1]
    assert (pr["best_before"], pr["faster_s"], pr["needed_s"], pr["nth"]) == (885, 25, 18, 1)
    # Faster on the second or third try is not a PR yet: too few times up the climb.
    assert moments.climb_prs(_found([1000, 900, 800])) == []


def test_five_seconds_is_the_least_a_pr_can_be_by():
    # 2% of 200 s is 4 s, so it takes 5.
    prs = moments.climb_prs(_found([220, 210, 200, 196, 190]))
    assert [(p["ride_id"], p["kind"]) for p in prs] == [("r3", "close"), ("r4", "pr")]


def test_indoor_rides_never_set_a_climb_pr():
    prs = moments.climb_prs(_found([1000, 990, 980, 900], ["a", "b", "c", "zwift"]), indoor={"zwift"})
    assert prs == []
