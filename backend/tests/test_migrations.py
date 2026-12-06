"""The Alembic migration creates exactly the schema of the ORM models."""

from __future__ import annotations

from pathlib import Path

from alembic import command
from alembic.autogenerate import compare_metadata
from alembic.config import Config
from alembic.migration import MigrationContext
from app.core.config import BACKEND_DIR
from app.db.session import create_db_engine
from app.models import Base
from sqlalchemy import inspect


def _alembic(url: str) -> Config:
    cfg = Config(str(BACKEND_DIR / "alembic.ini"))
    cfg.set_main_option("sqlalchemy.url", url)
    cfg.attributes["configure_logger"] = False
    return cfg


def test_upgrade_matches_models_and_downgrade_removes_all(tmp_path: Path) -> None:
    url = f"sqlite:///{(tmp_path / 'm.db').as_posix()}"
    cfg = _alembic(url)
    command.upgrade(cfg, "head")
    engine = create_db_engine(url)
    try:
        tables = set(inspect(engine).get_table_names())
        assert {"users", "ratings", "favorites", "user_profiles"} <= tables
        uniques = {
            t: [tuple(u["column_names"]) for u in inspect(engine).get_unique_constraints(t)]
            for t in ("users", "ratings", "favorites")
        }
        assert uniques == {
            "users": [("email",)],
            "ratings": [("user_id", "recipe_id")],
            "favorites": [("user_id", "recipe_id")],
        }
        with engine.connect() as conn:
            users_sql = conn.exec_driver_sql(
                "SELECT sql FROM sqlite_master WHERE type = 'table' AND name = 'users'"
            ).scalar_one()
            diff = compare_metadata(MigrationContext.configure(conn), Base.metadata)
        assert "AUTOINCREMENT" in users_sql  # deleted users' ids are never handed out again
        assert diff == []
        command.downgrade(cfg, "base")
        assert set(inspect(engine).get_table_names()) <= {"alembic_version"}
    finally:
        engine.dispose()
