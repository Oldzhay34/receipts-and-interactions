"""POST/DELETE /favorites/{recipe_id} (idempotent) and GET /me/favorites."""

from __future__ import annotations

from fastapi.testclient import TestClient

from tests.conftest import bearer, register


def _h(client: TestClient, email: str = "ada@example.com") -> dict:
    return bearer(register(client, email=email)["tokens"]["access_token"])


def test_add_is_idempotent(reco_client: TestClient) -> None:
    h = _h(reco_client)
    first = reco_client.post("/favorites/104", headers=h)
    again = reco_client.post("/favorites/104", headers=h)
    assert first.status_code == 201, first.text
    assert again.status_code == 200
    assert first.json() == again.json()
    assert first.json()["recipe"]["name"] == "lemon cake"
    assert reco_client.get("/me/favorites", headers=h).json()["total"] == 1


def test_delete_is_idempotent(reco_client: TestClient) -> None:
    h = _h(reco_client)
    reco_client.post("/favorites/104", headers=h)
    assert reco_client.delete("/favorites/104", headers=h).status_code == 204
    assert reco_client.delete("/favorites/104", headers=h).status_code == 204
    assert reco_client.delete("/favorites/999", headers=h).status_code == 204
    assert reco_client.get("/me/favorites", headers=h).json()["total"] == 0


def test_unknown_recipe_and_auth(reco_client: TestClient) -> None:
    h = _h(reco_client)
    assert reco_client.post("/favorites/999", headers=h).status_code == 404
    assert reco_client.post("/favorites/-5", headers=h).status_code == 422
    assert reco_client.post("/favorites/104").status_code == 401
    assert reco_client.get("/me/favorites").status_code == 401


def test_favorites_are_paginated_and_per_user(reco_client: TestClient) -> None:
    h1 = _h(reco_client, "one@example.com")
    h2 = _h(reco_client, "two@example.com")
    for recipe_id in (101, 102, 103):
        assert reco_client.post(f"/favorites/{recipe_id}", headers=h1).status_code == 201
    page = reco_client.get("/me/favorites", params={"limit": 2}, headers=h1).json()
    assert page["total"] == 3 and len(page["items"]) == 2
    assert [i["recipe_id"] for i in page["items"]] == [103, 102]  # newest first
    page = reco_client.get("/me/favorites", params={"offset": 2}, headers=h1).json()
    assert [i["recipe_id"] for i in page["items"]] == [101]
    assert reco_client.get("/me/favorites", headers=h2).json()["total"] == 0
