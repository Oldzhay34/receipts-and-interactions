"""POST /auth/register, /auth/login, /auth/refresh."""

from __future__ import annotations

from fastapi import APIRouter, Request, status

from app.api.deps import AuthServiceDep
from app.core.security import TokenPair
from app.schemas.auth import (
    ErrorResponse,
    LoginRequest,
    RefreshRequest,
    RegisterRequest,
    RegisterResponse,
    TokenResponse,
    UserResponse,
)

router = APIRouter(prefix="/auth", tags=["auth"])


def _tokens(pair: TokenPair) -> TokenResponse:
    return TokenResponse(
        access_token=pair.access_token,
        refresh_token=pair.refresh_token,
        expires_in=pair.access_expires_in,
    )


@router.post(
    "/register",
    status_code=status.HTTP_201_CREATED,
    responses={409: {"model": ErrorResponse, "description": "Email already registered"}},
)
def register(body: RegisterRequest, service: AuthServiceDep) -> RegisterResponse:
    user, pair = service.register(body.email, body.password, body.display_name)
    return RegisterResponse(user=UserResponse.model_validate(user), tokens=_tokens(pair))


@router.post(
    "/login",
    responses={
        401: {"model": ErrorResponse, "description": "Invalid email or password"},
        429: {"model": ErrorResponse, "description": "Too many failed attempts"},
    },
)
def login(body: LoginRequest, request: Request, service: AuthServiceDep) -> TokenResponse:
    client = request.client.host if request.client else "unknown"
    return _tokens(service.login(body.email, body.password, client))


@router.post(
    "/refresh",
    responses={401: {"model": ErrorResponse, "description": "Invalid or expired refresh token"}},
)
def refresh(body: RefreshRequest, service: AuthServiceDep) -> TokenResponse:
    return _tokens(service.refresh(body.refresh_token))
