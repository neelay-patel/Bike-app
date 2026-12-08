"""Garmin Connect sign-in and pushes (backend/connectors/garmin.py), against a fake Garmin: no network."""
import json
from urllib.parse import parse_qs, urlsplit

import pytest

pytest.importorskip("fastapi")
pytest.importorskip("httpx")
pytest.importorskip("cryptography")

import httpx  # noqa: E402
from fastapi.testclient import TestClient  # noqa: E402

from backend.app import create_app  # noqa: E402
from backend.config import Settings  # noqa: E402
from backend.connectors.apple_health import AppleHealth  # noqa: E402
from backend.connectors.garmin import Garmin, device_label, pkce_pair  # noqa: E402
from backend.connectors.garmin_file import GarminFile  # noqa: E402
from backend.connectors.garmin_personal import GarminPersonal  # noqa: E402
from backend.service import Backend  # noqa: E402
from fitwriter import write_fit  # noqa: E402
from test_engine import T0, line_ride  # noqa: E402

GARMIN_IP = "204.77.163.244"
FIT = write_fit(line_ride(minutes=40).samples, {"distance_m": 16000, "elapsed_s": 2400})


class FakeGarmin:
    """Garmin's token, user and file endpoints, recording what was asked."""

    def __init__(self):
        self.calls, self.downloaded, self.revoked, self.refreshes = [], set(), 0, 0
        self.user_id = "g-123"
        self.permissions = ["ACTIVITY_EXPORT", "WORKOUT_IMPORT", "COURSE_IMPORT"]
        self.files = {"a1": FIT}

    def __call__(self, req: httpx.Request) -> httpx.Response:
        url = urlsplit(str(req.url))
        self.calls.append((req.method, url.path))
        if url.path == "/di-oauth2-service/oauth/token":
            form = parse_qs(req.content.decode())
            if form["grant_type"] == ["authorization_code"]:
                if form.get("code") != ["good-code"] or not form.get("code_verifier"):
                    return httpx.Response(400, json={"error": "invalid_grant"})
            else:
                self.refreshes += 1
            return httpx.Response(200, json={"access_token": f"at{self.refreshes}", "refresh_token": f"rt{self.refreshes}",
                                             "expires_in": 86400, "refresh_token_expires_in": 7775998})
        if not req.headers.get("authorization", "").startswith("Bearer at"):
            return httpx.Response(401)
        if url.path == "/partner-gateway/rest/user/id":
            return httpx.Response(200, json={"userId": self.user_id})
        if url.path == "/partner-gateway/rest/user/permissions":
            if self.permissions is None:
                return httpx.Response(403)
            return httpx.Response(200, json={"permissions": self.permissions})
        if url.path == "/partner-gateway/rest/user/registration" and req.method == "DELETE":
            self.revoked += 1
            return httpx.Response(204)
        if url.path == "/wellness-api/rest/activityFile":
            fid = parse_qs(url.query)["id"][0]
            if fid in self.downloaded:
                return httpx.Response(410)
            self.downloaded.add(fid)
            return httpx.Response(200, content=self.files[fid])
        return httpx.Response(404)


@pytest.fixture
def fake():
    return FakeGarmin()


@pytest.fixture
def be(tmp_path, fake):
    settings = Settings(data_dir=str(tmp_path), database=str(tmp_path / "db.sqlite3"), raw_dir=str(tmp_path / "raw"),
                        secret_key_file=str(tmp_path / "secret.key"), public_base_url="https://kovalabs.test",
                        garmin_client_id="cid")
    garmin = Garmin("cid", "csecret", "https://kovalabs.test/garmin/callback",
                    client=httpx.Client(transport=httpx.MockTransport(fake)))
    return Backend(settings, registry={"apple_health": AppleHealth(), "garmin": garmin,
                                       "garmin_personal": GarminPersonal(), "garmin_file": GarminFile()})


def client(be, token=None):
    return TestClient(create_app(be), headers={"Authorization": f"Bearer {token}"} if token else {})


def connect(be, token) -> dict:
    url = client(be, token).post("/v1/connections/garmin/authorize").json()["url"]
    q = parse_qs(urlsplit(url).query)
    r = client(be).get("/garmin/callback", params={"state": q["state"][0], "code": "good-code"}, follow_redirects=False)
    assert r.status_code == 302
    return parse_qs(urlsplit(r.headers["location"]).query)


