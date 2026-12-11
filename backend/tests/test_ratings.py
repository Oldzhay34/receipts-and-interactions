"""POST /ratings: one transaction (rating + profile), idempotent upsert; GET /me/history."""

from __future__ import annotations

from collections.abc import Mapping
from datetime import UTC, datetime
from typing import Any

import numpy as np
import pytest
from app.core.errors import InvalidInputError, NotFoundError
from app.main import create_app
from app.models import Rating
from app.models import UserProfile as ProfileRow
from app.repositories.sqlalchemy import SqlAlchemyUnitOfWork
from app.services.ports import TasteProfile
from app.services.profiles import rebuild_profile
from app.services.ratings import RatingService
from fastapi.testclient import TestClient
from sqlalchemy import select
from sqlalchemy.orm import Session, sessionmaker

from tests.conftest import bearer, register


def _user(client: TestClient, email: str = "ada@example.com") -> tuple[int, dict]:
    data = register(client, email=email)
    return data["user"]["id"], bearer(data["tokens"]["access_token"])


def _rate(client: TestClient, h: dict, recipe_id: int, rating: int) -> Any:
    return client.post("/ratings", json={"recipe_id": recipe_id, "rating": rating}, headers=h)


def _rows(factory: sessionmaker[Session], user_id: int) -> tuple[list[Rating], ProfileRow | None]:
    with factory() as s:
        ratings = list(s.scalars(select(Rating).where(Rating.user_id == user_id)))
        return ratings, s.get(ProfileRow, user_id)


def test_rating_creates_rating_and_profile(
    reco_client: TestClient, session_factory: sessionmaker[Session]
) -> None:
    uid, h = _user(reco_client)
    r = _rate(reco_client, h, 104, 5)
    assert r.status_code == 200, r.text
    body = r.json()
    assert body["recipe_id"] == 104 and body["rating"] == 5
    assert body["created"] is True and body["changed"] is True
    assert body["recipe"]["name"] == "lemon cake"
    ratings, row = _rows(session_factory, uid)
    assert [(x.recipe_id, x.rating) for x in ratings] == [(104, 5)]
    assert row is not None
    profile = TasteProfile.from_bytes(row.vector)
    assert profile.n_items == 1 and profile.weight_sum == 2.0  # rating_weights {5: 2.0}


def test_same_rating_twice_changes_nothing(
    reco_client: TestClient, session_factory: sessionmaker[Session]
) -> None:
    uid, h = _user(reco_client)
    first = _rate(reco_client, h, 101, 4).json()
    _, row1 = _rows(session_factory, uid)
    second = _rate(reco_client, h, 101, 4).json()
    ratings, row2 = _rows(session_factory, uid)
    assert second["created"] is False and second["changed"] is False
    assert second["rated_at"] == first["rated_at"]
    assert len(ratings) == 1
    assert row1 is not None and row2 is not None and row1.vector == row2.vector


def test_changed_rating_equals_a_rebuild(
    reco_client: TestClient, session_factory: sessionmaker[Session], provider: Any
) -> None:
    uid, h = _user(reco_client)
    for recipe_id, rating in ((101, 5), (104, 4), (105, 5), (104, 2), (101, 4)):
        assert _rate(reco_client, h, recipe_id, rating).status_code == 200
    ratings, row = _rows(session_factory, uid)
    assert sorted((x.recipe_id, x.rating) for x in ratings) == [(101, 4), (104, 2), (105, 5)]
    stored = TasteProfile.from_bytes(row.vector)
    with SqlAlchemyUnitOfWork(session_factory) as uow:
        rebuilt = rebuild_profile(uow, provider.profile_updater, uid)
    assert stored.n_items == rebuilt.n_items == 2  # rating 2 has no weight
    assert stored.weight_sum == pytest.approx(rebuilt.weight_sum)
    np.testing.assert_allclose(stored.ingredients, rebuilt.ingredients, atol=1e-12)
    np.testing.assert_allclose(stored.tags, rebuilt.tags, atol=1e-12)


def test_rating_validation_and_unknown_recipe(reco_client: TestClient) -> None:
    _, h = _user(reco_client)
    for rating in (0, 6, -1):
        assert _rate(reco_client, h, 101, rating).status_code == 422
    assert reco_client.post("/ratings", json={"recipe_id": 101}, headers=h).status_code == 422
    assert _rate(reco_client, h, 999, 5).status_code == 404
    assert _rate(reco_client, {}, 101, 5).status_code == 401


