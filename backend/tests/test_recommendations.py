"""Recommendation contract: POST /recommend, GET /recipes/{id}, GET /ingredients/suggest."""

from __future__ import annotations

import itertools
from collections.abc import Mapping, Sequence
from typing import Any

from app.main import create_app
from app.repositories.sqlalchemy import SqlAlchemyUnitOfWork
from fastapi.testclient import TestClient
from recsys.interfaces import Recommendation

from tests.conftest import bearer, register

ITEM_FIELDS = {
    "recipe_id",
    "name",
    "score",
    "similarity",
    "predicted_rating",
    "rating_is_estimated",
    "minutes",
    "minutes_bin",
    "matched_ingredients",
    "missing_ingredients",
    "user_rating",
}


def test_rated_recipes_stay_and_carry_the_users_rating(reco_client: TestClient) -> None:
    tokens = register(reco_client)["tokens"]
    h = bearer(tokens["access_token"])
    query = {"ingredients": ["chicken", "garlic", "lemon"], "k": 8}
    assert all(
        i["user_rating"] is None
        for i in _recommend(reco_client, h, **query).json()["recommendations"]
    )
    for recipe_id, rating in ((101, 5), (103, 2)):
        reco_client.post("/ratings", json={"recipe_id": recipe_id, "rating": rating}, headers=h)
    items = {
        i["recipe_id"]: i for i in _recommend(reco_client, h, **query).json()["recommendations"]
    }
    assert items[101]["user_rating"] == 5  # rated recipes are not removed
    assert items[103]["user_rating"] == 2
    assert all(i["user_rating"] is None for rid, i in items.items() if rid not in (101, 103))
    other = bearer(register(reco_client, "bob@example.com")["tokens"]["access_token"])
    theirs = _recommend(reco_client, other, **query).json()["recommendations"]
    assert all(i["user_rating"] is None for i in theirs)  # never another user's rating


_NEW_USER = "new-user"
_user_numbers = itertools.count(1)


def _recommend(client: TestClient, headers: dict | str | None = _NEW_USER, **body: Any) -> Any:
    """POST /recommend, by default as a newly registered user; headers=None sends no token."""
    if headers == _NEW_USER:
        email = f"user{next(_user_numbers)}@example.com"
        headers = bearer(register(client, email)["tokens"]["access_token"])
    payload = {"ingredients": ["chicken", "garlic"], "k": 3} | body
    return client.post("/recommend", json=payload, headers=headers or {})


def test_recommend_requires_a_token(reco_client: TestClient) -> None:
    r = _recommend(reco_client, None)
    assert r.status_code == 401, r.text


def test_recommendation_contract(reco_client: TestClient) -> None:
    r = _recommend(reco_client, ingredients=["Chicken", "garlic", "unobtainium"], k=3)
    assert r.status_code == 200, r.text
    body = r.json()
    assert set(body) == {"recommendations", "unknown_ingredients", "mode"}
    assert body["mode"] == "cold_start"
    assert body["unknown_ingredients"] == ["unobtainium"]
    recs = body["recommendations"]
    assert 1 <= len(recs) <= 3
    for item in recs:
        assert set(item) == ITEM_FIELDS
        assert 0.0 <= item["similarity"] <= 1.0
        assert 1.0 <= item["predicted_rating"] <= 5.0
        assert set(item["matched_ingredients"]) <= {"chicken", "garlic"}
    scores = [i["score"] for i in recs]
    assert scores == sorted(scores, reverse=True)
    assert len({i["recipe_id"] for i in recs}) == len(recs)


def test_k_and_filter(reco_client: TestClient) -> None:
    r = _recommend(reco_client, ingredients=["butter"], k=2, minutes_bin="quick")
    assert r.status_code == 200, r.text
    recs = r.json()["recommendations"]
    assert len(recs) == 2
    assert {i["minutes_bin"] for i in recs} == {"quick"}


def test_only_unknown_ingredients_give_an_empty_list(reco_client: TestClient) -> None:
    body = _recommend(reco_client, ingredients=["unobtainium"]).json()
    assert body["recommendations"] == []
    assert body["unknown_ingredients"] == ["unobtainium"]


def test_input_validation(reco_client: TestClient) -> None:
    for body in (
        {"k": 0},
        {"k": 51},
        {"ingredients": []},
        {"minutes_bin": "instant"},
        {"ingredients": ["x"] * 31},
    ):
        assert _recommend(reco_client, **body).status_code == 422, body
    assert _recommend(reco_client, k=50).status_code == 200


def test_signed_in_user_without_ratings_is_cold_start(reco_client: TestClient) -> None:
    tokens = register(reco_client)["tokens"]
    body = _recommend(reco_client, bearer(tokens["access_token"])).json()
    assert body["mode"] == "cold_start"


