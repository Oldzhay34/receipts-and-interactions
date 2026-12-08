"""Application settings, read from environment variables or the repository-root ``.env`` file
(git-ignored; template: ``.env.example``)."""

from __future__ import annotations

from functools import lru_cache
from pathlib import Path
from typing import Literal

from pydantic import Field, field_validator
from pydantic_settings import BaseSettings, SettingsConfigDict

BACKEND_DIR = Path(__file__).resolve().parents[2]

ENV_FILE = BACKEND_DIR.parent / ".env"
_ENV = SettingsConfigDict(env_file=ENV_FILE, env_file_encoding="utf-8", extra="ignore")


class DatabaseSettings(BaseSettings):
    """Only what the database layer (and Alembic) needs."""

    model_config = _ENV

    database_url: str = "sqlite:///./recsys.db"
    sql_echo: bool = False


class Settings(DatabaseSettings):
    """All tunables of the API. ``JWT_SECRET`` has no default: the app refuses to start without
    it (at least 32 characters)."""

    model_config = _ENV

    jwt_secret: str = Field(min_length=32)
    jwt_algorithm: str = "HS256"
    access_token_minutes: int = Field(default=15, gt=0)
    refresh_token_days: int = Field(default=7, gt=0)
    login_max_attempts: int = Field(default=5, gt=0)
    login_window_seconds: int = Field(default=300, gt=0)

    # Recommender artefacts (P4.2). RECSYS_DATA_ROOT = the pipeline's DATA_ROOT (the folder with
    # outputs/); without it the app starts, but the recommender endpoints answer 503.
    recsys_data_root: Path | None = None
    recsys_personalization_version: str = "LATEST"  # LATEST = newest version of kind `model`
    recsys_on_version_mismatch: Literal["error", "warn"] = "error"  # pickled pipeline check

    @field_validator("recsys_data_root", mode="before")
    @classmethod
    def _empty_is_unset(cls, value: object) -> object:
        """``RECSYS_DATA_ROOT=`` (empty, as in .env.example) means "not set", not ``Path('.')``."""
        return None if isinstance(value, str) and not value.strip() else value


@lru_cache
def get_settings() -> Settings:
    """Settings from the environment (cached for the process)."""
    return Settings()  # type: ignore[call-arg]  # values come from the environment
