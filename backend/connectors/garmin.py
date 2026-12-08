"""Garmin Connect, through the Connect Developer Program (Starter access, approved 2 Dec 2026): any rider signs in
with Garmin, and Garmin pushes each new activity to us. Garmin's documents are confidential and live in
data/garmin-docs/ (git-ignored); what the code relies on, in our own words:

- Sign-in is OAuth 2.0 with PKCE (S256). The rider approves on connect.garmin.com; the code comes back to our
  callback and is exchanged for tokens on the server only (the client secret never leaves it). Access tokens last a
  day, refresh tokens about three months, and every refresh returns a new refresh token, so connections are kept
  fresh even when a rider doesn't ride.
- Starter access is push only, with no history: Garmin POSTs JSON to our endpoint. For an activity's original file
  the push carries a callback URL on apis.garmin.com that works once, for 24 hours. We must answer 200 within 30
  seconds and do the work afterwards; otherwise Garmin retries hourly for 7 days.
- Deregistrations (the rider removed Rohv in Garmin Connect, or we called DELETE registration) and permission
  changes arrive the same way. A "Disconnect" or "Delete account" in Rohv must call DELETE registration.
- Pushes come from Garmin's published address ranges and carry our client id in a header.

- The Activity Files feed carries only activities recorded on a Garmin device. Rides another app uploaded to
  Garmin Connect (Zwift's) come, if at all, in the Activity Details feed, flagged "manual" (not from a Garmin
  device), with the activity's samples in the push itself. Garmin says the samples may be empty for those: tried
  8 Dec 2026 to find out (read_details; Garmin-device details are left to the files feed).

Only cycling activities are kept (CYCLING_TYPES); everything else is ignored without being downloaded.
"""
from __future__ import annotations

import base64
import hashlib
import ipaddress
import json
import os
import secrets
import time
from typing import Callable, Optional
from urllib.parse import urlencode, urlsplit

import httpx

from rideengine.importers.fit import read_fit
from rideengine.importers.gpx import read_gpx
from rideengine.model import Recording, Sample

from .base import Connector, ConnectorError, ProviderInfo
from .garmin_personal import MAX_FILE_BYTES, _unzip_activity

AUTHORIZE_URL = "https://connect.garmin.com/oauth2Confirm"
TOKEN_URL = "https://diauth.garmin.com/di-oauth2-service/oauth/token"
API = "https://apis.garmin.com"
USER_ID_PATH = "/partner-gateway/rest/user/id"
PERMISSIONS_PATH = "/partner-gateway/rest/user/permissions"
REGISTRATION_PATH = "/partner-gateway/rest/user/registration"
REFRESH_WITHIN_S = 900          # Garmin suggests refreshing at least 10 minutes early
KEEP_ALIVE_WITHIN_S = 30 * 86400  # refresh tokens last ~90 days: renew any with under a month left

# Garmin's activity types that are bike rides (Activity API, appendix A). Indoor and virtual rides count too.
CYCLING_TYPES = {
    "CYCLING", "BMX", "CYCLOCROSS", "DOWNHILL_BIKING", "E_BIKE_FITNESS", "E_BIKE_MOUNTAIN", "E_ENDURO_MTB",
    "ENDURO_MTB", "GRAVEL_CYCLING", "INDOOR_CYCLING", "MOUNTAIN_BIKING", "RECUMBENT_CYCLING", "ROAD_BIKING",
    "TRACK_CYCLING", "VIRTUAL_RIDE", "HANDCYCLING", "INDOOR_HANDCYCLING",
}

# Where Garmin's pushes come from (Activity API, push service).
PUSH_NETWORKS = [ipaddress.ip_network(n) for n in (
    "204.77.162.0/23", "204.77.163.0/24", "98.199.124.0/23", "185.132.79.0/24", "208.65.206.0/23",
    "185.207.94.0/23", "198.233.176.0/24")]


def from_garmin(ip: Optional[str]) -> bool:
    try:
        addr = ipaddress.ip_address((ip or "").strip())
    except ValueError:
        return False
    return any(addr in n for n in PUSH_NETWORKS)


def pkce_pair() -> tuple[str, str]:
    """(code_verifier, code_challenge): 86 URL-safe characters, and base64url(sha256(verifier)) unpadded."""
    verifier = secrets.token_urlsafe(64)
    challenge = base64.urlsafe_b64encode(hashlib.sha256(verifier.encode()).digest()).rstrip(b"=").decode()
    return verifier, challenge


def device_label(name: Optional[str]) -> str:
    """Garmin's brand rules: data is attributed as "Garmin [device model]", or "Garmin" when unknown."""
    name = " ".join((name or "").split())[:60]
    if not name or name.lower() == "unknown":
        return "Garmin"
    return name if name.lower().startswith("garmin") else f"Garmin {name}"


# An Activity Details sample's fields, as our sample channels.
DETAIL_CHANNELS = {"latitudeInDegree": "lat", "longitudeInDegree": "lon", "elevationInMeters": "ele",
                   "speedMetersPerSecond": "speed", "heartRate": "hr", "powerInWatts": "power",
                   "bikeCadenceInRPM": "cadence", "airTemperatureCelcius": "temp"}
