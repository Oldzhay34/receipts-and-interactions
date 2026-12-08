"""Dependency providers, all built from ``app.state`` (set in :func:`app.main.create_app`),
so tests swap the database or clock by building another app, not by patching globals."""

from __future__ import annotations

from collections.abc import Iterator
from typing import Annotated

from fastapi import Depends, Request
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer

from app.core.errors import AuthenticationError, ServiceUnavailableError
from app.models import User
from app.repositories.protocols import UnitOfWork
from app.services.auth import AuthService
from app.services.ports import RecommenderProvider
from app.services.ratings import FavoriteService, RatingService
from app.services.recommendations import RecommendationService

_bearer = HTTPBearer(auto_error=False)


def get_uow(request: Request) -> Iterator[UnitOfWork]:
    """One Unit of Work (= one transaction) per request; rolled back unless a service commits."""
    with request.app.state.uow_factory() as uow:
        yield uow


def get_auth_service(request: Request, uow: Annotated[UnitOfWork, Depends(get_uow)]) -> AuthService:
    state = request.app.state
    return AuthService(uow, state.hasher, state.tokens, state.login_limiter)


def get_current_user(
    service: Annotated[AuthService, Depends(get_auth_service)],
    credentials: Annotated[HTTPAuthorizationCredentials | None, Depends(_bearer)],
) -> User:
    if credentials is None or credentials.scheme.lower() != "bearer":
        raise AuthenticationError("not authenticated")
    return service.current_user(credentials.credentials)


def get_optional_user(
    service: Annotated[AuthService, Depends(get_auth_service)],
    credentials: Annotated[HTTPAuthorizationCredentials | None, Depends(_bearer)],
) -> User | None:
    """None without an Authorization header; a sent but invalid token is still a 401 (the
    client must not silently get anonymous results)."""
    if credentials is None:
        return None
    return get_current_user(service, credentials)


def get_provider(request: Request) -> RecommenderProvider:
    provider = getattr(request.app.state, "provider", None)
    if provider is None:
        raise ServiceUnavailableError("the recommender is not loaded (RECSYS_DATA_ROOT not set)")
    return provider


ProviderDep = Annotated[RecommenderProvider, Depends(get_provider)]
UowDep = Annotated[UnitOfWork, Depends(get_uow)]


def get_recommendation_service(provider: ProviderDep, uow: UowDep) -> RecommendationService:
    return RecommendationService(provider, uow)


def get_rating_service(provider: ProviderDep, uow: UowDep) -> RatingService:
    return RatingService(uow, provider.catalog, provider.profile_updater)


def get_favorite_service(provider: ProviderDep, uow: UowDep) -> FavoriteService:
    return FavoriteService(uow, provider.catalog)


AuthServiceDep = Annotated[AuthService, Depends(get_auth_service)]
CurrentUser = Annotated[User, Depends(get_current_user)]
OptionalUser = Annotated[User | None, Depends(get_optional_user)]
RecommendationServiceDep = Annotated[RecommendationService, Depends(get_recommendation_service)]
RatingServiceDep = Annotated[RatingService, Depends(get_rating_service)]
FavoriteServiceDep = Annotated[FavoriteService, Depends(get_favorite_service)]
