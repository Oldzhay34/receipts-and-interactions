"""Domain errors raised by services; the API layer maps each to one HTTP status."""

from __future__ import annotations


class DomainError(Exception):
    """Base class. ``status_code`` is the HTTP status the API returns."""

    status_code = 400

    def __init__(self, detail: str) -> None:
        super().__init__(detail)
        self.detail = detail


class ConflictError(DomainError):
    """A unique constraint would be violated (e.g. the email is already registered)."""

    status_code = 409


class AuthenticationError(DomainError):
    """Missing, invalid or expired credentials / token."""

    status_code = 401


class NotFoundError(DomainError):
    status_code = 404


class RateLimitedError(DomainError):
    """Too many attempts; ``retry_after`` seconds until the next one is allowed."""

    status_code = 429

    def __init__(self, detail: str, retry_after: int) -> None:
        super().__init__(detail)
        self.retry_after = retry_after


class ConstraintViolationError(DomainError):
    """A non-unique database constraint failed (check / foreign key): invalid data."""

    status_code = 422


class InvalidInputError(DomainError):
    """The request is well-formed but a value cannot be used (e.g. an unknown filter value)."""

    status_code = 422


class ServiceUnavailableError(DomainError):
    """A required component (the recommender artefacts) is not loaded."""

    status_code = 503
