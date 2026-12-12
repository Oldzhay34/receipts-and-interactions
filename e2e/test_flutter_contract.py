"""Contract test: every endpoint, query parameter and JSON field the Flutter client uses exists
in ``api/openapi.json`` with a compatible shape; and the contract file is the one the backend
generates (so client, contract and server agree)."""

from __future__ import annotations

from pathlib import Path

import pytest
from app.export_openapi import render

from e2e.flutter_contract import MOBILE_DIR, OPENAPI_PATH, check, load_openapi, scan

# every datasource of the client and the operation it must reach
EXPECTED_CALLS = {
    ("POST", "/auth/register"),
    ("POST", "/auth/login"),
    ("POST", "/auth/refresh"),
    ("GET", "/me"),
    ("DELETE", "/me"),
    ("POST", "/recommend"),
    ("GET", "/ingredients/suggest"),
    ("GET", "/recipes/{recipe_id}"),
    ("POST", "/ratings"),
    ("POST", "/favorites/{recipe_id}"),
    ("DELETE", "/favorites/{recipe_id}"),
    ("GET", "/me/favorites"),
    ("GET", "/me/history"),
}


def test_the_contract_file_is_what_the_backend_serves() -> None:
    assert OPENAPI_PATH.read_text(encoding="utf-8") == render()


def test_the_flutter_client_only_uses_the_contract() -> None:
    report = check(scan(MOBILE_DIR), load_openapi())
    assert report.problems == []
    assert {(m, p) for m, p, _ in report.operations} >= EXPECTED_CALLS
    assert report.checked_keys["read"] > 0 and report.checked_keys["written"] > 0
    assert report.checked_keys["enums"] >= 2  # MinutesBin, RecommendationMode


# --------------------------------------------------------------------------- the checker itself


def _client(tmp_path: Path, api: str, dto: str = "", enum: str = "") -> Path:
    data = tmp_path / "lib" / "features" / "demo" / "data"
    (data / "datasources").mkdir(parents=True)
    (data / "dto").mkdir()
    (data / "datasources" / "demo_api.dart").write_text(api, encoding="utf-8")
    (data / "dto" / "demo_dto.dart").write_text(dto, encoding="utf-8")
    if enum:
        entities = tmp_path / "lib" / "features" / "demo" / "domain" / "entities"
        entities.mkdir(parents=True)
        (entities / "demo_enum.dart").write_text(enum, encoding="utf-8")
    return tmp_path


GOOD_API = """
class DemoApi {
  Future<void> page(int offset) => _page('/me/history', offset);
  Future<Map<String, dynamic>> _page(String path, int offset) async {
    final r = await _dio.get<Map<String, dynamic>>(
      path, queryParameters: <String, dynamic>{'offset': offset, 'limit': 20});
    return r.data!;
  }
  Future<void> recipe(int id) => _dio.get<Map<String, dynamic>>('/recipes/$id');
}
"""
GOOD_DTO = """
final total = (json['total'] as num?)?.toInt() ?? 0;
final id = (item['recipe_id'] as num).toInt();
"""


def test_the_checker_accepts_a_correct_client(tmp_path: Path) -> None:
    report = check(scan(_client(tmp_path, GOOD_API, GOOD_DTO)), load_openapi())
    assert report.problems == []
    assert {(m, p) for m, p, _ in report.operations} == {
        ("GET", "/me/history"),
        ("GET", "/recipes/{recipe_id}"),
    }


@pytest.mark.parametrize(
    ("api", "dto", "enum", "expected"),
    [
        (GOOD_API.replace("/me/history", "/me/historie"), GOOD_DTO, "", "is not in openapi"),
        (GOOD_API.replace("'limit'", "'size'"), GOOD_DTO, "", "query parameter 'size'"),
        (GOOD_API, GOOD_DTO + "final x = json['totl'] as int?;", "", "response key 'totl'"),
        (
            GOOD_API,
            GOOD_DTO + "final d = json['description'] as String;",
            "",
            "reads 'description' as non-null; nullable in RecipeDetail",
        ),
        (
            GOOD_API + "Future<void> rate() => _dio.post('/ratings', data: {'stars': 5});",
            GOOD_DTO,
            "",
            "request key 'stars'",
        ),
        (
            GOOD_API,
            GOOD_DTO,
            "enum Bin { quick('quick'), slow('slow'); const Bin(this.wireValue); "
            "final String wireValue; }",
            "enum demo_enum",
        ),
    ],
    ids=[
        "unknown-path",
        "unknown-query",
        "unknown-field",
        "nullable-as-non-null",
        "unknown-request-key",
        "enum-values",
    ],
)
def test_the_checker_finds_each_kind_of_mismatch(
    tmp_path: Path, api: str, dto: str, enum: str, expected: str
) -> None:
    report = check(scan(_client(tmp_path, api, dto, enum)), load_openapi())
    assert any(expected in problem for problem in report.problems), report.problems