class FailingUpdater:
    """The real updater, except that ``update`` fails (e.g. a corrupt vector)."""

    def __init__(self, inner: Any) -> None:
        self.inner = inner

    def empty(self, user_id: int) -> TasteProfile:
        return self.inner.empty(user_id)

    def weight(self, rating: Any) -> float:
        return self.inner.weight(rating)

    def update(self, profile: TasteProfile, new_rating: Mapping[str, Any]) -> TasteProfile:
        raise RuntimeError("injected profile update failure")

    def remove(self, profile: TasteProfile, old_rating: Mapping[str, Any]) -> TasteProfile:
        return self.inner.remove(profile, old_rating)


class FailingProvider:
    def __init__(self, base: Any) -> None:
        self.catalog = base.catalog
        self.vocabulary = base.vocabulary
        self.profile_updater = FailingUpdater(base.profile_updater)
        self._base = base

    def recommender(self, profiles: Mapping[int, Any]) -> Any:
        return self._base.recommender(profiles)

    def info(self) -> dict[str, Any]:
        return {}


def test_profile_failure_rolls_the_rating_back(
    settings: Any, session_factory: sessionmaker[Session], provider: Any
) -> None:
    """Failure injection: the profile update raises AFTER the rating was staged in the session
    (and, for a changed rating, after the row was modified): nothing may be committed."""
    good = create_app(
        settings, uow_factory=lambda: SqlAlchemyUnitOfWork(session_factory), provider=provider
    )
    bad = create_app(
        settings,
        uow_factory=lambda: SqlAlchemyUnitOfWork(session_factory),
        provider=FailingProvider(provider),
    )
    with TestClient(good) as ok:
        uid, h = _user(ok)
        assert _rate(ok, h, 101, 5).status_code == 200
    before_ratings, before_row = _rows(session_factory, uid)

    with TestClient(bad, raise_server_exceptions=False) as failing:
        assert _rate(failing, h, 104, 5).status_code == 500  # new rating
        assert _rate(failing, h, 101, 3).status_code == 500  # changed rating

    after_ratings, after_row = _rows(session_factory, uid)
    assert (
        [(x.recipe_id, x.rating) for x in after_ratings]
        == [(x.recipe_id, x.rating) for x in before_ratings]
        == [(101, 5)]
    )
    assert after_row is not None and before_row is not None
    assert after_row.vector == before_row.vector


def test_service_rolls_back_on_failure(
    session_factory: sessionmaker[Session], provider: Any
) -> None:
    from app.models import User

    with SqlAlchemyUnitOfWork(session_factory) as uow:
        user = uow.users.add(User(email="b@example.com", password_hash="x", display_name="B"))
        uow.commit()
        uid = user.id
    with SqlAlchemyUnitOfWork(session_factory) as uow:
        service = RatingService(uow, provider.catalog, FailingUpdater(provider.profile_updater))
        with pytest.raises(RuntimeError, match="injected"):
            service.rate(uid, 101, 5)
    assert _rows(session_factory, uid) == ([], None)
    with SqlAlchemyUnitOfWork(session_factory) as uow:
        service = RatingService(uow, provider.catalog, provider.profile_updater)
        with pytest.raises(InvalidInputError):
            service.rate(uid, 101, 6)
        with pytest.raises(NotFoundError):
            service.rate(uid, 999, 5)


def test_history_is_paginated_newest_first(reco_client: TestClient, clock: Any) -> None:
    _, h = _user(reco_client)
    for recipe_id in (101, 102, 103, 104, 105):
        assert _rate(reco_client, h, recipe_id, 4).status_code == 200
    page = reco_client.get("/me/history", params={"offset": 0, "limit": 2}, headers=h).json()
    assert page["total"] == 5 and page["offset"] == 0 and page["limit"] == 2
    assert [i["recipe_id"] for i in page["items"]] == [105, 104]
    page = reco_client.get("/me/history", params={"offset": 4, "limit": 2}, headers=h).json()
    assert [i["recipe_id"] for i in page["items"]] == [101]
    assert page["items"][0]["recipe"]["recipe_id"] == 101
    for params in ({"limit": 0}, {"limit": 101}, {"offset": -1}):
        assert reco_client.get("/me/history", params=params, headers=h).status_code == 422
    assert reco_client.get("/me/history").status_code == 401


