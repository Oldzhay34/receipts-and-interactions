"""User taste profiles (P3, task 2).

A profile is the WEIGHTED MEAN of the ingredient vectors and of the tag vectors of the recipes a
user rated highly, built only from interactions BEFORE a cut-off (4.1: profiles come from the
past only):

``profile = sum_i w(r_i) * x_i / sum_i w(r_i)``

``w`` maps a rating to a weight (config ``personalization.profile.rating_weights``, e.g.
``{4: 1.0, 5: 2.0}``); ratings without a weight (low ratings, 0 = no stars) do not enter the
profile. Because the profile is a weighted mean, it can be updated one rating at a time
(:meth:`UserProfileBuilder.update`, called by the Phase 4 API on every new rating) and gives
exactly what a rebuild from all ratings would give (:meth:`UserProfileBuilder.remove` undoes one
rating, e.g. before re-adding a changed one).

:class:`ProfileSet` holds the profiles of many users as two sparse matrices (stored through the
ArtifactStore) and is a read-only ``Mapping[user_id, UserProfile]``.
"""

from __future__ import annotations

import io
from collections.abc import Iterator, Mapping, Sequence
from dataclasses import dataclass, replace
from typing import Any

import numpy as np
import pandas as pd
from scipy import sparse

from recsys.personalization.features import ItemFeatures

_NO_DATE = pd.NaT


@dataclass(frozen=True)
class UserProfile:
    """One user's profile.

    Attributes:
        user_id: The user.
        ingredients: Weighted mean ingredient vector (length = ingredient vocab).
        tags: Weighted mean tag vector (length = tag vocab).
        weight_sum: Sum of the weights of the ratings in the profile (0 = empty profile).
        n_items: Number of ratings in the profile.
        last_date: Latest interaction date the profile has seen (NaT if none).
    """

    user_id: int
    ingredients: np.ndarray
    tags: np.ndarray
    weight_sum: float = 0.0
    n_items: int = 0
    last_date: pd.Timestamp = _NO_DATE

    @property
    def is_empty(self) -> bool:
        return self.weight_sum <= 0.0

    def to_bytes(self) -> bytes:
        """Serialised profile (the ``user_profiles.vector`` blob of the Phase 4 database)."""
        buf = io.BytesIO()
        np.savez(
            buf,
            user_id=np.int64(self.user_id),
            ingredients=self.ingredients.astype(np.float64),
            tags=self.tags.astype(np.float64),
            weight_sum=np.float64(self.weight_sum),
            n_items=np.int64(self.n_items),
            last_date=np.int64(pd.Timestamp(self.last_date).value)
            if pd.notna(self.last_date)
            else np.int64(np.iinfo(np.int64).min),
        )
        return buf.getvalue()

    @classmethod
    def from_bytes(cls, data: bytes) -> UserProfile:
        with np.load(io.BytesIO(data), allow_pickle=False) as z:
            last = int(z["last_date"])
            return cls(
                user_id=int(z["user_id"]),
                ingredients=z["ingredients"],
                tags=z["tags"],
                weight_sum=float(z["weight_sum"]),
                n_items=int(z["n_items"]),
                last_date=_NO_DATE if last == np.iinfo(np.int64).min else pd.Timestamp(last),
            )


def _cosine(rows: sparse.csr_matrix, row_norms: np.ndarray, vec: np.ndarray) -> np.ndarray:
    v_norm = float(np.linalg.norm(vec))
    out = np.zeros(rows.shape[0], dtype=np.float64)
    if v_norm == 0.0:
        return out
    dots = np.asarray(rows.astype(np.float64) @ vec, dtype=np.float64).ravel()
    ok = row_norms > 0
    out[ok] = dots[ok] / (row_norms[ok] * v_norm)
    return np.clip(out, 0.0, 1.0)  # non-negative vectors; clip rounding above 1


def profile_similarity(
    profile: UserProfile, items: ItemFeatures, recipe_ids: Sequence[int], tag_weight: float
) -> np.ndarray:
    """``(1 - tag_weight) * cos(ingredients) + tag_weight * cos(tags)`` of every recipe to the
    profile, in [0, 1] (all vectors are non-negative). 0 for an empty profile."""
    if not 0.0 <= tag_weight <= 1.0:
        raise ValueError(f"tag_weight must be in [0, 1], got {tag_weight}")
    rows = items.rows(recipe_ids)
    if profile.is_empty or len(rows) == 0:
        return np.zeros(len(rows), dtype=np.float64)
    ing = _cosine(items.ingredients[rows], items.ingredient_norms[rows], profile.ingredients)
    tag = _cosine(items.tags[rows], items.tag_norms[rows], profile.tags)
    return (1.0 - tag_weight) * ing + tag_weight * tag


