"""The served recommender, assembled from the pipeline's artefacts (implements
:class:`app.services.ports.RecommenderProvider`).

Source: one ``personalization`` version of type ``model`` (P3 notebook). Its manifest holds the
P3 parameters (``params.personalization``), the inner kNN settings (``params.inner_knn``) and the
exact ``splits`` / ``loaded`` versions it was built from (``inputs``); those versions are loaded
and their manifest hashes compared, so the API never mixes artefacts of different runs.

Serving vs evaluation: the P3 artefact was fitted on the temporal TRAIN history (evaluation). The
API recommends to real users, so the known ratings, Bayesian averages and popularity are fitted
here on ALL loaded interactions (no split is evaluated by the API). The profiles of app users
come from the API database, not from the artefact (Food.com users are not app users).
"""

from __future__ import annotations

import json
import logging
import math
from collections.abc import Callable, Mapping, Sequence
from typing import Any

import numpy as np
import pandas as pd
from recsys import registry
from recsys.contracts import NUTRITION_COLUMNS
from recsys.data.targets import recipe_rating_stats
from recsys.features.ingredients import DEFAULT_MODIFIERS, normalize_ingredient
from recsys.interfaces import Recommender
from recsys.io import ArtifactStore
from recsys.io.artifact_store import MANIFEST_NAME, ArtifactError, sha256_file
from recsys.models.knn import KNNRecipeRecommender, catalogue_table, query_vectorizer_from_pipeline
from recsys.personalization.evaluation import PersonalizationConfig
from recsys.personalization.features import ItemFeatures, encode_tags
from recsys.personalization.profile import UserProfileBuilder
from recsys.personalization.recommender import PersonalizedRecommender
from recsys.ranking.score import BayesianRating, HybridScorer, Popularity, ScoredRecommender

from app.services.ports import RecipeInfo, TasteProfile

logger = logging.getLogger(__name__)

STAGE = "personalization"
MODEL_KIND = "model"
_INGREDIENT_COL = "ingredients_filtered"


# --------------------------------------------------------------------------- small helpers


def _none_if_missing(value: Any) -> Any:
    if value is None:
        return None
    try:
        return None if pd.isna(value) else value
    except (TypeError, ValueError):  # lists / arrays: not a scalar missing value
        return value


def _as_tuple(value: Any) -> tuple[str, ...]:
    if isinstance(value, (list, tuple, np.ndarray)):
        return tuple(str(x) for x in value)
    return ()


def _float_or_none(value: Any) -> float | None:
    v = _none_if_missing(value)
    if v is None:
        return None
    f = float(v)
    return None if math.isnan(f) else f


def _int_or_none(value: Any) -> int | None:
    v = _float_or_none(value)
    return None if v is None else int(v)


def line_normalizer(vectorizer: Any) -> Callable[[str], str]:
    """One ingredient line -> its name in the model, with the query vectoriser's own normaliser
    settings (so recipe lines and ``matched_ingredients`` use the same names)."""
    normalizer = getattr(vectorizer, "normalizer", None)
    modifiers = (
        getattr(normalizer, "modifiers_", None)
        or getattr(normalizer, "modifiers", None)
        or DEFAULT_MODIFIERS
    )
    return lambda text: normalize_ingredient(text, modifiers)


# --------------------------------------------------------------------------- catalogue


