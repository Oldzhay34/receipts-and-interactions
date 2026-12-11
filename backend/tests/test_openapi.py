"""api/openapi.json is the contract of the Flutter client: it must match the code."""

from __future__ import annotations

import json

from app.export_openapi import OPENAPI_PATH, main, render


def test_committed_contract_is_up_to_date() -> None:
    assert OPENAPI_PATH.is_file(), "run: python -m app.export_openapi"
    assert OPENAPI_PATH.read_text(encoding="utf-8") == render()
    assert main(["--check"]) == 0


def test_contract_lists_every_endpoint() -> None:
    doc = json.loads(render())
    ops = {(p, m) for p, item in doc["paths"].items() for m in item}
    assert ops == {
        ("/auth/register", "post"),
        ("/auth/login", "post"),
        ("/auth/refresh", "post"),
        ("/me", "get"),
        ("/me", "delete"),
        ("/recommend", "post"),
        ("/recipes/{recipe_id}", "get"),
        ("/ingredients/suggest", "get"),
        ("/ratings", "post"),
        ("/ratings/{recipe_id}", "delete"),
        ("/me/history", "get"),
        ("/favorites/{recipe_id}", "post"),
        ("/favorites/{recipe_id}", "delete"),
        ("/me/favorites", "get"),
    }
    assert "409" in doc["paths"]["/auth/register"]["post"]["responses"]
    assert "429" in doc["paths"]["/auth/login"]["post"]["responses"]
    assert "503" in doc["paths"]["/recommend"]["post"]["responses"]
    fav = doc["paths"]["/favorites/{recipe_id}"]["post"]["responses"]
    assert {"200", "201", "404"} <= set(fav)
    rating = doc["components"]["schemas"]["RatingRequest"]["properties"]["rating"]
    assert (rating["minimum"], rating["maximum"]) == (1, 5)
    k = doc["components"]["schemas"]["RecommendRequest"]["properties"]["k"]
    assert (k["minimum"], k["maximum"]) == (1, 50)
