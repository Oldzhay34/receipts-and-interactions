"""Schemas of the ``personalization`` stage tables (P3), checked by ArtifactStore.save.

Kept next to the code that produces the tables (P3 does not write ``recsys.contracts``); they use
the same :class:`~recsys.contracts.Schema` / :class:`~recsys.contracts.Column` contract.
"""

from __future__ import annotations

from collections.abc import Mapping

from recsys.contracts import Column, Schema

_SYSTEMS = frozenset({"not_personalized", "personalized"})
_USER_MODES = frozenset({"personalized", "cold_start"})
_RATE = {"min": 0.0, "max": 1.0}

RATING_TABLE_SCHEMA = Schema(
    "personalization_rating_table",
    {
        "recipe_id": Column("int", nullable=False, unique=True),
        "avg_rating": Column("float", nullable=False, min=1.0, max=5.0),
        "n_ratings": Column("int", nullable=False, min=1),
        "bayes_rating": Column("float", nullable=False, min=1.0, max=5.0),
    },
    min_rows=1,
)

TAG_VOCAB_SCHEMA = Schema(
    "personalization_tag_vocab",
    {
        "tag": Column("str", nullable=False, unique=True),
        "n_recipes": Column("int", nullable=False, min=1),
        "share": Column("float", nullable=False, min=0.0, max=1.0),
    },
)

PROFILE_INDEX_SCHEMA = Schema(
    "personalization_profile_index",
    {
        "user_id": Column("int", nullable=False, unique=True),
        "row": Column("int", nullable=False, unique=True, min=0),
        "weight_sum": Column("float", nullable=False, min=0.0),
        "n_items": Column("int", nullable=False, min=1),
        "last_date": Column("datetime"),
    },
)


def comparison_schemas(prefix: str, split: str) -> dict[str, Schema]:
    """Schemas of the tables of one comparison (:func:`recsys.personalization.evaluation.
    result_objects`), with ``split`` as the only allowed split."""
    only = frozenset({split})
    summary = Schema(
        f"personalization_{split}_summary",
        {
            "system": Column("str", nullable=False, allowed=_SYSTEMS),
            "split": Column("str", nullable=False, allowed=only),
            "k": Column("int", nullable=False, min=1),
            "n_users": Column("int", nullable=False, min=1),
            "precision": Column("float", nullable=False, **_RATE),
            "recall": Column("float", nullable=False, **_RATE),
            "ndcg": Column("float", nullable=False, **_RATE),
            "hit_rate": Column("float", nullable=False, **_RATE),
        },
        unique_together=(("system", "k"),),
        min_rows=1,
    )
    by_mode = summary.derive(
        f"personalization_{split}_summary_by_mode",
        add={"mode": Column("str", nullable=False, allowed=_USER_MODES)},
        unique_together=(("system", "mode", "k"),),
    )
    per_user = Schema(
        f"personalization_{split}_per_user",
        {
            "system": Column("str", nullable=False, allowed=_SYSTEMS),
            "mode": Column("str", nullable=False, allowed=_USER_MODES),
            "user_id": Column("int", nullable=False),
            "k": Column("int", nullable=False, min=1),
            "precision": Column("float", nullable=False, **_RATE),
            "recall": Column("float", nullable=False, **_RATE),
            "ndcg": Column("float", nullable=False, **_RATE),
            "hit": Column("bool", nullable=False),
        },
        unique_together=(("system", "user_id", "k"),),
        min_rows=1,
    )
    cases = Schema(
        f"personalization_{split}_cases",
        {
            "user_id": Column("int", nullable=False, unique=True),
            "query_recipe_id": Column("int", nullable=False),
            "query": Column("str", nullable=False),
            "n_relevant": Column("int", nullable=False, min=1),
            "mode": Column("str", nullable=False, allowed=_USER_MODES),
            "n_candidates": Column("int", nullable=False, min=0),
        },
        min_rows=1,
    )
    return {
        f"{prefix}_summary": summary,
        f"{prefix}_summary_by_mode": by_mode,
        f"{prefix}_per_user": per_user,
        f"{prefix}_cases": cases,
    }


#: object name -> schema of the model version (profiles, ratings, parameters, val comparison).
PERSONALIZATION_MODEL_SCHEMA: Mapping[str, Schema] = {
    "rating_table": RATING_TABLE_SCHEMA,
    "tag_vocab": TAG_VOCAB_SCHEMA,
    "profile_index": PROFILE_INDEX_SCHEMA,
    **comparison_schemas("val", "val"),
}

#: object name -> schema of the single test version.
PERSONALIZATION_TEST_SCHEMA: Mapping[str, Schema] = comparison_schemas("test", "test")

__all__ = [
    "PERSONALIZATION_MODEL_SCHEMA",
    "PERSONALIZATION_TEST_SCHEMA",
    "PROFILE_INDEX_SCHEMA",
    "RATING_TABLE_SCHEMA",
    "TAG_VOCAB_SCHEMA",
    "comparison_schemas",
]