class ProfileSet(Mapping[int, UserProfile]):
    """Profiles of many users, stored as sparse matrices (rows = ``index`` rows).

    ``index`` columns: user_id, row, weight_sum, n_items, last_date.
    """

    def __init__(
        self,
        index: pd.DataFrame,
        ingredients: sparse.csr_matrix,
        tags: sparse.csr_matrix,
    ) -> None:
        if ingredients.shape[0] != len(index) or tags.shape[0] != len(index):
            raise ValueError("profile matrices and index have different numbers of rows")
        if not (index["row"].to_numpy() == np.arange(len(index))).all():
            raise ValueError("index rows must be 0..n-1 in order")
        self.index = index.reset_index(drop=True)
        self.ingredients = sparse.csr_matrix(ingredients)
        self.tags = sparse.csr_matrix(tags)
        self._pos = pd.Series(self.index["row"].to_numpy(), index=self.index["user_id"].to_numpy())

    def __getitem__(self, user_id: int) -> UserProfile:
        r = int(self._pos.loc[user_id])
        meta = self.index.iloc[r]
        return UserProfile(
            user_id=int(meta["user_id"]),
            ingredients=self.ingredients[r].toarray().ravel().astype(np.float64),
            tags=self.tags[r].toarray().ravel().astype(np.float64),
            weight_sum=float(meta["weight_sum"]),
            n_items=int(meta["n_items"]),
            last_date=pd.Timestamp(meta["last_date"]),
        )

    def __iter__(self) -> Iterator[int]:
        return iter(self.index["user_id"].tolist())

    def __len__(self) -> int:
        return len(self.index)

    def __contains__(self, user_id: object) -> bool:
        return user_id in self._pos.index

    def objects(self) -> dict[str, Any]:
        """ArtifactStore objects: ``profile_index``, ``profiles_ingredients``, ``profiles_tags``."""
        return {
            "profile_index": self.index,
            "profiles_ingredients": self.ingredients.astype(np.float32),
            "profiles_tags": self.tags.astype(np.float32),
        }

    @classmethod
    def from_objects(cls, objects: Mapping[str, Any]) -> ProfileSet:
        """Inverse of :meth:`objects` (e.g. ``ProfileSet.from_objects(store.load(...))``)."""
        return cls(
            objects["profile_index"],
            sparse.csr_matrix(objects["profiles_ingredients"], dtype=np.float64),
            sparse.csr_matrix(objects["profiles_tags"], dtype=np.float64),
        )


def _cutoff_mask(
    interactions: pd.DataFrame, as_of: pd.Timestamp | Mapping[int, Any] | None, date_col: str
) -> np.ndarray:
    if as_of is None:
        return np.ones(len(interactions), dtype=bool)
    dates = pd.to_datetime(interactions[date_col])
    if isinstance(as_of, Mapping):
        cut = interactions["user_id"].map(pd.Series(as_of, dtype="datetime64[ns]"))
        if cut.isna().any():
            raise KeyError("as_of has no cut-off for some users of the interactions")
        return (dates < cut).to_numpy()
    return (dates < pd.Timestamp(as_of)).to_numpy()