class FrameCatalog:
    """:class:`app.services.ports.RecipeCatalog` over the loaded recipes.

    Args:
        recipes: ``loaded/recipes`` (id, name, description, ingredients, steps, tags, n_steps,
            n_ingredients, nutrition columns).
        catalogue: Recommender catalogue (id, minutes: raw minutes or NaN if invalid,
            minutes_bin); its ids are the recipes the API serves.
        rating_stats: recipe_id, avg_rating, n_ratings (ratings > 0 of all interactions).
        normalize: One ingredient line -> the model's name for it (``ingredients_normalized``);
            None leaves that field empty.
    """

    def __init__(
        self,
        recipes: pd.DataFrame,
        catalogue: pd.DataFrame,
        rating_stats: pd.DataFrame,
        normalize: Callable[[str], str] | None = None,
    ) -> None:
        self._normalize = normalize
        cat = catalogue[["id", "minutes", "minutes_bin"]].set_index("id")
        if cat.index.has_duplicates:
            raise ValueError("catalogue ids are not unique")
        extra = [
            c
            for c in (
                "description",
                "ingredients",
                "steps",
                "tags",
                "n_steps",
                "n_ingredients",
                *NUTRITION_COLUMNS,
            )
            if c in recipes.columns
        ]
        rec = recipes.set_index("id")[["name", *extra]]
        self._table = cat.join(rec, how="left")
        stats = rating_stats.set_index("recipe_id")
        self._table["avg_rating"] = stats["avg_rating"].reindex(self._table.index)
        self._table["n_ratings"] = (
            stats["n_ratings"].reindex(self._table.index).fillna(0).astype("int64")
        )
        self.nutrition_columns = tuple(c for c in NUTRITION_COLUMNS if c in self._table.columns)
        self.minutes_bins = tuple(sorted(self._table["minutes_bin"].dropna().astype(str).unique()))

    def __contains__(self, recipe_id: object) -> bool:
        return recipe_id in self._table.index

    def __len__(self) -> int:
        return len(self._table)

    def get(self, recipe_id: int) -> RecipeInfo | None:
        if recipe_id not in self._table.index:
            return None
        row = self._table.loc[recipe_id]
        ingredients = _as_tuple(row.get("ingredients"))
        normalized = (
            tuple(self._normalize(s) for s in ingredients) if self._normalize is not None else ()
        )
        return RecipeInfo(
            recipe_id=int(recipe_id),
            name=str(_none_if_missing(row.get("name")) or ""),
            minutes=_int_or_none(row["minutes"]),
            minutes_bin=_none_if_missing(row["minutes_bin"]),
            description=_none_if_missing(row.get("description")),
            ingredients=ingredients,
            ingredients_normalized=normalized,
            steps=_as_tuple(row.get("steps")),
            tags=_as_tuple(row.get("tags")),
            n_steps=_int_or_none(row.get("n_steps")),
            n_ingredients=_int_or_none(row.get("n_ingredients")),
            nutrition={c: _float_or_none(row[c]) for c in self.nutrition_columns},
            avg_rating=_float_or_none(row["avg_rating"]),
            n_ratings=int(row["n_ratings"]),
        )


# --------------------------------------------------------------------------- vocabulary


class VocabularyIndex:
    """:class:`app.services.ports.IngredientVocabulary` over the query vectoriser's vocab.

    Suggestions: the typed text itself, then ingredients starting with it, then those with a word
    starting with it, then those containing it; inside each group the ingredients used by more
    catalogue recipes come first (then alphabetical).
    """

    def __init__(self, vectorizer: Any, recipe_counts: Sequence[int]) -> None:
        vocab = list(vectorizer.vocab)
        if len(vocab) != len(recipe_counts):
            raise ValueError("one recipe count per vocabulary entry is needed")
        self._vectorizer = vectorizer
        self._entries = sorted(
            zip(vocab, (int(c) for c in recipe_counts), strict=True), key=lambda e: (-e[1], e[0])
        )

    @staticmethod
    def _clean(text: str) -> str:
        return " ".join(text.lower().split())

    def suggest(self, prefix: str, limit: int) -> list[str]:
        q = self._clean(prefix)
        if not q or limit < 1:
            return []
        groups: tuple[list[str], list[str], list[str], list[str]] = ([], [], [], [])
        for term, _ in self._entries:
            if term == q:
                groups[0].append(term)
            elif term.startswith(q):
                groups[1].append(term)
            elif f" {q}" in f" {term}":
                groups[2].append(term)
            elif q in term:
                groups[3].append(term)
        return [t for g in groups for t in g][:limit]

    def unknown(self, ingredients: Sequence[str]) -> list[str]:
        return list(self._vectorizer.vectorize(list(ingredients))[1])


