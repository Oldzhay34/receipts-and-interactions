"""Recommendation score: ingredient similarity blended with the recipe rating (P3, task 1).

``score = alpha * similarity + (1 - alpha) * rating_01``

* ``similarity`` is the inner recommender's ingredient similarity (``1 - Jaccard / cosine
  distance``), already in [0, 1].
* ``rating_01`` puts the rating on the same [0, 1] scale: ``(r - rating_min) / (rating_max -
  rating_min)``.
* The rating ``r`` of a recipe with known ratings is its Bayesian average
  ``(n * mean + m * C) / (n + m)``: few ratings are pulled towards the global mean ``C``, many
  ratings keep their own mean. ``C`` and the per-recipe ``n`` / ``mean`` are computed from the
  interactions passed to :meth:`BayesianRating.fit` (TRAIN only, 4.1); ``m`` comes from config.
* A recipe without any known rating keeps the kNN estimate of the inner recommender
  (:class:`recsys.models.knn.KNNRecipeRecommender`, ``rating_is_estimated=True``).

:class:`ScoredRecommender` applies this as a decorator around any
:class:`~recsys.interfaces.Recommender`: it asks the inner recommender for a candidate pool and
re-orders it by the score. :class:`Popularity` (number of interactions, log-scaled) is the
non-personalised signal used for cold-start users (:mod:`recsys.personalization.recommender`).
"""

from __future__ import annotations

import dataclasses
from collections.abc import Mapping, Sequence
from typing import Any

import numpy as np
import pandas as pd

from recsys.data.targets import recipe_rating_stats
from recsys.interfaces import Recommendation, Recommender


def bayesian_average(
    mean: np.ndarray | float, n: np.ndarray | float, prior_mean: float, m: float
) -> np.ndarray:
    """``(n * mean + m * prior_mean) / (n + m)`` element-wise.

    Raises:
        ValueError: ``m`` < 0, or ``n + m`` is 0 somewhere.
    """
    if m < 0:
        raise ValueError(f"m must be >= 0, got {m}")
    mean_a = np.asarray(mean, dtype=np.float64)
    n_a = np.asarray(n, dtype=np.float64)
    denom = n_a + m
    if np.any(denom <= 0):
        raise ValueError("n + m must be > 0 (m = 0 needs at least one rating per recipe)")
    return (n_a * mean_a + m * prior_mean) / denom


class BayesianRating:
    """Bayesian-average rating of every recipe rated in the fitted interactions.

    Args:
        m: Prior weight, in "number of ratings" (config ``personalization.score.bayes_m``).

    Fitted attributes:
        prior_mean_: Global mean ``C`` of the ratings > 0 (every rating counts once).
        table_: recipe_id, avg_rating, n_ratings, bayes_rating (sorted by recipe_id).
    """

    def __init__(self, m: float) -> None:
        self.m = m

    def fit(self, interactions: pd.DataFrame, rating_col: str = "rating") -> BayesianRating:
        """Learn ``C`` and the per-recipe statistics; pass TRAIN interactions only."""
        stats = recipe_rating_stats(interactions, rating_col)
        if stats.empty:
            raise ValueError("no rated interactions (rating > 0) to fit the Bayesian average on")
        r = interactions[rating_col].astype("float64")
        self.prior_mean_ = float(r[r.notna() & (r > 0)].mean())
        stats["bayes_rating"] = bayesian_average(
            stats["avg_rating"].to_numpy(), stats["n_ratings"].to_numpy(), self.prior_mean_, self.m
        )
        self.table_ = stats
        self._lookup = stats.set_index("recipe_id")["bayes_rating"]
        return self

    def _check_fitted(self) -> None:
        if not hasattr(self, "table_"):
            raise RuntimeError("BayesianRating is not fitted")

    def get(self, recipe_ids: Sequence[int]) -> np.ndarray:
        """Bayesian ratings of ``recipe_ids``; NaN for recipes without a known rating."""
        self._check_fitted()
        return self._lookup.reindex(pd.Index(recipe_ids, dtype="int64")).to_numpy(np.float64)

    def __contains__(self, recipe_id: object) -> bool:
        self._check_fitted()
        return recipe_id in self._lookup.index


class Popularity:
    """``log1p(interactions of the recipe) / log1p(max interactions)`` in [0, 1].

    Every interaction counts (a review without stars, rating 0, is still a visit). Recipes with
    no interaction in the fitted data get 0.
    """

    def fit(self, interactions: pd.DataFrame) -> Popularity:
        """Count interactions per recipe; pass TRAIN / history interactions only."""
        counts = interactions.groupby("recipe_id").size()
        if counts.empty:
            raise ValueError("no interactions to compute popularity from")
        self.counts_ = counts.astype("int64")
        self.max_count_ = int(counts.max())
        return self

    def get(self, recipe_ids: Sequence[int]) -> np.ndarray:
        if not hasattr(self, "counts_"):
            raise RuntimeError("Popularity is not fitted")
        c = self.counts_.reindex(pd.Index(recipe_ids, dtype="int64")).fillna(0).to_numpy(float)
        return np.log1p(c) / np.log1p(self.max_count_)


