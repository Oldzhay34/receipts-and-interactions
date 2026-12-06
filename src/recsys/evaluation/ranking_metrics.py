"""Top-k ranking metrics and the test-set guard of the temporal (per-user) split (P3).

Metrics, binary relevance, one ranked list and one set of relevant items per user:

* ``Precision@k`` = |relevant in top k| / k
* ``Recall@k``    = |relevant in top k| / |relevant|
* ``NDCG@k``      = DCG@k / IDCG@k with ``DCG@k = sum_{i<=k} rel_i / log2(i + 1)``

The table functions average over users (every user counts once, whatever the length of his list).
A user without any relevant item is left out of the averages (the metrics are undefined for him);
callers report how many were left out.

Test-set guard. The 1.10 guard (:mod:`recsys.evaluation.metrics`) checks RECIPES of the grouped
split. The temporal split holds out (user, recipe) INTERACTIONS: the same recipe can be in one
user's test set and another user's train set. :class:`HeldOutInteractions` holds the test pairs;
:func:`check_ranking_split` refuses test pairs under any other split name, and a ``"test"``
evaluation needs ``allow_test=True`` and must consist of test pairs only.
"""

from __future__ import annotations

from collections.abc import Iterable, Mapping, Sequence
from dataclasses import dataclass
from typing import Any

import numpy as np
import pandas as pd

from recsys.evaluation.metrics import TestSetAccessError

RANKING_SPLITS: frozenset[str] = frozenset({"val", "test"})


# --------------------------------------------------------------------------- per-user metrics


def _check_k(k: int) -> None:
    if k < 1:
        raise ValueError(f"k must be >= 1, got {k}")


def hits_at_k(ranked: Sequence[Any], relevant: Iterable[Any], k: int) -> int:
    """Number of relevant items among the first ``k`` of ``ranked``."""
    _check_k(k)
    rel = set(relevant)
    return sum(1 for item in list(ranked)[:k] if item in rel)


def precision_at_k(ranked: Sequence[Any], relevant: Iterable[Any], k: int) -> float:
    """|relevant in top k| / k (a list shorter than k counts its missing places as misses)."""
    return hits_at_k(ranked, relevant, k) / k


def recall_at_k(ranked: Sequence[Any], relevant: Iterable[Any], k: int) -> float:
    """|relevant in top k| / |relevant|.

    Raises:
        ValueError: ``relevant`` is empty (recall is undefined).
    """
    rel = set(relevant)
    if not rel:
        raise ValueError("recall@k is undefined without relevant items")
    return hits_at_k(ranked, rel, k) / len(rel)


def ndcg_at_k(ranked: Sequence[Any], relevant: Iterable[Any], k: int) -> float:
    """Binary-relevance NDCG@k; the ideal list puts all relevant items first.

    Raises:
        ValueError: ``relevant`` is empty (NDCG is undefined).
    """
    _check_k(k)
    rel = set(relevant)
    if not rel:
        raise ValueError("NDCG@k is undefined without relevant items")
    gains = np.array([1.0 if item in rel else 0.0 for item in list(ranked)[:k]])
    discounts = 1.0 / np.log2(np.arange(2, k + 2))
    dcg = float((gains * discounts[: len(gains)]).sum())
    idcg = float(discounts[: min(len(rel), k)].sum())
    return dcg / idcg


# --------------------------------------------------------------------------- tables


def per_user_metrics(
    rankings: Mapping[Any, Sequence[Any]],
    relevant: Mapping[Any, Iterable[Any]],
    ks: Sequence[int],
) -> pd.DataFrame:
    """Precision / recall / NDCG at every k for every user with at least one relevant item.

    Args:
        rankings: user -> ranked item ids (best first). A user without a ranking gets an empty one.
        relevant: user -> relevant item ids.
        ks: Cut-offs.

    Returns:
        Columns user_id, k, precision, recall, ndcg, hit (relevant item in the top k); sorted by
        user_id, k.
    """
    rows = []
    for user in sorted(relevant):
        rel = set(relevant[user])
        if not rel:
            continue
        ranked = list(rankings.get(user, ()))
        for k in sorted({int(x) for x in ks}):
            h = hits_at_k(ranked, rel, k)
            rows.append(
                {
                    "user_id": user,
                    "k": k,
                    "precision": h / k,
                    "recall": h / len(rel),
                    "ndcg": ndcg_at_k(ranked, rel, k),
                    "hit": h > 0,
                }
            )
    out = pd.DataFrame(rows, columns=["user_id", "k", "precision", "recall", "ndcg", "hit"])
    out["k"] = out["k"].astype("int64")
    out["hit"] = out["hit"].astype(bool)
    return out


