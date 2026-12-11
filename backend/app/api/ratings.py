"""POST /ratings, DELETE /ratings/{recipe_id}, GET /me/history, POST/DELETE
/favorites/{recipe_id}, GET /me/favorites."""

from __future__ import annotations

from typing import Annotated

from fastapi import APIRouter, Path, Query, Response, status

from app.api.deps import CurrentUser, FavoriteServiceDep, RatingServiceDep
from app.schemas.auth import ErrorResponse
from app.schemas.ratings import (
    PAGE_LIMIT_DEFAULT,
    PAGE_LIMIT_MAX,
    FavoriteItem,
    FavoritesPage,
    HistoryPage,
    RatedRecipeItem,
    RatingRequest,
    RatingResponse,
)
from app.schemas.recommendations import RecipeSummary
from app.services.ratings import FavoriteRecipe, RatedRecipe

router = APIRouter(tags=["ratings and favorites"])

_COMMON = {
    401: {"model": ErrorResponse, "description": "Missing or invalid access token"},
    503: {"model": ErrorResponse, "description": "Recommender not loaded"},
}
_NOT_FOUND = {404: {"model": ErrorResponse, "description": "Unknown recipe"}}
_CONFLICT = {409: {"model": ErrorResponse, "description": "Concurrent duplicate write; retry"}}

Offset = Annotated[int, Query(ge=0)]
Limit = Annotated[int, Query(ge=1, le=PAGE_LIMIT_MAX)]
RecipeId = Annotated[int, Path(ge=0)]


def _rated_item(r: RatedRecipe) -> dict:
    return {
        "recipe_id": r.recipe_id,
        "rating": r.rating,
        "rated_at": r.rated_at,
        "recipe": None if r.recipe is None else RecipeSummary.of(r.recipe),
    }


def _favorite_item(f: FavoriteRecipe) -> FavoriteItem:
    return FavoriteItem(
        recipe_id=f.recipe_id,
        added_at=f.added_at,
        recipe=None if f.recipe is None else RecipeSummary.of(f.recipe),
    )


@router.post("/ratings", responses={**_COMMON, **_NOT_FOUND, **_CONFLICT})
def rate_recipe(
    body: RatingRequest, user: CurrentUser, service: RatingServiceDep
) -> RatingResponse:
    """Create or change the user's rating of a recipe and update the taste profile in the same
    transaction. Sending the same rating again changes nothing (``changed: false``)."""
    outcome = service.rate(user.id, body.recipe_id, body.rating)
    return RatingResponse(
        **_rated_item(outcome.rated), created=outcome.created, changed=outcome.changed
    )


@router.delete("/ratings/{recipe_id}", status_code=status.HTTP_204_NO_CONTENT, responses=_COMMON)
def delete_rating(recipe_id: RecipeId, user: CurrentUser, service: RatingServiceDep) -> Response:
    """Remove the user's rating of a recipe and take it out of the taste profile in the same
    transaction. Idempotent: 204 whether or not the recipe was rated."""
    service.unrate(user.id, recipe_id)
    return Response(status_code=status.HTTP_204_NO_CONTENT)


@router.get("/me/history", responses=_COMMON)
def read_history(
    user: CurrentUser,
    service: RatingServiceDep,
    offset: Offset = 0,
    limit: Limit = PAGE_LIMIT_DEFAULT,
) -> HistoryPage:
    """The user's ratings, newest first."""
    page = service.history(user.id, offset, limit)
    return HistoryPage(
        items=[RatedRecipeItem(**_rated_item(r)) for r in page.items],
        total=page.total,
        offset=page.offset,
        limit=page.limit,
    )


@router.post(
    "/favorites/{recipe_id}",
    responses={
        201: {"model": FavoriteItem, "description": "Added"},
        **_COMMON,
        **_NOT_FOUND,
        **_CONFLICT,
    },
)
def add_favorite(
    recipe_id: RecipeId, user: CurrentUser, service: FavoriteServiceDep, response: Response
) -> FavoriteItem:
    """Idempotent: 201 when added, 200 when it already was a favorite (same body)."""
    favorite, created = service.add(user.id, recipe_id)
    response.status_code = status.HTTP_201_CREATED if created else status.HTTP_200_OK
    return _favorite_item(favorite)


@router.delete("/favorites/{recipe_id}", status_code=status.HTTP_204_NO_CONTENT, responses=_COMMON)
def remove_favorite(
    recipe_id: RecipeId, user: CurrentUser, service: FavoriteServiceDep
) -> Response:
    """Idempotent: 204 whether or not it was a favorite."""
    service.remove(user.id, recipe_id)
    return Response(status_code=status.HTTP_204_NO_CONTENT)


@router.get("/me/favorites", responses=_COMMON)
def read_favorites(
    user: CurrentUser,
    service: FavoriteServiceDep,
    offset: Offset = 0,
    limit: Limit = PAGE_LIMIT_DEFAULT,
) -> FavoritesPage:
    """The user's favorites, newest first."""
    page = service.list(user.id, offset, limit)
    return FavoritesPage(
        items=[_favorite_item(f) for f in page.items],
        total=page.total,
        offset=page.offset,
        limit=page.limit,
    )
