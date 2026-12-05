"""SQLAlchemy ORM models (tables)."""

from app.models.base import Base
from app.models.entities import Favorite, Rating, User, UserProfile

__all__ = ["Base", "Favorite", "Rating", "User", "UserProfile"]
