"""Tests for P2 modeling: fast neighbours, combined distance, weighted models, grid search,
selection, plots and the single logged test evaluation."""

from __future__ import annotations

import ast
import json
import warnings

import numpy as np
import pandas as pd
import pytest
from matplotlib.figure import Figure
from scipy import sparse

from recsys import registry
from recsys.config import REPO_ROOT, Config
from recsys.contracts import MODELING_OUTPUT_SCHEMA, validate
from recsys.evaluation import metrics as M
from recsys.evaluation import tuning as T
from recsys.features.distance import CosineDistance, JaccardDistance
from recsys.features.scaling import WeightedCombinedDistance
from recsys.io import ArtifactStore
from recsys.io.artifact_store import read_artifact_dir
from recsys.models.knn import RatingClassifierKNN, RatingRegressorKNN, nearest_neighbors
from recsys.models.neighbors import ColumnSplitDistance, _top_k_block, top_k_neighbors
from recsys.models.rating import (
    WeightedRatingClassifierKNN,
    WeightedRatingRegressorKNN,
    class_votes,
)

from .conftest import require_sample

NOTEBOOK = REPO_ROOT / "notebooks" / "20_modeling.ipynb"
NOTEBOOK_09 = REPO_ROOT / "notebooks" / "09_split.ipynb"
LABELS = ["high", "low", "medium"]


def _binary(n: int, m: int, density: float, seed: int) -> sparse.csr_matrix:
    X = sparse.random(n, m, density=density, random_state=seed, format="csr")
    X.data[:] = 1.0
    return X


# --------------------------------------------------------------------------- neighbours


def test_top_k_block_equals_stable_argsort_with_ties() -> None:
    rng = np.random.default_rng(0)
    for _ in range(300):
        n, m = int(rng.integers(1, 25)), int(rng.integers(1, 50))
        d = rng.integers(0, 4, (n, m)).astype(float) / 3  # many ties
        k = int(rng.integers(1, m + 1))
        order = np.argsort(d, axis=1, kind="stable")[:, :k]
        idx, dist = _top_k_block(d, k)
        assert (idx == order).all()
        assert (dist == np.take_along_axis(d, order, axis=1)).all()


@pytest.mark.parametrize("metric", [JaccardDistance(), CosineDistance()])
@pytest.mark.parametrize("k", [1, 7, 60, 500])
def test_top_k_neighbors_matches_full_sort(metric, k) -> None:
    A, B = _binary(80, 30, 0.12, 1), _binary(400, 30, 0.12, 2)
    i1, d1 = nearest_neighbors(metric, A, B, k, batch_size=17)
    i2, d2 = top_k_neighbors(metric, A, B, k, batch_size=17)
    assert (i1 == i2).all()
    assert np.allclose(d1, d2)


def test_top_k_neighbors_validates() -> None:
    A = _binary(3, 5, 0.5, 1)
    with pytest.raises(ValueError):
        top_k_neighbors(JaccardDistance(), A, A[:0], 3)
    with pytest.raises(ValueError):
        top_k_neighbors(JaccardDistance(), A, A, 0)


def test_column_split_distance_equals_tuple_metric_and_works_in_knn() -> None:
    rng = np.random.default_rng(3)
    ing_a, ing_b = _binary(20, 12, 0.3, 4), _binary(50, 12, 0.3, 5)
    num_a, num_b = rng.random((20, 3)), rng.random((50, 3))
    A = sparse.hstack([ing_a, sparse.csr_matrix(num_a)], format="csr")
    B = sparse.hstack([ing_b, sparse.csr_matrix(num_b)], format="csr")
    metric = ColumnSplitDistance("jaccard", 0.25, 12)
    expected = WeightedCombinedDistance(JaccardDistance(), 0.25).pairwise(
        (ing_a, num_a), (ing_b, num_b)
    )
    assert np.allclose(metric.pairwise(A, B), expected)
    assert np.allclose(metric.pairwise(A, B), expected)  # cached reference split
    y = rng.choice(LABELS, 50)
    pred = RatingClassifierKNN(metric, 5).fit(B, y).predict(A)  # the 1.10 model accepts it
    assert len(pred) == 20
    assert isinstance(
        registry.create("distance", "weighted_combined", n_ingredient_columns=12),
        ColumnSplitDistance,
    )
    with pytest.raises(ValueError):
        metric.pairwise(ing_a, ing_b)  # no numeric columns


