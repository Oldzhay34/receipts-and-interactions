"""Application factory. ``uvicorn app.main:app`` serves the settings from the environment."""

from __future__ import annotations

import logging
from collections.abc import AsyncIterator, Callable
from contextlib import asynccontextmanager
from datetime import timedelta

from fastapi import FastAPI, Request
from fastapi.responses import JSONResponse

from app.api import auth, me, ratings, recommendations
from app.core.config import Settings, get_settings
from app.core.errors import DomainError, RateLimitedError
from app.core.rate_limit import SlidingWindowRateLimiter
from app.core.security import PasswordHasher, TokenService
from app.db.session import create_db_engine, create_session_factory
from app.repositories.protocols import UnitOfWork
from app.repositories.sqlalchemy import SqlAlchemyUnitOfWork
from app.services.ports import RecommenderProvider

API_TITLE = "Food.com Recipe Recommender API"
API_VERSION = "0.2.0"

logger = logging.getLogger(__name__)


def load_provider(settings: Settings) -> RecommenderProvider | None:
    """The recommender from ``RECSYS_DATA_ROOT`` (None if it is not set)."""
    if settings.recsys_data_root is None:
        logger.warning("RECSYS_DATA_ROOT is not set: recommender endpoints will answer 503")
        return None
    from recsys.config import load_config  # heavy imports only when a model is served
    from recsys.io import ArtifactStore

    from app.ml.artifact_provider import ArtifactRecommenderProvider

    store = ArtifactStore.from_config(load_config(data_root=settings.recsys_data_root))
    return ArtifactRecommenderProvider.from_store(
        store,
        settings.recsys_personalization_version,
        on_version_mismatch=settings.recsys_on_version_mismatch,
    )


def _domain_error_handler(_request: Request, exc: Exception) -> JSONResponse:
    assert isinstance(exc, DomainError)  # noqa: S101 - registered for DomainError only
    headers = {}
    if isinstance(exc, RateLimitedError):
        headers["Retry-After"] = str(exc.retry_after)
    if exc.status_code == 401:
        headers["WWW-Authenticate"] = "Bearer"
    return JSONResponse({"detail": exc.detail}, status_code=exc.status_code, headers=headers)


def create_app(
    settings: Settings | None = None,
    uow_factory: Callable[[], UnitOfWork] | None = None,
    limiter: SlidingWindowRateLimiter | None = None,
    provider: RecommenderProvider | None = None,
) -> FastAPI:
    """Build the API. Tests pass their own settings / Unit of Work factory / limiter /
    recommender provider. Without ``provider`` the recommender is loaded from
    ``RECSYS_DATA_ROOT`` once, at startup (lifespan), not on import."""
    settings = settings or get_settings()

    @asynccontextmanager
    async def lifespan(app: FastAPI) -> AsyncIterator[None]:
        if app.state.provider is None:
            app.state.provider = load_provider(settings)
        yield

    app = FastAPI(title=API_TITLE, version=API_VERSION, lifespan=lifespan)
    app.state.provider = provider

    if uow_factory is None:
        engine = create_db_engine(settings.database_url, settings.sql_echo)
        session_factory = create_session_factory(engine)
        app.state.engine = engine

        def uow_factory() -> UnitOfWork:
            return SqlAlchemyUnitOfWork(session_factory)

    app.state.uow_factory = uow_factory
    app.state.hasher = PasswordHasher()
    app.state.tokens = TokenService(
        settings.jwt_secret,
        settings.jwt_algorithm,
        timedelta(minutes=settings.access_token_minutes),
        timedelta(days=settings.refresh_token_days),
    )
    app.state.login_limiter = limiter or SlidingWindowRateLimiter(
        settings.login_max_attempts, settings.login_window_seconds
    )

    app.add_exception_handler(DomainError, _domain_error_handler)
    app.include_router(auth.router)
    app.include_router(me.router)
    app.include_router(recommendations.router)
    app.include_router(ratings.router)
    return app


def __getattr__(name: str) -> FastAPI:
    # `uvicorn app.main:app`: build the app lazily, so importing this module needs no secrets
    if name == "app":
        return create_app()
    raise AttributeError(name)