def push(be, body, client_id="cid", ip=GARMIN_IP):
    return client(be).post("/garmin/push", content=json.dumps(body),
                           headers={"garmin-client-id": client_id, "fly-client-ip": ip})


def ride_file(aid="a1", kind="ROAD_BIKING", device="Edge 840", user="g-123", url=None):
    return {"activityFiles": [{"userId": user, "summaryId": f"{aid}-file", "activityId": aid, "fileType": "FIT",
                               "callbackURL": url or f"https://apis.garmin.com/wellness-api/rest/activityFile?id={aid}&token=t",
                               "activityType": kind, "deviceName": device, "startTimeInSeconds": int(T0),
                               "activityName": "Morning ride near home", "manual": False}]}


def garmin_row(be, uid):
    return next(c for c in be.connections(uid) if c["provider"] == "garmin")


# --- sign-in -------------------------------------------------------------------------------------
def test_pkce_challenge_is_the_hashed_verifier():
    import base64
    import hashlib
    v, c = pkce_pair()
    assert 43 <= len(v) <= 128
    assert c == base64.urlsafe_b64encode(hashlib.sha256(v.encode()).digest()).rstrip(b"=").decode()


def test_signing_in_with_garmin_connects_the_rider(be, fake):
    uid, token = be.create_user()
    url = client(be, token).post("/v1/connections/garmin/authorize").json()["url"]
    q = parse_qs(urlsplit(url).query)
    assert url.startswith("https://connect.garmin.com/oauth2Confirm?")
    assert q["client_id"] == ["cid"] and q["code_challenge_method"] == ["S256"]
    assert q["redirect_uri"] == ["https://kovalabs.test/garmin/callback"] and "csecret" not in url
    r = client(be).get("/garmin/callback", params={"state": q["state"][0], "code": "good-code"}, follow_redirects=False)
    assert r.headers["location"].startswith("rohv://garmin?ok=1")
    assert garmin_row(be, uid)["state"] == "connected"
    # the same sign-in can't be used twice
    again = client(be).get("/garmin/callback", params={"state": q["state"][0], "code": "good-code"},
                           follow_redirects=False)
    assert "ok=0" in again.headers["location"]


def test_signing_in_works_when_garmin_wont_list_permissions(be, fake):
    # an app under review: Garmin answered 403 on the permissions endpoint (2 Dec 2026)
    fake.permissions = None
    uid, token = be.create_user()
    assert connect(be, token)["ok"] == ["1"]
    assert garmin_row(be, uid)["state"] == "connected"


def test_a_declined_or_unknown_sign_in_changes_nothing(be):
    uid, token = be.create_user()
    url = client(be, token).post("/v1/connections/garmin/authorize").json()["url"]
    state = parse_qs(urlsplit(url).query)["state"][0]
    r = client(be).get("/garmin/callback", params={"state": state, "error": "access_denied"}, follow_redirects=False)
    assert "ok=0" in r.headers["location"] and garmin_row(be, uid)["state"] == "not_connected"
    r = client(be).get("/garmin/callback", params={"state": "made-up", "code": "good-code"}, follow_redirects=False)
    assert "expired" in parse_qs(urlsplit(r.headers["location"]).query)["message"][0]


def test_one_garmin_account_belongs_to_one_rider(be):
    _, a = be.create_user()
    uid_b, b = be.create_user()
    assert connect(be, a)["ok"] == ["1"]
    got = connect(be, b)
    assert got["ok"] == ["0"] and "another Rohv account" in got["message"][0]
    assert garmin_row(be, uid_b)["state"] == "not_connected"


# --- pushes ----------------------------------------------------------------------------------------
def test_a_pushed_ride_arrives_with_its_garmin_device(be, fake):
    uid, token = be.create_user()
    connect(be, token)
    r = push(be, ride_file())
    assert r.status_code == 200 and r.json() == {"kept": 1}
    rides = be.rides(uid)
    assert len(rides) == 1
    assert rides[0]["attribution"] == "Garmin Edge 840"   # named under the ride's title (brand rules)
    rec = be.db.execute("SELECT data FROM recordings WHERE user_id = ? AND provider = 'garmin'", (uid,)).fetchone()
    from backend import db
    assert json.loads(db.unpack(rec["data"]))["device"] == "Garmin Edge 840"
    # no names or notes kept from the push
    assert "Morning ride" not in be.db.execute("SELECT group_concat(body) AS b FROM push_inbox").fetchone()["b"]
    # Garmin pushes the same activity again: nothing downloaded twice, no second ride
    push(be, ride_file())
    assert len(be.rides(uid)) == 1 and fake.downloaded == {"a1"}


