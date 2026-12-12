"""One app user driven through the public HTTP API only (what the Flutter client does).

Every step asserts the status code the contract promises and returns the parsed body, so a test
reads as the user story: register, sign in, enter ingredients, get recommendations, rate,
favourite, delete the account.
"""

from __future__ import annotations

from dataclasses import dataclass, field
from typing import Any

from fastapi.testclient import TestClient

PASSWORD = "correct-horse-battery-1"  # noqa: S105 - test value


def _ok(response: Any, status: int) -> Any:
    request = response.request
    assert response.status_code == status, (  # noqa: S101
        f"{request.method} {request.url}: {response.status_code} {response.text}"
    )
    return response.json() if response.content else None


@dataclass
class Journey:
    client: TestClient
    email: str
    display_name: str = "E2E User"
    user_id: int | None = None
    access_token: str | None = None
    refresh_token: str | None = None
    log: list[str] = field(default_factory=list)

    # ------------------------------------------------------------------ auth
    @property
    def headers(self) -> dict[str, str]:
        assert self.access_token is not None  # noqa: S101
        return {"Authorization": f"Bearer {self.access_token}"}

    def register(self) -> dict:
        body = _ok(
            self.client.post(
                "/auth/register",
                json={"email": self.email, "password": PASSWORD, "display_name": self.display_name},
            ),
            201,
        )
        self.user_id = body["user"]["id"]
        self.log.append("register")
        return body

    def login(self) -> dict:
        body = _ok(
            self.client.post("/auth/login", json={"email": self.email, "password": PASSWORD}), 200
        )
        self.access_token = body["access_token"]
        self.refresh_token = body["refresh_token"]
        self.log.append("login")
        return body

    def me(self) -> dict:
        return _ok(self.client.get("/me", headers=self.headers), 200)

    # ------------------------------------------------------------------ discovery
    def suggest(self, prefix: str, limit: int = 10) -> list[str]:
        body = _ok(
            self.client.get("/ingredients/suggest", params={"q": prefix, "limit": limit}), 200
        )
        self.log.append(f"suggest {prefix!r}")
        return body["suggestions"]

    def recommend(self, ingredients: list[str], k: int = 10, signed_in: bool = True) -> dict:
        body = _ok(
            self.client.post(
                "/recommend",
                json={"ingredients": ingredients, "k": k},
                headers=self.headers if signed_in else {},
            ),
            200,
        )
        self.log.append(f"recommend ({body['mode']})")
        return body

    def recipe(self, recipe_id: int) -> dict:
        return _ok(self.client.get(f"/recipes/{recipe_id}", headers=self.headers), 200)

    # ------------------------------------------------------------------ feedback
    def rate(self, recipe_id: int, rating: int) -> dict:
        body = _ok(
            self.client.post(
                "/ratings", json={"recipe_id": recipe_id, "rating": rating}, headers=self.headers
            ),
            200,
        )
        self.log.append(f"rate {recipe_id}={rating}")
        return body

    def favorite(self, recipe_id: int) -> dict:
        body = _ok(self.client.post(f"/favorites/{recipe_id}", headers=self.headers), 201)
        self.log.append(f"favorite {recipe_id}")
        return body

    def history(self) -> dict:
        return _ok(self.client.get("/me/history", headers=self.headers), 200)

    def favorites(self) -> dict:
        return _ok(self.client.get("/me/favorites", headers=self.headers), 200)

    # ------------------------------------------------------------------ account
    def delete_account(self) -> None:
        _ok(self.client.delete("/me", headers=self.headers), 204)
        self.log.append("delete account")


def ranking(body: dict) -> list[int]:
    return [item["recipe_id"] for item in body["recommendations"]]


def scored(body: dict) -> list[tuple[int, float]]:
    return [(item["recipe_id"], round(item["score"], 9)) for item in body["recommendations"]]


__all__ = ["PASSWORD", "Journey", "ranking", "scored"]
