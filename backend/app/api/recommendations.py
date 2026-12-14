"""POST /recommend, GET /recipes/{recipe_id}, GET /ingredients/suggest."""

from __future__ import annotations

from typing import Annotated

from fastapi import APIRouter, Path, Query

from app.api.deps import CurrentUser, OptionalUser, RecommendationServiceDep
from app.schemas.auth import ErrorResponse
from app.schemas.recommendations import (
    INGREDIENT_MAX_LENGTH,
    SUGGEST_DEFAULT,
    SUGGEST_MAX,
    IngredientSuggestions,
    RecipeDetail,
    RecommendationItem,
    RecommendRequest,
    RecommendResponse,
)

router = APIRouter(tags=["recommendations"])

_UNAVAILABLE = {503: {"model": ErrorResponse, "description": "Recommender not loaded"}}


@router.post(
    "/recommend",
    responses={
        401: {"model": ErrorResponse, "description": "Missing or invalid token"},
        **_UNAVAILABLE,
    },
)
def recommend(
    body: RecommendRequest, user: CurrentUser, service: RecommendationServiceDep
) -> RecommendResponse:
    """Recipes for the given ingredients, for a signed-in user (the app requires an account).
    Personalised by the taste profile, or mixed with popularity for a user without high
    ratings yet (cold start)."""
    outcome = service.recommend(body.cleaned_ingredients(), body.k, body.minutes_bin, user.id)
    return RecommendResponse(
        recommendations=[
            RecommendationItem(
                recipe_id=r.recipe_id,
                name=r.name,
                score=r.score,
                similarity=r.similarity,
                predicted_rating=r.predicted_rating,
                rating_is_estimated=r.rating_is_estimated,
                minutes=r.minutes,
                minutes_bin=r.minutes_bin,
                matched_ingredients=list(r.matched_ingredients),
                missing_ingredients=list(r.missing_ingredients),
                user_rating=r.user_rating,
            )
            for r in outcome.recommendations
        ],
        unknown_ingredients=outcome.unknown_ingredients,
        mode=outcome.mode,
    )


@router.get(
    "/recipes/{recipe_id}",
    responses={
        401: {"model": ErrorResponse, "description": "A token was sent but is invalid"},
        404: {"model": ErrorResponse, "description": "Unknown recipe"},
        **_UNAVAILABLE,
    },
)
def read_recipe(
    recipe_id: Annotated[int, Path(ge=0)], user: OptionalUser, service: RecommendationServiceDep
) -> RecipeDetail:
    """Recipe details. With a bearer token also the user's own rating and favorite flag."""
    view = service.recipe(recipe_id, None if user is None else user.id)
    return RecipeDetail.of(view.info, view.user_rating, view.is_favorite)


@router.get("/ingredients/suggest", responses=_UNAVAILABLE)
def suggest_ingredients(
    q: Annotated[str, Query(min_length=1, max_length=INGREDIENT_MAX_LENGTH)],
    service: RecommendationServiceDep,
    limit: Annotated[int, Query(ge=1, le=SUGGEST_MAX)] = SUGGEST_DEFAULT,
) -> IngredientSuggestions:
    """Autocomplete from the model's ingredient vocabulary."""
    return IngredientSuggestions(query=q, suggestions=service.suggest(q, limit))
