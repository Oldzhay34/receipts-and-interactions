"""E2E scenario: register -> sign in -> enter ingredients -> recommendations -> rate -> the
personalised recommendations change -> favourite -> delete the account -> every row of the user
is gone (and nothing of another user)."""

from __future__ import annotations

from typing import Any

import pytest
from app.models import Favorite, Rating, User, UserProfile
from sqlalchemy import func, select
from sqlalchemy.orm import Session, sessionmaker

from e2e.journey import PASSWORD, Journey, ranking, scored

# what the tiny catalogue (backend/tests/ml_fixtures.py) is known to contain
TINY_QUERY = ["butter", "lemon"]
TINY_LOVED = (104, 105)  # the two desserts


def rows_of(factory: sessionmaker[Session], user_id: int) -> dict[str, int]:
    """Rows that belong to ``user_id`` in every table of the API database."""
    with factory() as s:
        return {
            "users": s.scalar(select(func.count()).select_from(User).where(User.id == user_id)),
            "ratings": s.scalar(
                select(func.count()).select_from(Rating).where(Rating.user_id == user_id)
            ),
            "favorites": s.scalar(
                select(func.count()).select_from(Favorite).where(Favorite.user_id == user_id)
            ),
            "user_profiles": s.scalar(
                select(func.count()).select_from(UserProfile).where(UserProfile.user_id == user_id)
            ),
        }


def full_journey(
    client: Any,
    factory: sessionmaker[Session],
    query: list[str],
    loved: tuple[int, ...],
    suggest_prefix: str,
) -> dict[str, Any]:
    """The whole user story; returns what the tests and the report quote."""
    bystander = Journey(client, "bystander@example.com")
    bystander.register()
    bystander.login()
    bystander.rate(loved[0], 5)
    bystander.favorite(loved[0])

    user = Journey(client, "e2e@example.com")
    user.register()
    tokens = user.login()
    assert user.me()["email"] == "e2e@example.com"

    suggestions = user.suggest(suggest_prefix)
    assert suggestions, "autocomplete returned nothing"

    without_token = client.post("/recommend", json={"ingredients": query, "k": 8})
    assert without_token.status_code == 401  # the app requires an account
    before = user.recommend(query, k=8)
    assert before["mode"] == "cold_start"  # signed in, no rating yet
    assert before["recommendations"], "no recommendation for the query"

    for recipe_id in loved:
        rated = user.rate(recipe_id, 5)
        assert rated["created"] and rated["changed"]
    after = user.recommend(query, k=8)
    assert after["mode"] == "personalized"
    assert scored(after) != scored(before), "the profile did not change the recommendations"
    own = {i["recipe_id"]: i["user_rating"] for i in after["recommendations"]}
    for recipe_id in loved:
        if recipe_id in own:
            assert own[recipe_id] == 5  # rated recipes stay, with the user's stars

    user.favorite(loved[0])
    detail = user.recipe(loved[0])
    assert detail["is_favorite"] is True and detail["user_rating"] == 5
    assert user.favorites()["total"] == 1
    assert user.history()["total"] == len(loved)

    assert user.user_id is not None and bystander.user_id is not None
    before_delete = rows_of(factory, user.user_id)
    assert before_delete == {
        "users": 1,
        "ratings": len(loved),
        "favorites": 1,
        "user_profiles": 1,
    }
    bystander_before = rows_of(factory, bystander.user_id)

    user.delete_account()

    after_delete = rows_of(factory, user.user_id)
    assert after_delete == {"users": 0, "ratings": 0, "favorites": 0, "user_profiles": 0}
    assert rows_of(factory, bystander.user_id) == bystander_before  # nobody else touched
    # the old credentials and tokens are dead
    assert client.get("/me", headers=user.headers).status_code == 401
    assert (
        client.post("/auth/refresh", json={"refresh_token": tokens["refresh_token"]}).status_code
        == 401
    )
    assert (
        client.post("/auth/login", json={"email": user.email, "password": PASSWORD}).status_code
        == 401
    )
    # the bystander's recommendations still use their own profile
    assert bystander.recommend(query, k=8)["mode"] == "personalized"
    return {
        "steps": user.log,
        "before": ranking(before),
        "after": ranking(after),
        "rows_before_delete": before_delete,
        "rows_after_delete": after_delete,
    }


def test_full_journey_on_the_tiny_catalogue(
    make_client: Any, tiny_provider: Any, session_factory: sessionmaker[Session]
) -> None:
    result = full_journey(
        make_client(tiny_provider), session_factory, TINY_QUERY, TINY_LOVED, "gar"
    )
    # same candidate pool, re-ranked towards the loved desserts
    assert sorted(result["after"]) == sorted(result["before"])
    assert result["after"].index(105) < result["before"].index(105)
    assert result["steps"][:2] == ["register", "login"]
    assert result["steps"][-1] == "delete account"


def test_full_journey_on_real_artefacts(
    make_client: Any, artifact_provider: Any, session_factory: sessionmaker[Session]
) -> None:
    """Same story against a real ``personalization`` model (E2E_DATA_ROOT)."""
    client = make_client(artifact_provider)
    query = ["chicken", "garlic", "onion"]
    scout = Journey(client, "scout@example.com")  # picks two recipes the query surely returns
    scout.register()
    scout.login()
    picks = tuple(i["recipe_id"] for i in scout.recommend(query)["recommendations"][-2:])
    if len(picks) < 2:
        pytest.skip("the model returned fewer than two recommendations for the query")
    full_journey(client, session_factory, query, picks, "chick")


def test_a_second_registration_with_the_deleted_email_starts_from_zero(
    make_client: Any, tiny_provider: Any, session_factory: sessionmaker[Session]
) -> None:
    client = make_client(tiny_provider)
    first = Journey(client, "again@example.com")
    first.register()
    first.login()
    first.rate(104, 5)
    first.delete_account()
    second = Journey(client, "again@example.com")
    second.register()
    second.login()
    assert second.user_id != first.user_id
    assert second.history()["total"] == 0 and second.favorites()["total"] == 0
    assert second.recommend(TINY_QUERY)["mode"] == "cold_start"