def test_column_split_distance_does_not_pickle_the_reference() -> None:
    import pickle

    B = sparse.hstack([_binary(30, 6, 0.4, 1), sparse.csr_matrix(np.ones((30, 2)))], format="csr")
    metric = ColumnSplitDistance("cosine", 0.5, 6)
    metric.pairwise(B[:2], B)
    assert pickle.loads(pickle.dumps(metric))._cache is None


# --------------------------------------------------------------------------- models


def test_weighted_models_equal_the_1_10_models_without_class_weight() -> None:
    rng = np.random.default_rng(7)
    A, B = _binary(60, 25, 0.15, 8), _binary(300, 25, 0.15, 9)
    y = rng.choice(LABELS, 300, p=[0.65, 0.07, 0.28])
    yr = rng.uniform(1, 5, 300)
    for w in ("uniform", "distance"):
        old = RatingClassifierKNN(JaccardDistance(), 9, w).fit(B, y)
        new = WeightedRatingClassifierKNN(JaccardDistance(), 9, w).fit(B, y)
        assert np.allclose(old.predict_proba(A), new.predict_proba(A))
        assert (old.predict(A) == new.predict(A)).all()
        r_old = RatingRegressorKNN(JaccardDistance(), 9, w).fit(B, yr).predict(A)
        r_new = WeightedRatingRegressorKNN(JaccardDistance(), 9, w).fit(B, yr).predict(A)
        assert np.allclose(r_old, r_new)


def test_inverse_class_frequency_lifts_the_rare_class() -> None:
    # 3 neighbours: two "high", one "low"; low is 5x rarer in train -> weighted vote picks low
    codes = np.array([[0, 0, 1]])
    dist = np.zeros((1, 3))
    plain = class_votes(codes, dist, 3)
    weighted = class_votes(codes, dist, 3, code_weights=np.array([0.5, 5.0, 1.0]))
    assert plain.argmax() == 0
    assert weighted.argmax() == 1
    assert np.allclose(weighted.sum(), 1.0)

    rng = np.random.default_rng(1)
    A, B = _binary(200, 20, 0.15, 2), _binary(800, 20, 0.15, 3)
    y = rng.choice(LABELS, 800, p=[0.8, 0.05, 0.15])
    plain_pred = WeightedRatingClassifierKNN(JaccardDistance(), 15).fit(B, y).predict(A)
    bal = WeightedRatingClassifierKNN(JaccardDistance(), 15, class_weight="balanced").fit(B, y)
    assert (bal.predict(A) == "low").sum() > (plain_pred == "low").sum()
    with pytest.raises(KeyError):
        WeightedRatingClassifierKNN(class_weight={"high": 1.0}).fit(B, y)


def test_models_registered() -> None:
    assert registry.get("model", "weighted_knn_classifier") is WeightedRatingClassifierKNN
    assert registry.get("model", "weighted_knn_regressor") is WeightedRatingRegressorKNN


# --------------------------------------------------------------------------- tuning (synthetic)


def _toy_data(n_train: int = 240, n_val: int = 80, n_test: int = 60, seed: int = 0):
    rng = np.random.default_rng(seed)
    vocab = [f"ing{i:02d}" for i in range(15)]
    n = n_train + n_val + n_test
    ids = np.arange(1000, 1000 + n)
    lists = [sorted(rng.choice(vocab, int(rng.integers(2, 6)), replace=False)) for _ in range(n)]
    feats = pd.DataFrame(
        {
            "id": ids,
            "ingredients_filtered": lists,
            "n_steps": rng.random(n),
            "n_ingredients": rng.random(n),
            "calories": rng.random(n),
            "minutes": rng.random(n),
            "minutes_bin": rng.choice(["quick", "medium", "long"], n),
        }
    )
    vti = {v: i for i, v in enumerate(vocab)}
    rows = [r for r, li in enumerate(lists) for _ in li]
    cols = [vti[x] for li in lists for x in li]
    matrix = sparse.csr_matrix((np.ones(len(rows)), (rows, cols)), shape=(n, len(vocab)))
    avg = rng.uniform(1, 5, n)
    cls = np.where(avg < 2.5, "low", np.where(avg < 4.0, "medium", "high"))

    def targets(sl: slice) -> pd.DataFrame:
        return pd.DataFrame(
            {"recipe_id": ids[sl], "avg_rating": avg[sl], "n_ratings": 1, "rating_class": cls[sl]}
        )

    data = T.ModelingData(
        catalogue_ids=ids,
        features=feats,
        ingredient_matrix=matrix,
        vocab=vocab,
        train_recipe_ids=ids[:n_train],
        targets_train=targets(slice(0, n_train)),
        targets_val=targets(slice(n_train, n_train + n_val)),
        test_recipe_ids=ids[n_train + n_val :],
        dev_recipe_ids=ids[::2],
        labels=LABELS,
    )
    return data, targets(slice(n_train + n_val, n))