# --------------------------------------------------------------------------- provider


class ArtifactRecommenderProvider:
    """Fitted parts shared by all requests; :meth:`recommender` wraps them per request with the
    user's profile (cheap: no fitting)."""

    def __init__(
        self,
        scored: ScoredRecommender,
        items: ItemFeatures,
        popularity: Popularity,
        pcfg: PersonalizationConfig,
        catalog: FrameCatalog,
        vocabulary: VocabularyIndex,
        profile_updater: UserProfileBuilder,
        meta: Mapping[str, Any],
    ) -> None:
        self.scored = scored
        self.items = items
        self.popularity = popularity
        self.pcfg = pcfg
        self.catalog = catalog
        self.vocabulary = vocabulary
        self.profile_updater = profile_updater
        self._meta = dict(meta)

    def recommender(self, profiles: Mapping[int, TasteProfile]) -> Recommender:
        return PersonalizedRecommender(
            self.scored,
            profiles,
            self.items,
            self.popularity,
            self.pcfg.beta,
            self.pcfg.gamma,
            self.pcfg.tag_weight,
            self.pcfg.candidate_pool,
        )

    def info(self) -> Mapping[str, Any]:
        return dict(self._meta)

    # ------------------------------------------------------------------ building
    @classmethod
    def from_frames(
        cls,
        recipes: pd.DataFrame,
        interactions: pd.DataFrame,
        catalogue: pd.DataFrame,
        ingredient_matrix: Any,
        vectorizer: Any,
        tag_vocab: Sequence[str],
        pcfg: PersonalizationConfig,
        inner_knn: Mapping[str, Any],
        meta: Mapping[str, Any] | None = None,
    ) -> ArtifactRecommenderProvider:
        """Fit the serving parts on ``interactions`` (all of them when serving).

        Args:
            recipes: ``loaded/recipes``.
            interactions: user_id, recipe_id, rating (0 = no stars), date.
            catalogue: :func:`recsys.models.knn.catalogue_table` output (rows = matrix rows).
            ingredient_matrix: Catalogue ingredient matrix (``splits/ingredient_matrix``).
            vectorizer: Query vectoriser with the catalogue vocab.
            tag_vocab: Tag columns of the profiles (``personalization/tag_vocab``).
            pcfg: P3 parameters.
            inner_knn: ``metric``, ``rating_neighbors``, ``batch_size`` of the inner kNN.
        """
        inner = KNNRecipeRecommender(
            vectorizer=vectorizer,
            metric=registry.create("distance", inner_knn["metric"]),
            rating_neighbors=int(inner_knn["rating_neighbors"]),
            batch_size=int(inner_knn["batch_size"]),
        )
        scored = ScoredRecommender(
            inner,
            BayesianRating(pcfg.bayes_m),
            HybridScorer(pcfg.alpha, pcfg.rating_min, pcfg.rating_max),
            pcfg.candidate_pool,
        ).fit(catalogue, interactions, ingredient_matrix=ingredient_matrix)
        tags = recipes.set_index("id")["tags"].reindex(pd.Index(catalogue["id"])).to_list()
        vocab = list(tag_vocab)
        items = ItemFeatures(catalogue["id"], ingredient_matrix, encode_tags(tags, vocab), vocab)
        counts = np.diff(scored.inner.matrix_.tocsc().indptr)  # recipes per ingredient
        catalog = FrameCatalog(
            recipes, catalogue, recipe_rating_stats(interactions), line_normalizer(vectorizer)
        )
        info = {
            "n_catalogue_recipes": len(catalog),
            "n_interactions": int(len(interactions)),
            "personalization": pcfg.raw,
            "inner_knn": dict(inner_knn),
            **dict(meta or {}),
        }
        return cls(
            scored,
            items,
            Popularity().fit(interactions),
            pcfg,
            catalog,
            VocabularyIndex(vectorizer, counts),
            UserProfileBuilder(items, pcfg.rating_weights),
            info,
        )

    @classmethod
    def from_store(
        cls,
        store: ArtifactStore,
        version: str = "LATEST",
        on_version_mismatch: str = "error",
    ) -> ArtifactRecommenderProvider:
        """Load the ``personalization`` model version (``LATEST`` = newest of type ``model``)
        and the ``splits`` / ``loaded`` versions it was built from."""
        model_version = resolve_model_version(store, version)
        art = store.load(STAGE, model_version, names=["tag_vocab"])
        params = art.manifest.get("params", {})
        if params.get("kind") != MODEL_KIND:
            raise ArtifactError(f"{STAGE}/{model_version} is not a {MODEL_KIND!r} version")
        inputs = model_inputs(store, art.manifest)
        splits = store.load(
            "splits",
            inputs["splits"],
            names=["ingredient_matrix", "pipeline", "recipe_features"],
            on_version_mismatch=on_version_mismatch,  # type: ignore[arg-type]
        )
        loaded = store.load("loaded", inputs["loaded"], names=["recipes", "interactions"])
        catalogue = catalogue_table(splits["recipe_features"], loaded["recipes"], _INGREDIENT_COL)
        provider = cls.from_frames(
            recipes=loaded["recipes"],
            interactions=loaded["interactions"],
            catalogue=catalogue,
            ingredient_matrix=splits["ingredient_matrix"],
            vectorizer=query_vectorizer_from_pipeline(splits["pipeline"]),
            tag_vocab=art["tag_vocab"]["tag"].astype(str).to_list(),
            pcfg=PersonalizationConfig.from_mapping(params["personalization"]),
            inner_knn=params["inner_knn"],
            meta={
                "personalization_version": model_version,
                "splits_version": splits.version,
                "loaded_version": loaded.version,
            },
        )
        logger.info("recommender loaded: %s", provider.info())
        return provider


