"""Decision trees as the second model family for the rating tasks (P2b).

The kNN models of :mod:`recsys.evaluation.tuning` are compared with a decision-tree classifier
(``low`` / ``medium`` / ``high``) and a decision-tree regressor (average rating) on exactly the
same data: the 1.9 grouped split, the binary ingredient matrix of the fitted pipeline and the
numeric recipe features the combined kNN distance uses. Trees need no scaling, so the features
go in as they are.

The search space is read from ``config.yaml: modeling_tree``: maximum depth, minimum samples per
leaf and (classification only) the class weighting. Every configuration is fitted on the full
TRAIN set and scored on the full VALIDATION set; the choice uses the same rule as the kNN search
(maximum macro-F1, minimum MAE) and prefers the simpler tree on ties. The TEST set is scored ONCE
by :func:`final_test_evaluation`, with the same guards as the kNN test run but its own stage, so
the kNN test run (``modeling``) and the tree test run (``modeling_tree``) are each recorded once.
"""

from __future__ import annotations

import json
import logging
import time
from collections.abc import Iterator, Mapping, Sequence
from contextlib import contextmanager
from datetime import UTC, datetime
from typing import Any

import matplotlib.pyplot as plt
import numpy as np
import pandas as pd
from matplotlib.figure import Figure
from scipy import sparse
from sklearn.tree import DecisionTreeClassifier, DecisionTreeRegressor

from recsys.evaluation import metrics as M
from recsys.evaluation.tuning import ModelingData, assert_not_test_recipes
from recsys.models.knn import MajorityBaseline, MeanBaseline
from recsys.viz.style import PALETTE, apply_style

logger = logging.getLogger(__name__)

#: Stage of every decision-tree artefact (config ``stages``).
STAGE = "modeling_tree"
CLASS_WEIGHTS: tuple[str, ...] = ("none", "balanced")
_UNLIMITED = 10**6  # sort key of max_depth = None (no limit)


# --------------------------------------------------------------------------- features


class TreeFeatures:
    """Catalogue feature matrix of the trees: binary ingredients + numeric recipe features.

    Rows follow the catalogue (``splits/recipe_features`` = ingredient matrix rows), as in
    :class:`recsys.evaluation.tuning.FeatureFactory`.
    """

    def __init__(self, data: ModelingData, numeric_features: Sequence[str]) -> None:
        missing = [c for c in numeric_features if c not in data.features.columns]
        if missing:
            raise ValueError(f"numeric features not in splits/recipe_features: {missing}")
        self.data = data
        self.numeric_features = [str(c) for c in numeric_features]
        binary = (sparse.csr_matrix(data.ingredient_matrix) > 0).astype(np.float32)
        numeric = data.features[self.numeric_features].to_numpy(dtype=np.float64)
        if np.isnan(numeric).any():
            raise ValueError("numeric features contain NaN")
        self.matrix = sparse.hstack(
            [binary, sparse.csr_matrix(numeric)], format="csr", dtype=np.float64
        )
        self.feature_names = [f"ingredient:{v}" for v in data.vocab] + self.numeric_features
        if self.matrix.shape[1] != len(self.feature_names):
            raise ValueError("ingredient matrix columns differ from the pipeline vocab")

    def rows(self, frame: pd.DataFrame) -> sparse.csr_matrix:
        """Feature rows of ``frame`` (output of :meth:`ModelingData.rows`)."""
        return self.matrix[frame["row"].to_numpy()]


# --------------------------------------------------------------------------- grid


def _depth(value: Any) -> int | None:
    return None if value is None or (isinstance(value, float) and np.isnan(value)) else int(value)


def grid(tcfg: Mapping[str, Any]) -> tuple[list[dict[str, Any]], list[dict[str, Any]]]:
    """Classifier and regressor configurations of ``config.yaml: modeling_tree``."""
    depths = [_depth(d) for d in tcfg["max_depth"]]
    leaves = [int(x) for x in tcfg["min_samples_leaf"]]
    weights = [str(w) for w in tcfg["class_weight"]]
    bad = set(weights) - set(CLASS_WEIGHTS)
    if bad:
        raise ValueError(f"unknown class_weight {bad}; expected {CLASS_WEIGHTS}")
    if not depths or not leaves or not weights or min(leaves) < 1:
        raise ValueError("modeling_tree grid must be non-empty with min_samples_leaf >= 1")
    cls = [
        {"max_depth": d, "min_samples_leaf": leaf, "class_weight": w}
        for w in weights
        for d in depths
        for leaf in leaves
    ]
    reg = [{"max_depth": d, "min_samples_leaf": leaf} for d in depths for leaf in leaves]
    return cls, reg


