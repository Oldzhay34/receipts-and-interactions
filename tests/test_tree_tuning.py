"""Tests for P2b: decision trees on the same split and features, and the single test run."""

from __future__ import annotations

import numpy as np
import pandas as pd
import pytest
from matplotlib.figure import Figure

from recsys.evaluation import metrics as M
from recsys.evaluation import tree_tuning as TT
from recsys.io import ArtifactStore

from .test_modeling import _toy_data

TCFG = {
    "numeric_features": ["n_steps", "n_ingredients", "calories", "minutes"],
    "max_depth": [2, 4, None],
    "min_samples_leaf": [1, 5],
    "class_weight": ["none", "balanced"],
    "criterion": "gini",
    "regression_criterion": "squared_error",
}


@pytest.fixture
def store(tmp_path) -> ArtifactStore:
    return ArtifactStore(tmp_path / "outputs", allowed_stages=[TT.STAGE])


def _setup():
    data, targets_test = _toy_data()
    return data, targets_test, TT.TreeFeatures(data, TCFG["numeric_features"])


def test_features_are_ingredients_plus_numeric_in_catalogue_order() -> None:
    data, _, f = _setup()
    assert f.matrix.shape == (len(data.catalogue_ids), len(data.vocab) + 4)
    assert f.feature_names[-4:] == TCFG["numeric_features"]
    assert np.array_equal(
        f.matrix[:, : len(data.vocab)].toarray(), data.ingredient_matrix.toarray()
    )
    assert np.allclose(f.matrix[:, -1].toarray().ravel(), data.features["minutes"])
    with pytest.raises(ValueError):
        TT.TreeFeatures(data, ["not_a_column"])


def test_grid_follows_config() -> None:
    cls, reg = TT.grid(TCFG)
    assert len(cls) == 3 * 2 * 2 and len(reg) == 3 * 2
    assert {c["class_weight"] for c in cls} == {"none", "balanced"}
    with pytest.raises(ValueError):
        TT.grid(TCFG | {"class_weight": ["inverse"]})
    with pytest.raises(ValueError):
        TT.grid(TCFG | {"min_samples_leaf": [0]})


def test_grid_scores_equal_refitted_models_and_never_see_test_recipes() -> None:
    data, _, f = _setup()
    cls, reg = TT.run_grid(data, f, TCFG, 42)
    assert len(cls) == 12 and len(reg) == 6
    assert set(cls["split"]) == {"val"} and set(reg["split"]) == {"val"}
    assert (cls["n_recipes"] == len(data.targets_val)).all()
    sel = TT.selection_summary(cls, reg)
    models = TT.build_models(sel, data, f, TCFG, 42)
    ev = data.rows(data.targets_val, None)
    pred = models["classifier"].predict(f.rows(ev))
    m = M.evaluate_classification(ev["rating_class"], pred, data.labels, split="val")
    assert m["macro_f1"] == pytest.approx(sel["classification"]["macro_f1"])
    r = M.evaluate_regression(
        ev["avg_rating"], models["regressor"].predict(f.rows(ev)), split="val"
    )
    assert r["mae"] == pytest.approx(sel["regression"]["mae"])
    # a test recipe in the training targets is refused
    bad = data.targets_train.copy()
    bad.loc[0, "recipe_id"] = int(data.test_recipe_ids[0])
    data.targets_train = bad
    with pytest.raises(M.TestSetAccessError):
        TT.run_grid(data, f, TCFG, 42)


def test_selection_prefers_the_simpler_tree_on_ties() -> None:
    cls = pd.DataFrame(
        {
            "max_depth": pd.array([None, 4, 4, 2], dtype="Int64"),
            "min_samples_leaf": [1, 1, 5, 1],
            "class_weight": ["none"] * 4,
            "macro_f1": [0.5, 0.5, 0.5, 0.4],
            "balanced_accuracy": [0.6] * 4,
        }
    )
    best = TT.best_classification(cls)
    assert best["max_depth"] == 4 and best["min_samples_leaf"] == 5
    reg = pd.DataFrame(
        {
            "max_depth": pd.array([None, 8], dtype="Int64"),
            "min_samples_leaf": [10, 10],
            "mae": [0.3, 0.3],
            "rmse": [0.4, 0.4],
        }
    )
    assert TT.best_regression(reg)["max_depth"] == 8