def summarize_metrics(per_user: pd.DataFrame, system: str, split: str) -> pd.DataFrame:
    """Mean of the per-user metrics at every k (each user weighs the same).

    Returns:
        Columns system, split, k, n_users, precision, recall, ndcg, hit_rate.
    """
    if per_user.empty:
        raise ValueError(f"{system}: no user with a relevant item to evaluate")
    g = per_user.groupby("k", sort=True)
    out = pd.DataFrame(
        {
            "system": system,
            "split": split,
            "k": g.size().index.to_numpy(dtype="int64"),
            "n_users": g["user_id"].nunique().to_numpy(dtype="int64"),
            "precision": g["precision"].mean().to_numpy(dtype="float64"),
            "recall": g["recall"].mean().to_numpy(dtype="float64"),
            "ndcg": g["ndcg"].mean().to_numpy(dtype="float64"),
            "hit_rate": g["hit"].mean().to_numpy(dtype="float64"),
        }
    )
    return out.reset_index(drop=True)


# --------------------------------------------------------------------------- test-set guard


@dataclass(frozen=True)
class HeldOutInteractions:
    """(user_id, recipe_id) pairs of the temporal TEST split."""

    pairs: frozenset[tuple[int, int]]

    @classmethod
    def from_frame(
        cls, test: pd.DataFrame, user_col: str = "user_id", item_col: str = "recipe_id"
    ) -> HeldOutInteractions:
        """From the temporal test interactions (or any table with the two id columns)."""
        missing = [c for c in (user_col, item_col) if c not in test.columns]
        if missing:
            raise KeyError(f"table has no {missing} column(s)")
        users = test[user_col].to_numpy(dtype=np.int64)
        items = test[item_col].to_numpy(dtype=np.int64)
        return cls(frozenset(zip(users.tolist(), items.tolist(), strict=True)))

    def overlap(self, pairs: Iterable[tuple[Any, Any]]) -> int:
        """Number of distinct ``pairs`` that are test interactions."""
        return len(self.pairs.intersection((int(u), int(i)) for u, i in pairs))


def check_ranking_split(
    split: str,
    pairs: Iterable[tuple[Any, Any]],
    held_out: HeldOutInteractions,
    allow_test: bool = False,
) -> None:
    """Raise unless the (user, relevant recipe) ``pairs`` may be evaluated as ``split``.

    Raises:
        ValueError: unknown split name.
        TestSetAccessError: test pairs under another split name; ``"test"`` without
            ``allow_test=True``; a ``"test"`` evaluation that contains non-test pairs.
    """
    if split not in RANKING_SPLITS:
        raise ValueError(f"unknown split {split!r}; expected one of {sorted(RANKING_SPLITS)}")
    distinct = {(int(u), int(i)) for u, i in pairs}
    n_test = held_out.overlap(distinct)
    if split != "test":
        if n_test:
            raise TestSetAccessError(
                f"{n_test} of the {len(distinct)} evaluated (user, recipe) pairs are temporal "
                f"test interactions, but split={split!r}"
            )
        return
    if not allow_test:
        raise TestSetAccessError(
            "the temporal test set is reserved for the single final comparison (allow_test=True)"
        )
    if n_test != len(distinct):
        raise TestSetAccessError(
            f"split='test' but {len(distinct) - n_test} of the {len(distinct)} evaluated pairs "
            "are not temporal test interactions"
        )


def evaluate_rankings(
    rankings: Mapping[Any, Sequence[Any]],
    relevant: Mapping[Any, Iterable[Any]],
    ks: Sequence[int],
    system: str,
    split: str,
    held_out: HeldOutInteractions,
    allow_test: bool = False,
) -> tuple[pd.DataFrame, pd.DataFrame]:
    """Guarded evaluation of one system: ``(summary, per_user)`` tables.

    The guard runs on the RELEVANT pairs (the held-out interactions being predicted).
    """
    pairs = [(u, i) for u, items in relevant.items() for i in items]
    check_ranking_split(split, pairs, held_out, allow_test)
    per_user = per_user_metrics(rankings, relevant, ks)
    return summarize_metrics(per_user, system, split), per_user


__all__ = [
    "RANKING_SPLITS",
    "HeldOutInteractions",
    "check_ranking_split",
    "evaluate_rankings",
    "hits_at_k",
    "ndcg_at_k",
    "per_user_metrics",
    "precision_at_k",
    "recall_at_k",
    "summarize_metrics",
]
