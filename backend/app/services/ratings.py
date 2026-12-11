"""Ratings (with the taste-profile update) and favorites.

``rate`` is ONE transaction: the rating upsert and the profile update are staged in the same
Unit of Work and committed together; if the profile update fails, nothing is committed and the
Unit of Work rolls the rating back (atomicity). Repeating a request changes nothing (idempotent
upsert): the same rating again is a no-op; a changed rating first removes the old one from the
profile, then adds the new one. Concurrent ratings of one user are serialised by a lock on the
user's row (isolation), so no rating is lost from the profile. ``unrate`` deletes a rating and
takes it out of the profile in the same way (one transaction, same lock).
"""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass
from datetime import UTC, datetime
from typing import Generic, TypeVar

from app.core.errors import InvalidInputError, NotFoundError
from app.models import Favorite, Rating
from app.models.entities import RATING_MAX, RATING_MIN
from app.repositories.protocols import UnitOfWork
from app.services.ports import ProfileUpdater, RecipeCatalog, RecipeInfo
from app.services.profiles import load_profile, naive_utc, rebuild_profile, save_profile

T = TypeVar("T")
Clock = Callable[[], datetime]


def utcnow() -> datetime:
    return datetime.now(UTC)


def as_utc(moment: datetime) -> datetime:
    """SQLite drops the time zone of stored UTC values; PostgreSQL keeps it. Same output."""
    return moment.replace(tzinfo=UTC) if moment.tzinfo is None else moment.astimezone(UTC)


@dataclass(frozen=True)
class Page(Generic[T]):
    items: list[T]
    total: int
    offset: int
    limit: int


@dataclass(frozen=True)
class RatedRecipe:
    recipe_id: int
    rating: int
    rated_at: datetime
    recipe: RecipeInfo | None  # None if the recipe left the served catalogue


@dataclass(frozen=True)
class RatingOutcome:
    rated: RatedRecipe
    created: bool  # first rating of this recipe by the user
    changed: bool  # False when the same rating was sent again (nothing written)


@dataclass(frozen=True)
class FavoriteRecipe:
    recipe_id: int
    added_at: datetime
    recipe: RecipeInfo | None


def _check_page(offset: int, limit: int) -> None:
    if offset < 0 or limit < 1:
        raise InvalidInputError("offset must be >= 0 and limit >= 1")


