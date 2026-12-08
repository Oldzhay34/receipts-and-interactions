"""Bodies of the rating, history and favorite endpoints."""

from __future__ import annotations

from datetime import datetime

from pydantic import BaseModel, Field

from app.models.entities import RATING_MAX, RATING_MIN
from app.schemas.recommendations import RecipeSummary

PAGE_LIMIT_MAX, PAGE_LIMIT_DEFAULT = 100, 20


class RatingRequest(BaseModel):
    recipe_id: int = Field(ge=0)
    rating: int = Field(ge=RATING_MIN, le=RATING_MAX, description="Stars, 1-5.")


class RatedRecipeItem(BaseModel):
    recipe_id: int
    rating: int
    rated_at: datetime = Field(description="When the current value was given (UTC).")
    recipe: RecipeSummary | None = Field(
        description="Null if the recipe is no longer in the served catalogue."
    )


class RatingResponse(RatedRecipeItem):
    created: bool = Field(description="First rating of this recipe by the user.")
    changed: bool = Field(description="False if the same rating was sent again (no-op).")


class HistoryPage(BaseModel):
    items: list[RatedRecipeItem]
    total: int
    offset: int
    limit: int


class FavoriteItem(BaseModel):
    recipe_id: int
    added_at: datetime
    recipe: RecipeSummary | None


class FavoritesPage(BaseModel):
    items: list[FavoriteItem]
    total: int
    offset: int
    limit: int
