"""Sign in with Apple: check the identity token the iPhone app gets from Apple (30 Nov 2026).

The token is a JWT signed by Apple (RS256). We check its signature against Apple's published keys, that
Apple issued it for this app (audience = the app's bundle id), and that it hasn't expired; then the
rider is whoever its `sub` (Apple's stable, app-specific user id) says. Nothing else from Apple is kept.
"""
from __future__ import annotations

import base64
import json
import threading
import time
from typing import Callable, Optional

from cryptography.exceptions import InvalidSignature
from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.asymmetric import padding, rsa

APPLE_ISSUER = "https://appleid.apple.com"
APPLE_KEYS_URL = "https://appleid.apple.com/auth/keys"
KEYS_MAX_AGE_S = 24 * 3600


class AppleSignInError(ValueError):
    """The token isn't a valid Sign in with Apple token for this app (safe to show)."""


def _b64(s: str) -> bytes:
    return base64.urlsafe_b64decode(s + "=" * (-len(s) % 4))


def _fetch_keys() -> list[dict]:
    import httpx
    r = httpx.get(APPLE_KEYS_URL, timeout=10)
    r.raise_for_status()
    return r.json()["keys"]


class AppleVerifier:
    """Verifies identity tokens; Apple's keys are fetched once a day (or when an unknown key id shows up)."""

    def __init__(self, audience: str, fetch_keys: Callable[[], list[dict]] = _fetch_keys,
                 clock: Callable[[], float] = time.time):
        self.audience = audience
        self.fetch_keys = fetch_keys
        self.clock = clock
        self._keys: dict[str, dict] = {}
        self._at = 0.0
        self._lock = threading.Lock()

    def _key(self, kid: str) -> dict:
        with self._lock:
            if kid not in self._keys or self.clock() - self._at > KEYS_MAX_AGE_S:
                self._keys = {k["kid"]: k for k in self.fetch_keys()}
                self._at = self.clock()
            if kid not in self._keys:
                raise AppleSignInError("Sign in with Apple: unknown signing key")
            return self._keys[kid]

    def verify(self, token: str) -> dict:
        """The token's claims if it's genuine, for this app and current; raises AppleSignInError otherwise."""
        try:
            h64, p64, s64 = token.split(".")
            header, claims, sig = json.loads(_b64(h64)), json.loads(_b64(p64)), _b64(s64)
        except (ValueError, TypeError) as exc:
            raise AppleSignInError("Sign in with Apple: not a valid token") from exc
        if header.get("alg") != "RS256":
            raise AppleSignInError("Sign in with Apple: unexpected token type")
        jwk = self._key(str(header.get("kid")))
        public = rsa.RSAPublicNumbers(int.from_bytes(_b64(jwk["e"]), "big"),
                                      int.from_bytes(_b64(jwk["n"]), "big")).public_key()
        try:
            public.verify(sig, f"{h64}.{p64}".encode(), padding.PKCS1v15(), hashes.SHA256())
        except InvalidSignature as exc:
            raise AppleSignInError("Sign in with Apple: the token's signature doesn't check out") from exc
        if claims.get("iss") != APPLE_ISSUER:
            raise AppleSignInError("Sign in with Apple: not issued by Apple")
        aud = claims.get("aud")
        if aud != self.audience and not (isinstance(aud, list) and self.audience in aud):
            raise AppleSignInError("Sign in with Apple: issued for a different app")
        if float(claims.get("exp", 0)) < self.clock():
            raise AppleSignInError("Sign in with Apple: the token has expired; try again")
        if not claims.get("sub"):
            raise AppleSignInError("Sign in with Apple: no user in the token")
        return claims


def subject(verifier: Optional[AppleVerifier], token: str) -> str:
    if verifier is None:
        raise AppleSignInError("Sign in with Apple isn't set up on this server")
    return str(verifier.verify(token)["sub"])
