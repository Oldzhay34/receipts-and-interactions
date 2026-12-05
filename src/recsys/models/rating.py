"""Tuned kNN rating models (P2): weighted classifier and regressor with fast neighbour search.

Both extend the 1.10 models (:class:`~recsys.models.knn.RatingClassifierKNN`,
:class:`~recsys.models.knn.RatingRegressorKNN`) and keep their contract (``fit`` / ``predict`` /
``predict_proba``, ties to the first class in sorted order). Two things change:

* neighbours come from :func:`recsys.models.neighbors.top_k_neighbors` (same result, faster);
* the classifier vote can also be weighted by the inverse class frequency of the TRAIN labels
  (``class_weight="balanced"``: weight ``n / (n_classes * count_c)``, see
  :func:`recsys.imbalance.resampling.class_weights`), so the rare ``low`` class is not outvoted
  by ``high`` neighbours only because ``high`` is common.

:func:`class_votes` and :func:`regression_estimate` are the single implementation of the vote;
the grid search (:mod:`recsys.evaluation.tuning`) calls them on cached neighbours, so a tuned
configuration and the model built from it predict the same thing.
"""

from __future__ import annotations

from collections.abc import Mapping, Sequence
from typing import Any, Literal

import numpy as np
import pandas as pd

from recsys.imbalance.resampling import class_weights
from recsys.models.knn import RatingClassifierKNN, RatingRegressorKNN
from recsys.models.neighbors import top_k_neighbors
from recsys.registry import register

Weights = Literal["uniform", "distance"]
ClassWeight = Literal["balanced"] | Mapping[str, float] | None

#: Grid-search names of the vote weightings -> (distance weights, class weight).
WEIGHTINGS: dict[str, tuple[Weights, str | None]] = {
    "uniform": ("uniform", None),
    "distance": ("distance", None),
    "inverse_class_frequency": ("uniform", "balanced"),
    "distance_inverse_class_frequency": ("distance", "balanced"),
}


def neighbour_weights(distances: np.ndarray, weights: Weights, eps: float) -> np.ndarray:
    """Vote weight of every neighbour: 1 (``uniform``) or ``1 / (d + eps)`` (``distance``)."""
    if weights == "uniform":
        return np.ones_like(distances, dtype=np.float64)
    if weights == "distance":
        return 1.0 / (np.asarray(distances, dtype=np.float64) + eps)
    raise ValueError(f"weights must be 'uniform' or 'distance', got {weights!r}")


def class_votes(
    neighbour_codes: np.ndarray,
    distances: np.ndarray,
    n_classes: int,
    weights: Weights = "uniform",
    eps: float = 1e-6,
    code_weights: np.ndarray | None = None,
) -> np.ndarray:
    """Weighted vote shares per class.

    Args:
        neighbour_codes: ``(n, k)`` class codes of the neighbours.
        distances: ``(n, k)`` neighbour distances.
        n_classes: Number of classes (columns of the result).
        weights: Distance weighting of a vote.
        eps: Keeps ``1 / (d + eps)`` finite for d = 0.
        code_weights: Optional ``(n_classes,)`` multiplier per class (inverse class frequency).

    Returns:
        ``(n, n_classes)`` shares; each row sums to 1.
    """
    w = neighbour_weights(distances, weights, eps)
    if code_weights is not None:
        w = w * np.asarray(code_weights, dtype=np.float64)[neighbour_codes]
    votes = np.zeros((neighbour_codes.shape[0], n_classes))
    for c in range(n_classes):
        votes[:, c] = (w * (neighbour_codes == c)).sum(axis=1)
    return votes / votes.sum(axis=1, keepdims=True)


def regression_estimate(
    neighbour_values: np.ndarray, distances: np.ndarray, weights: Weights, eps: float = 1e-6
) -> np.ndarray:
    """(Distance-)weighted mean of the neighbours' target values."""
    w = neighbour_weights(distances, weights, eps)
    return (w * neighbour_values).sum(axis=1) / w.sum(axis=1)


def resolve_class_weights(
    class_weight: ClassWeight, classes: np.ndarray, y: np.ndarray
) -> np.ndarray | None:
    """Per-class multipliers in ``classes`` order (``None`` = unweighted)."""
    if class_weight is None:
        return None
    table = class_weights(pd.Series(y)) if class_weight == "balanced" else dict(class_weight)
    missing = [str(c) for c in classes if str(c) not in table]
    if missing:
        raise KeyError(f"class_weight has no weight for classes {missing}")
    return np.array([float(table[str(c)]) for c in classes], dtype=np.float64)


class _FastNeighbours:
    """Replaces the full-sort neighbour search of the 1.10 models (same result)."""

    def _neighbours(self, X: Any) -> tuple[np.ndarray, np.ndarray]:
        if not hasattr(self, "X_fit_"):
            raise RuntimeError(f"{type(self).__name__} is not fitted")
        return top_k_neighbors(
            self._metric(),  # type: ignore[attr-defined]
            X,
            self.X_fit_,
            self.n_neighbors,  # type: ignore[attr-defined]
            self.batch_size,  # type: ignore[attr-defined]
        )


@register("model", "weighted_knn_classifier")
class WeightedRatingClassifierKNN(_FastNeighbours, RatingClassifierKNN):
    """kNN rating-class vote with optional inverse-class-frequency weighting.

    Args:
        metric: Injected distance (default Jaccard).
        n_neighbors: k.
        weights: ``"uniform"`` or ``"distance"`` (``1 / (d + eps)``).
        class_weight: ``None``, ``"balanced"`` (inverse TRAIN class frequency) or an explicit
            ``{class: weight}`` mapping.
        batch_size: Query rows per distance block.
        eps: See ``weights``.
    """

    def __init__(
        self,
        metric: Any = None,
        n_neighbors: int = 15,
        weights: Weights = "uniform",
        class_weight: ClassWeight = None,
        batch_size: int = 512,
        eps: float = 1e-6,
    ) -> None:
        super().__init__(metric, n_neighbors, weights, batch_size, eps)
        self.class_weight = class_weight

    def fit(self, X: Any, y: Sequence[str]) -> WeightedRatingClassifierKNN:
        super().fit(X, y)
        y_arr = np.asarray(y).astype(str)
        self.class_weights_ = resolve_class_weights(self.class_weight, self.classes_, y_arr)
        return self

    def predict_proba(self, X: Any) -> np.ndarray:
        idx, dist = self._neighbours(X)
        return class_votes(
            self.y_codes_[idx],
            dist,
            len(self.classes_),
            self.weights,
            self.eps,
            self.class_weights_,
        )


@register("model", "weighted_knn_regressor")
class WeightedRatingRegressorKNN(_FastNeighbours, RatingRegressorKNN):
    """kNN (distance-weighted) mean rating with the fast neighbour search."""

    def predict(self, X: Any) -> np.ndarray:
        idx, dist = self._neighbours(X)
        return regression_estimate(self.y_fit_[idx], dist, self.weights, self.eps)
