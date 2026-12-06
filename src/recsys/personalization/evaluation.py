"""Personalised vs non-personalised ranking on the temporal user split (P3, task 4).

Protocol (one evaluated split ``s`` = ``"val"`` or, once, ``"test"``):

1. History = the interactions BEFORE ``s`` in the 1.9 temporal split: ``train`` for ``val``,
   ``train + val`` for ``test``. The inner recommender's known ratings, the Bayesian ratings,
   popularity and the user profiles are all fitted on the history only (4.1); the per-user order
   history -> ``s`` is checked (:func:`recsys.contracts.assert_temporal_order`).
2. Relevant items of a user = his ``s`` interactions with rating >= ``relevant_min_rating``
   whose recipe has ingredients in the catalogue. Users without one are not evaluated (counted).
3. Query = ``query_size`` ingredients drawn (seeded per user) from the user's latest relevant
   recipe: the user types some ingredients he has. Both systems get the same query and the same
   candidate pool (the ``candidate_pool`` best inner results by hybrid score); recipes in the
   user's history are removed from both rankings.
4. Non-personalised ranking = :class:`~recsys.ranking.score.ScoredRecommender`; personalised =
   :class:`~recsys.personalization.recommender.PersonalizedRecommender` re-ranking that pool
   (profile users) or adding popularity (cold-start users).
5. Precision@k, Recall@k, NDCG@k (:mod:`recsys.evaluation.ranking_metrics`), guarded: the
   relevant (user, recipe) pairs of a ``val`` run must not be temporal test interactions; the
   ``test`` run needs ``allow_test=True``, may run only once per store and is logged.
"""

from __future__ import annotations

import copy
import json
import logging
from collections.abc import Mapping, Sequence
from dataclasses import dataclass, field
from datetime import UTC, datetime
from typing import Any

import numpy as np
import pandas as pd

from recsys.contracts import assert_temporal_order
from recsys.evaluation.ranking_metrics import (
    HeldOutInteractions,
    evaluate_rankings,
    summarize_metrics,
)
from recsys.interfaces import Recommender, SplitResult
from recsys.personalization.features import ItemFeatures
from recsys.personalization.plots import plot_ranking_comparison
from recsys.personalization.profile import ProfileSet, UserProfileBuilder
from recsys.personalization.recommender import PersonalizedRecommender
from recsys.ranking.score import BayesianRating, HybridScorer, Popularity, ScoredRecommender

logger = logging.getLogger(__name__)

#: Stage of every P3 artefact (config ``stages``).
STAGE = "personalization"
SYSTEMS: tuple[str, ...] = ("not_personalized", "personalized")


# --------------------------------------------------------------------------- config


@dataclass(frozen=True)
class PersonalizationConfig:
    """The ``personalization`` config block, checked."""

    alpha: float
    bayes_m: float
    rating_min: float
    rating_max: float
    candidate_pool: int
    rating_weights: dict[int, float]
    tag_min_count: int
    tag_max_df: float
    beta: float
    gamma: float
    tag_weight: float
    ks: tuple[int, ...]
    relevant_min_rating: int
    query_size: int
    max_users: int | None
    raw: dict[str, Any] = field(default_factory=dict, compare=False)

    @classmethod
    def from_mapping(cls, block: Mapping[str, Any]) -> PersonalizationConfig:
        s, p, r, e = (block[k] for k in ("score", "profile", "recommender", "evaluation"))
        ks = tuple(sorted({int(k) for k in e["ks"]}))
        if not ks or ks[0] < 1:
            raise ValueError("evaluation.ks needs cut-offs >= 1")
        if int(s["candidate_pool"]) < ks[-1]:
            raise ValueError("score.candidate_pool must be >= the largest evaluation k")
        if int(e["query_size"]) < 1:
            raise ValueError("evaluation.query_size must be >= 1")
        max_users = e.get("max_users")
        return cls(
            alpha=float(s["alpha"]),
            bayes_m=float(s["bayes_m"]),
            rating_min=float(s["rating_min"]),
            rating_max=float(s["rating_max"]),
            candidate_pool=int(s["candidate_pool"]),
            rating_weights={int(k): float(v) for k, v in p["rating_weights"].items()},
            tag_min_count=int(p["tag_min_count"]),
            tag_max_df=float(p["tag_max_df"]),
            beta=float(r["beta"]),
            gamma=float(r["gamma"]),
            tag_weight=float(r["tag_weight"]),
            ks=ks,
            relevant_min_rating=int(e["relevant_min_rating"]),
            query_size=int(e["query_size"]),
            max_users=None if max_users is None else int(max_users),
            raw=json.loads(json.dumps(dict(block), default=str)),
        )


