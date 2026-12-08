"""Shared fixtures: a throw-away SQLite database per test and an app wired to it."""

from __future__ import annotations

from collections.abc import Iterator
from pathlib import Path
from typing import Any

import pytest
from app.core.config import Settings
from app.core.rate_limit import SlidingWindowRateLimiter
from app.db.session import create_db_engine, create_session_factory
from app.main import create_app
from app.models import Base
from app.repositories.sqlalchemy import SqlAlchemyUnitOfWork
from fastapi.testclient import TestClient
from sqlalchemy import Engine
from sqlalchemy.orm import Session, sessionmaker

TEST_SECRET = "test-secret-" + "x" * 32  # test-only value


class FakeClock:
    def __init__(self) -> None:
        self.t = 1000.0

    def __call__(self) -> float:
        return self.t


@pytest.fixture()
def settings(tmp_path: Path) -> Settings:
    return Settings(
        jwt_secret=TEST_SECRET,
        database_url=f"sqlite:///{(tmp_path / 'test.db').as_posix()}",
        login_max_attempts=3,
        login_window_seconds=60,
        recsys_data_root=None,  # never load real artefacts from a local .env in tests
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


@pytest.fixture()
def clock() -> FakeClock:
    return FakeClock()


@pytest.fixture()
def client(
    settings: Settings, session_factory: sessionmaker[Session], clock: FakeClock
) -> Iterator[TestClient]:
    limiter = SlidingWindowRateLimiter(
        settings.login_max_attempts, settings.login_window_seconds, clock=clock
    )
    app = create_app(
        settings, uow_factory=lambda: SqlAlchemyUnitOfWork(session_factory), limiter=limiter
    )
    with TestClient(app) as c:
        yield c


def register(
    client: TestClient,
    email: str = "ada@example.com",
    password: str = "correct-horse-1",  # noqa: S107 - test value
) -> dict:
    r = client.post(
        "/auth/register", json={"email": email, "password": password, "display_name": "Ada"}
    )
    assert r.status_code == 201, r.text
    return r.json()


def bearer(token: str) -> dict[str, str]:
    return {"Authorization": f"Bearer {token}"}


@pytest.fixture(scope="session")
def provider() -> Any:
    from tests.ml_fixtures import make_provider

    return make_provider()


@pytest.fixture()
def reco_client(
    settings: Settings, session_factory: sessionmaker[Session], clock: FakeClock, provider: Any
) -> Iterator[TestClient]:
    """App with the tiny real recommender (tests/ml_fixtures.py)."""
    limiter = SlidingWindowRateLimiter(
        settings.login_max_attempts, settings.login_window_seconds, clock=clock
    )
    app = create_app(
        settings,
        uow_factory=lambda: SqlAlchemyUnitOfWork(session_factory),
        limiter=limiter,
        provider=provider,
    )
    with TestClient(app) as c:
        yield c
