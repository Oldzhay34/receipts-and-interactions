"""Bodies of the recommendation, recipe and ingredient endpoints (one small schema each)."""

from __future__ import annotations

from typing import Literal

from pydantic import BaseModel, Field

from app.services.ports import RecipeInfo

K_MIN, K_MAX, K_DEFAULT = 1, 50, 10
MAX_QUERY_INGREDIENTS = 30
INGREDIENT_MAX_LENGTH = 100
SUGGEST_MAX, SUGGEST_DEFAULT = 50, 10

MinutesBin = Literal["quick", "medium", "long"]  # config binning.minutes.labels
Mode = Literal["not_personalized", "personalized", "cold_start"]


class RecommendRequest(BaseModel):
    ingredients: list[str] = Field(
        min_length=1,
        max_length=MAX_QUERY_INGREDIENTS,
        description="Free-text ingredient names, e.g. ['chicken', 'garlic'].",
    )
    k: int = Field(default=K_DEFAULT, ge=K_MIN, le=K_MAX, description="Number of results.")
    minutes_bin: MinutesBin | None = Field(
        default=None, description="Only recipes of this preparation-time class."
    )

    def cleaned_ingredients(self) -> list[str]:
        return [s.strip() for s in self.ingredients if s.strip()]


class RecommendationItem(BaseModel):
    recipe_id: int
    name: str
    score: float = Field(description="Ranking score, higher is better.")
    similarity: float | None = Field(description="Ingredient similarity to the query, 0-1.")
    predicted_rating: float | None = Field(
        description="Bayesian-average rating, or a kNN estimate for unrated recipes (1-5)."
    )
    rating_is_estimated: bool | None
    minutes: int | None = Field(description="Preparation time; null if unknown.")
    minutes_bin: str | None
    matched_ingredients: list[str]
    missing_ingredients: list[str]
    user_rating: int | None = Field(
        description="The signed-in user's own rating of this recipe (1-5); null if not rated "
        "or no token. Rated recipes stay in the list (the client shows a badge)."
    )


class RecommendResponse(BaseModel):
    recommendations: list[RecommendationItem]
    unknown_ingredients: list[str] = Field(
        description="Query ingredients the model does not know (ignored)."
    )
    mode: Mode = Field(
        description="personalized (user has a taste profile) or cold_start (no high rating "
        "yet: popularity is mixed in). POST /recommend requires a token since 0.4.0, so "
        "not_personalized is no longer returned; the value is kept for older clients."
    )


class RecipeSummary(BaseModel):
    recipe_id: int
    name: str
    minutes: int | None
    minutes_bin: str | None
    avg_rating: float | None
    n_ratings: int

    @classmethod
    def of(cls, info: RecipeInfo) -> RecipeSummary:
        return cls(
            recipe_id=info.recipe_id,
            name=info.name,
            minutes=info.minutes,
            minutes_bin=info.minutes_bin,
            avg_rating=info.avg_rating,
            n_ratings=info.n_ratings,
        )


class RecipeDetail(RecipeSummary):
    description: str | None
    ingredients: list[str] = Field(description="The recipe's own wording.")
    ingredients_normalized: list[str] = Field(
        description="ingredients[i] as the model names it (lower case, no cooking words, "
        "singular): the names used by matched_ingredients / missing_ingredients of /recommend. "
        "Same length and order as ingredients."
    )
    steps: list[str]
    tags: list[str]
    n_steps: int | None
    n_ingredients: int | None
    nutrition: dict[str, float | None]
    user_rating: int | None = Field(
        description="The signed-in user's own rating of this recipe (1-5); null if not rated "
        "or no token."
    )
    is_favorite: bool = Field(
        description="Whether the recipe is in the signed-in user's favorites; false without "
        "a token."
    )

    @classmethod
    def of(
        cls, info: RecipeInfo, user_rating: int | None = None, is_favorite: bool = False
    ) -> RecipeDetail:
        return cls(
            **RecipeSummary.of(info).model_dump(),
            description=info.description,
            ingredients=list(info.ingredients),
            ingredients_normalized=list(info.ingredients_normalized),
            user_rating=user_rating,
            is_favorite=is_favorite,
            steps=list(info.steps),
            tags=list(info.tags),
            n_steps=info.n_steps,
            n_ingredients=info.n_ingredients,
            nutrition=dict(info.nutrition),
        )


class IngredientSuggestions(BaseModel):
    query: str
    suggestions: list[str]
