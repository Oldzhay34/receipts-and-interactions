"""Registration, login, token refresh, profile lookup and account deletion."""

from __future__ import annotations

import logging
from dataclasses import dataclass

from app.core.errors import AuthenticationError, ConflictError, NotFoundError
from app.core.rate_limit import SlidingWindowRateLimiter
from app.core.security import PasswordHasher, TokenPair, TokenService
from app.models import User
from app.repositories.protocols import UnitOfWork

logger = logging.getLogger(__name__)

# Same message for unknown email and wrong password: do not reveal which accounts exist.
_BAD_CREDENTIALS = "invalid email or password"


def normalize_email(email: str) -> str:
    """Emails are unique case-insensitively: store and look them up in lower case."""
    return email.strip().lower()


@dataclass(frozen=True)
class DeletionReport:
    """Rows removed by :meth:`AuthService.delete_account` (all in one transaction)."""

    ratings: int
    favorites: int
    profiles: int


class AuthService:
    """Every public method runs inside the request's single :class:`UnitOfWork` and commits at
    most once, at the end: either all its writes are stored or none."""

    def __init__(
        self,
        uow: UnitOfWork,
        hasher: PasswordHasher,
        tokens: TokenService,
        limiter: SlidingWindowRateLimiter,
    ) -> None:
        self.uow = uow
        self.hasher = hasher
        self.tokens = tokens
        self.limiter = limiter

    def register(self, email: str, password: str, display_name: str) -> tuple[User, TokenPair]:
        user = User(
            email=normalize_email(email),
            password_hash=self.hasher.hash(password),
            display_name=display_name.strip(),
        )
        self.uow.users.add(user)
        try:
            self.uow.commit()  # the unique constraint decides (no check-then-insert race)
        except ConflictError as err:
            raise ConflictError("email is already registered") from err
        logger.info("user registered: id=%s", user.id)
        return user, self.tokens.issue(user.id)

    def login(self, email: str, password: str, client: str) -> TokenPair:
        """``client`` (e.g. the remote address) is part of the rate-limit key."""
        email = normalize_email(email)
        key = f"{client}|{email}"
        self.limiter.check(key)
        user = self.uow.users.get_by_email(email)
        if user is None:
            self.hasher.verify_dummy(password)  # same cost as a wrong password
        if user is None or not self.hasher.verify(user.password_hash, password):
            self.limiter.record_failure(key)
            logger.info("login failed")
            raise AuthenticationError(_BAD_CREDENTIALS)
        self.limiter.reset(key)
        logger.info("login ok: id=%s", user.id)
        return self.tokens.issue(user.id)

    def refresh(self, refresh_token: str) -> TokenPair:
        user_id = self.tokens.verify(refresh_token, "refresh")
        if self.uow.users.get(user_id) is None:  # account deleted after the token was issued
            raise AuthenticationError("invalid token")
        return self.tokens.issue(user_id)

    def current_user(self, access_token: str) -> User:
        user = self.uow.users.get(self.tokens.verify(access_token, "access"))
        if user is None:
            raise AuthenticationError("invalid token")
        return user

    def delete_account(self, user_id: int) -> DeletionReport:
        """Delete the user and ALL related rows in one transaction (all or nothing)."""
        user = self.uow.users.get(user_id)
        if user is None:
            raise NotFoundError("user not found")
        report = DeletionReport(
            ratings=self.uow.ratings.delete_for_user(user_id),
            favorites=self.uow.favorites.delete_for_user(user_id),
            profiles=self.uow.profiles.delete_for_user(user_id),
        )
        self.uow.users.delete(user)
        self.uow.commit()
        logger.info("account deleted: id=%s", user_id)
        return report