def make_classifier(params: Mapping[str, Any], tcfg: Mapping[str, Any], random_state: int):
    return DecisionTreeClassifier(
        criterion=str(tcfg.get("criterion", "gini")),
        max_depth=_depth(params["max_depth"]),
        min_samples_leaf=int(params["min_samples_leaf"]),
        class_weight=None if params["class_weight"] == "none" else "balanced",
        random_state=random_state,
    )


def make_regressor(params: Mapping[str, Any], tcfg: Mapping[str, Any], random_state: int):
    return DecisionTreeRegressor(
        criterion=str(tcfg.get("regression_criterion", "squared_error")),
        max_depth=_depth(params["max_depth"]),
        min_samples_leaf=int(params["min_samples_leaf"]),
        random_state=random_state,
    )


def _split_rows(data: ModelingData) -> tuple[pd.DataFrame, pd.DataFrame]:
    ref = data.rows(data.targets_train, None)
    ev = data.rows(data.targets_val, None)
    assert_not_test_recipes(ref["recipe_id"], data.test_recipe_ids)
    assert_not_test_recipes(ev["recipe_id"], data.test_recipe_ids)
    return ref, ev


def run_grid(
    data: ModelingData,
    features: TreeFeatures,
    tcfg: Mapping[str, Any],
    random_state: int,
) -> tuple[pd.DataFrame, pd.DataFrame]:
    """Fit every configuration on TRAIN and score it on VALIDATION (classification, regression)."""
    ref, ev = _split_rows(data)
    X_tr, X_va = features.rows(ref).tocsc(), features.rows(ev)
    y_cls, y_val = ref["rating_class"].to_numpy(), ev["rating_class"].to_numpy()
    y_avg, v_avg = (
        ref["avg_rating"].to_numpy(dtype=np.float64),
        ev["avg_rating"].to_numpy(dtype=np.float64),
    )
    cls_specs, reg_specs = grid(tcfg)
    keep = ("split", "n_recipes", "accuracy", "balanced_accuracy", "macro_f1")

    rows = []
    for i, p in enumerate(cls_specs, start=1):
        t0 = time.perf_counter()
        model = make_classifier(p, tcfg, random_state).fit(X_tr, y_cls)
        m = M.evaluate_classification(y_val, model.predict(X_va), data.labels, split="val")
        rows.append(
            dict(p)
            | {"depth": model.get_depth(), "n_leaves": model.get_n_leaves()}
            | {"n_train": len(ref)}
            | {k: m[k] for k in keep}
            | {"seconds": round(time.perf_counter() - t0, 2)}
        )
        print(
            f"[tree cls {i}/{len(cls_specs)}] depth={p['max_depth']} leaf={p['min_samples_leaf']} "
            f"{p['class_weight']}: macro-F1 {m['macro_f1']:.4f} ({rows[-1]['seconds']}s)"
        )

    reg_rows = []
    for i, p in enumerate(reg_specs, start=1):
        t0 = time.perf_counter()
        model = make_regressor(p, tcfg, random_state).fit(X_tr, y_avg)
        m = M.evaluate_regression(v_avg, model.predict(X_va), split="val")
        reg_rows.append(
            dict(p)
            | {"depth": model.get_depth(), "n_leaves": model.get_n_leaves()}
            | {"n_train": len(ref)}
            | {k: m[k] for k in ("split", "n_recipes", "mae", "rmse")}
            | {"seconds": round(time.perf_counter() - t0, 2)}
        )
        print(
            f"[tree reg {i}/{len(reg_specs)}] depth={p['max_depth']} leaf={p['min_samples_leaf']}: "
            f"MAE {m['mae']:.4f} ({reg_rows[-1]['seconds']}s)"
        )
    return _typed(pd.DataFrame(rows)), _typed(pd.DataFrame(reg_rows))


def _typed(df: pd.DataFrame) -> pd.DataFrame:
    df = df.copy()
    df["max_depth"] = df["max_depth"].astype("Int64")
    for c in ("min_samples_leaf", "depth", "n_leaves", "n_train", "n_recipes"):
        df[c] = df[c].astype("int64")
    return df


