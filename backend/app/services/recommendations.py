"""Recommendations, recipe details and ingredient suggestions.

The service talks to :class:`recsys.interfaces.Recommender` (obtained from the
:class:`~app.services.ports.RecommenderProvider`) and reads only the fields of
:class:`recsys.interfaces.Recommendation`; richer fields (``name``, ``similarity``, ...) are used
when the served recommender provides them, otherwise they come from the catalogue.
"""

from __future__ import annotations

from collections.abc import Sequence
from dataclasses import dataclass
from typing import Any, Literal

from recsys.interfaces import Recommendation

from app.core.errors import InvalidInputError, NotFoundError
from app.repositories.protocols import UnitOfWork
from app.services.ports import RecipeInfo, RecommenderProvider, TasteProfile
from app.services.profiles import load_profile

Mode = Literal["not_personalized", "personalized", "cold_start"]


@dataclass(frozen=True)
class RecommendedRecipe:
    recipe_id: int
    name: str
    score: float
    similarity: float | None
    predicted_rating: float | None
    rating_is_estimated: bool | None
    minutes: int | None
    minutes_bin: str | None
    matched_ingredients: tuple[str, ...]
    missing_ingredients: tuple[str, ...]
    user_rating: int | None = None  # the signed-in user's own rating of the recipe, if any


@dataclass(frozen=True)
class RecommendationOutcome:
    recommendations: list[RecommendedRecipe]
    unknown_ingredients: list[str]
    mode: Mode


@dataclass(frozen=True)
class RecipeView:
    """A catalogue recipe as one user sees it."""

    info: RecipeInfo
    user_rating: int | None = None
    is_favorite: bool = False


def _optional(rec: Recommendation, name: str) -> Any:
    return getattr(rec, name, None)


class RecommendationService:
    def __init__(self, provider: RecommenderProvider, uow: UnitOfWork) -> None:
        self.provider = provider
        self.uow = uow

    def _item(self, rec: Recommendation, user_rating: int | None = None) -> RecommendedRecipe:
        info = self.provider.catalog.get(int(rec.recipe_id))
        similarity = _optional(rec, "similarity")
        if similarity is None and rec.distance is not None:
            similarity = 1.0 - float(rec.distance)
        name = _optional(rec, "name") or (info.name if info else "")
        minutes = _optional(rec, "minutes")
        minutes_bin = _optional(rec, "minutes_bin")
        if info is not None:
            minutes = info.minutes if minutes is None else minutes
            minutes_bin = info.minutes_bin if minutes_bin is None else minutes_bin
        return RecommendedRecipe(
            recipe_id=int(rec.recipe_id),
            name=str(name),
            score=float(rec.score),
            similarity=None if similarity is None else float(similarity),
            predicted_rating=(
                None if rec.predicted_rating is None else float(rec.predicted_rating)
            ),
            rating_is_estimated=_optional(rec, "rating_is_estimated"),
            minutes=None if minutes is None else int(minutes),
            minutes_bin=None if minutes_bin is None else str(minutes_bin),
            matched_ingredients=tuple(rec.matched_ingredients),
            missing_ingredients=tuple(rec.missing_ingredients),
            user_rating=user_rating,
        )

    def recommend(
        self,
        ingredients: Sequence[str],
        k: int,
        minutes_bin: str | None = None,
        user_id: int | None = None,
    ) -> RecommendationOutcome:
        """Top-``k`` recipes for the ingredients; personalised when ``user_id`` is given.

        Recipes the user already rated stay in the list; each result carries the user's own
        rating (``user_rating``, None if not rated or anonymous) so the client can mark it.

        Raises:
            InvalidInputError: ``k`` < 1 or an unknown ``minutes_bin``.
        """
        if k < 1:
            raise InvalidInputError("k must be at least 1")
        bins = self.provider.catalog.minutes_bins
        if minutes_bin is not None and minutes_bin not in bins:
            raise InvalidInputError(f"unknown minutes_bin {minutes_bin!r}; use one of {list(bins)}")
        profiles: dict[int, TasteProfile] = {}
        own: dict[int, int] = {}
        mode: Mode = "not_personalized"
        if user_id is not None:
            profile = load_profile(self.uow, self.provider.profile_updater, user_id)
            profiles[user_id] = profile
            mode = "cold_start" if profile.is_empty else "personalized"
            own = {r.recipe_id: r.rating for r in self.uow.ratings.list_for_user(user_id)}
        filters = {"minutes_bin": minutes_bin} if minutes_bin is not None else None
        recs = self.provider.recommender(profiles).recommend(list(ingredients), k, user_id, filters)
        return RecommendationOutcome(
            recommendations=[self._item(r, own.get(int(r.recipe_id))) for r in recs],
            unknown_ingredients=self.provider.vocabulary.unknown(list(ingredients)),
            mode=mode,
        )

    def recipe(self, recipe_id: int, user_id: int | None = None) -> RecipeView:
        """The recipe with the signed-in user's own rating and favorite flag (None / False
        without a user), so the client needs no extra request to show them.

        Raises:
            NotFoundError: the recipe is not in the catalogue.
        """
        info = self.provider.catalog.get(recipe_id)
        if info is None:
            raise NotFoundError(f"recipe {recipe_id} not found")
        if user_id is None:
            return RecipeView(info)
        rating = self.uow.ratings.get(user_id, recipe_id)
        favorite = self.uow.favorites.get(user_id, recipe_id)
        return RecipeView(
            info,
            user_rating=None if rating is None else rating.rating,
            is_favorite=favorite is not None,
        )

    def suggest(self, prefix: str, limit: int) -> list[str]:
        return self.provider.vocabulary.suggest(prefix, limit)


__all__ = [
    "Mode",
    "RecipeView",
    "RecommendationOutcome",
    "RecommendationService",
    "RecommendedRecipe",
]
