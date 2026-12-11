"""Small repository interfaces. Services depend on these, never on SQLAlchemy (Dependency
Inversion); the SQLAlchemy classes in :mod:`app.repositories.sqlalchemy` implement them."""

from __future__ import annotations

from types import TracebackType
from typing import Protocol, Self

from app.models import Favorite, Rating, User, UserProfile


class UserRepository(Protocol):
    def add(self, user: User) -> User:
        """Stage a new user; its id is assigned at the next flush / commit."""
        ...

    def get(self, user_id: int) -> User | None: ...

    def get_by_email(self, email: str) -> User | None: ...

    def lock(self, user_id: int) -> bool:
        """Take the user's write lock until the transaction ends (concurrent requests of the
        same user wait here). False if the user does not exist."""
        ...

    def delete(self, user: User) -> None: ...


class RatingRepository(Protocol):
    def add(self, rating: Rating) -> Rating: ...

    def get(self, user_id: int, recipe_id: int) -> Rating | None: ...

    def list_for_user(self, user_id: int) -> list[Rating]: ...

    def page_for_user(self, user_id: int, offset: int, limit: int) -> list[Rating]:
        """Newest first (then highest id)."""
        ...

    def count_for_user(self, user_id: int) -> int: ...

    def delete(self, rating: Rating) -> None:
        """Delete one rating (staged in the current transaction)."""
        ...

    def delete_for_user(self, user_id: int) -> int:
        """Delete every rating of the user; returns the number of rows."""
        ...


class FavoriteRepository(Protocol):
    def add(self, favorite: Favorite) -> Favorite: ...

    def get(self, user_id: int, recipe_id: int) -> Favorite | None: ...

    def delete(self, user_id: int, recipe_id: int) -> int:
        """Delete one favorite; returns the number of rows (0 if it did not exist)."""
        ...

    def list_for_user(self, user_id: int) -> list[Favorite]: ...

    def page_for_user(self, user_id: int, offset: int, limit: int) -> list[Favorite]:
        """Newest first (then highest id)."""
        ...

    def count_for_user(self, user_id: int) -> int: ...

    def delete_for_user(self, user_id: int) -> int: ...


class ProfileRepository(Protocol):
    def get(self, user_id: int) -> UserProfile | None: ...

    def upsert(self, profile: UserProfile) -> UserProfile: ...

    def delete_for_user(self, user_id: int) -> int: ...


class UnitOfWork(Protocol):
    """One database transaction. Writes become visible only through :meth:`commit`; leaving the
    ``with`` block without a commit (or with an exception) rolls everything back.

    Unique-constraint violations surface as :class:`app.core.errors.ConflictError` from
    :meth:`flush` or :meth:`commit`.
    """

    users: UserRepository
    ratings: RatingRepository
    favorites: FavoriteRepository
    profiles: ProfileRepository

    def __enter__(self) -> Self: ...

    def __exit__(
        self,
        exc_type: type[BaseException] | None,
        exc: BaseException | None,
        tb: TracebackType | None,
    ) -> None: ...

    def flush(self) -> None: ...

    def commit(self) -> None: ...

    def rollback(self) -> None: ...