# --------------------------------------------------------------------------- systems


@dataclass
class Systems:
    """Everything fitted on one history."""

    scored: ScoredRecommender
    personalized: PersonalizedRecommender
    profiles: ProfileSet
    builder: UserProfileBuilder


def build_systems(
    inner: Recommender,
    catalogue: pd.DataFrame,
    history: pd.DataFrame,
    items: ItemFeatures,
    pcfg: PersonalizationConfig,
    **inner_fit_kwargs: Any,
) -> Systems:
    """Fit a COPY of ``inner`` (unfitted) and all P3 parts on ``history`` (the past only).

    ``inner_fit_kwargs`` go to ``inner.fit`` (e.g. ``ingredient_matrix=`` for
    :class:`recsys.models.knn.KNNRecipeRecommender`).
    """
    scored = ScoredRecommender(
        copy.deepcopy(inner),
        BayesianRating(pcfg.bayes_m),
        HybridScorer(pcfg.alpha, pcfg.rating_min, pcfg.rating_max),
        pcfg.candidate_pool,
    ).fit(catalogue, history, **inner_fit_kwargs)
    builder = UserProfileBuilder(items, pcfg.rating_weights)
    profiles = builder.build(history)
    personalized = PersonalizedRecommender(
        scored,
        profiles,
        items,
        Popularity().fit(history),
        pcfg.beta,
        pcfg.gamma,
        pcfg.tag_weight,
        pcfg.candidate_pool,
    )
    return Systems(scored, personalized, profiles, builder)


# --------------------------------------------------------------------------- cases


def history_and_target(temporal: SplitResult, split: str) -> tuple[pd.DataFrame, pd.DataFrame]:
    """``(history, target)`` interactions of an evaluated split, in temporal order per user."""
    if split == "val":
        history, target = temporal.train, temporal.val
    elif split == "test":
        history, target = pd.concat([temporal.train, temporal.val]), temporal.test
    else:
        raise ValueError(f"split must be 'val' or 'test', got {split!r}")
    assert_temporal_order({"history": history, "target": target})
    return history, target


def evaluation_cases(
    target: pd.DataFrame,
    catalogue: pd.DataFrame,
    pcfg: PersonalizationConfig,
    random_state: int,
    ingredient_col: str = "ingredients_filtered",
) -> tuple[pd.DataFrame, dict[str, int]]:
    """One case per evaluated user: relevant recipes and the query.

    Returns:
        ``(cases, counts)``. Cases columns: user_id, query_recipe_id, query (", "-joined, for
        display), query_items (list), relevant (list of recipe ids). Counts: users in the
        target split, users with a relevant recipe, evaluated users.
    """
    ings = catalogue.set_index("id")[ingredient_col]
    has_ings = target["recipe_id"].map(lambda i: len(ings.get(i, ())) > 0)
    rel = target[(target["rating"] >= pcfg.relevant_min_rating) & has_ings.to_numpy()]
    rel = rel.sort_values(["user_id", "date", "recipe_id"], kind="mergesort")
    users = np.sort(rel["user_id"].unique())
    counts = {
        "n_target_users": int(target["user_id"].nunique()),
        "n_users_with_relevant": int(len(users)),
    }
    if pcfg.max_users is not None and len(users) > pcfg.max_users:
        rng = np.random.default_rng(random_state)
        users = np.sort(rng.choice(users, size=pcfg.max_users, replace=False))
    rel = rel[rel["user_id"].isin(users)]
    rows = []
    for user, g in rel.groupby("user_id", sort=True):
        query_recipe = int(g["recipe_id"].iloc[-1])  # latest relevant (then highest id)
        pool = sorted(set(ings.loc[query_recipe]))
        rng = np.random.default_rng([random_state, int(user)])
        size = min(pcfg.query_size, len(pool))
        query = sorted(rng.choice(pool, size=size, replace=False).tolist())
        rows.append(
            {
                "user_id": int(user),
                "query_recipe_id": query_recipe,
                "query": ", ".join(query),
                "query_items": query,
                "relevant": sorted(int(x) for x in g["recipe_id"].unique()),
            }
        )
    counts["n_evaluated_users"] = len(rows)
    cases = pd.DataFrame(
        rows, columns=["user_id", "query_recipe_id", "query", "query_items", "relevant"]
    )
    return cases, counts


