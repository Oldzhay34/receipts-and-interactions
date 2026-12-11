"""SQLAlchemy implementations of the repository interfaces and the Unit of Work."""

from __future__ import annotations

from types import TracebackType
from typing import Self

from sqlalchemy import delete, func, select, update
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session, sessionmaker

from app.core.errors import ConflictError, ConstraintViolationError
from app.models import Favorite, Rating, User, UserProfile

_UNIQUE_SQLSTATE = "23505"  # PostgreSQL unique_violation


def is_unique_violation(err: IntegrityError) -> bool:
    """True for a unique / primary-key violation on PostgreSQL or SQLite."""
    orig = err.orig
    if getattr(orig, "sqlstate", None) == _UNIQUE_SQLSTATE:
        return True
    return "UNIQUE constraint failed" in str(orig)


class SqlUserRepository:
    def __init__(self, session: Session) -> None:
        self._s = session

    def add(self, user: User) -> User:
        self._s.add(user)
        return user

    def get(self, user_id: int) -> User | None:
        return self._s.get(User, user_id)

    def get_by_email(self, email: str) -> User | None:
        return self._s.scalars(select(User).where(User.email == email)).one_or_none()

    def lock(self, user_id: int) -> bool:
        # A no-op UPDATE is a write: PostgreSQL locks the row, SQLite takes the database write
        # lock. Both are held until commit / rollback, and reads made after it see what the
        # previous holder committed (unlike SELECT, which SQLite runs before the transaction).
        q = update(User).where(User.id == user_id).values(id=User.id)
        return self._s.execute(q).rowcount == 1

    def delete(self, user: User) -> None:
        self._s.delete(user)


class SqlRatingRepository:
    def __init__(self, session: Session) -> None:
        self._s = session

    def add(self, rating: Rating) -> Rating:
        self._s.add(rating)
        return rating

    def get(self, user_id: int, recipe_id: int) -> Rating | None:
        q = select(Rating).where(Rating.user_id == user_id, Rating.recipe_id == recipe_id)
        return self._s.scalars(q).one_or_none()

    def list_for_user(self, user_id: int) -> list[Rating]:
        q = select(Rating).where(Rating.user_id == user_id).order_by(Rating.recipe_id)
        return list(self._s.scalars(q))

    def page_for_user(self, user_id: int, offset: int, limit: int) -> list[Rating]:
        q = (
            select(Rating)
            .where(Rating.user_id == user_id)
            .order_by(Rating.created_at.desc(), Rating.id.desc())
            .offset(offset)
            .limit(limit)
        )
        return list(self._s.scalars(q))

    def count_for_user(self, user_id: int) -> int:
        q = select(func.count()).select_from(Rating).where(Rating.user_id == user_id)
        return int(self._s.scalar(q) or 0)

    def delete(self, rating: Rating) -> None:
        self._s.delete(rating)
        self._s.flush()  # later reads in the same transaction no longer see it

    def delete_for_user(self, user_id: int) -> int:
        return self._s.execute(delete(Rating).where(Rating.user_id == user_id)).rowcount


class SqlFavoriteRepository:
    def __init__(self, session: Session) -> None:
        self._s = session

    def add(self, favorite: Favorite) -> Favorite:
        self._s.add(favorite)
        return favorite

    def get(self, user_id: int, recipe_id: int) -> Favorite | None:
        q = select(Favorite).where(Favorite.user_id == user_id, Favorite.recipe_id == recipe_id)
        return self._s.scalars(q).one_or_none()

    def delete(self, user_id: int, recipe_id: int) -> int:
        q = delete(Favorite).where(Favorite.user_id == user_id, Favorite.recipe_id == recipe_id)
        return self._s.execute(q).rowcount

    def list_for_user(self, user_id: int) -> list[Favorite]:
        q = select(Favorite).where(Favorite.user_id == user_id).order_by(Favorite.recipe_id)
        return list(self._s.scalars(q))

    def page_for_user(self, user_id: int, offset: int, limit: int) -> list[Favorite]:
        q = (
            select(Favorite)
            .where(Favorite.user_id == user_id)
            .order_by(Favorite.created_at.desc(), Favorite.id.desc())
            .offset(offset)
            .limit(limit)
        )
        return list(self._s.scalars(q))

    def count_for_user(self, user_id: int) -> int:
        q = select(func.count()).select_from(Favorite).where(Favorite.user_id == user_id)
        return int(self._s.scalar(q) or 0)

    def delete_for_user(self, user_id: int) -> int:
        return self._s.execute(delete(Favorite).where(Favorite.user_id == user_id)).rowcount


class SqlProfileRepository:
    def __init__(self, session: Session) -> None:
        self._s = session

    def get(self, user_id: int) -> UserProfile | None:
        return self._s.get(UserProfile, user_id)

    def upsert(self, profile: UserProfile) -> UserProfile:
        return self._s.merge(profile)

    def delete_for_user(self, user_id: int) -> int:
        q = delete(UserProfile).where(UserProfile.user_id == user_id)
        return self._s.execute(q).rowcount


class SqlAlchemyUnitOfWork:
    """Opens one session (= one transaction) on ``__enter__``; see
    :class:`app.repositories.protocols.UnitOfWork`."""

    def __init__(self, session_factory: sessionmaker[Session]) -> None:
        self._factory = session_factory
        self._session: Session | None = None

    def __enter__(self) -> Self:
        if self._session is not None:
            raise RuntimeError("UnitOfWork is already active")
        self._session = self._factory()
        self.users = SqlUserRepository(self._session)
        self.ratings = SqlRatingRepository(self._session)
        self.favorites = SqlFavoriteRepository(self._session)
        self.profiles = SqlProfileRepository(self._session)
        return self

    def __exit__(
        self,
        exc_type: type[BaseException] | None,
        exc: BaseException | None,
        tb: TracebackType | None,
    ) -> None:
        session = self._require()
        try:
            session.rollback()  # no-op after a commit; discards everything otherwise
        finally:
            session.close()
            self._session = None

    def _require(self) -> Session:
        if self._session is None:
            raise RuntimeError("UnitOfWork is not active; use it in a `with` block")
        return self._session

    def _guard(self, action: str) -> None:
        session = self._require()
        try:
            session.flush() if action == "flush" else session.commit()
        except IntegrityError as err:
            session.rollback()
            if is_unique_violation(err):
                raise ConflictError("the resource already exists") from err
            raise ConstraintViolationError("the data violates a database constraint") from err

    def flush(self) -> None:
        self._guard("flush")

    def commit(self) -> None:
        self._guard("commit")

    def rollback(self) -> None:
        self._require().rollback()