class UserProfileBuilder:
    """Builds and updates :class:`UserProfile` objects.

    Args:
        items: Catalogue item vectors.
        rating_weights: rating -> weight in the profile (config); other ratings are ignored.
        date_col: Interaction date column.
    """

    def __init__(
        self,
        items: ItemFeatures,
        rating_weights: Mapping[int, float],
        date_col: str = "date",
    ) -> None:
        weights = {int(k): float(v) for k, v in rating_weights.items()}
        if not weights or any(v <= 0 for v in weights.values()):
            raise ValueError("rating_weights needs at least one rating with a weight > 0")
        self.items = items
        self.rating_weights = weights
        self.date_col = date_col

    def weight(self, rating: Any) -> float:
        """Weight of a rating in the profile (0 if it does not enter the profile)."""
        if rating is None or pd.isna(rating):
            return 0.0
        return self.rating_weights.get(int(rating), 0.0)

    def empty(self, user_id: int) -> UserProfile:
        """Profile of a user without any (high) rating yet."""
        return UserProfile(
            user_id=int(user_id),
            ingredients=np.zeros(self.items.n_ingredients),
            tags=np.zeros(self.items.n_tags),
        )

    # ------------------------------------------------------------------ batch
    def build(
        self,
        interactions: pd.DataFrame,
        as_of: pd.Timestamp | Mapping[int, Any] | None = None,
    ) -> ProfileSet:
        """Profiles of every user with at least one weighted rating before the cut-off.

        Args:
            interactions: user_id, recipe_id, rating, date.
            as_of: Only interactions with ``date < as_of`` are used: one timestamp for everyone,
                or ``{user_id: timestamp}`` (every user of ``interactions`` needs one). ``None``
                uses all given interactions (the caller passes the past only).

        Recipes that are not in the catalogue are ignored. ``last_date`` is the latest date of
        the interactions used (all ratings, also those without a weight).
        """
        df = interactions.loc[_cutoff_mask(interactions, as_of, self.date_col)]
        df = df[self.items.contains(df["recipe_id"].to_numpy())]
        last = df.groupby("user_id")[self.date_col].max()
        w = df["rating"].map(self.weight).to_numpy(dtype=np.float64)
        liked = df.loc[w > 0]
        w = w[w > 0]
        users = np.sort(liked["user_id"].unique()).astype(np.int64)
        u_pos = pd.Series(np.arange(len(users)), index=users)
        rows = u_pos.loc[liked["user_id"].to_numpy()].to_numpy()
        cols = self.items.rows(liked["recipe_id"].to_numpy())
        W = sparse.csr_matrix(
            (w, (rows, cols)), shape=(len(users), len(self.items.catalogue_ids))
        )  # duplicates (same user and recipe twice) are summed, like two updates
        wsum = np.asarray(W.sum(axis=1)).ravel()
        if len(users):
            inv = sparse.diags(1.0 / wsum)
            ing = (inv @ W @ self.items.ingredients.astype(np.float64)).tocsr()
            tag = (inv @ W @ self.items.tags.astype(np.float64)).tocsr()
        else:
            ing = sparse.csr_matrix((0, self.items.n_ingredients), dtype=np.float64)
            tag = sparse.csr_matrix((0, self.items.n_tags), dtype=np.float64)
        n_items = np.bincount(rows, minlength=len(users)).astype(np.int64)
        index = pd.DataFrame(
            {
                "user_id": users,
                "row": np.arange(len(users), dtype=np.int64),
                "weight_sum": wsum.astype(np.float64),
                "n_items": n_items,
                "last_date": last.reindex(users).to_numpy(dtype="datetime64[ns]"),
            }
        )
        return ProfileSet(index, ing, tag)

    # ------------------------------------------------------------------ incremental
    def _vectors(self, recipe_id: int) -> tuple[np.ndarray, np.ndarray]:
        r = int(self.items.rows([recipe_id])[0])
        return (
            self.items.ingredients[r].toarray().ravel().astype(np.float64),
            self.items.tags[r].toarray().ravel().astype(np.float64),
        )

    def _check_dims(self, profile: UserProfile) -> None:
        if len(profile.ingredients) != self.items.n_ingredients or len(profile.tags) != (
            self.items.n_tags
        ):
            raise ValueError("profile dimensions do not match the item vocabularies")

    def update(self, profile: UserProfile, new_rating: Mapping[str, Any]) -> UserProfile:
        """Profile after one new rating (``recipe_id``, ``rating``, optional ``date``).

        A rating without a weight changes only ``last_date``. Returns a new object; ``profile``
        is not modified.

        Raises:
            KeyError: the recipe is not in the catalogue.
        """
        self._check_dims(profile)
        recipe_id = int(new_rating["recipe_id"])
        ing, tag = self._vectors(recipe_id)  # KeyError for unknown recipes, even unweighted
        date = new_rating.get("date")
        last = profile.last_date
        if date is not None and pd.notna(date):
            date = pd.Timestamp(date)
            last = date if pd.isna(last) else max(pd.Timestamp(last), date)
        w = self.weight(new_rating.get("rating"))
        if w == 0.0:
            return replace(profile, last_date=last)
        total = profile.weight_sum + w
        return replace(
            profile,
            ingredients=(profile.ingredients * profile.weight_sum + w * ing) / total,
            tags=(profile.tags * profile.weight_sum + w * tag) / total,
            weight_sum=total,
            n_items=profile.n_items + 1,
            last_date=last,
        )

    def remove(self, profile: UserProfile, old_rating: Mapping[str, Any]) -> UserProfile:
        """Profile without one rating that was added before (inverse of :meth:`update`).

        Raises:
            ValueError: the rating's weight is larger than what the profile holds.
        """
        self._check_dims(profile)
        w = self.weight(old_rating.get("rating"))
        if w == 0.0:
            return profile
        ing, tag = self._vectors(int(old_rating["recipe_id"]))
        total = profile.weight_sum - w
        if total < -1e-9 or profile.n_items < 1:
            raise ValueError("cannot remove a rating the profile does not contain")
        if profile.n_items == 1 or total <= 1e-12:
            return replace(self.empty(profile.user_id), last_date=profile.last_date)
        return replace(
            profile,
            ingredients=(profile.ingredients * profile.weight_sum - w * ing) / total,
            tags=(profile.tags * profile.weight_sum - w * tag) / total,
            weight_sum=total,
            n_items=profile.n_items - 1,
        )

    def params(self) -> dict[str, Any]:
        return {
            "rating_weights": {str(k): v for k, v in sorted(self.rating_weights.items())},
            "n_ingredients": self.items.n_ingredients,
            "n_tags": self.items.n_tags,
            "date_rule": "only interactions with date < cut-off (or the past split) are used",
        }


__all__ = [
    "ProfileSet",
    "UserProfile",
    "UserProfileBuilder",
    "profile_similarity",
]
