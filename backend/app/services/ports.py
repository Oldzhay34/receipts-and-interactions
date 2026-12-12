"""What the API needs from the ML side, as small interfaces (Interface Segregation + Dependency
Inversion). Services depend on these Protocols only; :mod:`app.ml.artifact_provider` implements
them from the ArtifactStore, tests implement them from tiny in-memory data.

The recommender itself is :class:`recsys.interfaces.Recommender`: if the served model changes,
the provider builds another one and no API code changes.
"""

from __future__ import annotations

from collections.abc import Mapping, Sequence
from dataclasses import dataclass, field
from typing import Any, Protocol

from recsys.interfaces import Recommender
from recsys.personalization.profile import UserProfile as TasteProfile


@dataclass(frozen=True)
class RecipeInfo:
    """One catalogue recipe as the app shows it."""

    recipe_id: int
    name: str
    minutes: int | None
    minutes_bin: str | None
    description: str | None = None
    ingredients: tuple[str, ...] = ()
    # ``ingredients[i]`` as the model sees it (same normaliser as the queries): the names that
    # ``matched_ingredients`` / ``missing_ingredients`` of a recommendation use. Same length.
    ingredients_normalized: tuple[str, ...] = ()
    steps: tuple[str, ...] = ()
    tags: tuple[str, ...] = ()
    n_steps: int | None = None
    n_ingredients: int | None = None
    nutrition: Mapping[str, float | None] = field(default_factory=dict)
    avg_rating: float | None = None
    n_ratings: int = 0


class RecipeCatalog(Protocol):
    minutes_bins: tuple[str, ...]  # values of the minutes_bin filter

    def get(self, recipe_id: int) -> RecipeInfo | None:
        """The recipe, or None if it is not in the catalogue."""
        ...

    def __contains__(self, recipe_id: object) -> bool: ...


class IngredientVocabulary(Protocol):
    def suggest(self, prefix: str, limit: int) -> list[str]:
        """Vocabulary ingredients matching ``prefix`` (autocomplete), best first."""
        ...

    def unknown(self, ingredients: Sequence[str]) -> list[str]:
        """Normalised query ingredients that are not in the vocabulary (ignored by the model)."""
        ...


class ProfileUpdater(Protocol):
    """Incremental taste-profile updates (:class:`recsys.personalization.profile.UserProfileBuilder`
    implements it)."""

    def empty(self, user_id: int) -> TasteProfile: ...

    def weight(self, rating: Any) -> float:
        """Weight of a rating in the profile (0: the rating does not enter it)."""
        ...

    def update(self, profile: TasteProfile, new_rating: Mapping[str, Any]) -> TasteProfile: ...

    def remove(self, profile: TasteProfile, old_rating: Mapping[str, Any]) -> TasteProfile: ...


class RecommenderProvider(Protocol):
    """Everything the recommendation, rating and catalogue endpoints use, loaded once."""

    catalog: RecipeCatalog
    vocabulary: IngredientVocabulary
    profile_updater: ProfileUpdater

    def recommender(self, profiles: Mapping[int, TasteProfile]) -> Recommender:
        """The served recommender, personalised with ``profiles`` (``user_id -> profile``)."""
        ...

    def info(self) -> Mapping[str, Any]:
        """Which artefact versions and parameters are served (logged at startup)."""
        ...


__all__ = [
    "IngredientVocabulary",
    "ProfileUpdater",
    "RecipeCatalog",
    "RecipeInfo",
    "RecommenderProvider",
    "TasteProfile",
]
