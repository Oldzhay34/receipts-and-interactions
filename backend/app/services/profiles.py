"""Reading and writing a user's taste profile (``user_profiles.vector``) inside a Unit of Work.

The stored blob is :meth:`recsys.personalization.profile.UserProfile.to_bytes`. A missing profile,
one whose vector sizes no longer match the served model (another vocabulary after a model
change), or one that disagrees with the stored ratings is rebuilt from the user's ratings with the
same incremental update the rating endpoint uses, so a rebuild gives what the stored profile
would have been.
"""

from __future__ import annotations

import math
from collections.abc import Sequence
from datetime import UTC, datetime

import pandas as pd

from app.models import Rating
from app.models import UserProfile as ProfileRow
from app.repositories.protocols import UnitOfWork
from app.services.ports import ProfileUpdater, TasteProfile


def naive_utc(moment: datetime) -> pd.Timestamp:
    """Profile dates are time-zone-naive UTC (how ``UserProfile.from_bytes`` returns them)."""
    if moment.tzinfo is not None:
        moment = moment.astimezone(UTC).replace(tzinfo=None)
    return pd.Timestamp(moment)


def _fits(profile: TasteProfile, updater: ProfileUpdater) -> bool:
    template = updater.empty(profile.user_id)
    return (
        profile.ingredients.shape == template.ingredients.shape
        and profile.tags.shape == template.tags.shape
    )


def rebuild_profile(uow: UnitOfWork, updater: ProfileUpdater, user_id: int) -> TasteProfile:
    """Profile from all stored ratings of the user (oldest first)."""
    profile = updater.empty(user_id)
    ratings = sorted(uow.ratings.list_for_user(user_id), key=lambda r: (r.created_at, r.id))
    for r in ratings:
        try:
            profile = updater.update(
                profile,
                {"recipe_id": r.recipe_id, "rating": r.rating, "date": naive_utc(r.created_at)},
            )
        except KeyError:  # recipe no longer in the served catalogue: it cannot shape the profile
            continue
    return profile


def _agrees_with_ratings(
    profile: TasteProfile, updater: ProfileUpdater, ratings: Sequence[Rating]
) -> bool:
    """Same number of weighted ratings and same weight sum as the stored ratings."""
    weights = [updater.weight(r.rating) for r in ratings]
    weights = [w for w in weights if w > 0]
    return profile.n_items == len(weights) and math.isclose(
        profile.weight_sum, math.fsum(weights), rel_tol=1e-9, abs_tol=1e-9
    )


def load_profile(uow: UnitOfWork, updater: ProfileUpdater, user_id: int) -> TasteProfile:
    """The user's current profile.

    It is rebuilt from the ratings if it is missing, was built for another vocabulary, or does
    not agree with the stored ratings (count and weight sum): a profile left stale by any earlier
    write heals on the next read instead of staying wrong.
    """
    row = uow.profiles.get(user_id)
    if row is not None:
        profile = TasteProfile.from_bytes(row.vector)
        if (
            profile.user_id == user_id
            and _fits(profile, updater)
            and _agrees_with_ratings(profile, updater, uow.ratings.list_for_user(user_id))
        ):
            return profile
    return rebuild_profile(uow, updater, user_id)


def save_profile(uow: UnitOfWork, profile: TasteProfile) -> None:
    """Stage the profile in the current transaction (committed by the caller)."""
    uow.profiles.upsert(ProfileRow(user_id=profile.user_id, vector=profile.to_bytes()))


__all__ = ["load_profile", "naive_utc", "rebuild_profile", "save_profile"]
