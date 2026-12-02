"""Garmin history file: the rider's own export from Garmin (Account › Data Management › Export Your Data),
added once (30 Nov 2026). Garmin's sign-in for other riders (Starter tier) sends new rides only, so this
is how a Garmin rider's earlier rides arrive: every cycling FIT in the export, Zwift's included (Zwift
uploads to Garmin Connect). Kept as the original FIT, like every other source; the source key is
"garmin", so Garmin's rules in SOURCE_POLICY apply.
"""
from __future__ import annotations

import os
import shutil
import tempfile
import zipfile
from typing import Iterator

from rideengine.importers.fit import decode, read_fit
from rideengine.model import Recording

from .base import Connector, ProviderInfo

MAX_DEPTH = 3            # Garmin's export nests zips (UploadedFiles_...zip inside the main one)
MAX_FIT_BYTES = 64 * 1024 * 1024
CYCLING = 2              # FIT sport 2 = cycling (road, gravel, mountain, indoor and virtual all sub-sports)


class GarminFile(Connector):
    info = ProviderInfo(
        key="garmin_file", name="Garmin history file", auth="device", status="available",
        gives="Every ride in Garmin's export of your data: route, heart rate, power (Zwift's too), climbing",
        notes="Ask Garmin for your data (Account › Data Management › Export Your Data), then add the file. "
              "Once is enough.")

    def normalize(self, path: str, external_id: str) -> Recording:
        rec = read_fit(path, source="garmin", device="Garmin (FIT)")
        rec.origin = f"garmin_file:{external_id}"
        return rec


def is_cycling(fit: bytes) -> bool:
    """True for a FIT whose session says cycling, or that doesn't say (then the ride's own data decides)."""
    try:
        sports = [v.get(5) for g, v in decode(fit) if g == 18]
    except Exception:
        return False
    return not sports or any(s == CYCLING for s in sports) or all(s is None for s in sports)


def fit_files(path: str, depth: int = 0) -> Iterator[tuple[str, bytes]]:
    """Every .fit inside a file on disk (a FIT itself, or a zip of zips of FITs): (name, bytes). Nested zips
    are unpacked to disk one at a time, never into memory (Garmin's are hundreds of MB; the server has 1 GB)."""
    with open(path, "rb") as fh:
        head = fh.read(12)
    if head[8:12] == b".FIT":
        with open(path, "rb") as fh:
            yield os.path.basename(path), fh.read()
        return
    if head[:4] != b"PK\x03\x04" or depth > MAX_DEPTH:
        return
    with zipfile.ZipFile(path) as zf:
        for m in zf.infolist():
            name = m.filename.lower()
            if m.is_dir():
                continue
            if name.endswith(".fit") and m.file_size <= MAX_FIT_BYTES:
                yield m.filename, zf.read(m)
            elif name.endswith(".zip"):
                fd, inner = tempfile.mkstemp(suffix=".zip", dir=os.path.dirname(path))
                try:
                    with os.fdopen(fd, "wb") as out, zf.open(m) as src:
                        shutil.copyfileobj(src, out, 1024 * 1024)
                    yield from fit_files(inner, depth + 1)
                finally:
                    os.remove(inner)