MCFG = {
    "k_values": [1, 3, 5, 9],
    "distances": ["jaccard", "cosine", "tfidf_cosine", "weighted_combined"],
    "weightings": [
        "uniform",
        "distance",
        "inverse_class_frequency",
        "distance_inverse_class_frequency",
    ],
    "regression_weightings": ["uniform", "distance"],
    "imbalance": ["none", "random_under", "random_over"],
    "combined": {
        "ingredient_metric": "jaccard",
        "numeric_weights": [0.1, 0.3],
        "minutes_modes": ["numeric", "bin"],
        "numeric_features": ["n_steps", "n_ingredients", "calories"],
    },
    "refine_top": 2,
    "reference": {"distance": "jaccard", "imbalance": "none"},
    "distance_eps": 1e-6,
    "batch_size": 32,
}
MINUTES = ["quick", "medium", "long"]


def test_grid_specs_follow_config() -> None:
    specs = T.grid_specs(MCFG)
    assert len(specs) == 3 * 3 + 2 * 2 * 3
    assert len({s.trial_id for s in specs}) == len(specs)
    with pytest.raises(ValueError):
        T.TrialSpec("euclidean")
    with pytest.raises(ValueError):
        T.TrialSpec("jaccard", numeric_weight=0.2)
    with pytest.raises(ValueError):
        T.TrialSpec("weighted_combined")
    s = specs[-1]
    assert T.TrialSpec.from_dict(s.describe()) == s


