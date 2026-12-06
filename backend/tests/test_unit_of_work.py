"""ACID: one transaction per Unit of Work; failures roll back every write of it."""

from __future__ import annotations

from datetime import timedelta

import pytest
from app.core.errors import ConflictError, ConstraintViolationError
from app.core.rate_limit import SlidingWindowRateLimiter
from app.core.security import PasswordHasher, TokenService
from app.models import Favorite, Rating, User, UserProfile
from app.repositories.sqlalchemy import SqlAlchemyUnitOfWork
from app.services.auth import AuthService
from sqlalchemy import func, select
from sqlalchemy.orm import Session, sessionmaker

from .conftest import TEST_SECRET


def _count(factory: sessionmaker[Session], model: type) -> int:
    with factory() as s:
        return s.scalar(select(func.count()).select_from(model))


def _user(email: str = "u@example.com") -> User:
    return User(email=email, password_hash="h", display_name="U")


def test_second_write_fails_first_is_rolled_back_too(session_factory) -> None:
    """User + rating written, then a duplicate rating: nothing at all is stored."""
    with pytest.raises(ConflictError), SqlAlchemyUnitOfWork(session_factory) as uow:
        user = uow.users.add(_user())
        uow.flush()  # user gets an id (still uncommitted)
        uow.ratings.add(Rating(user_id=user.id, recipe_id=7, rating=5))
        uow.favorites.add(Favorite(user_id=user.id, recipe_id=7))
        uow.ratings.add(Rating(user_id=user.id, recipe_id=7, rating=3))  # unique(user, recipe)
        uow.commit()
    assert _count(session_factory, User) == 0
    assert _count(session_factory, Rating) == 0
    assert _count(session_factory, Favorite) == 0


def test_without_commit_nothing_is_stored(session_factory) -> None:
    with SqlAlchemyUnitOfWork(session_factory) as uow:
        uow.users.add(_user())
        uow.flush()
    assert _count(session_factory, User) == 0


def test_exception_inside_the_block_rolls_back(session_factory) -> None:
    with pytest.raises(RuntimeError), SqlAlchemyUnitOfWork(session_factory) as uow:
        uow.users.add(_user())
        uow.flush()
        raise RuntimeError("boom")
    assert _count(session_factory, User) == 0


def test_commit_stores_all_writes_together(session_factory) -> None:
    with SqlAlchemyUnitOfWork(session_factory) as uow:
        user = uow.users.add(_user())
        uow.flush()
        uow.ratings.add(Rating(user_id=user.id, recipe_id=1, rating=4))
        uow.favorites.add(Favorite(user_id=user.id, recipe_id=1))
        uow.profiles.upsert(UserProfile(user_id=user.id, vector=b"\x00\x01"))
        uow.commit()
    assert [_count(session_factory, m) for m in (User, Rating, Favorite, UserProfile)] == [1] * 4


def test_unique_violation_is_conflict_other_violations_are_not(session_factory) -> None:
    with SqlAlchemyUnitOfWork(session_factory) as uow:
        uow.users.add(_user())
        uow.commit()
    with pytest.raises(ConflictError), SqlAlchemyUnitOfWork(session_factory) as uow:
        uow.users.add(_user())  # same email
        uow.commit()
    with SqlAlchemyUnitOfWork(session_factory) as uow:
        uid = uow.users.get_by_email("u@example.com").id
    with pytest.raises(ConstraintViolationError), SqlAlchemyUnitOfWork(session_factory) as uow:
        uow.ratings.add(Rating(user_id=uid, recipe_id=1, rating=9))  # CHECK 1..5
        uow.commit()
    with pytest.raises(ConstraintViolationError), SqlAlchemyUnitOfWork(session_factory) as uow:
        uow.favorites.add(Favorite(user_id=999, recipe_id=1))  # FK
        uow.commit()


def test_unit_of_work_cannot_be_nested_or_used_outside_with(session_factory) -> None:
    uow = SqlAlchemyUnitOfWork(session_factory)
    with pytest.raises(RuntimeError):
        uow.commit()
    with uow, pytest.raises(RuntimeError):
        uow.__enter__()


class _FailingProfiles:
    def delete_for_user(self, user_id: int) -> int:
        raise RuntimeError("disk full")


def test_account_deletion_is_all_or_nothing(session_factory) -> None:
    """If deleting one kind of row fails, the rows already deleted come back."""
    with SqlAlchemyUnitOfWork(session_factory) as uow:
        user = uow.users.add(_user())
        uow.flush()
        uow.ratings.add(Rating(user_id=user.id, recipe_id=1, rating=4))
        uow.favorites.add(Favorite(user_id=user.id, recipe_id=1))
        uow.commit()
        uid = user.id
    tokens = TokenService(TEST_SECRET, "HS256", timedelta(minutes=15), timedelta(days=7))
    with pytest.raises(RuntimeError), SqlAlchemyUnitOfWork(session_factory) as uow:
        uow.profiles = _FailingProfiles()  # type: ignore[assignment]
        AuthService(uow, PasswordHasher(), tokens, SlidingWindowRateLimiter(3, 60)).delete_account(
            uid
        )
    assert _count(session_factory, User) == 1
    assert _count(session_factory, Rating) == 1
    assert _count(session_factory, Favorite) == 1