def model_inputs(store: ArtifactStore, manifest: Mapping[str, Any]) -> dict[str, str]:
    """``{"splits": version, "loaded": version}`` recorded by a model version, after checking
    that those versions still have the manifest the model was built from.

    Raises:
        ArtifactError: an input is not recorded, or its manifest changed since.
    """
    refs = {r["stage"]: r for r in manifest.get("inputs", []) if isinstance(r, Mapping)}
    missing = {"splits", "loaded"} - set(refs)
    if missing:
        raise ArtifactError(f"the model version does not record inputs {sorted(missing)}")
    for stage in ("splits", "loaded"):
        ref = refs[stage]
        path = store.stage_dir(stage) / ref["version"] / MANIFEST_NAME
        if not path.is_file():
            raise ArtifactError(f"{stage}/{ref['version']} (model input) does not exist")
        if ref.get("manifest_sha256") and sha256_file(path) != ref["manifest_sha256"]:
            raise ArtifactError(f"{stage}/{ref['version']} changed after the model was built")
    return {stage: str(refs[stage]["version"]) for stage in ("splits", "loaded")}


def resolve_model_version(store: ArtifactStore, version: str = "LATEST") -> str:
    """``version`` itself, or for ``LATEST`` the newest ``personalization`` version of type
    ``model`` (the test comparison is saved after it and is not a servable model)."""
    if version != "LATEST":
        return version

    for v in reversed(store.versions(STAGE)):
        path = store.stage_dir(STAGE) / v / MANIFEST_NAME
        if path.is_file():
            kind = json.loads(path.read_text(encoding="utf-8")).get("params", {}).get("kind")
            if kind == MODEL_KIND:
                return v
    raise ArtifactError(f"no {STAGE!r} version of kind {MODEL_KIND!r} under {store.root}")


__all__ = [
    "ArtifactRecommenderProvider",
    "FrameCatalog",
    "VocabularyIndex",
    "resolve_model_version",
]
