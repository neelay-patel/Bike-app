"""A new rider: Sign in with Apple, a Garmin history file, delete account, and riders kept apart (30 Nov 2026).
Synthetic data only."""
import base64
import json
import os
import time
import zipfile

import pytest

pytest.importorskip("fastapi")
pytest.importorskip("httpx")
pytest.importorskip("cryptography")

from cryptography.hazmat.primitives import hashes  # noqa: E402
from cryptography.hazmat.primitives.asymmetric import padding, rsa  # noqa: E402
from fastapi.testclient import TestClient  # noqa: E402

from backend.app import create_app  # noqa: E402
from backend.auth_apple import AppleSignInError, AppleVerifier  # noqa: E402
from backend.config import Settings  # noqa: E402
from backend.service import Backend  # noqa: E402
from fitwriter import write_fit  # noqa: E402
from test_engine import T0, line_ride  # noqa: E402

AUD = "com.neelaypatel.rideapp"
KEY = rsa.generate_private_key(public_exponent=65537, key_size=2048)


def _b64(b: bytes) -> str:
    return base64.urlsafe_b64encode(b).rstrip(b"=").decode()


def _jwk():
    n = KEY.public_key().public_numbers()
    return {"kid": "k1", "kty": "RSA", "alg": "RS256",
            "n": _b64(n.n.to_bytes((n.n.bit_length() + 7) // 8, "big")), "e": _b64(n.e.to_bytes(3, "big"))}


def apple_token(sub="apple-001", aud=AUD, exp=None, key=KEY, iss="https://appleid.apple.com"):
    h = _b64(json.dumps({"alg": "RS256", "kid": "k1"}).encode())
    p = _b64(json.dumps({"iss": iss, "aud": aud, "sub": sub, "exp": exp or time.time() + 600}).encode())
    sig = key.sign(f"{h}.{p}".encode(), padding.PKCS1v15(), hashes.SHA256())
    return f"{h}.{p}.{_b64(sig)}"


@pytest.fixture
def be(tmp_path):
    settings = Settings(data_dir=str(tmp_path), database=str(tmp_path / "db.sqlite3"), raw_dir=str(tmp_path / "raw"),
                        secret_key_file=str(tmp_path / "secret.key"), public_base_url="http://test")
    b = Backend(settings)
    b.apple = AppleVerifier(AUD, fetch_keys=lambda: [_jwk()])
    return b


def client(be, token=None):
    return TestClient(create_app(be), headers={"Authorization": f"Bearer {token}"} if token else {})


# --- Sign in with Apple ------------------------------------------------------------------------
def test_sign_in_with_apple_makes_one_account_per_apple_id(be):
    c = client(be)
    r = c.post("/v1/auth/apple", json={"identity_token": apple_token(), "name": "Maya"})
    assert r.status_code == 200 and r.json()["new"] is True and r.json()["me"]["name"] == "Maya"
    token = r.json()["token"]
    assert client(be, token).get("/v1/me").json()["name"] == "Maya"
    again = c.post("/v1/auth/apple", json={"identity_token": apple_token()})
    assert again.json()["new"] is False and again.json()["me"]["id"] == r.json()["me"]["id"]


def test_a_signed_in_rider_links_their_apple_id_instead_of_a_second_account(be):
    uid, token = be.create_user()
    r = client(be, token).post("/v1/auth/apple", json={"identity_token": apple_token("apple-neelay")})
    assert r.json()["new"] is False and r.json()["me"]["id"] == uid
    assert client(be).post("/v1/auth/apple", json={"identity_token": apple_token("apple-neelay")}).json()["me"]["id"] == uid
    assert be.me(uid)["apple"] is True
    assert client(be, token).get("/v1/me").status_code == 401   # linking hands out a fresh token; the old one stops


@pytest.mark.parametrize("bad", [
    lambda: apple_token(aud="com.someone.else"),
    lambda: apple_token(exp=time.time() - 5),
    lambda: apple_token(iss="https://example.com"),
    lambda: apple_token(key=rsa.generate_private_key(public_exponent=65537, key_size=2048)),
    lambda: "not.a.token",
])
def test_tokens_that_arent_apples_for_this_app_are_refused(be, bad):
    r = client(be).post("/v1/auth/apple", json={"identity_token": bad()})
    assert r.status_code == 401
    with pytest.raises(AppleSignInError):
        be.apple.verify(bad())


# --- riders kept apart, and deleting an account ---------------------------------------------------
def _garmin_zip(tmp_path, rides) -> bytes:
    inner = tmp_path / "UploadedFiles_0-_Part1.zip"
    with zipfile.ZipFile(inner, "w") as z:
        for i, r in enumerate(rides):
            z.writestr(f"rider_{i}.fit", write_fit(r.samples, {"distance_m": 20000, "elapsed_s": 3600}))
        z.writestr("not-a-ride.txt", b"hello")
    outer = tmp_path / "export.zip"
    with zipfile.ZipFile(outer, "w") as z:
        z.write(inner, "DI_CONNECT/DI-Connect-Uploaded-Files/UploadedFiles_0-_Part1.zip")
        z.writestr("DI_CONNECT/DI-Connect-User/user_profile.json", b"{}")
    return outer.read_bytes()


def test_a_garmin_history_file_adds_every_ride_once(be, tmp_path):
    uid, token = be.create_user()
    c = client(be, token)
    blob = _garmin_zip(tmp_path, [line_ride(40), line_ride(30, start=T0 + 86400)])
    assert c.post("/v1/imports/garmin", content=blob).status_code == 202
    st = c.get("/v1/imports/garmin").json()
    assert (st["state"], st["found"], st["added"]) == ("done", 2, 2)
    assert len(c.get("/v1/rides").json()) == 2
    c.post("/v1/imports/garmin", content=blob)            # the same file again adds nothing
    st = c.get("/v1/imports/garmin").json()
    assert (st["added"], st["known"]) == (0, 2)
    assert not [f for f in os.listdir(os.path.join(be.settings.raw_dir, str(uid), "garmin_file"))
                if f.endswith(".upload")]                 # the upload itself is gone; each ride's FIT stays


def test_riders_cant_see_each_others_rides_and_deleting_removes_everything(be, tmp_path):
    a, ta = be.create_user()
    b, tb = be.create_user()
    ca, cb = client(be, ta), client(be, tb)
    ca.post("/v1/imports/garmin", content=_garmin_zip(tmp_path, [line_ride(40)]))
    ride_id = ca.get("/v1/rides").json()[0]["ride_id"]
    assert cb.get("/v1/rides").json() == []
    assert cb.get(f"/v1/rides/{ride_id}").status_code == 404
    assert cb.get(f"/v1/rides/{ride_id}/card").status_code == 404
    removed = ca.delete("/v1/me").json()["removed"]
    assert removed.get("recordings") == 1 and removed.get("rides") == 1
    assert ca.get("/v1/rides").status_code == 401        # the account is gone
    assert not os.path.exists(os.path.join(be.settings.raw_dir, str(a)))
    assert cb.get("/v1/me").status_code == 200            # the other rider is untouched


def test_garmins_personal_key_is_offered_to_the_developer_only(be):
    _, owner = be.create_user()                           # user 1: the developer
    _, other = be.create_user()
    assert "garmin_personal" in {x["provider"] for x in client(be, owner).get("/v1/connections").json()}
    rows = {x["provider"] for x in client(be, other).get("/v1/connections").json()}
    assert "garmin_personal" not in rows and "garmin_file" in rows
    r = client(be, other).put("/v1/connections/garmin_personal", json={"key": "x"})
    assert r.status_code == 400


def test_the_privacy_page_says_what_is_kept(be):
    page = client(be).get("/privacy").text
    assert "Sign in with Apple" in page and "Delete account" in page and "never sold" in page


def test_the_website_pages_answer(be, monkeypatch):
    monkeypatch.setenv("RIDE_CONTACT_EMAIL", "help@example.com")
    c = client(be)
    home = c.get("/")
    assert home.status_code == 200 and "Kova Labs" in home.text and "rohv" in home.text
    assert "mailto:help@example.com" in home.text
    for path, words in [("/terms", "not medical advice"), ("/support", "Delete my account"),
                        ("/privacy", "Garmin Connect")]:
        r = c.get(path)
        assert r.status_code == 200 and words in r.text, path
    privacy = c.get("/privacy").text
    assert "never used to train, evaluate or improve AI models" in privacy
    # what Garmin's developer programme asks a privacy policy to say
    assert "AI transparency" in privacy and "withdraw" in privacy and "Export it" in privacy
    icon = c.get("/rohv.png")
    assert icon.status_code == 200 and icon.headers["content-type"] == "image/png" and icon.content[:4] == b"\x89PNG"
    # link checkers (Garmin's portal) ask with HEAD first
    for path in ("/rohv.png", "/privacy", "/", "/terms", "/support"):
        assert c.head(path).status_code == 200, path
    font = c.get("/fonts/IBMPlexSans-SemiBold.ttf")
    assert font.status_code == 200 and font.headers["content-type"] == "font/ttf"
    assert c.get("/fonts/..%2Fapp.py").status_code == 404 and c.get("/fonts/nope.ttf").status_code == 404
