"""Reading and writing a user's taste profile (``user_profiles.vector``) inside a Unit of Work.

The stored blob is :meth:`recsys.personalization.profile.UserProfile.to_bytes`. A missing profile,
or one whose vector sizes no longer match the served model (another vocabulary after a model
change), is rebuilt from the user's ratings with the same incremental update the rating endpoint
uses, so a rebuild gives what the stored profile would have been.
"""

from __future__ import annotations

from datetime import UTC, datetime

import pandas as pd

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


def load_profile(uow: UnitOfWork, updater: ProfileUpdater, user_id: int) -> TasteProfile:
    """The user's current profile (rebuilt if missing or built for another vocabulary)."""
    row = uow.profiles.get(user_id)
    if row is not None:
        profile = TasteProfile.from_bytes(row.vector)
        if profile.user_id == user_id and _fits(profile, updater):
            return profile
    return rebuild_profile(uow, updater, user_id)


def save_profile(uow: UnitOfWork, profile: TasteProfile) -> None:
    """Stage the profile in the current transaction (committed by the caller)."""
    uow.profiles.upsert(ProfileRow(user_id=profile.user_id, vector=profile.to_bytes()))


__all__ = ["load_profile", "naive_utc", "rebuild_profile", "save_profile"]
