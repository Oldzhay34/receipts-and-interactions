"""Fast deterministic neighbour search and a combined distance over ONE feature matrix (P2).

* :func:`top_k_neighbors` returns exactly what :func:`recsys.models.knn.nearest_neighbors`
  returns (same order, same tie rule: on equal distance the lower reference row wins) but selects
  the k smallest distances with ``np.partition`` instead of sorting every row in full. Only the
  candidates at or below the k-th distance are sorted.
* :class:`ColumnSplitDistance` makes the weighted ingredient + numeric distance usable by the kNN
  models: they need one matrix with ``.shape`` and row slicing, not a ``(ingredients, numeric)``
  tuple. The features are stored side by side (``[ingredient columns | numeric columns]``) and
  the metric splits them again at ``n_ingredient_columns`` before delegating to
  :class:`recsys.features.scaling.WeightedCombinedDistance`. Ingredient distance stays Jaccard or
  cosine; only the small numeric block uses a (normalised) Euclidean distance.
"""

from __future__ import annotations

from typing import Any

import numpy as np
from scipy import sparse

from recsys import registry
from recsys.features.scaling import WeightedCombinedDistance
from recsys.interfaces import DistanceMetric
from recsys.registry import register


def _top_k_block(d: np.ndarray, k: int) -> tuple[np.ndarray, np.ndarray]:
    """Indices and distances of the ``k`` smallest entries of every row of ``d``.

    Order: distance ascending, then column ascending (identical to a stable full argsort).
    """
    n_rows, n_cols = d.shape
    if k >= n_cols:
        order = np.argsort(d, axis=1, kind="stable")
        return order, np.take_along_axis(d, order, axis=1)
    # k-th smallest distance of each row: all entries below it are in the top k; of the entries
    # equal to it, only the lowest columns that are still needed (stable-sort tie rule)
    kth = np.partition(d, k - 1, axis=1)[:, k - 1 : k]
    below = d < kth
    need = k - below.sum(axis=1, keepdims=True)
    equal = d == kth
    keep = below | (equal & (np.cumsum(equal, axis=1, dtype=np.int64) <= need))
    rows, cols = np.nonzero(keep)  # exactly k per row, row-major
    vals = d[rows, cols]
    order = np.lexsort((cols, vals, rows))  # by row, then distance, then column
    return cols[order].reshape(n_rows, k), vals[order].reshape(n_rows, k)


def top_k_neighbors(
    metric: DistanceMetric,
    X: Any,
    reference: Any,
    k: int,
    batch_size: int = 512,
) -> tuple[np.ndarray, np.ndarray]:
    """The ``k`` nearest ``reference`` rows of every ``X`` row, in row batches.

    Same contract and output as :func:`recsys.models.knn.nearest_neighbors`.

    Returns:
        ``(indices, distances)``, both of shape ``(n_X, min(k, n_reference))``, nearest first.
    """
    n_ref = reference.shape[0]
    if n_ref == 0:
        raise ValueError("reference set is empty")
    if k < 1:
        raise ValueError(f"k must be >= 1, got {k}")
    if batch_size < 1:
        raise ValueError(f"batch_size must be >= 1, got {batch_size}")
    k = min(k, n_ref)
    n = X.shape[0]
    idx = np.empty((n, k), dtype=np.int64)
    dist = np.empty((n, k), dtype=np.float64)
    for start in range(0, n, batch_size):
        stop = min(start + batch_size, n)
        d = np.asarray(metric.pairwise(X[start:stop], reference), dtype=np.float64)
        idx[start:stop], dist[start:stop] = _top_k_block(d, k)
    return idx, dist


def _dense(block: Any) -> np.ndarray:
    return block.toarray() if sparse.issparse(block) else np.asarray(block, dtype=np.float64)


@register("distance", "weighted_combined")
class ColumnSplitDistance:
    """Weighted ingredient + numeric distance over ``[ingredients | numeric]`` matrices.

    ``d = (1 - numeric_weight) * d_ingredients + numeric_weight * euclidean(numeric) / sqrt(p)``
    (the formula of :class:`~recsys.features.scaling.WeightedCombinedDistance`, which does the
    computation).

    Args:
        ingredient_metric: Injected ingredient distance, or its registry name (``"jaccard"``,
            ``"cosine"``).
        numeric_weight: Share of the numeric distance, in [0, 1].
        n_ingredient_columns: Number of leading columns that are ingredients; the remaining
            ``p`` columns are the scaled numeric features.
    """

    def __init__(
        self,
        ingredient_metric: DistanceMetric | str = "jaccard",
        numeric_weight: float = 0.2,
        n_ingredient_columns: int = 0,
    ) -> None:
        if n_ingredient_columns < 1:
            raise ValueError("n_ingredient_columns must be >= 1")
        metric = (
            registry.create("distance", ingredient_metric)
            if isinstance(ingredient_metric, str)
            else ingredient_metric
        )
        self.ingredient_metric = metric
        self.numeric_weight = float(numeric_weight)
        self.n_ingredient_columns = int(n_ingredient_columns)
        self._combined = WeightedCombinedDistance(metric, numeric_weight)
        self._cache: tuple[Any, Any, np.ndarray] | None = None

    def split(self, M: Any) -> tuple[Any, np.ndarray]:
        """``(ingredient block, dense numeric block)`` of a combined matrix."""
        if M.shape[1] <= self.n_ingredient_columns:
            raise ValueError(
                f"matrix has {M.shape[1]} columns; expected more than "
                f"{self.n_ingredient_columns} ingredient columns plus numeric columns"
            )
        M = sparse.csr_matrix(M) if sparse.issparse(M) else np.asarray(M, dtype=np.float64)
        n = self.n_ingredient_columns
        return M[:, :n], _dense(M[:, n:])

    def _split_reference(self, B: Any) -> tuple[Any, np.ndarray]:
        # the reference matrix is the same object for every query batch: split it once
        if self._cache is not None and self._cache[0] is B:
            return self._cache[1], self._cache[2]
        ing, num = self.split(B)
        self._cache = (B, ing, num)
        return ing, num

    def pairwise(self, A: Any, B: Any) -> np.ndarray:
        return self._combined.pairwise(self.split(A), self._split_reference(B))

    def __getstate__(self) -> dict[str, Any]:
        state = self.__dict__.copy()
        state["_cache"] = None  # never pickle a copy of the reference matrix
        return state
