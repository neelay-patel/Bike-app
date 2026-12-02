"""Settings from environment variables, with dev defaults that keep everything under data/ (git-ignored)."""
from __future__ import annotations

import os
from dataclasses import dataclass


@dataclass(frozen=True)
class Settings:
    data_dir: str
    database: str
    raw_dir: str
    secret_key_file: str
    public_base_url: str
    # Sign in with Apple: the app's bundle id (the identity token's audience).
    apple_audience: str = "com.neelaypatel.rideapp"
    # The developer's own account: the only one shown the Garmin personal-key connector (Garmin's terms).
    owner_user_id: int = 1
    # Garmin Connect Developer Program (backend/connectors/garmin.py): the app's client id and secret (Fly secrets).
    garmin_client_id: str = ""
    garmin_client_secret: str = ""
    # Accept Garmin pushes only from Garmin's published address ranges (off for local testing).
    garmin_check_ip: bool = True

    @staticmethod
    def from_env() -> "Settings":
        data = os.environ.get("RIDE_DATA_DIR", "data/backend")
        return Settings(
            data_dir=data,
            database=os.environ.get("RIDE_DATABASE", os.path.join(data, "rides.sqlite3")),
            raw_dir=os.environ.get("RIDE_RAW_DIR", os.path.join(data, "raw")),
            secret_key_file=os.environ.get("RIDE_SECRET_KEY_FILE", os.path.join(data, "secret.key")),
            public_base_url=os.environ.get("RIDE_PUBLIC_BASE_URL", "http://localhost:8000"),
            apple_audience=os.environ.get("RIDE_APPLE_AUDIENCE", "com.neelaypatel.rideapp"),
            owner_user_id=int(os.environ.get("RIDE_OWNER_USER_ID", "1")),
            garmin_client_id=os.environ.get("RIDE_GARMIN_CLIENT_ID", ""),
            garmin_client_secret=os.environ.get("RIDE_GARMIN_CLIENT_SECRET", ""),
            garmin_check_ip=os.environ.get("RIDE_GARMIN_CHECK_IP", "1") != "0",
        )