def test_history_is_per_user(reco_client: TestClient) -> None:
    _, h1 = _user(reco_client, "one@example.com")
    _, h2 = _user(reco_client, "two@example.com")
    _rate(reco_client, h1, 101, 5)
    assert reco_client.get("/me/history", headers=h2).json()["total"] == 0


def test_account_deletion_removes_ratings_and_profile(
    reco_client: TestClient, session_factory: sessionmaker[Session]
) -> None:
    uid, h = _user(reco_client)
    _rate(reco_client, h, 101, 5)
    assert reco_client.delete("/me", headers=h).status_code == 204
    assert _rows(session_factory, uid) == ([], None)


def test_deleting_a_rating_updates_the_profile_like_a_rebuild(
    reco_client: TestClient, session_factory: sessionmaker[Session], provider: Any
) -> None:
    uid, h = _user(reco_client)
    for recipe_id, rating in ((101, 5), (104, 4), (105, 5)):
        _rate(reco_client, h, recipe_id, rating)
    r = reco_client.delete("/ratings/104", headers=h)
    assert r.status_code == 204, r.text
    ratings, row = _rows(session_factory, uid)
    assert sorted((x.recipe_id, x.rating) for x in ratings) == [(101, 5), (105, 5)]
    stored = TasteProfile.from_bytes(row.vector)
    with SqlAlchemyUnitOfWork(session_factory) as uow:
        rebuilt = rebuild_profile(uow, provider.profile_updater, uid)
    assert stored.n_items == rebuilt.n_items == 2
    assert stored.weight_sum == pytest.approx(rebuilt.weight_sum)
    np.testing.assert_allclose(stored.ingredients, rebuilt.ingredients, atol=1e-12)
    np.testing.assert_allclose(stored.tags, rebuilt.tags, atol=1e-12)
    assert reco_client.get("/me/history", headers=h).json()["total"] == 2
    assert reco_client.get("/recipes/104", headers=h).json()["user_rating"] is None


def test_deleting_the_last_rating_empties_the_profile(
    reco_client: TestClient, session_factory: sessionmaker[Session]
) -> None:
    uid, h = _user(reco_client)
    _rate(reco_client, h, 101, 5)
    assert reco_client.delete("/ratings/101", headers=h).status_code == 204
    ratings, row = _rows(session_factory, uid)
    assert ratings == [] and row is not None
    profile = TasteProfile.from_bytes(row.vector)
    assert profile.is_empty and profile.n_items == 0
    body = reco_client.post(
        "/recommend", json={"ingredients": ["chicken"], "k": 3}, headers=h
    ).json()
    assert body["mode"] == "cold_start"


def test_deleting_a_rating_is_idempotent_and_per_user(
    reco_client: TestClient, session_factory: sessionmaker[Session]
) -> None:
    uid1, h1 = _user(reco_client, "one@example.com")
    _, h2 = _user(reco_client, "two@example.com")
    _rate(reco_client, h1, 101, 5)
    assert reco_client.delete("/ratings/101", headers=h2).status_code == 204  # not theirs
    assert [x.recipe_id for x in _rows(session_factory, uid1)[0]] == [101]
    assert reco_client.delete("/ratings/101", headers=h1).status_code == 204
    assert reco_client.delete("/ratings/101", headers=h1).status_code == 204  # again: no error
    assert reco_client.delete("/ratings/999", headers=h1).status_code == 204  # never rated
    assert reco_client.delete("/ratings/101").status_code == 401
    assert reco_client.delete("/ratings/-1", headers=h1).status_code == 422


def test_deleting_a_rating_of_a_recipe_that_left_the_catalogue(
    reco_client: TestClient, session_factory: sessionmaker[Session]
) -> None:
    uid, h = _user(reco_client)
    _rate(reco_client, h, 101, 5)
    with session_factory() as s:  # e.g. a model update dropped recipe 999
        s.add(Rating(user_id=uid, recipe_id=999, rating=5, created_at=datetime.now(UTC)))
        s.commit()
    assert reco_client.delete("/ratings/999", headers=h).status_code == 204
    ratings, row = _rows(session_factory, uid)
    assert [x.recipe_id for x in ratings] == [101]
    assert TasteProfile.from_bytes(row.vector).n_items == 1
