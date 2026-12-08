"""Layering (Dependency Inversion): routers -> services -> repository interfaces."""

from __future__ import annotations

import ast
from pathlib import Path

APP = Path(__file__).resolve().parents[1] / "app"


def _imports(path: Path) -> set[str]:
    mods: set[str] = set()
    for node in ast.walk(ast.parse(path.read_text(encoding="utf-8"))):
        if isinstance(node, ast.ImportFrom) and node.module:
            mods.add(node.module)
        elif isinstance(node, ast.Import):
            mods.update(a.name for a in node.names)
    return mods


def test_routers_do_not_touch_repositories_or_the_database() -> None:
    for f in (APP / "api").glob("*.py"):
        bad = {
            m for m in _imports(f) if m.startswith(("app.repositories.sqlalchemy", "sqlalchemy"))
        }
        assert not bad, (f.name, bad)


def test_services_depend_on_interfaces_only() -> None:
    for f in (APP / "services").glob("*.py"):
        bad = {
            m
            for m in _imports(f)
            if m.startswith(("sqlalchemy", "app.repositories.sqlalchemy", "fastapi", "app.api"))
        }
        assert not bad, (f.name, bad)


def test_only_the_app_factory_knows_the_concrete_recommender() -> None:
    """Routers and services see the RecommenderProvider interface, never app.ml."""
    for folder in ("api", "services"):
        for f in (APP / folder).glob("*.py"):
            bad = {m for m in _imports(f) if m.startswith("app.ml")}
            assert not bad, (folder, f.name, bad)