class RatingService:
    def __init__(
        self,
        uow: UnitOfWork,
        catalog: RecipeCatalog,
        profile_updater: ProfileUpdater,
        clock: Clock = utcnow,
    ) -> None:
        self.uow = uow
        self.catalog = catalog
        self.profile_updater = profile_updater
        self.clock = clock

    def _rated(self, row: Rating) -> RatedRecipe:
        return RatedRecipe(
            row.recipe_id, row.rating, as_utc(row.created_at), self.catalog.get(row.recipe_id)
        )

    def rate(self, user_id: int, recipe_id: int, rating: int) -> RatingOutcome:
        """Upsert the rating and update the profile in one commit.

        Raises:
            InvalidInputError: rating outside 1-5.
            NotFoundError: the recipe is not in the catalogue.
        """
        if not RATING_MIN <= rating <= RATING_MAX:
            raise InvalidInputError(f"rating must be between {RATING_MIN} and {RATING_MAX}")
        if recipe_id not in self.catalog:
            raise NotFoundError(f"recipe {recipe_id} not found")
        # Serialise the user's rating requests: without the lock two concurrent requests both
        # read the same profile and the later commit drops the other's rating from it.
        if not self.uow.users.lock(user_id):
            raise NotFoundError(f"user {user_id} not found")
        existing = self.uow.ratings.get(user_id, recipe_id)
        if existing is not None and existing.rating == rating:
            return RatingOutcome(self._rated(existing), created=False, changed=False)

        now = self.clock()
        profile = load_profile(self.uow, self.profile_updater, user_id)  # before the upsert
        if existing is not None:
            profile = self.profile_updater.remove(
                profile, {"recipe_id": recipe_id, "rating": existing.rating}
            )
            existing.rating = rating
            existing.created_at = now  # rated_at = when the current value was given
            row = existing
        else:
            row = self.uow.ratings.add(
                Rating(user_id=user_id, recipe_id=recipe_id, rating=rating, created_at=now)
            )
        profile = self.profile_updater.update(
            profile, {"recipe_id": recipe_id, "rating": rating, "date": naive_utc(now)}
        )
        save_profile(self.uow, profile)
        self.uow.commit()  # rating + profile together, or neither
        return RatingOutcome(self._rated(row), created=existing is None, changed=True)

    def unrate(self, user_id: int, recipe_id: int) -> bool:
        """Delete the user's rating of the recipe and remove it from the profile, in one commit.

        Idempotent: deleting a rating that does not exist is not an error. True if one was
        deleted.
        """
        if not self.uow.users.lock(user_id):  # same serialisation as rate()
            raise NotFoundError(f"user {user_id} not found")
        existing = self.uow.ratings.get(user_id, recipe_id)
        if existing is None:
            return False
        profile = load_profile(self.uow, self.profile_updater, user_id)  # before the delete
        old = {"recipe_id": recipe_id, "rating": existing.rating}
        self.uow.ratings.delete(existing)
        if recipe_id in self.catalog:
            profile = self.profile_updater.remove(profile, old)
        else:  # the recipe left the served catalogue: it never shaped the profile
            profile = rebuild_profile(self.uow, self.profile_updater, user_id)
        save_profile(self.uow, profile)
        self.uow.commit()  # rating delete + profile together, or neither
        return True

    def history(self, user_id: int, offset: int, limit: int) -> Page[RatedRecipe]:
        _check_page(offset, limit)
        rows = self.uow.ratings.page_for_user(user_id, offset, limit)
        total = self.uow.ratings.count_for_user(user_id)
        return Page([self._rated(r) for r in rows], total, offset, limit)


class FavoriteService:
    def __init__(self, uow: UnitOfWork, catalog: RecipeCatalog, clock: Clock = utcnow) -> None:
        self.uow = uow
        self.catalog = catalog
        self.clock = clock

    def _favorite(self, row: Favorite) -> FavoriteRecipe:
        return FavoriteRecipe(
            row.recipe_id, as_utc(row.created_at), self.catalog.get(row.recipe_id)
        )

    def add(self, user_id: int, recipe_id: int) -> tuple[FavoriteRecipe, bool]:
        """Idempotent: adding an existing favorite returns it unchanged. ``(favorite, created)``.

        Raises:
            NotFoundError: the recipe is not in the catalogue.
        """
        if recipe_id not in self.catalog:
            raise NotFoundError(f"recipe {recipe_id} not found")
        existing = self.uow.favorites.get(user_id, recipe_id)
        if existing is not None:
            return self._favorite(existing), False
        row = self.uow.favorites.add(
            Favorite(user_id=user_id, recipe_id=recipe_id, created_at=self.clock())
        )
        self.uow.commit()  # a concurrent duplicate hits the unique constraint -> 409
        return self._favorite(row), True

    def remove(self, user_id: int, recipe_id: int) -> bool:
        """Idempotent: removing a missing favorite is not an error. True if a row was deleted."""
        deleted = self.uow.favorites.delete(user_id, recipe_id)
        self.uow.commit()
        return deleted > 0

    def list(self, user_id: int, offset: int, limit: int) -> Page[FavoriteRecipe]:
        _check_page(offset, limit)
        rows = self.uow.favorites.page_for_user(user_id, offset, limit)
        total = self.uow.favorites.count_for_user(user_id)
        return Page([self._favorite(r) for r in rows], total, offset, limit)


__all__ = [
    "FavoriteRecipe",
    "FavoriteService",
    "Page",
    "RatedRecipe",
    "RatingOutcome",
    "RatingService",
]
