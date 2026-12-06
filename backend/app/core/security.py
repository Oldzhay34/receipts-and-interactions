"""Password hashing (argon2) and JWT access / refresh tokens.

Neither class logs passwords, hashes or tokens.
"""

from __future__ import annotations

import uuid
from collections.abc import Callable
from dataclasses import dataclass
from datetime import UTC, datetime, timedelta
from typing import Literal

import jwt
from argon2 import PasswordHasher as _Argon2
from argon2.exceptions import InvalidHashError, VerificationError

from app.core.errors import AuthenticationError

TokenType = Literal["access", "refresh"]


class PasswordHasher:
    """argon2id hashing with the library's recommended parameters."""

    def __init__(self) -> None:
        self._ph = _Argon2()
        self._dummy_hash: str | None = None

    def hash(self, password: str) -> str:
        return self._ph.hash(password)

    def verify(self, password_hash: str, password: str) -> bool:
        try:
            return self._ph.verify(password_hash, password)
        except (VerificationError, InvalidHashError):
            return False

    def verify_dummy(self, password: str) -> None:
        """Spend the time of one verification when there is no account to check against, so a
        login for an unknown email takes as long as one with a wrong password."""
        if self._dummy_hash is None:
            self._dummy_hash = self._ph.hash(uuid.uuid4().hex)
        self.verify(self._dummy_hash, password)


@dataclass(frozen=True)
class TokenPair:
    access_token: str
    refresh_token: str
    access_expires_in: int  # seconds


class TokenService:
    """Signs and verifies JWTs. Claims: ``sub`` (user id), ``type``, ``iat``, ``exp``, ``jti``."""

    def __init__(
        self,
        secret: str,
        algorithm: str,
        access_ttl: timedelta,
        refresh_ttl: timedelta,
        now: Callable[[], datetime] = lambda: datetime.now(UTC),
    ) -> None:
        self._secret = secret
        self._algorithm = algorithm
        self._ttl: dict[TokenType, timedelta] = {"access": access_ttl, "refresh": refresh_ttl}
        self._now = now

    def _encode(self, user_id: int, token_type: TokenType) -> str:
        now = self._now()
        claims = {
            "sub": str(user_id),
            "type": token_type,
            "iat": now,
            "exp": now + self._ttl[token_type],
            "jti": uuid.uuid4().hex,
        }
        return jwt.encode(claims, self._secret, algorithm=self._algorithm)

    def issue(self, user_id: int) -> TokenPair:
        return TokenPair(
            access_token=self._encode(user_id, "access"),
            refresh_token=self._encode(user_id, "refresh"),
            access_expires_in=int(self._ttl["access"].total_seconds()),
        )

    def verify(self, token: str, expected: TokenType) -> int:
        """User id of a valid, unexpired token of the ``expected`` type."""
        try:
            claims = jwt.decode(
                token,
                self._secret,
                algorithms=[self._algorithm],
                options={"require": ["sub", "type", "exp", "iat"]},
                leeway=0,
            )
        except jwt.ExpiredSignatureError as err:
            raise AuthenticationError("token expired") from err
        except jwt.InvalidTokenError as err:
            raise AuthenticationError("invalid token") from err
        if claims.get("type") != expected:
            raise AuthenticationError(f"expected a {expected} token")
        try:
            return int(claims["sub"])
        except (TypeError, ValueError) as err:
            raise AuthenticationError("invalid token") from err
