"""End-to-end fixtures: the whole backend (FastAPI app, SQLAlchemy Unit of Work, the real
recommender stack) wired together exactly as in production, on a throw-away SQLite database.

Two recommenders:

* ``tiny`` (always): the hand-made catalogue of ``backend/tests/ml_fixtures.py`` served by the
  same classes the API serves from the artefacts.
* ``artifacts`` (opt-in): a real ``personalization`` model version from a DATA_ROOT, enabled with
  ``E2E_DATA_ROOT=<DATA_ROOT>``; skipped otherwise.
"""

from __future__ import annotations

import importlib.util
import os
from collections.abc import Callable, Iterator
from pathlib import Path
from types import ModuleType
from typing import Any

import pytest
from app.core.config import Settings
from app.core.rate_limit import SlidingWindowRateLimiter
from app.db.session import create_db_engine, create_session_factory
from app.main import create_app
from app.models import Base
from app.repositories.protocols import UnitOfWork
from app.repositories.sqlalchemy import SqlAlchemyUnitOfWork
from fastapi.testclient import TestClient
from sqlalchemy import Engine
from sqlalchemy.orm import Session, sessionmaker

REPO_ROOT = Path(__file__).resolve().parents[1]
E2E_SECRET = "e2e-secret-" + "x" * 32  # test-only value
DATA_ROOT_ENV = "E2E_DATA_ROOT"


def _load_backend_fixtures() -> ModuleType:
    """``backend/tests/ml_fixtures.py`` by file path (the name ``tests`` is taken by the root
    test package, so it cannot be imported as ``tests.ml_fixtures`` from here)."""
    path = REPO_ROOT / "backend" / "tests" / "ml_fixtures.py"
    spec = importlib.util.spec_from_file_location("backend_ml_fixtures", path)
    assert spec is not None and spec.loader is not None  # noqa: S101 - fixed path
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


@pytest.fixture()
def settings(tmp_path: Path) -> Settings:
    return Settings(
        jwt_secret=E2E_SECRET,
        database_url=f"sqlite:///{(tmp_path / 'e2e.db').as_posix()}",
        recsys_data_root=None,  # the provider is injected; never read a local .env model
    )


@pytest.fixture()
def engine(settings: Settings) -> Iterator[Engine]:
    eng = create_db_engine(settings.database_url)
    Base.metadata.create_all(eng)
    yield eng
    eng.dispose()


@pytest.fixture()
def session_factory(engine: Engine) -> sessionmaker[Session]:
    return create_session_factory(engine)


@pytest.fixture(scope="session")
def tiny_provider() -> Any:
    return _load_backend_fixtures().make_provider()


@pytest.fixture(scope="session")
def artifact_provider() -> Any:
    root = os.environ.get(DATA_ROOT_ENV)
    if not root:
        pytest.skip(f"set {DATA_ROOT_ENV} to a DATA_ROOT with a personalization model version")
    from app.ml.artifact_provider import ArtifactRecommenderProvider

    from recsys.config import load_config
    from recsys.io import ArtifactStore

    store = ArtifactStore.from_config(load_config(data_root=root))
    return ArtifactRecommenderProvider.from_store(store, on_version_mismatch="warn")


AppFactory = Callable[..., TestClient]


@pytest.fixture()
def make_client(settings: Settings, session_factory: sessionmaker[Session]) -> Iterator[AppFactory]:
    """Build a client for ``provider`` (and optionally another Unit of Work factory)."""
    clients: list[TestClient] = []

    def factory(
        provider: Any,
        uow_factory: Callable[[], UnitOfWork] | None = None,
        raise_server_exceptions: bool = True,
    ) -> TestClient:
        app = create_app(
            settings,
            uow_factory=uow_factory or (lambda: SqlAlchemyUnitOfWork(session_factory)),
            limiter=SlidingWindowRateLimiter(
                settings.login_max_attempts, settings.login_window_seconds
            ),
            provider=provider,
        )
        client = TestClient(app, raise_server_exceptions=raise_server_exceptions)
        client.__enter__()
        clients.append(client)
        return client

    yield factory
    for client in clients:
        client.__exit__(None, None, None)
