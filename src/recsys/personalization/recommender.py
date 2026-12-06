"""Personalised recommender (P3, task 3): a decorator around any Recommender.

``PersonalizedRecommender`` implements :class:`~recsys.interfaces.Recommender` with the same
signature as the recommender it wraps, so it can replace it anywhere (Liskov):

* ``user_id is None``: the inner results, unchanged.
* user with a profile: the inner candidate pool is re-ranked by
  ``(1 - beta) * inner_score + beta * profile_similarity``
  (:func:`recsys.personalization.profile.profile_similarity`, ingredients + tags).
* cold start (user without a profile, or an empty one): the non-personalised result plus
  popularity, ``(1 - gamma) * inner_score + gamma * popularity``
  (:class:`recsys.ranking.score.Popularity`).

``inner_score`` is the score of the wrapped recommender (normally the hybrid similarity + rating
score of :class:`recsys.ranking.score.ScoredRecommender`, in [0, 1]).
"""

from __future__ import annotations

import dataclasses
from collections.abc import Mapping, Sequence
from typing import Any

import numpy as np
import pandas as pd

from recsys.interfaces import Recommendation, Recommender
from recsys.personalization.features import ItemFeatures
from recsys.personalization.profile import UserProfile, profile_similarity
from recsys.ranking.score import Popularity

#: How each result was ranked (``mode`` of :meth:`PersonalizedRecommender.rank`).
MODES: tuple[str, ...] = ("not_personalized", "personalized", "cold_start")


class PersonalizedRecommender:
    """Re-ranks the wrapped recommender's candidates with the user's profile.

    Args:
        inner: Fitted recommender (any :class:`~recsys.interfaces.Recommender`).
        profiles: ``user_id -> UserProfile`` (a :class:`~recsys.personalization.profile.ProfileSet`
            or, in the API, a database-backed mapping).
        items: Item vectors the profiles were built on.
        popularity: Fitted :class:`~recsys.ranking.score.Popularity` (cold start).
        beta: Weight of the profile similarity, in [0, 1] (config).
        gamma: Weight of popularity for cold-start users, in [0, 1] (config).
        tag_weight: Share of the tag cosine in the profile similarity (config).
        candidate_pool: How many inner results are re-ranked (at least ``k``).
    """

    def __init__(
        self,
        inner: Recommender,
        profiles: Mapping[int, UserProfile],
        items: ItemFeatures,
        popularity: Popularity,
        beta: float,
        gamma: float,
        tag_weight: float,
        candidate_pool: int = 100,
    ) -> None:
        for name, v in (("beta", beta), ("gamma", gamma), ("tag_weight", tag_weight)):
            if not 0.0 <= v <= 1.0:
                raise ValueError(f"{name} must be in [0, 1], got {v}")
        if candidate_pool < 1:
            raise ValueError("candidate_pool must be >= 1")
        self.inner = inner
        self.profiles = profiles
        self.items = items
        self.popularity = popularity
        self.beta = float(beta)
        self.gamma = float(gamma)
        self.tag_weight = float(tag_weight)
        self.candidate_pool = candidate_pool

    def fit(
        self, recipes: pd.DataFrame, interactions: pd.DataFrame | None = None, **kwargs: Any
    ) -> PersonalizedRecommender:
        """Fit the inner recommender and popularity on the same (past) interactions.

        Profiles are built separately (:class:`~recsys.personalization.profile.UserProfileBuilder`)
        because they need a per-user cut-off date.
        """
        if interactions is None:
            raise ValueError("interactions are needed")
        self.inner.fit(recipes, interactions, **kwargs)
        self.popularity.fit(interactions)
        return self

    def profile_of(self, user_id: int | None) -> UserProfile | None:
        """The user's non-empty profile, or None (anonymous or cold-start user)."""
        if user_id is None or user_id not in self.profiles:
            return None
        p = self.profiles[user_id]
        return None if p.is_empty else p

    def mode(self, user_id: int | None) -> str:
        if user_id is None:
            return "not_personalized"
        return "personalized" if self.profile_of(user_id) is not None else "cold_start"

    def rerank(
        self, candidates: Sequence[Recommendation], user_id: int | None
    ) -> list[Recommendation]:
        """Re-order ``candidates`` for ``user_id`` (best first; ties: lower recipe_id)."""
        mode = self.mode(user_id)
        if mode == "not_personalized" or not candidates:
            return list(candidates)
        ids = [r.recipe_id for r in candidates]
        base = np.array([float(r.score) for r in candidates])
        if mode == "personalized":
            profile = self.profile_of(user_id)
            assert profile is not None  # noqa: S101 - mode guarantees it
            known = self.items.contains(ids)
            extra = np.zeros(len(ids))
            if known.any():
                extra[known] = profile_similarity(
                    profile, self.items, np.asarray(ids)[known], self.tag_weight
                )
            score = (1.0 - self.beta) * base + self.beta * extra
        else:
            score = (1.0 - self.gamma) * base + self.gamma * self.popularity.get(ids)
        order = np.lexsort((np.array(ids), -score))
        return [dataclasses.replace(candidates[i], score=float(score[i])) for i in order]

    def recommend(
        self,
        ingredients: Sequence[str],
        k: int = 10,
        user_id: int | None = None,
        filters: Mapping[str, Any] | None = None,
    ) -> list[Recommendation]:
        """Same contract as the wrapped recommender; personalised when ``user_id`` is given."""
        if k < 1:
            raise ValueError(f"k must be >= 1, got {k}")
        if user_id is None:
            return self.inner.recommend(ingredients, k, None, filters)
        pool = self.inner.recommend(ingredients, max(k, self.candidate_pool), user_id, filters)
        return self.rerank(pool, user_id)[:k]

    def params(self) -> dict[str, Any]:
        return {
            "beta": self.beta,
            "gamma": self.gamma,
            "tag_weight": self.tag_weight,
            "candidate_pool": self.candidate_pool,
        }


__all__ = ["MODES", "PersonalizedRecommender"]