def test_only_rides_are_downloaded(be, fake):
    _, token = be.create_user()
    connect(be, token)
    assert push(be, ride_file(kind="RUNNING")).json() == {"kept": 0}
    assert push(be, ride_file(kind="VIRTUAL_RIDE")).json() == {"kept": 1}


def test_every_push_is_logged_without_garmin_user_ids(be, fake, caplog):
    _, token = be.create_user()
    connect(be, token)
    with caplog.at_level("INFO", logger="uvicorn.error"):
        push(be, ride_file(kind="RUNNING"))
        push(be, ride_file(user="g-unknown"))
        push(be, ride_file())
    lines = [r.getMessage() for r in caplog.records if r.getMessage().startswith("garmin push:")]
    assert lines == ["garmin push: activityFiles 1; kept 0; not rides: RUNNING",
                     "garmin push: activityFiles 1; kept 0; unknown riders: 1",
                     "garmin push: activityFiles 1; kept 1"]
    assert not any("g-unknown" in m or "g-123" in m for m in lines)


def test_pushes_not_from_garmin_are_refused(be):
    _, token = be.create_user()
    connect(be, token)
    assert push(be, ride_file(), client_id="someone-else").status_code == 403
    assert push(be, ride_file(), ip="8.8.8.8").status_code == 403
    assert push(be, ride_file(user="g-unknown")).json() == {"kept": 0}


def test_a_link_off_garmins_api_is_never_followed(be, fake):
    uid, token = be.create_user()
    connect(be, token)
    push(be, ride_file(url="https://evil.example/steal?id=a1"))
    assert be.rides(uid) == [] and fake.downloaded == set()
    row = be.db.execute("SELECT done_at, result FROM push_inbox").fetchone()
    assert row["done_at"] and "apis.garmin.com" in row["result"]


def test_a_ride_already_in_from_the_personal_key_isnt_added_twice(be, fake):
    uid, token = be.create_user()
    be.ingest(uid, "garmin_personal", "a1", "fit", FIT)
    connect(be, token)
    push(be, ride_file())
    assert fake.downloaded == set() and len(be.rides(uid)) == 1
    assert be.rides(uid)[0]["attribution"] == "Garmin"   # the personal key's files don't name the model


def test_turning_sharing_off_in_garmin_connect_shows_on_the_connection(be):
    uid, token = be.create_user()
    connect(be, token)
    push(be, {"userPermissionsChange": [{"userId": "g-123", "permissions": ["WORKOUT_IMPORT"]}]})
    row = garmin_row(be, uid)
    assert row["state"] == "error" and "Garmin Connect" in row["detail"]
    push(be, {"userPermissionsChange": [{"userId": "g-123", "permissions": ["ACTIVITY_EXPORT"]}]})
    assert garmin_row(be, uid)["state"] == "connected"


# --- disconnecting -----------------------------------------------------------------------------------
def test_disconnecting_in_rohv_tells_garmin_and_deletes_the_rides(be, fake):
    uid, token = be.create_user()
    connect(be, token)
    push(be, ride_file())
    assert client(be, token).delete("/v1/connections/garmin").status_code in (200, 204)
    assert fake.revoked == 1 and be.rides(uid) == []
    assert be.db.execute("SELECT COUNT(*) AS n FROM provider_accounts").fetchone()["n"] == 0


def test_removing_rohv_in_garmin_connect_deletes_the_rides(be, fake):
    uid, token = be.create_user()
    connect(be, token)
    push(be, ride_file())
    push(be, {"deregistrations": [{"userId": "g-123"}]})
    assert be.rides(uid) == [] and garmin_row(be, uid)["state"] == "not_connected" and fake.revoked == 0