def test_trial_scores_equal_the_fitted_models() -> None:
    """The cached-neighbour scores of a trial are exactly what the models predict."""
    data, _ = _toy_data()
    factory = T.FeatureFactory(data, MCFG["combined"]["numeric_features"], MINUTES)
    for spec in (
        T.TrialSpec("tfidf_cosine", "random_over"),
        T.TrialSpec("weighted_combined", "none", 0.3, "bin"),
    ):
        res = T.run_trial(spec, data, factory, MCFG, "full", 42)
        validate(res.classification, MODELING_OUTPUT_SCHEMA["classification"])
        row = res.classification.iloc[len(res.classification) // 2]
        sel = {
            "classification": row.to_dict(),
            "regression": (
                res.regression
                if not res.regression.empty
                else T.run_trial(T.TrialSpec("jaccard"), data, factory, MCFG, "full", 42).regression
            )
            .iloc[3]
            .to_dict(),
        }
        models = T.build_models(sel, data, factory, MCFG, 42)
        ev = data.rows(data.targets_val, None)
        pred = models["classifier"].predict(models["classifier_matrix"][ev["row"].to_numpy()])
        m = M.macro_f1(ev["rating_class"], pred, LABELS)
        assert m == pytest.approx(row["macro_f1"])
        r = sel["regression"]
        rp = models["regressor"].predict(models["regressor_matrix"][ev["row"].to_numpy()])
        assert M.mae(ev["avg_rating"], rp) == pytest.approx(r["mae"])


def test_imbalance_only_touches_train_and_regression_only_unresampled() -> None:
    data, _ = _toy_data()
    factory = T.FeatureFactory(data, MCFG["combined"]["numeric_features"], MINUTES)
    none = T.run_trial(T.TrialSpec("jaccard"), data, factory, MCFG, "dev", 42)
    under = T.run_trial(T.TrialSpec("jaccard", "random_under"), data, factory, MCFG, "dev", 42)
    over = T.run_trial(T.TrialSpec("jaccard", "random_over"), data, factory, MCFG, "dev", 42)
    assert under.n_reference < none.n_reference < over.n_reference
    assert none.n_eval == under.n_eval == over.n_eval  # validation never resampled
    assert not none.regression.empty and under.regression.empty and over.regression.empty
    ref = T.resample_reference(data.rows(data.targets_train, None), "random_under", 42)
    assert ref["rating_class"].value_counts().nunique() == 1


def test_tfidf_uses_train_idf_and_pipeline_vocab() -> None:
    data, _ = _toy_data()
    factory = T.FeatureFactory(data, ["n_steps"], MINUTES)
    tf = factory.tfidf()
    assert tf.shape == data.ingredient_matrix.shape
    assert np.allclose(sparse.linalg.norm(tf, axis=1), 1.0)
    data.vocab = data.vocab[:-1]
    with pytest.raises(ValueError, match="vocab"):
        T.FeatureFactory(data, ["n_steps"], MINUTES).tfidf()


def test_test_recipes_are_refused_by_id_not_by_label() -> None:
    data, targets_test = _toy_data()
    data.targets_val = pd.concat([data.targets_val, targets_test.head(3)])
    factory = T.FeatureFactory(data, ["n_steps"], MINUTES)
    with pytest.raises(T.TestRecipeLeakError):
        T.run_trial(T.TrialSpec("jaccard"), data, factory, MCFG, "full", 42)
    assert issubclass(T.TestRecipeLeakError, M.TestSetAccessError)


def test_selection_rule_and_tie_breaks() -> None:
    df = pd.DataFrame(
        {
            "k": [9, 3, 5, 1],
            "macro_f1": [0.5, 0.5, 0.5, 0.4],
            "balanced_accuracy": [0.6, 0.6, 0.55, 0.9],
            "mae": [0.4, 0.3, 0.3, 0.5],
            "rmse": [0.5, 0.6, 0.6, 0.5],
        }
    )
    assert T.best_classification(df)["k"] == 3
    assert T.best_regression(df)["k"] == 3


def _run_all(store: ArtifactStore):
    data, targets_test = _toy_data()
    factory = T.FeatureFactory(data, MCFG["combined"]["numeric_features"], MINUTES)
    specs = T.grid_specs(MCFG)
    cls_dev, reg_dev, v_dev = T.run_grid(
        store, data, factory, MCFG, specs, "dev", 42, [], MODELING_OUTPUT_SCHEMA
    )
    reference = T.TrialSpec.from_dict(MCFG["reference"])
    refine = T.refine_specs(cls_dev, reg_dev, MCFG["refine_top"], reference)
    cls_full, reg_full, v_full = T.run_grid(
        store, data, factory, MCFG, refine, "full", 42, [], MODELING_OUTPUT_SCHEMA
    )
    selection = T.selection_summary(cls_full, reg_full, v_dev + v_full)
    return data, targets_test, factory, specs, refine, cls_full, reg_full, selection, v_dev + v_full


def test_every_trial_is_one_version_with_params_and_metrics(store: ArtifactStore) -> None:
    data, _, _, specs, refine, cls_full, reg_full, sel, versions = _run_all(store)
    assert len(versions) == len(specs) + len(refine) == len(store.versions("modeling"))
    assert refine[-1] == T.TrialSpec("jaccard") or T.TrialSpec("jaccard") in refine
    first = store.load("modeling", versions[0])
    p = first.manifest["params"]
    assert p["kind"] == "trial" and p["phase"] == "dev"
    assert p["trial"]["trial_id"] == specs[0].trial_id
    assert 0.0 <= p["best"]["classification"]["macro_f1"] <= 1.0
    assert first.manifest["files"]["classification"]["schema"] == "modeling_classification_trials"
    assert set(first["classification"]["split"]) == {"val"}
    # selection is made on the full phase, with the documented rule
    assert sel["classification"]["phase"] == "full"
    assert sel["classification"]["macro_f1"] == cls_full["macro_f1"].max()
    assert sel["regression"]["mae"] == reg_full["mae"].min()
    rc = T.recommender_config(sel)
    assert rc["metric"] in {"jaccard", "cosine"} and rc["rating_neighbors"] >= 1
    json.dumps(rc)


def test_comparison_and_plots(store: ArtifactStore) -> None:
    data, _, _, _, _, cls_full, reg_full, sel, _ = _run_all(store)
    cls_cmp, reg_cmp = T.validation_comparison(
        sel, cls_full, reg_full, data, T.TrialSpec("jaccard"), 5
    )
    assert list(cls_cmp["model"]) == [
        "majority",
        "prototype_uniform",
        "prototype_distance",
        "tuned",
    ]
    validate(cls_cmp, MODELING_OUTPUT_SCHEMA["comparison_classification"])
    validate(reg_cmp, MODELING_OUTPUT_SCHEMA["comparison_regression"])
    assert cls_cmp.iloc[-1]["macro_f1"] >= cls_cmp.iloc[1:3]["macro_f1"].max()
    assert isinstance(T.plot_k_curve(cls_full, sel["classification"]["trial_id"], 0.2), Figure)
    assert isinstance(T.plot_metric_comparison(cls_cmp, reg_cmp), Figure)


def test_final_test_runs_once_and_relocks_the_guard(store: ArtifactStore) -> None:
    data, targets_test, factory, *_, sel, _ = _run_all(store)
    args = (store, data, targets_test, sel, factory, MCFG, 42, [], MODELING_OUTPUT_SCHEMA)
    with pytest.raises(M.TestSetAccessError):
        T.final_test_evaluation(*args)  # no explicit opt-in
    saved = T.final_test_evaluation(*args, allow_test=True)
    assert M.TEST_EVALUATION_UNLOCKED is False  # locked again afterwards
    with pytest.raises(M.TestSetAccessError):
        M.check_split("test", allow_test=True)
    assert saved.manifest["params"]["kind"] == "final_test"
    assert saved.manifest["params"]["test_evaluation"]["n_test_recipes"] == len(targets_test)
    assert set(saved["test_classification"]["split"]) == {"test"}
    marker = saved.manifest["params"]["test_evaluation"]["marker_version"]
    assert store.load("modeling", marker).manifest["params"]["kind"] == "final_test_started"
    assert T.previous_test_runs(store) == [marker, saved.version]
    with pytest.raises(M.TestSetAccessError, match="already evaluated"):
        T.final_test_evaluation(*args, allow_test=True)


def test_a_crashed_test_run_still_counts_as_used(
    store: ArtifactStore, monkeypatch: pytest.MonkeyPatch
) -> None:
    data, targets_test, factory, *_, sel, _ = _run_all(store)
    args = (store, data, targets_test, sel, factory, MCFG, 42, [], MODELING_OUTPUT_SCHEMA)

    def boom(*a: object, **k: object) -> None:
        raise RuntimeError("crash after the test set was opened")

    monkeypatch.setattr(T, "build_models", boom)
    with pytest.raises(RuntimeError):
        T.final_test_evaluation(*args, allow_test=True)
    monkeypatch.undo()
    assert len(T.previous_test_runs(store)) == 1  # the started marker
    with pytest.raises(M.TestSetAccessError, match="already evaluated"):
        T.final_test_evaluation(*args, allow_test=True)


# --------------------------------------------------------------------------- notebook


def _code_cells(path) -> list[str]:
    nb = json.loads(path.read_text(encoding="utf-8"))
    return ["".join(c["source"]) for c in nb["cells"] if c["cell_type"] == "code"]


def test_notebook_starts_with_colab_cell_and_has_no_logic() -> None:
    cells = _code_cells(NOTEBOOK)
    for needle in ("drive.mount", "git clone", "pip install -q -e .", "DATA_ROOT", "load_config()"):
        assert needle in cells[0]
    for src in cells[1:]:
        defs = [
            n
            for n in ast.walk(ast.parse(src))
            if isinstance(n, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef, ast.Lambda))
        ]
        assert not defs, src[:80]
    # the test set is touched in exactly one cell: the last one, through the guarded function
    touching = [i for i, src in enumerate(cells) if "targets_test" in src or "allow_test" in src]
    assert touching == [len(cells) - 1]
    assert "final_test_evaluation" in cells[-1]