class HybridScorer:
    """``alpha * similarity + (1 - alpha) * (rating - rating_min) / (rating_max - rating_min)``.

    Args:
        alpha: Weight of the ingredient similarity, in [0, 1] (config).
        rating_min / rating_max: Rating scale (1-5 on Food.com).
    """

    def __init__(self, alpha: float, rating_min: float = 1.0, rating_max: float = 5.0) -> None:
        if not 0.0 <= alpha <= 1.0:
            raise ValueError(f"alpha must be in [0, 1], got {alpha}")
        if rating_max <= rating_min:
            raise ValueError("rating_max must be > rating_min")
        self.alpha = float(alpha)
        self.rating_min = float(rating_min)
        self.rating_max = float(rating_max)

    def rating_01(self, rating: np.ndarray | float) -> np.ndarray:
        r = np.asarray(rating, dtype=np.float64)
        return np.clip((r - self.rating_min) / (self.rating_max - self.rating_min), 0.0, 1.0)

    def score(self, similarity: np.ndarray | float, rating: np.ndarray | float) -> np.ndarray:
        """Blended score; NaN ratings are not allowed (resolve them first)."""
        s = np.asarray(similarity, dtype=np.float64)
        r = np.asarray(rating, dtype=np.float64)
        if np.isnan(r).any():
            raise ValueError("rating contains NaN; resolve unknown ratings before scoring")
        return self.alpha * s + (1.0 - self.alpha) * self.rating_01(r)


def _similarity(rec: Recommendation) -> float:
    sim = getattr(rec, "similarity", None)
    if sim is not None:
        return float(sim)
    if rec.distance is not None:
        return 1.0 - float(rec.distance)
    return float(rec.score)


def resolve_ratings(
    recs: Sequence[Recommendation], ratings: BayesianRating
) -> tuple[np.ndarray, np.ndarray]:
    """Rating used in the score for every recommendation, and whether it is a kNN estimate.

    Known recipes (in ``ratings``) get their Bayesian average; the others keep the inner
    recommender's ``predicted_rating`` (the kNN estimate); without either, the prior mean ``C``.
    """
    ids = [r.recipe_id for r in recs]
    bayes = ratings.get(ids)
    estimated = np.isnan(bayes)
    out = bayes.copy()
    for pos in np.flatnonzero(estimated):
        pred = recs[pos].predicted_rating
        out[pos] = float(pred) if pred is not None else ratings.prior_mean_
    return out, estimated


def _with(rec: Recommendation, **changes: Any) -> Recommendation:
    """Copy of a (frozen) recommendation with some fields changed; unknown fields are skipped."""
    names = {f.name for f in dataclasses.fields(rec)}
    return dataclasses.replace(rec, **{k: v for k, v in changes.items() if k in names})


class ScoredRecommender:
    """Recommender decorator: re-ranks the inner recommender's candidates by the hybrid score.

    Args:
        inner: Any :class:`~recsys.interfaces.Recommender` (normally the fitted
            :class:`recsys.models.knn.KNNRecipeRecommender`), already fitted.
        ratings: Fitted :class:`BayesianRating` (same TRAIN interactions as ``inner``).
        scorer: The :class:`HybridScorer`.
        candidate_pool: How many inner results are re-ranked (at least ``k``).

    Each result keeps every field of the inner recommendation; ``score`` becomes the hybrid score
    and ``predicted_rating`` the rating used in it (Bayesian average or kNN estimate).
    """

    def __init__(
        self,
        inner: Recommender,
        ratings: BayesianRating,
        scorer: HybridScorer,
        candidate_pool: int = 100,
    ) -> None:
        if candidate_pool < 1:
            raise ValueError("candidate_pool must be >= 1")
        self.inner = inner
        self.ratings = ratings
        self.scorer = scorer
        self.candidate_pool = candidate_pool

    def fit(
        self, recipes: pd.DataFrame, interactions: pd.DataFrame | None = None, **kwargs: Any
    ) -> ScoredRecommender:
        """Fit the inner recommender and the Bayesian ratings on the same interactions."""
        if interactions is None:
            raise ValueError("interactions are needed for the ratings")
        self.inner.fit(recipes, interactions, **kwargs)
        self.ratings.fit(interactions)
        return self

    def score_candidates(self, recs: Sequence[Recommendation]) -> list[Recommendation]:
        """Hybrid score of every candidate, best first (ties: lower recipe_id)."""
        if not recs:
            return []
        rating, _ = resolve_ratings(recs, self.ratings)
        sims = np.array([_similarity(r) for r in recs])
        scores = self.scorer.score(sims, rating)
        order = np.lexsort((np.array([r.recipe_id for r in recs]), -scores))
        return [
            _with(recs[i], score=float(scores[i]), predicted_rating=float(rating[i])) for i in order
        ]

    def recommend(
        self,
        ingredients: Sequence[str],
        k: int = 10,
        user_id: int | None = None,
        filters: Mapping[str, Any] | None = None,
    ) -> list[Recommendation]:
        """The ``k`` best candidates by hybrid score (``user_id`` is passed to the inner one)."""
        if k < 1:
            raise ValueError(f"k must be >= 1, got {k}")
        pool = self.inner.recommend(ingredients, max(k, self.candidate_pool), user_id, filters)
        return self.score_candidates(pool)[:k]

    def params(self) -> dict[str, Any]:
        """JSON-serialisable parameters (for the artefact manifest)."""
        return {
            "alpha": self.scorer.alpha,
            "rating_min": self.scorer.rating_min,
            "rating_max": self.scorer.rating_max,
            "bayes_m": float(self.ratings.m),
            "prior_mean": getattr(self.ratings, "prior_mean_", None),
            "candidate_pool": self.candidate_pool,
        }


__all__ = [
    "BayesianRating",
    "HybridScorer",
    "Popularity",
    "ScoredRecommender",
    "bayesian_average",
    "resolve_ratings",
]
