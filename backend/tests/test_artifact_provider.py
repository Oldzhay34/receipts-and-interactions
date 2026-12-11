"""Loading the served model from the ArtifactStore (app.ml.artifact_provider)."""

from __future__ import annotations

import os
from pathlib import Path

import pandas as pd
import pytest
from app.ml.artifact_provider import (
    STAGE,
    FrameCatalog,
    VocabularyIndex,
    line_normalizer,
    model_inputs,
    resolve_model_version,
)
from recsys.io import ArtifactStore
from recsys.io.artifact_store import MANIFEST_NAME, ArtifactError

from tests.ml_fixtures import frames, make_provider


def _store(tmp_path: Path) -> tuple[ArtifactStore, dict]:
    store = ArtifactStore(tmp_path / "outputs")
    splits = store.save("splits", {"t": pd.DataFrame({"a": [1]})})
    loaded = store.save("loaded", {"t": pd.DataFrame({"a": [2]})})
    tags = {"tag_vocab": pd.DataFrame({"tag": ["dinner"]})}
    store.save(STAGE, tags, inputs=[splits, loaded], params={"kind": "model"})  # v1
    model = store.save(STAGE, tags, inputs=[splits, loaded], params={"kind": "model"})  # v2
    store.save(STAGE, {"test_log": {"x": 1}}, inputs=[model], params={"kind": "final_test"})
    return store, {"splits": splits, "loaded": loaded, "model": model}


def test_latest_skips_the_test_comparison(tmp_path: Path) -> None:
    store, _ = _store(tmp_path)
    assert store.latest(STAGE) == "v3"  # the final_test version
    assert resolve_model_version(store) == "v2"
    assert resolve_model_version(store, "v1") == "v1"
    with pytest.raises(ArtifactError):
        resolve_model_version(ArtifactStore(tmp_path / "empty"))


def test_model_inputs_are_checked(tmp_path: Path) -> None:
    store, arts = _store(tmp_path)
    assert model_inputs(store, arts["model"].manifest) == {"splits": "v1", "loaded": "v1"}
    with pytest.raises(ArtifactError, match="inputs"):
        model_inputs(store, {"inputs": []})
    manifest = store.stage_dir("loaded") / "v1" / MANIFEST_NAME
    manifest.write_text(manifest.read_text(encoding="utf-8") + " ", encoding="utf-8")
    with pytest.raises(ArtifactError, match="changed"):
        model_inputs(store, arts["model"].manifest)


def test_suggestion_order() -> None:
    class Vec:
        vocab = ["chicken broth", "chicken", "chickpea", "smoked chicken", "unchickened"]

    index = VocabularyIndex(Vec(), [50, 10, 5, 3, 1])
    assert index.suggest("Chicken", 10) == [
        "chicken",  # exact
        "chicken broth",  # prefix, more recipes first
        "smoked chicken",  # word prefix
        "unchickened",  # substring
    ]
    assert index.suggest("chick", 2) == ["chicken broth", "chicken"]
    assert index.suggest("   ", 5) == []


def test_catalogue_minutes_bins_and_missing_values() -> None:
    p = make_provider()
    assert p.catalog.minutes_bins == ("long", "medium", "quick")
    assert 101 in p.catalog and 999 not in p.catalog
    assert p.catalog.get(999) is None


@pytest.mark.skipif(
    not os.environ.get("RECSYS_SMOKE_DATA_ROOT"),
    reason="set RECSYS_SMOKE_DATA_ROOT to a DATA_ROOT with a personalization model version",
)
def test_real_artefacts_smoke() -> None:  # pragma: no cover - needs local artefacts
    from app.ml.artifact_provider import ArtifactRecommenderProvider
    from recsys.config import load_config

    root = os.environ["RECSYS_SMOKE_DATA_ROOT"]
    store = ArtifactStore.from_config(load_config(data_root=root))
    p = ArtifactRecommenderProvider.from_store(store, on_version_mismatch="warn")
    recs = p.recommender({}).recommend(["chicken", "garlic"], 5)
    assert 1 <= len(recs) <= 5
    assert all(r.recipe_id in p.catalog for r in recs)


def test_empty_data_root_means_not_set() -> None:
    from app.core.config import Settings

    s = Settings(jwt_secret="x" * 32, recsys_data_root="  ")
    assert s.recsys_data_root is None
    assert Settings(jwt_secret="x" * 32, recsys_data_root="/data").recsys_data_root == Path("/data")


def test_recipe_lines_get_the_models_names() -> None:
    f = frames()
    recipes = f["recipes"].copy()
    recipes.at[0, "ingredients"] = ["Chopped Potatoes", "fresh garlic cloves", "salt"]
    recipe_id = int(recipes.at[0, "id"])
    no_stats = pd.DataFrame({"recipe_id": [], "avg_rating": [], "n_ratings": []})
    catalog = FrameCatalog(recipes, f["catalogue"], no_stats, line_normalizer(f["vectorizer"]))
    info = catalog.get(recipe_id)
    assert info is not None
    assert info.ingredients == ("Chopped Potatoes", "fresh garlic cloves", "salt")
    # the same names as the query side ("potatos" / "Potatoes" -> "potato")
    assert info.ingredients_normalized == ("potato", "garlic clove", "salt")
    plain = FrameCatalog(recipes, f["catalogue"], no_stats).get(recipe_id)
    assert plain is not None and plain.ingredients_normalized == ()