def test_notebook_runs_on_sample(cfg: Config) -> None:
    """Run 09 (to create `splits`) and then 20 on the local sample with a reduced grid."""
    import matplotlib

    matplotlib.use("Agg")
    art = read_artifact_dir(require_sample(), names=["recipes", "interactions"])
    cfg.raw["splits"]["dev_sample"]["n_recipes"] = 1000
    m = cfg.raw["modeling"]
    m["k_values"] = [1, 5, 15]
    m["imbalance"] = ["none", "random_under"]
    m["combined"]["numeric_weights"] = [0.2]
    m["refine_top"] = 1
    store = ArtifactStore.from_config(cfg)
    store.save("loaded", {"recipes": art["recipes"], "interactions": art["interactions"]})
    ns: dict[str, object] = {"CFG": cfg, "display": lambda *a, **k: None}
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        for path in (NOTEBOOK_09, NOTEBOOK):
            for src in _code_cells(path)[1:]:
                exec(compile(src, str(path), "exec"), ns)  # noqa: S102 - our own notebooks
    versions = store.versions("modeling")
    n_trials = 3 * 2 + 2 * 2  # 3 ingredient distances + 2 minutes modes, x 2 imbalance
    kinds = [store.load("modeling", v).manifest["params"]["kind"] for v in versions]
    assert kinds.count("trial") >= n_trials + 1
    assert kinds[-3:] == ["selection", "final_test_started", "final_test"]
    sel = store.load("modeling", versions[-3])
    for name in ("classification_trials", "regression_trials", "comparison_classification"):
        assert sel.manifest["files"][name]["schema"] == MODELING_OUTPUT_SCHEMA[name].name
    assert sel.manifest["files"]["fig_k_curve"]["kind"] == "figure"
    test = store.load("modeling", versions[-1])
    assert test["test_classification"]["n_recipes"].iloc[0] >= 1
    assert M.TEST_EVALUATION_UNLOCKED is False