def _depth_key(df: pd.DataFrame) -> pd.Series:
    return df["max_depth"].astype("float64").fillna(_UNLIMITED)


def best_classification(df: pd.DataFrame) -> pd.Series:
    """Highest macro-F1; ties: higher balanced accuracy, then the simpler tree (smaller maximum
    depth, larger leaves), then table order."""
    order = df.assign(_d=_depth_key(df), _pos=np.arange(len(df))).sort_values(
        ["macro_f1", "balanced_accuracy", "_d", "min_samples_leaf", "_pos"],
        ascending=[False, False, True, False, True],
        kind="mergesort",
    )
    return order.iloc[0].drop(["_d", "_pos"])


def best_regression(df: pd.DataFrame) -> pd.Series:
    """Lowest MAE; ties: lower RMSE, then the simpler tree, then table order."""
    order = df.assign(_d=_depth_key(df), _pos=np.arange(len(df))).sort_values(
        ["mae", "rmse", "_d", "min_samples_leaf", "_pos"],
        ascending=[True, True, True, False, True],
        kind="mergesort",
    )
    return order.iloc[0].drop(["_d", "_pos"])


def _jsonable(row: pd.Series) -> dict[str, Any]:
    out: dict[str, Any] = {}
    for k, v in row.items():
        if isinstance(v, np.generic):
            v = v.item()
        if v is pd.NA or (isinstance(v, float) and np.isnan(v)):
            v = None
        out[str(k)] = v
    return out


def selection_summary(cls: pd.DataFrame, reg: pd.DataFrame) -> dict[str, Any]:
    return {
        "classification": _jsonable(best_classification(cls)),
        "regression": _jsonable(best_regression(reg)),
        "rule": {
            "classification": "max macro_f1; ties: balanced_accuracy, smaller max_depth, "
            "larger min_samples_leaf",
            "regression": "min mae; ties: rmse, smaller max_depth, larger min_samples_leaf",
            "split": "val (full train as training set)",
        },
    }


# --------------------------------------------------------------------------- models and tables


def build_models(
    selection: Mapping[str, Any],
    data: ModelingData,
    features: TreeFeatures,
    tcfg: Mapping[str, Any],
    random_state: int,
) -> dict[str, Any]:
    """Fit the selected classifier and regressor on the full TRAIN set."""
    ref = data.rows(data.targets_train, None)
    assert_not_test_recipes(ref["recipe_id"], data.test_recipe_ids)
    X = features.rows(ref).tocsc()
    return {
        "classifier": make_classifier(selection["classification"], tcfg, random_state).fit(
            X, ref["rating_class"].to_numpy()
        ),
        "regressor": make_regressor(selection["regression"], tcfg, random_state).fit(
            X, ref["avg_rating"].to_numpy(dtype=np.float64)
        ),
    }


def feature_importance(
    models: Mapping[str, Any], features: TreeFeatures, top: int = 20
) -> pd.DataFrame:
    """Top ``top`` impurity-based importances of each fitted tree."""
    rows = []
    for name in ("classifier", "regressor"):
        imp = np.asarray(models[name].feature_importances_, dtype=np.float64)
        order = np.argsort(-imp, kind="stable")[:top]
        for rank, j in enumerate(order, start=1):
            rows.append(
                {
                    "model": name,
                    "rank": rank,
                    "feature": features.feature_names[j],
                    "importance": float(imp[j]),
                }
            )
    out = pd.DataFrame(rows)
    out["rank"] = out["rank"].astype("int64")
    return out