DETAIL_TOTALS = {"distanceInMeters": "distance_m", "durationInSeconds": "elapsed_s", "activeKilocalories": "calories",
                 "totalElevationGainInMeters": "ascent_m", "totalElevationLossInMeters": "descent_m",
                 "averageHeartRateInBeatsPerMinute": "avg_hr", "maxHeartRateInBeatsPerMinute": "max_hr",
                 "maxSpeedInMetersPerSecond": "max_speed_ms"}
INDOOR_TYPES = {"INDOOR_CYCLING", "VIRTUAL_RIDE", "INDOOR_HANDCYCLING"}


def details_shape(item: dict) -> str:
    """What an Activity Details push holds, for the log: no ids, names, places or values."""
    summary = item.get("summary") if isinstance(item.get("summary"), dict) else {}
    samples = item.get("samples") if isinstance(item.get("samples"), list) else []
    keys = sorted({DETAIL_CHANNELS[k] for s in samples if isinstance(s, dict) for k in s if k in DETAIL_CHANNELS})
    return (f"{summary.get('activityType', '?')} manual={summary.get('manual', item.get('manual'))} "
            f"device={str(summary.get('deviceName', '?'))[:30]} samples={len(samples)} "
            f"channels={'/'.join(keys) or 'none'} laps={len(item.get('laps') or [])}")


def read_details(path: str, external_id: str) -> Recording:
    """A ride from an Activity Details push (kept as JSON): Zwift's ride as Garmin hands it on."""
    item = json.load(open(path))
    summary = item.get("summary") or {}
    samples: list[Sample] = []
    for s in item.get("samples") or []:
        t = s.get("startTimeInSeconds")
        if not isinstance(t, (int, float)):
            continue
        vals = {ch: float(s[k]) for k, ch in DETAIL_CHANNELS.items() if isinstance(s.get(k), (int, float))}
        samples.append(Sample(t=float(t), **vals))
    if not samples:
        raise ValueError("Garmin's activity details had no samples")
    samples.sort(key=lambda x: x.t)
    totals = {key: float(summary[k]) for k, key in DETAIL_TOTALS.items() if isinstance(summary.get(k), (int, float))}
    moving = [s.get("movingDurationInSeconds") for s in item.get("samples") or []
              if isinstance(s.get("movingDurationInSeconds"), (int, float))]
    if moving:
        totals["moving_s"] = float(max(moving))
    name = " ".join(str(summary.get("deviceName") or "").split())[:40]
    device = device_label(name) if summary.get("manual") is False else \
        f"{name if name and name.lower() not in ('unknown', 'garmin') else 'Another app'} (via Garmin)"
    kind = str(summary.get("activityType", "")).upper()
    indoor = kind in INDOOR_TYPES or (not any(s.lat is not None for s in samples)
                                      and any(s.power is not None for s in samples))
    return Recording(source="garmin", device=device, start=samples[0].t, end=samples[-1].t, indoor=indoor,
                     samples=samples, totals=totals, origin=f"garmin:{external_id}")


