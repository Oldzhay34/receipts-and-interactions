"""Concurrent ratings of one user must not lose a rating from the taste profile."""

from __future__ import annotations

import threading
import time
from collections.abc import Mapping
from typing import Any

import numpy as np
import pytest
from app.models import User
from app.models import UserProfile as ProfileRow
from app.repositories.sqlalchemy import SqlAlchemyUnitOfWork
from app.services.ports import TasteProfile
from app.services.profiles import rebuild_profile, save_profile
from app.services.ratings import RatingService
from sqlalchemy.orm import Session, sessionmaker


class SlowUpdater:
    """The real updater, but slow: two requests overlap between reading and writing the profile."""

    def __init__(self, inner: Any, delay: float) -> None:
        self.inner = inner
        self.delay = delay

    def empty(self, user_id: int) -> TasteProfile:
        return self.inner.empty(user_id)

    def weight(self, rating: Any) -> float:
        return self.inner.weight(rating)

    def update(self, profile: TasteProfile, new_rating: Mapping[str, Any]) -> TasteProfile:
        time.sleep(self.delay)
        return self.inner.update(profile, new_rating)

    def remove(self, profile: TasteProfile, old_rating: Mapping[str, Any]) -> TasteProfile:
        return self.inner.remove(profile, old_rating)


def _new_user(factory: sessionmaker[Session], provider: Any) -> int:
    with SqlAlchemyUnitOfWork(factory) as uow:
        user = uow.users.add(User(email="c@example.com", password_hash="x", display_name="C"))
        uow.commit()
        uid = user.id
    with SqlAlchemyUnitOfWork(factory) as uow:  # a first rating, so a profile row exists
        RatingService(uow, provider.catalog, provider.profile_updater).rate(uid, 101, 5)
    return uid


def _rate_in_threads(
    factory: sessionmaker[Session], provider: Any, uid: int, ratings: list[tuple[int, int]]
) -> list[BaseException]:
    errors: list[BaseException] = []
    start = threading.Barrier(len(ratings))

    def work(recipe_id: int, rating: int) -> None:
        try:
            start.wait()
            with SqlAlchemyUnitOfWork(factory) as uow:
                updater = SlowUpdater(provider.profile_updater, 0.3)
                RatingService(uow, provider.catalog, updater).rate(uid, recipe_id, rating)
        except BaseException as err:  # noqa: BLE001 - reported by the test
            errors.append(err)

    threads = [threading.Thread(target=work, args=r) for r in ratings]
    for t in threads:
        t.start()
    for t in threads:
        t.join(timeout=30)
    return errors


def _assert_profile_matches_ratings(
    factory: sessionmaker[Session], provider: Any, uid: int
) -> None:
    with SqlAlchemyUnitOfWork(factory) as uow:
        row = uow.profiles.get(uid)
        assert row is not None
        stored = TasteProfile.from_bytes(row.vector)
        rebuilt = rebuild_profile(uow, provider.profile_updater, uid)
    assert stored.n_items == rebuilt.n_items
    assert stored.weight_sum == pytest.approx(rebuilt.weight_sum)
    np.testing.assert_allclose(stored.ingredients, rebuilt.ingredients, atol=1e-12)


def test_concurrent_ratings_keep_the_profile_complete(
    session_factory: sessionmaker[Session], provider: Any
) -> None:
    uid = _new_user(session_factory, provider)
    errors = _rate_in_threads(session_factory, provider, uid, [(104, 5), (105, 4), (106, 5)])
    assert errors == []
    with SqlAlchemyUnitOfWork(session_factory) as uow:
        assert len(uow.ratings.list_for_user(uid)) == 4
    _assert_profile_matches_ratings(session_factory, provider, uid)


def test_a_stale_profile_is_rebuilt_on_the_next_read(
    session_factory: sessionmaker[Session], provider: Any
) -> None:
    """Profiles written before the fix (or by any other path) heal themselves."""
    from app.services.profiles import load_profile

    uid = _new_user(session_factory, provider)
    with SqlAlchemyUnitOfWork(session_factory) as uow:
        RatingService(uow, provider.catalog, provider.profile_updater).rate(uid, 104, 5)
    with SqlAlchemyUnitOfWork(session_factory) as uow:  # overwrite with a profile missing 104
        save_profile(
            uow,
            provider.profile_updater.update(
                provider.profile_updater.empty(uid), {"recipe_id": 101, "rating": 5}
            ),
        )
        uow.commit()
    with SqlAlchemyUnitOfWork(session_factory) as uow:
        healed = load_profile(uow, provider.profile_updater, uid)
        rebuilt = rebuild_profile(uow, provider.profile_updater, uid)
    assert healed.n_items == rebuilt.n_items == 2
    np.testing.assert_allclose(healed.ingredients, rebuilt.ingredients, atol=1e-12)
    # and the next rating starts from the healed profile
    with SqlAlchemyUnitOfWork(session_factory) as uow:
        RatingService(uow, provider.catalog, provider.profile_updater).rate(uid, 105, 4)
    _assert_profile_matches_ratings(session_factory, provider, uid)
    with SqlAlchemyUnitOfWork(session_factory) as uow:
        assert isinstance(uow.profiles.get(uid), ProfileRow)