def test_profile_changes_the_ranking(reco_client: TestClient) -> None:
    tokens = register(reco_client)["tokens"]
    h = bearer(tokens["access_token"])
    query = {"ingredients": ["butter", "lemon"], "k": 8}
    before = [i["recipe_id"] for i in _recommend(reco_client, h, **query).json()["recommendations"]]
    for recipe_id in (104, 105):  # loves desserts
        assert (
            reco_client.post(
                "/ratings", json={"recipe_id": recipe_id, "rating": 5}, headers=h
            ).status_code
            == 200
        )
    body = _recommend(reco_client, h, **query).json()
    assert body["mode"] == "personalized"
    after = [i["recipe_id"] for i in body["recommendations"]]
    assert sorted(after) == sorted(before)  # same candidate pool, re-ranked
    assert after.index(105) < before.index(105)


def test_invalid_token_is_rejected_not_ignored(reco_client: TestClient) -> None:
    assert _recommend(reco_client, bearer("not-a-token")).status_code == 401


def test_recipe_detail(reco_client: TestClient) -> None:
    r = reco_client.get("/recipes/101")
    assert r.status_code == 200, r.text
    body = r.json()
    assert body["recipe_id"] == 101
    assert body["name"] == "lemon garlic chicken"
    assert body["ingredients"] == ["chicken", "garlic", "lemon"]
    assert body["n_ratings"] == 3  # ratings > 0 of recipe 101 in tests/ml_fixtures.py
    assert set(body["nutrition"]) >= {"calories"}
    assert reco_client.get("/recipes/999").status_code == 404
    assert reco_client.get("/recipes/-1").status_code == 422


def test_ingredient_suggestions(reco_client: TestClient) -> None:
    r = reco_client.get("/ingredients/suggest", params={"q": "GAR", "limit": 5})
    assert r.status_code == 200, r.text
    body = r.json()
    assert body["suggestions"][0] == "garlic"  # prefix match before substring match ("sugar")
    assert set(body["suggestions"]) == {"garlic", "sugar"}
    assert reco_client.get("/ingredients/suggest", params={"q": "zzz"}).json()["suggestions"] == []
    assert reco_client.get("/ingredients/suggest", params={"q": ""}).status_code == 422
    assert (
        reco_client.get("/ingredients/suggest", params={"q": "a", "limit": 51}).status_code == 422
    )


def test_without_a_model_the_endpoints_answer_503(client: TestClient) -> None:
    assert _recommend(client).status_code == 503
    assert client.get("/recipes/101").status_code == 503
    assert client.post("/auth/login", json={"email": "a@b.co", "password": "x"}).status_code == 401


class PlainRecommender:
    """Another Recommender: only the base Recommendation fields (no name / similarity)."""

    def fit(self, recipes: Any, interactions: Any = None) -> PlainRecommender:
        return self

    def recommend(
        self,
        ingredients: Sequence[str],
        k: int = 10,
        user_id: int | None = None,
        filters: Mapping[str, Any] | None = None,
    ) -> list[Recommendation]:
        return [Recommendation(recipe_id=103, score=0.9, distance=0.25, predicted_rating=3.0)][:k]


class SwappedProvider:
    def __init__(self, base: Any) -> None:
        self.catalog = base.catalog
        self.vocabulary = base.vocabulary
        self.profile_updater = base.profile_updater

    def recommender(self, profiles: Mapping[int, Any]) -> PlainRecommender:
        return PlainRecommender()

    def info(self) -> dict[str, Any]:
        return {}


def test_another_recommender_needs_no_api_change(
    settings: Any, session_factory: Any, provider: Any
) -> None:
    app = create_app(
        settings,
        uow_factory=lambda: SqlAlchemyUnitOfWork(session_factory),
        provider=SwappedProvider(provider),
    )
    with TestClient(app) as c:
        item = _recommend(c).json()["recommendations"][0]
    assert item["recipe_id"] == 103
    assert item["name"] == "chicken soup"  # filled from the catalogue
    assert item["similarity"] == 0.75  # 1 - distance
    assert item["rating_is_estimated"] is None


def test_recipe_detail_carries_normalized_names_and_the_users_state(
    reco_client: TestClient,
) -> None:
    anon = reco_client.get("/recipes/101").json()
    assert anon["ingredients_normalized"] == ["chicken", "garlic", "lemon"]
    assert len(anon["ingredients_normalized"]) == len(anon["ingredients"])
    assert anon["user_rating"] is None and anon["is_favorite"] is False

    h = bearer(register(reco_client)["tokens"]["access_token"])
    own = reco_client.get("/recipes/101", headers=h).json()
    assert own["user_rating"] is None and own["is_favorite"] is False
    reco_client.post("/ratings", json={"recipe_id": 101, "rating": 4}, headers=h)
    reco_client.post("/favorites/101", headers=h)
    own = reco_client.get("/recipes/101", headers=h).json()
    assert own["user_rating"] == 4 and own["is_favorite"] is True
    other = reco_client.get("/recipes/102", headers=h).json()
    assert other["user_rating"] is None and other["is_favorite"] is False
    # never another user's state, and a bad token is an error, not an anonymous answer
    assert reco_client.get("/recipes/101").json()["user_rating"] is None
    assert reco_client.get("/recipes/101", headers=bearer("not-a-token")).status_code == 401