def test_deleting_the_account_tells_garmin(be, fake):
    uid, token = be.create_user()
    connect(be, token)
    be.delete_account(uid)
    assert fake.revoked == 1
    assert be.db.execute("SELECT COUNT(*) AS n FROM provider_accounts").fetchone()["n"] == 0


def test_connections_are_kept_alive_before_the_refresh_token_runs_out(be, fake):
    uid, token = be.create_user()
    connect(be, token)
    assert be.keep_tokens_alive() == 0
    be.registry["garmin"].clock = lambda: __import__("time").time() + 70 * 86400
    assert be.keep_tokens_alive() == 1 and fake.refreshes == 1
    assert garmin_row(be, uid)["state"] == "connected"


def test_garmin_attribution_names_the_device():
    assert device_label("Edge 840") == "Garmin Edge 840"
    assert device_label("Garmin fenix 8") == "Garmin fenix 8"
    assert device_label("unknown") == device_label(None) == "Garmin"


def test_the_rider_card_says_its_ratings_come_partly_from_garmin(be, fake):
    uid, token = be.create_user()
    connect(be, token)
    push(be, ride_file())
    assert be.garmin_devices(uid) == ["Garmin Edge 840"]
    assert "GARMIN EDGE 840 DATA" in be.rider_card_html(uid)
    other, _ = be.create_user()
    assert be.garmin_devices(other) == [] and "GARMIN" not in be.rider_card_html(other)


# --- Activity Details: another app's ride (Zwift's), handed on by Garmin (8 Dec 2026) --------------
def ride_details(aid="z1", manual=True, samples=True, device="Zwift", user="g-123"):
    s = [{"startTimeInSeconds": int(T0) + i, "latitudeInDegree": -11.64 + i * 1e-5, "longitudeInDegree": 166.95,
          "elevationInMeters": 10.0 + i * 0.05, "heartRate": 140, "speedMetersPerSecond": 9.0, "powerInWatts": 180.0,
          "bikeCadenceInRPM": 88.0, "totalDistanceInMeters": 9.0 * i, "movingDurationInSeconds": i}
         for i in range(0, 1800)] if samples else []
    return {"activityDetails": [{"userId": user, "summaryId": f"{aid}-detail", "activityId": aid,
                                 "summary": {"activityType": "VIRTUAL_RIDE", "startTimeInSeconds": int(T0),
                                             "durationInSeconds": 1800, "distanceInMeters": 16200.0,
                                             "totalElevationGainInMeters": 90.0, "activeKilocalories": 400,
                                             "deviceName": device, "manual": manual,
                                             "activityName": "Watopia ride"},
                                 "samples": s}]}


def test_another_apps_ride_arrives_from_activity_details(be, fake, caplog):
    uid, token = be.create_user()
    connect(be, token)
    with caplog.at_level("INFO", logger="uvicorn.error"):
        assert push(be, ride_details()).json() == {"kept": 1}
    line = next(r.getMessage() for r in caplog.records if r.getMessage().startswith("garmin push:"))
    assert "details: VIRTUAL_RIDE manual=True device=Zwift samples=1800" in line
    assert "cadence/ele/hr/lat/lon/power/speed" in line and "g-123" not in line and "Watopia" not in line
    rides = be.rides(uid)
    assert len(rides) == 1 and rides[0]["attribution"] == "Garmin"
    from backend import db
    rec = json.loads(db.unpack(be.db.execute("SELECT data FROM recordings WHERE provider = 'garmin'").fetchone()["data"]))
    assert rec["device"] == "Zwift (via Garmin)" and rec["indoor"] is True
    assert rec["totals"]["ascent_m"] == 90.0 and rec["totals"]["distance_m"] == 16200.0
    assert not fake.downloaded   # nothing to fetch: the samples came in the push
    push(be, ride_details())     # sent again: still one ride
    assert len(be.rides(uid)) == 1


def test_details_from_a_garmin_device_or_without_samples_add_nothing(be, fake):
    uid, token = be.create_user()
    connect(be, token)
    assert push(be, ride_details(manual=False, device="Edge 840")).json() == {"kept": 0}   # the files feed has it
    assert push(be, ride_details(aid="z2", samples=False)).json() == {"kept": 1}
    assert be.rides(uid) == []
    assert be.db.execute("SELECT result FROM push_inbox WHERE kind = 'activityDetails'").fetchone()["result"] \
        == "details without samples"