# --------------------------------------------------------------------------- comparison


@dataclass
class ComparisonResult:
    split: str
    summary: pd.DataFrame  # system, split, k, n_users, precision, recall, ndcg, hit_rate
    summary_by_mode: pd.DataFrame  # + mode (personalized / cold_start users)
    per_user: pd.DataFrame  # system, mode, user_id, k, precision, recall, ndcg, hit
    cases: pd.DataFrame  # user_id, query_recipe_id, query, n_relevant, mode, n_candidates
    counts: dict[str, int]


def rank_cases(
    systems: Systems,
    cases: pd.DataFrame,
    history: pd.DataFrame,
    max_k: int,
) -> tuple[dict[str, dict[int, list[int]]], dict[int, str], dict[int, int]]:
    """Rankings of both systems for every case, history recipes removed.

    Both rankings come from ONE candidate pool per user (the scored recommender's best
    ``candidate_pool``), so they differ only by the personalised re-ranking.
    """
    seen = history.groupby("user_id")["recipe_id"].agg(lambda s: set(s.tolist()))
    pool_k = systems.scored.candidate_pool
    rankings: dict[str, dict[int, list[int]]] = {s: {} for s in SYSTEMS}
    modes: dict[int, str] = {}
    n_candidates: dict[int, int] = {}
    for user, query in zip(cases["user_id"], cases["query_items"], strict=True):
        user = int(user)
        pool = systems.scored.recommend(list(query), k=pool_k)
        excluded = seen.get(user, set())
        pool = [r for r in pool if r.recipe_id not in excluded]
        n_candidates[user] = len(pool)
        modes[user] = systems.personalized.mode(user)
        rankings["not_personalized"][user] = [r.recipe_id for r in pool[:max_k]]
        personal = systems.personalized.rerank(pool, user)
        rankings["personalized"][user] = [r.recipe_id for r in personal[:max_k]]
    return rankings, modes, n_candidates


def compare(
    systems: Systems,
    temporal: SplitResult,
    catalogue: pd.DataFrame,
    pcfg: PersonalizationConfig,
    split: str,
    random_state: int,
    allow_test: bool = False,
) -> ComparisonResult:
    """Personalised vs non-personalised ranking metrics on ``split`` (see module docstring).

    ``systems`` must be fitted on :func:`history_and_target` ``(temporal, split)[0]``.
    """
    history, target = history_and_target(temporal, split)
    cases, counts = evaluation_cases(target, catalogue, pcfg, random_state)
    if cases.empty:
        raise ValueError(f"no user of the {split} split has a relevant recipe to evaluate")
    relevant = dict(zip(cases["user_id"].astype(int), cases["relevant"], strict=True))
    held_out = HeldOutInteractions.from_frame(temporal.test)
    rankings, modes, n_cand = rank_cases(systems, cases, history, max(pcfg.ks))

    summaries, per_users = [], []
    for system in SYSTEMS:
        summary, per_user = evaluate_rankings(
            rankings[system], relevant, pcfg.ks, system, split, held_out, allow_test
        )
        per_user.insert(0, "system", system)
        per_user.insert(1, "mode", per_user["user_id"].map(modes))
        summaries.append(summary)
        per_users.append(per_user)
    per_user_all = pd.concat(per_users, ignore_index=True)
    by_mode = []
    for (system, mode), g in per_user_all.groupby(["system", "mode"], sort=True):
        s = summarize_metrics(g.drop(columns=["system", "mode"]), str(system), split)
        s.insert(1, "mode", str(mode))
        by_mode.append(s)
    cases_out = cases.drop(columns=["relevant", "query_items"]).assign(
        n_relevant=cases["relevant"].map(len).astype("int64"),
        mode=cases["user_id"].map(modes),
        n_candidates=cases["user_id"].map(n_cand).astype("int64"),
    )
    counts = counts | {
        "n_personalized_users": int(sum(m == "personalized" for m in modes.values())),
        "n_cold_start_users": int(sum(m == "cold_start" for m in modes.values())),
    }
    return ComparisonResult(
        split,
        pd.concat(summaries, ignore_index=True),
        pd.concat(by_mode, ignore_index=True),
        per_user_all,
        cases_out,
        counts,
    )


