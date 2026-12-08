"""A tiny, hand-made catalogue served by the REAL recommender stack
(:class:`app.ml.artifact_provider.ArtifactRecommenderProvider.from_frames`): ingredient kNN ->
hybrid score -> personalisation, the same classes the API serves from the artefacts."""

from __future__ import annotations

from typing import Any

import numpy as np
import pandas as pd
from app.ml.artifact_provider import ArtifactRecommenderProvider
from recsys.contracts import NUTRITION_COLUMNS
from recsys.features.ingredients import IngredientNormalizer, QueryVectorizer
from recsys.personalization.evaluation import PersonalizationConfig
from scipy import sparse

# id, name, minutes, minutes_bin, ingredients, tags
RECIPES: list[tuple[int, str, int, str, list[str], list[str]]] = [
    (
        101,
        "lemon garlic chicken",
        30,
        "medium",
        ["chicken", "garlic", "lemon"],
        ["dinner", "poultry"],
    ),
    (102, "garlic chicken", 20, "quick", ["chicken", "garlic", "salt"], ["dinner", "poultry"]),
    (103, "chicken soup", 90, "long", ["chicken", "onion", "carrot", "salt"], ["soup", "poultry"]),
    (104, "lemon cake", 60, "long", ["flour", "sugar", "butter", "lemon"], ["dessert", "baking"]),
    (105, "butter cookies", 25, "quick", ["flour", "sugar", "butter"], ["dessert", "baking"]),
    (106, "garlic bread", 15, "quick", ["bread", "garlic", "butter"], ["side", "baking"]),
    (107, "onion soup", 70, "long", ["onion", "butter", "bread", "salt"], ["soup", "side"]),
    (
        108,
        "lemon chicken salad",
        10,
        "quick",
        ["chicken", "lemon", "lettuce"],
        ["salad", "poultry"],
    ),
]
# user_id, recipe_id, rating (0 = review without stars), day
INTERACTIONS: list[tuple[int, int, int, int]] = [
    (1, 101, 5, 1),
    (1, 102, 4, 2),
    (2, 101, 4, 3),
    (2, 104, 5, 4),
    (3, 105, 5, 5),
    (3, 104, 4, 6),
    (4, 103, 3, 7),
    (4, 106, 5, 8),
    (5, 107, 2, 9),
    (5, 102, 0, 10),
    (6, 108, 5, 11),
    (6, 101, 5, 12),
]

PCFG_BLOCK: dict[str, Any] = {
    "score": {"alpha": 0.7, "bayes_m": 2, "rating_min": 1, "rating_max": 5, "candidate_pool": 8},
    "profile": {"rating_weights": {4: 1.0, 5: 2.0}, "tag_min_count": 1, "tag_max_df": 1.0},
    "recommender": {"beta": 0.5, "gamma": 0.2, "tag_weight": 0.3},
    "evaluation": {"ks": [5], "relevant_min_rating": 4, "query_size": 2, "max_users": None},
}
INNER_KNN = {"metric": "jaccard", "rating_neighbors": 2, "batch_size": 64}


def frames() -> dict[str, Any]:
    normalizer = IngredientNormalizer().fit(None)
    lists = [normalizer.normalize_list(r[4]) for r in RECIPES]
    vocab = sorted({i for lst in lists for i in lst})
    col = {v: j for j, v in enumerate(vocab)}
    rows = [r for r, lst in enumerate(lists) for _ in lst]
    cols = [col[i] for lst in lists for i in lst]
    matrix = sparse.csr_matrix(
        (np.ones(len(rows), dtype=np.float32), (rows, cols)), shape=(len(RECIPES), len(vocab))
    )
    recipes = pd.DataFrame(
        {
            "id": [r[0] for r in RECIPES],
            "name": [r[1] for r in RECIPES],
            "minutes": [r[2] for r in RECIPES],
            "description": [f"a recipe for {r[1]}" for r in RECIPES],
            "ingredients": [list(r[4]) for r in RECIPES],
            "steps": [["prepare", "cook"] for _ in RECIPES],
            "tags": [list(r[5]) for r in RECIPES],
            "n_steps": [2] * len(RECIPES),
            "n_ingredients": [len(r[4]) for r in RECIPES],
            **{c: [float(i + 1) for i in range(len(RECIPES))] for c in NUTRITION_COLUMNS},
        }
    )
    catalogue = pd.DataFrame(
        {
            "id": recipes["id"],
            "name": recipes["name"],
            "minutes": recipes["minutes"].astype("float64"),
            "minutes_bin": [r[3] for r in RECIPES],
            "ingredients_filtered": lists,
        }
    )
    interactions = pd.DataFrame(
        {
            "user_id": [x[0] for x in INTERACTIONS],
            "recipe_id": [x[1] for x in INTERACTIONS],
            "rating": [x[2] for x in INTERACTIONS],
            "date": [pd.Timestamp("2020-01-01") + pd.Timedelta(days=x[3]) for x in INTERACTIONS],
        }
    )
    return {
        "recipes": recipes,
        "interactions": interactions,
        "catalogue": catalogue,
        "ingredient_matrix": matrix,
        "vectorizer": QueryVectorizer(normalizer=normalizer, vocab=vocab),
        "tag_vocab": sorted({t for r in RECIPES for t in r[5]}),
    }


def make_provider(**overrides: Any) -> ArtifactRecommenderProvider:
    f = frames() | overrides
    return ArtifactRecommenderProvider.from_frames(
        **f,
        pcfg=PersonalizationConfig.from_mapping(PCFG_BLOCK),
        inner_knn=INNER_KNN,
        meta={"source": "tests"},
    )