def validation_comparison(
    selection: Mapping[str, Any],
    data: ModelingData,
    knn_classification: Mapping[str, Any] | None = None,
    knn_regression: Mapping[str, Any] | None = None,
) -> tuple[pd.DataFrame, pd.DataFrame]:
    """Baselines vs the tuned kNN (``modeling`` selection) vs the tuned tree, on validation."""
    ref, ev = _split_rows(data)
    keep = ["split", "n_recipes", "accuracy", "balanced_accuracy", "macro_f1"]
    maj = MajorityBaseline().fit(None, ref["rating_class"])
    y_val = ev["rating_class"].to_numpy()
    rows = [
        {
            "model": "majority",
            **{
                k: v
                for k, v in M.evaluate_classification(
                    y_val, maj.predict(ev), data.labels, split="val"
                ).items()
                if k in keep
            },
        }
    ]
    if knn_classification is not None:
        rows.append({"model": "tuned_knn"} | {k: knn_classification[k] for k in keep})
    rows.append({"model": "tuned_tree"} | {k: selection["classification"][k] for k in keep})
    cls_cmp = pd.DataFrame(rows)
    cls_cmp["n_recipes"] = cls_cmp["n_recipes"].astype("int64")

    keep_r = ["split", "n_recipes", "mae", "rmse"]
    mean = MeanBaseline().fit(None, ref["avg_rating"])
    v = ev["avg_rating"].to_numpy(dtype=np.float64)
    rrows = [
        {
            "model": "mean",
            **{
                k: x
                for k, x in M.evaluate_regression(v, mean.predict(ev), split="val").items()
                if k in keep_r
            },
        }
    ]
    if knn_regression is not None:
        rrows.append({"model": "tuned_knn"} | {k: knn_regression[k] for k in keep_r})
    rrows.append({"model": "tuned_tree"} | {k: selection["regression"][k] for k in keep_r})
    reg_cmp = pd.DataFrame(rrows)
    reg_cmp["n_recipes"] = reg_cmp["n_recipes"].astype("int64")
    return cls_cmp, reg_cmp


# --------------------------------------------------------------------------- plots


def plot_depth_curve(cls: pd.DataFrame, reg: pd.DataFrame) -> Figure:
    """Validation macro-F1 (classifier) and MAE (regressor) against the maximum depth."""
    apply_style()
    fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(10, 3.8))
    colors = [PALETTE["primary"], PALETTE["secondary"], PALETTE["accent"], PALETTE["highlight"]]
    depths = sorted({_depth_key(cls).max(), *_depth_key(cls)})
    labels = {d: ("none" if d == _UNLIMITED else str(int(d))) for d in depths}
    pos = {d: i for i, d in enumerate(depths)}
    for ax, df, metric, by in (
        (ax1, cls, "macro_f1", ["class_weight", "min_samples_leaf"]),
        (ax2, reg, "mae", ["min_samples_leaf"]),
    ):
        df = df.assign(_d=_depth_key(df))
        for i, (key, g) in enumerate(df.groupby(by, sort=True)):
            g = g.sort_values("_d")
            key = key if isinstance(key, tuple) else (key,)
            style = "--" if key[0] == "none" and metric == "macro_f1" else "-"
            ax.plot(
                [pos[d] for d in g["_d"]],
                g[metric],
                style,
                marker="o",
                ms=3,
                color=colors[i % len(colors)],
                label=", ".join(f"{b}={k}" for b, k in zip(by, key, strict=True)),
            )
        ax.set_xticks(range(len(depths)), [labels[d] for d in depths])
        ax.set_xlabel("max_depth")
    ax1.set_ylabel("validation macro-F1")
    ax1.set_title("Classifier")
    ax2.set_ylabel("validation MAE")
    ax2.set_title("Regressor (lower is better)")
    ax1.legend(fontsize=6, ncol=2)
    ax2.legend(fontsize=6)
    fig.tight_layout()
    return fig


def plot_importance(importance: pd.DataFrame, top: int = 12) -> Figure:
    """Horizontal bars of the most important features of each tree."""
    apply_style()
    fig, axes = plt.subplots(1, 2, figsize=(10, 4))
    for ax, (name, color) in zip(
        axes,
        (("classifier", PALETTE["primary"]), ("regressor", PALETTE["secondary"])),
        strict=True,
    ):
        d = importance[importance["model"] == name].nsmallest(top, "rank").iloc[::-1]
        ax.barh(
            d["feature"].str.replace("ingredient:", "", regex=False), d["importance"], color=color
        )
        ax.set_title(f"Decision-tree {name}")
        ax.set_xlabel("impurity-based importance")
        ax.tick_params(axis="y", labelsize=7)
    fig.tight_layout()
    return fig


# --------------------------------------------------------------------------- the test run


def previous_test_runs(store: Any) -> list[str]:
    """``modeling_tree`` versions that record a test-set evaluation (started or finished)."""
    found = []
    for v in store.versions(STAGE):
        path = store.stage_dir(STAGE) / v / "manifest.json"
        if path.is_file():
            params = json.loads(path.read_text(encoding="utf-8")).get("params", {})
            if params.get("kind") in ("final_test", "final_test_started"):
                found.append(v)
    return found


