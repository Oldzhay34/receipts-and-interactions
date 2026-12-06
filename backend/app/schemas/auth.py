"""Request and response bodies of the auth and account endpoints."""

from __future__ import annotations

from datetime import UTC, datetime
from typing import Literal

from pydantic import BaseModel, ConfigDict, EmailStr, Field, field_validator

from app.models.entities import NAME_MAX

PASSWORD_MAX = 128  # bounds argon2 work per request


class RegisterRequest(BaseModel):
    email: EmailStr
    password: str = Field(min_length=8, max_length=PASSWORD_MAX)
    display_name: str = Field(min_length=1, max_length=NAME_MAX)


class LoginRequest(BaseModel):
    email: EmailStr
    password: str = Field(min_length=1, max_length=PASSWORD_MAX)


class RefreshRequest(BaseModel):
    refresh_token: str = Field(min_length=1)


class TokenResponse(BaseModel):
    access_token: str
    refresh_token: str
    token_type: Literal["bearer"] = "bearer"  # noqa: S105 - OAuth2 scheme name, not a secret
    expires_in: int = Field(description="Access-token lifetime in seconds")


class UserResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int
    email: EmailStr
    display_name: str
    created_at: datetime

    @field_validator("created_at")
    @classmethod
    def _as_utc(cls, value: datetime) -> datetime:
        """SQLite drops the time zone of stored UTC values; PostgreSQL keeps it. Same output."""
        return value.replace(tzinfo=UTC) if value.tzinfo is None else value.astimezone(UTC)


class RegisterResponse(BaseModel):
    user: UserResponse
    tokens: TokenResponse


class ErrorResponse(BaseModel):
    detail: str
