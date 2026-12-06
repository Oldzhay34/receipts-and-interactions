"""Dependency providers, all built from ``app.state`` (set in :func:`app.main.create_app`),
so tests swap the database or clock by building another app, not by patching globals."""

from __future__ import annotations

from collections.abc import Iterator
from typing import Annotated

from fastapi import Depends, Request
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer

from app.core.errors import AuthenticationError
from app.models import User
from app.repositories.protocols import UnitOfWork
from app.services.auth import AuthService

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


AuthServiceDep = Annotated[AuthService, Depends(get_auth_service)]
CurrentUser = Annotated[User, Depends(get_current_user)]