# --------------------------------------------------------------------------- the test run


def previous_test_runs(store: Any) -> list[str]:
    """``personalization`` versions that record a temporal test comparison (started or done)."""
    found = []
    for v in store.versions(STAGE):
        path = store.stage_dir(STAGE) / v / "manifest.json"
        if path.is_file():
            params = json.loads(path.read_text(encoding="utf-8")).get("params", {})
            if params.get("kind") in ("final_test", "final_test_started"):
                found.append(v)
    return found


def final_test_comparison(
    store: Any,
    systems: Systems,
    temporal: SplitResult,
    catalogue: pd.DataFrame,
    pcfg: PersonalizationConfig,
    random_state: int,
    inputs: Sequence[Any],
    schemas: Mapping[str, Any],
    *,
    allow_test: bool = False,
) -> tuple[ComparisonResult, Any]:
    """The single temporal TEST comparison, recorded in the store.

    Before anything is scored, a ``final_test_started`` version is written (so a crash or a
    failed save later still counts as "test used"); the results follow as a ``final_test``
    version.

    Returns:
        ``(result, saved results artifact)``.

    Raises:
        TestSetAccessError: ``allow_test`` is not set, or the store already records a test run.
    """
    from recsys.evaluation.metrics import TestSetAccessError

    if not allow_test:
        raise TestSetAccessError("final_test_comparison needs allow_test=True")
    previous = previous_test_runs(store)
    if previous:
        raise TestSetAccessError(
            f"the temporal test set was already evaluated ({STAGE}/{previous[0]}); it is used once"
        )
    started = datetime.now(UTC).isoformat(timespec="seconds")
    log = {"event": "temporal test comparison", "started_utc": started, "allow_test": True}
    marker = store.save(
        STAGE, {"test_log": log}, inputs=inputs, params={"kind": "final_test_started", **log}
    )
    logger.warning("temporal test set UNLOCKED once (%s/%s)", STAGE, marker.version)
    result = compare(systems, temporal, catalogue, pcfg, "test", random_state, allow_test=True)
    log = log | {
        "finished_utc": datetime.now(UTC).isoformat(timespec="seconds"),
        "marker_version": marker.version,
        "counts": dict(result.counts),
    }
    objects = result_objects(result, "test") | {
        "test_log": log,
        "fig_test_comparison": plot_ranking_comparison(result.summary),
    }
    saved = store.save(
        STAGE,
        objects,
        inputs=[*inputs, marker],
        params={"kind": "final_test", "test_evaluation": log, "personalization": pcfg.raw},
        schemas={k: v for k, v in schemas.items() if k in objects},
    )
    logger.warning("temporal test comparison saved: %s/%s", STAGE, saved.version)
    return result, saved


def result_objects(result: ComparisonResult, prefix: str) -> dict[str, Any]:
    """ArtifactStore objects of one comparison (names start with ``prefix``)."""
    return {
        f"{prefix}_summary": result.summary,
        f"{prefix}_summary_by_mode": result.summary_by_mode,
        f"{prefix}_per_user": result.per_user,
        f"{prefix}_cases": result.cases,
        f"{prefix}_counts": dict(result.counts),
    }


__all__ = [
    "STAGE",
    "SYSTEMS",
    "ComparisonResult",
    "PersonalizationConfig",
    "Systems",
    "build_systems",
    "compare",
    "evaluation_cases",
    "final_test_comparison",
    "history_and_target",
    "previous_test_runs",
    "rank_cases",
    "result_objects",
]