def test_comparison_importance_and_plots() -> None:
    data, _, f = _setup()
    cls, reg = TT.run_grid(data, f, TCFG, 42)
    sel = TT.selection_summary(cls, reg)
    knn_c = {
        "split": "val",
        "n_recipes": 80,
        "accuracy": 0.5,
        "balanced_accuracy": 0.4,
        "macro_f1": 0.3,
    }
    knn_r = {"split": "val", "n_recipes": 80, "mae": 1.0, "rmse": 1.2}
    c, r = TT.validation_comparison(sel, data, knn_c, knn_r)
    assert list(c["model"]) == ["majority", "tuned_knn", "tuned_tree"]
    assert list(r["model"]) == ["mean", "tuned_knn", "tuned_tree"]
    imp = TT.feature_importance(TT.build_models(sel, data, f, TCFG, 42), f, top=5)
    assert set(imp["model"]) == {"classifier", "regressor"} and imp["rank"].max() <= 5
    assert isinstance(TT.plot_depth_curve(cls, reg), Figure)
    assert isinstance(TT.plot_importance(imp), Figure)


def test_final_test_runs_once_and_relocks_the_guard(store: ArtifactStore) -> None:
    data, targets_test, f = _setup()
    cls, reg = TT.run_grid(data, f, TCFG, 42)
    sel = TT.selection_summary(cls, reg)
    args = (store, data, targets_test, sel, f, TCFG, 42, [])
    with pytest.raises(M.TestSetAccessError):
        TT.final_test_evaluation(*args)
    saved = TT.final_test_evaluation(*args, allow_test=True)
    assert M.TEST_EVALUATION_UNLOCKED is False
    assert saved.manifest["params"]["kind"] == "final_test"
    assert set(saved["test_classification"]["split"]) == {"test"}
    assert int(saved["test_classification"]["n_recipes"].iloc[0]) == len(targets_test)
    assert int(saved["test_confusion"]["count"].sum()) == len(targets_test)
    assert len(TT.previous_test_runs(store)) == 2  # started marker + result
    with pytest.raises(M.TestSetAccessError, match="already evaluated"):
        TT.final_test_evaluation(*args, allow_test=True)


def test_a_crashed_test_run_still_counts_as_used(
    store: ArtifactStore, monkeypatch: pytest.MonkeyPatch
) -> None:
    data, targets_test, f = _setup()
    cls, reg = TT.run_grid(data, f, TCFG, 42)
    sel = TT.selection_summary(cls, reg)

    def boom(*a: object, **k: object) -> None:
        raise RuntimeError("crash after the test set was opened")

    monkeypatch.setattr(TT, "build_models", boom)
    with pytest.raises(RuntimeError):
        TT.final_test_evaluation(store, data, targets_test, sel, f, TCFG, 42, [], allow_test=True)
    monkeypatch.undo()
    with pytest.raises(M.TestSetAccessError, match="already evaluated"):
        TT.final_test_evaluation(store, data, targets_test, sel, f, TCFG, 42, [], allow_test=True)


def test_notebook_starts_with_colab_cell_and_touches_the_test_set_last() -> None:
    import ast
    import json

    from recsys.config import REPO_ROOT

    nb = json.loads((REPO_ROOT / "notebooks" / "21_decision_tree.ipynb").read_text("utf-8"))
    cells = ["".join(c["source"]) for c in nb["cells"] if c["cell_type"] == "code"]
    for needle in ("drive.mount", "git clone", "pip install -q -e .", "DATA_ROOT", "load_config()"):
        assert needle in cells[0]
    for src in cells[1:]:
        defs = [
            n
            for n in ast.walk(ast.parse(src))
            if isinstance(n, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef, ast.Lambda))
        ]
        assert not defs, src[:80]
    touching = [i for i, src in enumerate(cells) if "targets_test" in src or "allow_test" in src]
    assert touching == [len(cells) - 1]