@contextmanager
def _test_guard_unlocked(reason: str) -> Iterator[None]:
    previous = M.TEST_EVALUATION_UNLOCKED
    M.TEST_EVALUATION_UNLOCKED = True
    logger.warning("test-set guard UNLOCKED: %s", reason)
    try:
        yield
    finally:
        M.TEST_EVALUATION_UNLOCKED = previous
        logger.warning("test-set guard locked again")


def final_test_evaluation(
    store: Any,
    data: ModelingData,
    targets_test: pd.DataFrame,
    selection: Mapping[str, Any],
    features: TreeFeatures,
    tcfg: Mapping[str, Any],
    random_state: int,
    inputs: Sequence[Any],
    *,
    allow_test: bool = False,
) -> Any:
    """Score the selected trees on the TEST set exactly once and save the run.

    A ``final_test_started`` version is written before anything is scored, so a crash afterwards
    still counts as "test set used".

    Raises:
        TestSetAccessError: ``allow_test`` is not set, or a ``modeling_tree`` version already
            records a test evaluation.
    """
    if not allow_test:
        raise M.TestSetAccessError("final_test_evaluation needs allow_test=True")
    previous = previous_test_runs(store)
    if previous:
        raise M.TestSetAccessError(
            f"the test set was already evaluated ({STAGE}/{previous[0]}); it is used only once"
        )
    test = data.rows(targets_test, None)
    leak = pd.Index(test["recipe_id"]).intersection(
        pd.Index(np.concatenate([data.targets_train["recipe_id"], data.targets_val["recipe_id"]]))
    )
    if len(leak):
        raise ValueError(f"{len(leak)} test recipes also appear in train / val")

    started = datetime.now(UTC).isoformat(timespec="seconds")
    marker = store.save(
        STAGE,
        {"test_log": {"event": "test set evaluation started", "started_utc": started}},
        inputs=inputs,
        params={"kind": "final_test_started", "started_utc": started, "allow_test": True},
    )
    models = build_models(selection, data, features, tcfg, random_state)
    X = features.rows(test)
    guard = {
        "recipe_ids": test["recipe_id"].to_numpy(),
        "held_out": M.HeldOutRecipes.from_targets(targets_test),
    }
    with _test_guard_unlocked("P2b final evaluation of the selected decision trees"):
        y_pred = models["classifier"].predict(X)
        y_true = test["rating_class"].to_numpy()
        cls = pd.DataFrame(
            [
                {
                    "model": "tuned_tree_classifier",
                    **M.evaluate_classification(
                        y_true, y_pred, data.labels, split="test", allow_test=True, **guard
                    ),
                }
            ]
        )
        reg = pd.DataFrame(
            [
                {
                    "model": "tuned_tree_regressor",
                    **M.evaluate_regression(
                        test["avg_rating"].to_numpy(dtype=np.float64),
                        models["regressor"].predict(X),
                        split="test",
                        allow_test=True,
                        **guard,
                    ),
                }
            ]
        )
    cm = M.confusion_matrix(y_true, y_pred, data.labels).stack().rename("count").reset_index()
    cm.insert(0, "model", "tuned_tree_classifier")
    cm["count"] = cm["count"].astype("int64")
    for df in (cls, reg):
        df["n_recipes"] = df["n_recipes"].astype("int64")
    importance = feature_importance(models, features)
    log = {
        "event": "test set evaluated once",
        "started_utc": started,
        "allow_test": True,
        "n_test_recipes": int(len(test)),
        "marker_version": marker.version,
        "selection": {k: dict(v) for k, v in selection.items() if k != "rule"},
    }
    logger.warning("tree test set evaluated: %s", started)
    return store.save(
        STAGE,
        {
            "test_classification": cls,
            "test_regression": reg,
            "test_confusion": cm,
            "feature_importance": importance,
            "fig_feature_importance": plot_importance(importance),
            "test_log": log,
            "selected_classifier": models["classifier"],
            "selected_regressor": models["regressor"],
        },
        inputs=[*inputs, marker],
        params={"kind": "final_test", "test_evaluation": log},
    )


__all__ = [
    "STAGE",
    "TreeFeatures",
    "best_classification",
    "best_regression",
    "build_models",
    "feature_importance",
    "final_test_evaluation",
    "grid",
    "plot_depth_curve",
    "plot_importance",
    "previous_test_runs",
    "run_grid",
    "selection_summary",
    "validation_comparison",
]