class Garmin(Connector):
    push = True   # rides arrive by push (Backend.garmin_receive), never by polling

    def __init__(self, client_id: str = "", client_secret: str = "", redirect_uri: str = "",
                 client: Optional[httpx.Client] = None, clock: Callable[[], float] = time.time):
        self.client_id, self.client_secret, self.redirect_uri = client_id, client_secret, redirect_uri
        self.http = client or httpx.Client(timeout=30.0)
        self.clock = clock
        self.info = ProviderInfo(
            key="garmin", name="Garmin Connect", auth="oauth2",
            status="available" if self.configured else "planned",
            gives="Original .FIT files from your Edge or Garmin watch: route, climbing, heart rate, power",
            notes="New rides arrive by themselves. Rides from before you connect: add your Garmin history file.")

    @property
    def configured(self) -> bool:
        return bool(self.client_id and self.client_secret and self.redirect_uri)

    # --- HTTP ----------------------------------------------------------------------------------
    def _send(self, method: str, url: str, **kw) -> httpx.Response:
        try:
            return self.http.request(method, url, **kw)
        except httpx.HTTPError as exc:
            raise ConnectorError(f"Couldn't reach Garmin: {type(exc).__name__}") from exc

    # --- sign-in -------------------------------------------------------------------------------
    def authorize_url(self, state: str, challenge: str) -> str:
        if not self.configured:
            raise ConnectorError("Garmin sign-in isn't set up on this server yet.")
        return AUTHORIZE_URL + "?" + urlencode({
            "response_type": "code", "client_id": self.client_id, "code_challenge": challenge,
            "code_challenge_method": "S256", "redirect_uri": self.redirect_uri, "state": state})

    def _token(self, form: dict) -> dict:
        body = {**form, "client_id": self.client_id, "client_secret": self.client_secret}
        r = self._send("POST", TOKEN_URL, data=body, headers={"Accept": "application/json"})
        if r.status_code == 401:   # some servers want the client in a Basic header instead
            basic = base64.b64encode(f"{self.client_id}:{self.client_secret}".encode()).decode()
            r = self._send("POST", TOKEN_URL, data=form,
                           headers={"Accept": "application/json", "Authorization": f"Basic {basic}"})
        if r.status_code >= 400:
            raise ConnectorError(f"Garmin didn't accept the sign-in ({r.status_code}). Try connecting again.")
        try:
            t = r.json()
            now = self.clock()
            return {"access_token": t["access_token"], "refresh_token": t["refresh_token"],
                    "expires_at": now + float(t.get("expires_in", 86400)),
                    "refresh_expires_at": now + float(t.get("refresh_token_expires_in", 90 * 86400))}
        except (ValueError, KeyError, TypeError) as exc:
            raise ConnectorError("Garmin returned an unexpected sign-in response") from exc

    def exchange(self, code: str, verifier: str) -> dict:
        """The code from Garmin's redirect, for tokens plus the rider's Garmin user id and permissions."""
        secret = self._token({"grant_type": "authorization_code", "code": code, "code_verifier": verifier,
                              "redirect_uri": self.redirect_uri})
        uid = self._get(secret, USER_ID_PATH).json().get("userId")
        if not uid:
            raise ConnectorError("Garmin didn't say which account this is. Try connecting again.")
        secret["garmin_user_id"] = str(uid)
        secret["permissions"] = self.permissions(secret)
        return secret

    def refresh(self, secret: dict) -> None:
        secret.update(self._token({"grant_type": "refresh_token", "refresh_token": secret["refresh_token"]}))

    def needs_keep_alive(self, secret: dict) -> bool:
        return secret.get("refresh_expires_at", 0) - self.clock() < KEEP_ALIVE_WITHIN_S

    def _bearer(self, secret: dict) -> dict:
        if secret.get("expires_at", 0) - self.clock() < REFRESH_WITHIN_S:
            self.refresh(secret)
        return {"Authorization": f"Bearer {secret['access_token']}"}

    def _get(self, secret: dict, path: str) -> httpx.Response:
        r = self._send("GET", API + path, headers=self._bearer(secret))
        if r.status_code >= 400:
            raise ConnectorError(f"Garmin request failed ({r.status_code}) for {path}")
        return r

    def permissions(self, secret: dict) -> Optional[list[str]]:
        """What the rider shared with Rohv, or None if Garmin won't say. Garmin answered 403 here for an app still
        under review (2 Dec 2026), so it never fails a sign-in: pushes of userPermissionsChange keep it current."""
        try:
            return list(self._get(secret, PERMISSIONS_PATH).json().get("permissions") or [])
        except (ConnectorError, ValueError, AttributeError):
            return None

    def revoke(self, secret: dict) -> None:
        """Tell Garmin the rider disconnected (required when they disconnect or delete their account in Rohv)."""
        r = self._send("DELETE", API + REGISTRATION_PATH, headers=self._bearer(secret))
        if r.status_code >= 400 and r.status_code not in (401, 403, 404):   # already gone is fine
            raise ConnectorError(f"Garmin didn't confirm the disconnect ({r.status_code})")

    # --- files -----------------------------------------------------------------------------------
    @staticmethod
    def safe_callback(url: str) -> bool:
        """Only ever follow a push's link to Garmin's own API over HTTPS."""
        try:
            u = urlsplit(url)
        except ValueError:
            return False
        return u.scheme == "https" and u.hostname == "apis.garmin.com" and u.port in (None, 443)

    def download(self, secret: dict, url: str, file_type: str) -> tuple[str, bytes]:
        """An activity file from a push's callback URL: (kind, bytes). The link works once, for 24 hours."""
        if not self.safe_callback(url):
            raise ConnectorError("Ignored a Garmin file link that isn't on apis.garmin.com")
        r = self._send("GET", url, headers={**self._bearer(secret), "Accept": "*/*"})
        if r.status_code == 410:
            raise ConnectorError("Garmin's file link was already used or has expired")
        if r.status_code >= 400:
            raise ConnectorError(f"Garmin file download failed ({r.status_code})")
        blob = r.content
        if len(blob) > MAX_FILE_BYTES:
            raise ConnectorError("Garmin sent a file too large to be a ride")
        if blob[:2] == b"PK":
            got = _unzip_activity(blob)
            if not got:
                raise ConnectorError("Garmin's download had no activity file in it")
            return got
        kind = (file_type or "fit").lower()
        if kind not in ("fit", "gpx"):
            raise ConnectorError(f"Rohv can't read {file_type} files yet")
        return kind, blob

    # --- normalize ------------------------------------------------------------------------------
    def normalize(self, path: str, external_id: str) -> Recording:
        if path.endswith(".json"):
            return read_details(path, external_id)
        device = "Garmin"
        meta = path + ".meta.json"
        if os.path.exists(meta):
            try:
                device = device_label(json.load(open(meta)).get("deviceName"))
            except (ValueError, OSError, AttributeError):
                pass
        rec = read_gpx(path, source="garmin", device=device) if path.endswith(".gpx") \
            else read_fit(path, source="garmin", device=device)
        rec.origin = f"garmin:{external_id}"
        return rec
