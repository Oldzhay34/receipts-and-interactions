"""api/openapi.json is the contract of the Flutter client: it must match the code."""

from __future__ import annotations

import json

from app.export_openapi import OPENAPI_PATH, main, render


def test_committed_contract_is_up_to_date() -> None:
    assert OPENAPI_PATH.is_file(), "run: python -m app.export_openapi"
    assert OPENAPI_PATH.read_text(encoding="utf-8") == render()
    assert main(["--check"]) == 0


def test_contract_lists_the_auth_and_account_endpoints() -> None:
    doc = json.loads(render())
    ops = {(p, m) for p, item in doc["paths"].items() for m in item}
    assert ops == {
        ("/auth/register", "post"),
        ("/auth/login", "post"),
        ("/auth/refresh", "post"),
        ("/me", "get"),
        ("/me", "delete"),
    }
    assert "409" in doc["paths"]["/auth/register"]["post"]["responses"]
    assert "429" in doc["paths"]["/auth/login"]["post"]["responses"]
