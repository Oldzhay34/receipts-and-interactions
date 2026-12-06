"""Grid search of the kNN rating models on the VALIDATION set and the single test run (P2).

The search space is read from ``config.yaml: modeling`` (nothing is hard-coded here):

* distance: ``jaccard`` / ``cosine`` (binary ingredients), ``tfidf_cosine`` (TF-IDF ingredients,
  IDF from TRAIN recipes) and ``weighted_combined`` (ingredient distance + scaled numeric
  features, :class:`recsys.models.neighbors.ColumnSplitDistance`);
* for ``weighted_combined``: the numeric weight and ``minutes`` as a scaled number or as the
  one-hot ``minutes_bin``;
* class imbalance of the TRAIN reference set: none / random under- / random over-sampling;
* k (1-50) and the vote weighting (uniform, distance, inverse class frequency, both).

One *trial* is one neighbour-search configuration (distance features + imbalance). Its
neighbours are searched once with the largest k; every k and weighting is then scored from that
cache with the same vote functions the models use (:mod:`recsys.models.rating`). Every trial is
written as its own ``modeling`` version (parameters and best metrics in the manifest).

Two phases: ``dev`` runs the whole grid on the 1.9 development sample; ``full`` re-runs the best
configurations (plus the 1.10 prototype configuration, for comparison) on the full train /
validation sets. The final choice is made on ``full`` only. The test set is scored ONCE by
:func:`final_test_evaluation`, which needs ``allow_test=True``, refuses a second run, unlocks the
1.10 guard only for its own duration and records the run (log + manifest).
"""

from __future__ import annotations

import json
import logging
import time
from collections.abc import Iterator, Mapping, Sequence
from contextlib import contextmanager
from dataclasses import dataclass
from datetime import UTC, datetime
from typing import Any

import matplotlib.pyplot as plt
import numpy as np
import pandas as pd
from matplotlib.figure import Figure
from scipy import sparse

from recsys import registry
from recsys.evaluation import metrics as M
from recsys.features.ingredients import IngredientEncoder
from recsys.models.knn import MajorityBaseline, MeanBaseline, catalogue_rows
from recsys.models.neighbors import ColumnSplitDistance, top_k_neighbors
from recsys.models.rating import (
    WEIGHTINGS,
    WeightedRatingClassifierKNN,
    WeightedRatingRegressorKNN,
    class_votes,
    regression_estimate,
    resolve_class_weights,
)
from recsys.viz.style import PALETTE, apply_style

logger = logging.getLogger(__name__)

#: Stage of every modeling artefact (config ``stages``).
STAGE = "modeling"
DISTANCES: tuple[str, ...] = ("jaccard", "cosine", "tfidf_cosine", "weighted_combined")
IMBALANCE: tuple[str, ...] = ("none", "random_under", "random_over")
MINUTES_MODES: tuple[str, ...] = ("numeric", "bin")
PHASES: tuple[str, ...] = ("dev", "full")

_SPEC_COLUMNS = (
    "trial_id",
    "phase",
    "distance",
    "encoding",
    "ingredient_metric",
    "numeric_weight",
    "minutes_mode",
    "imbalance",
)


# --------------------------------------------------------------------------- trial spec


@dataclass(frozen=True)
class TrialSpec:
    """One neighbour-search configuration (everything except k and the vote weighting)."""

    distance: str
    imbalance: str = "none"
    numeric_weight: float | None = None
    minutes_mode: str | None = None
    combined_ingredient_metric: str = "jaccard"

    def __post_init__(self) -> None:
        if self.distance not in DISTANCES:
            raise ValueError(f"unknown distance {self.distance!r}; expected one of {DISTANCES}")
        if self.imbalance not in IMBALANCE:
            raise ValueError(f"unknown imbalance {self.imbalance!r}; expected one of {IMBALANCE}")
        combined = self.distance == "weighted_combined"
        if combined and (self.numeric_weight is None or self.minutes_mode not in MINUTES_MODES):
            raise ValueError("weighted_combined needs numeric_weight and minutes_mode")
        if not combined and (self.numeric_weight is not None or self.minutes_mode is not None):
            raise ValueError(f"{self.distance} takes no numeric_weight / minutes_mode")

    @property
    def encoding(self) -> str:
        return "tfidf" if self.distance == "tfidf_cosine" else "binary"

    @property
    def ingredient_metric(self) -> str:
        if self.distance == "weighted_combined":
            return self.combined_ingredient_metric
        return "cosine" if self.distance == "tfidf_cosine" else self.distance

    @property
    def trial_id(self) -> str:
        name = self.distance
        if self.distance == "weighted_combined":
            name = (
                f"combined({self.ingredient_metric},w={self.numeric_weight:g},"
                f"minutes={self.minutes_mode})"
            )
        return f"{name}|{self.imbalance}"

    def describe(self) -> dict[str, Any]:
        return {
            "trial_id": self.trial_id,
            "distance": self.distance,
            "encoding": self.encoding,
            "ingredient_metric": self.ingredient_metric,
            "numeric_weight": self.numeric_weight,
            "minutes_mode": self.minutes_mode,
            "imbalance": self.imbalance,
        }

    @classmethod
    def from_dict(cls, d: Mapping[str, Any]) -> TrialSpec:
        nw = d.get("numeric_weight")
        mm = d.get("minutes_mode")
        return cls(
            distance=str(d["distance"]),
            imbalance=str(d.get("imbalance", "none")),
            numeric_weight=None if nw is None or pd.isna(nw) else float(nw),
            minutes_mode=None if mm is None or pd.isna(mm) else str(mm),
            combined_ingredient_metric=str(d.get("ingredient_metric", "jaccard"))
            if d.get("distance") == "weighted_combined"
            else "jaccard",
        )


def grid_specs(mcfg: Mapping[str, Any]) -> list[TrialSpec]:
    """Every trial of the ``modeling`` config block, in config order."""
    comb = mcfg.get("combined", {})
    specs: list[TrialSpec] = []
    for distance in mcfg["distances"]:
        for imbalance in mcfg["imbalance"]:
            if distance == "weighted_combined":
                for w in comb["numeric_weights"]:
                    for mm in comb["minutes_modes"]:
                        specs.append(
                            TrialSpec(
                                distance,
                                imbalance,
                                float(w),
                                str(mm),
                                str(comb.get("ingredient_metric", "jaccard")),
                            )
                        )
            else:
                specs.append(TrialSpec(distance, imbalance))
    return specs


# --------------------------------------------------------------------------- data


class TestRecipeLeakError(M.TestSetAccessError):
    """A validation evaluation was given recipes that belong to the test split."""

    __test__ = False


def assert_not_test_recipes(recipe_ids: Sequence[int], test_recipe_ids: Sequence[int]) -> None:
    """Guard on the DATA, not on the split label: refuse any test recipe in a tuning set."""
    overlap = pd.Index(recipe_ids).intersection(pd.Index(test_recipe_ids))
    if len(overlap):
        raise TestRecipeLeakError(
            f"{len(overlap)} evaluated recipes belong to the test split (e.g. {list(overlap[:5])})"
        )


@dataclass
class ModelingData:
    """Everything the search needs from stage ``splits`` (1.9).

    Test LABELS are not held here: only the test recipe ids, for the leak guard.
    """

    catalogue_ids: np.ndarray
    features: pd.DataFrame
    ingredient_matrix: Any
    vocab: list[str]
    train_recipe_ids: np.ndarray
    targets_train: pd.DataFrame
    targets_val: pd.DataFrame
    test_recipe_ids: np.ndarray
    dev_recipe_ids: np.ndarray
    labels: list[str]

    @classmethod
    def from_splits(cls, splits: Any, labels: Sequence[str]) -> ModelingData:
        ga = splits["grouped_assignments"]
        feats = splits["recipe_features"].reset_index(drop=True)
        return cls(
            catalogue_ids=feats["id"].to_numpy(dtype=np.int64),
            features=feats,
            ingredient_matrix=sparse.csr_matrix(splits["ingredient_matrix"]),
            vocab=list(splits["pipeline"].vocab_),
            train_recipe_ids=np.unique(ga.loc[ga["split"] == "train", "recipe_id"].to_numpy()),
            targets_train=splits["targets_train"],
            targets_val=splits["targets_val"],
            test_recipe_ids=splits["targets_test"]["recipe_id"].to_numpy(dtype=np.int64),
            dev_recipe_ids=splits["dev_recipes"]["id"].to_numpy(dtype=np.int64),
            labels=[str(x) for x in labels],
        )

    def rows(self, targets: pd.DataFrame, restrict_to: Sequence[int] | None) -> pd.DataFrame:
        """``recipe_id, row, avg_rating, rating_class`` sorted by recipe_id (row = matrix row)."""
        t = targets
        if restrict_to is not None:
            t = t[t["recipe_id"].isin(pd.Index(restrict_to))]
        t = t.sort_values("recipe_id", kind="mergesort").reset_index(drop=True)
        out = t[["recipe_id", "avg_rating", "rating_class"]].copy()
        out["rating_class"] = out["rating_class"].astype(str)
        out.insert(1, "row", catalogue_rows(self.catalogue_ids, out["recipe_id"].to_numpy()))
        return out


class FeatureFactory:
    """Builds (and caches) the catalogue feature matrix and metric of a :class:`TrialSpec`.

    Rows always follow the catalogue (``splits/recipe_features`` = ingredient matrix rows).
    """

    def __init__(
        self, data: ModelingData, numeric_features: Sequence[str], minutes_labels: Sequence[str]
    ) -> None:
        self.data = data
        self.numeric_features = [c for c in numeric_features if c != "minutes"]
        self.minutes_labels = [str(x) for x in minutes_labels]
        self._cache: dict[tuple[Any, ...], Any] = {}

    def binary(self) -> sparse.csr_matrix:
        if "binary" not in self._cache:
            m = (sparse.csr_matrix(self.data.ingredient_matrix) > 0).astype(np.float32)
            self._cache["binary"] = m.tocsr()
        return self._cache["binary"]

    def tfidf(self) -> sparse.csr_matrix:
        """TF-IDF ingredient matrix; IDF learned on TRAIN recipes only, same vocab as 1.9."""
        if "tfidf" not in self._cache:
            feats = self.data.features
            train = feats[feats["id"].isin(pd.Index(self.data.train_recipe_ids))]
            enc = IngredientEncoder(strategy="tfidf").fit(train)
            if list(enc.vocab_) != list(self.data.vocab):
                raise ValueError("TF-IDF vocab differs from the 1.9 pipeline vocab")
            self._cache["tfidf"] = enc.transform(feats).tocsr()
        return self._cache["tfidf"]

    def numeric(self, minutes_mode: str) -> np.ndarray:
        key = ("numeric", minutes_mode)
        if key not in self._cache:
            feats = self.data.features
            cols = [feats[c].to_numpy(dtype=np.float64) for c in self.numeric_features]
            if minutes_mode == "numeric":
                cols.append(feats["minutes"].to_numpy(dtype=np.float64))
            elif minutes_mode == "bin":
                b = feats["minutes_bin"].astype(str).to_numpy()
                unknown = set(b) - set(self.minutes_labels)
                if unknown:
                    raise ValueError(f"minutes_bin has labels outside the config: {unknown}")
                cols.extend((b == lab).astype(np.float64) for lab in self.minutes_labels)
            else:
                raise ValueError(f"unknown minutes_mode {minutes_mode!r}")
            block = np.column_stack(cols)
            if np.isnan(block).any():
                raise ValueError("numeric features contain NaN")
            self._cache[key] = block
        return self._cache[key]

    def build(self, spec: TrialSpec) -> tuple[Any, Any]:
        """``(catalogue matrix, distance metric)`` of ``spec``."""
        ing = self.tfidf() if spec.encoding == "tfidf" else self.binary()
        if spec.distance != "weighted_combined":
            return ing, registry.create("distance", spec.ingredient_metric)
        key = ("combined", spec.minutes_mode)
        if key not in self._cache:
            num = sparse.csr_matrix(self.numeric(str(spec.minutes_mode)))
            self._cache[key] = sparse.hstack([ing, num], format="csr", dtype=np.float64)
        metric = ColumnSplitDistance(
            spec.ingredient_metric, float(spec.numeric_weight or 0.0), ing.shape[1]
        )
        return self._cache[key], metric


def resample_reference(reference: pd.DataFrame, imbalance: str, random_state: int) -> pd.DataFrame:
    """Apply the imbalance strategy to the TRAIN reference rows (never to validation / test)."""
    if imbalance == "none":
        return reference
    sampler = registry.create("resampler", imbalance, random_state=random_state)
    X, _ = sampler.fit_resample(reference, reference["rating_class"])
    return X.reset_index(drop=True)


# --------------------------------------------------------------------------- one trial


@dataclass
class TrialResult:
    spec: TrialSpec
    phase: str
    classification: pd.DataFrame
    regression: pd.DataFrame
    n_reference: int
    n_eval: int
    seconds: float


def _phase_rows(data: ModelingData, phase: str) -> tuple[pd.DataFrame, pd.DataFrame]:
    if phase not in PHASES:
        raise ValueError(f"unknown phase {phase!r}; expected one of {PHASES}")
    restrict = data.dev_recipe_ids if phase == "dev" else None
    ref = data.rows(data.targets_train, restrict)
    ev = data.rows(data.targets_val, restrict)
    assert_not_test_recipes(ev["recipe_id"], data.test_recipe_ids)
    assert_not_test_recipes(ref["recipe_id"], data.test_recipe_ids)
    return ref, ev


def run_trial(
    spec: TrialSpec,
    data: ModelingData,
    factory: FeatureFactory,
    mcfg: Mapping[str, Any],
    phase: str,
    random_state: int,
) -> TrialResult:
    """Search neighbours once (largest k) and score every k x weighting on validation."""
    t0 = time.perf_counter()
    ref, ev = _phase_rows(data, phase)
    ref = resample_reference(ref, spec.imbalance, random_state)
    matrix, metric = factory.build(spec)
    ks = sorted({int(k) for k in mcfg["k_values"]})
    eps = float(mcfg["distance_eps"])
    idx, dist = top_k_neighbors(
        metric,
        matrix[ev["row"].to_numpy()],
        matrix[ref["row"].to_numpy()],
        max(ks),
        int(mcfg["batch_size"]),
    )
    y_ref = ref["rating_class"].to_numpy()
    classes = np.unique(y_ref)
    codes = np.searchsorted(classes, y_ref)
    y_val = ev["rating_class"].to_numpy()
    base = spec.describe() | {"phase": phase}

    rows = []
    for weighting in mcfg["weightings"]:
        weights, class_weight = WEIGHTINGS[weighting]
        cw = resolve_class_weights(class_weight, classes, y_ref)
        for k in ks:
            kk = min(k, idx.shape[1])
            proba = class_votes(codes[idx[:, :kk]], dist[:, :kk], len(classes), weights, eps, cw)
            pred = classes[np.argmax(proba, axis=1)]
            m = M.evaluate_classification(y_val, pred, data.labels, split="val")
            rows.append(
                base
                | {"k": k, "weighting": weighting, "n_reference": len(ref)}
                | {
                    key: m[key]
                    for key in ("split", "n_recipes", "accuracy", "balanced_accuracy", "macro_f1")
                }
            )
    cls = pd.DataFrame(rows)

    reg_rows = []
    if spec.imbalance == "none":  # resampling is a classification remedy only
        v_ref = ref["avg_rating"].to_numpy(dtype=np.float64)
        y_avg = ev["avg_rating"].to_numpy(dtype=np.float64)
        for weighting in mcfg["regression_weightings"]:
            weights, _ = WEIGHTINGS[weighting]
            for k in ks:
                kk = min(k, idx.shape[1])
                pred = regression_estimate(v_ref[idx[:, :kk]], dist[:, :kk], weights, eps)
                m = M.evaluate_regression(y_avg, pred, split="val")
                reg_rows.append(
                    base
                    | {"k": k, "weighting": weighting, "n_reference": len(ref)}
                    | {key: m[key] for key in ("split", "n_recipes", "mae", "rmse")}
                )
    reg = pd.DataFrame(reg_rows)
    return TrialResult(
        spec, phase, _typed(cls), _typed(reg), len(ref), len(ev), time.perf_counter() - t0
    )


def _typed(df: pd.DataFrame) -> pd.DataFrame:
    if df.empty:
        return df
    df = df.copy()
    df["numeric_weight"] = df["numeric_weight"].astype("float64")
    df["minutes_mode"] = df["minutes_mode"].astype("object")
    for c in ("k", "n_reference", "n_recipes"):
        df[c] = df[c].astype("int64")
    return df


def best_classification(df: pd.DataFrame) -> pd.Series:
    """Highest macro-F1; ties: higher balanced accuracy, then smaller k, then table order."""
    order = df.assign(_pos=np.arange(len(df))).sort_values(
        ["macro_f1", "balanced_accuracy", "k", "_pos"],
        ascending=[False, False, True, True],
        kind="mergesort",
    )
    return order.iloc[0].drop("_pos")


def best_regression(df: pd.DataFrame) -> pd.Series:
    """Lowest MAE; ties: lower RMSE, then smaller k, then table order."""
    order = df.assign(_pos=np.arange(len(df))).sort_values(
        ["mae", "rmse", "k", "_pos"], ascending=True, kind="mergesort"
    )
    return order.iloc[0].drop("_pos")


def _jsonable(row: pd.Series) -> dict[str, Any]:
    out = {}
    for k, v in row.items():
        if isinstance(v, np.generic):
            v = v.item()
        if isinstance(v, float) and np.isnan(v):
            v = None
        out[str(k)] = v
    return out


def save_trial(
    store: Any, result: TrialResult, inputs: Sequence[Any], schemas: Mapping[str, Any]
) -> Any:
    """Write one trial as one ``modeling`` version (params + best metrics in the manifest)."""
    objects: dict[str, Any] = {"classification": result.classification}
    best: dict[str, Any] = {"classification": _jsonable(best_classification(result.classification))}
    if not result.regression.empty:
        objects["regression"] = result.regression
        best["regression"] = _jsonable(best_regression(result.regression))
    params = {
        "kind": "trial",
        "phase": result.phase,
        "trial": result.spec.describe(),
        "n_reference": result.n_reference,
        "n_eval": result.n_eval,
        "seconds": round(result.seconds, 2),
        "best": best,
    }
    return store.save(
        STAGE,
        objects,
        inputs=inputs,
        params=params,
        schemas={k: v for k, v in schemas.items() if k in objects},
    )


def run_grid(
    store: Any,
    data: ModelingData,
    factory: FeatureFactory,
    mcfg: Mapping[str, Any],
    specs: Sequence[TrialSpec],
    phase: str,
    random_state: int,
    inputs: Sequence[Any],
    schemas: Mapping[str, Any],
) -> tuple[pd.DataFrame, pd.DataFrame, list[str]]:
    """Run and save every trial; returns the concatenated tables and the trial versions."""
    cls, reg, versions = [], [], []
    for i, spec in enumerate(specs, start=1):
        res = run_trial(spec, data, factory, mcfg, phase, random_state)
        saved = save_trial(store, res, inputs, schemas)
        versions.append(saved.version)
        cls.append(res.classification)
        if not res.regression.empty:
            reg.append(res.regression)
        b = best_classification(res.classification)
        logger.info(
            "%s %d/%d %s -> %s: macro-F1 %.4f (k=%d, %s) in %.1fs",
            phase,
            i,
            len(specs),
            spec.trial_id,
            saved.version,
            b["macro_f1"],
            b["k"],
            b["weighting"],
            res.seconds,
        )
        print(
            f"[{phase} {i}/{len(specs)}] {spec.trial_id} -> {STAGE}/{saved.version} "
            f"best macro-F1 {b['macro_f1']:.4f} (k={b['k']}, {b['weighting']}) "
            f"{res.seconds:.1f}s"
        )
    return (
        pd.concat(cls, ignore_index=True),
        pd.concat(reg, ignore_index=True) if reg else pd.DataFrame(),
        versions,
    )


def refine_specs(
    cls: pd.DataFrame,
    reg: pd.DataFrame,
    n_top: int,
    reference: TrialSpec,
) -> list[TrialSpec]:
    """Best ``n_top`` dev configurations for classification and for regression, plus the
    reference (1.10 prototype) configuration; no duplicates, best first."""
    out: list[TrialSpec] = []

    def add(spec: TrialSpec) -> None:
        if spec not in out:
            out.append(spec)

    best_c = cls.groupby("trial_id", sort=False).apply(best_classification, include_groups=False)
    ranked_c = best_c.reset_index().sort_values(
        ["macro_f1", "balanced_accuracy", "k"], ascending=[False, False, True], kind="mergesort"
    )
    for _, row in ranked_c.head(n_top).iterrows():
        add(TrialSpec.from_dict(row))
    if not reg.empty:
        best_r = reg.groupby("trial_id", sort=False).apply(best_regression, include_groups=False)
        ranked_r = best_r.reset_index().sort_values(["mae", "rmse", "k"], kind="mergesort")
        for _, row in ranked_r.head(n_top).iterrows():
            add(TrialSpec.from_dict(row))
    add(reference)
    return out


# --------------------------------------------------------------------------- selection


def selection_summary(
    cls_full: pd.DataFrame, reg_full: pd.DataFrame, trial_versions: Sequence[str]
) -> dict[str, Any]:
    """The chosen classification and regression configurations (full validation only)."""
    if set(cls_full["phase"]) != {"full"}:
        raise ValueError("the final choice is made on the full validation phase only")
    return {
        "classification": _jsonable(best_classification(cls_full)),
        "regression": _jsonable(best_regression(reg_full)),
        "rule": {
            "classification": "max macro_f1; ties: balanced_accuracy, smaller k",
            "regression": "min mae; ties: rmse, smaller k",
            "split": "val (full)",
        },
        "trial_versions": list(trial_versions),
    }


def recommender_config(selection: Mapping[str, Any]) -> dict[str, Any]:
    """Default ``recommender`` config block derived from the selection.

    The recommender scores free-text queries, which have no numeric features, so it uses the
    INGREDIENT part (metric + encoding) of the selected configurations.
    """
    c, r = selection["classification"], selection["regression"]
    return {
        "metric": r["ingredient_metric"],
        "encoding": r["encoding"],
        "rating_neighbors": int(r["k"]),
        "rating_weights": WEIGHTINGS[r["weighting"]][0],
        "classifier": {
            "distance": c["distance"],
            "encoding": c["encoding"],
            "ingredient_metric": c["ingredient_metric"],
            "numeric_weight": c["numeric_weight"],
            "minutes_mode": c["minutes_mode"],
            "imbalance": c["imbalance"],
            "n_neighbors": int(c["k"]),
            "weighting": c["weighting"],
        },
    }


def build_models(
    selection: Mapping[str, Any],
    data: ModelingData,
    factory: FeatureFactory,
    mcfg: Mapping[str, Any],
    random_state: int,
) -> dict[str, Any]:
    """Fit the selected classifier and regressor on the full TRAIN set.

    Returns:
        ``classifier``, ``regressor`` (fitted models) and ``classifier_matrix`` /
        ``regressor_matrix`` (catalogue feature matrices to build query rows from).
    """
    eps = float(mcfg["distance_eps"])
    bs = int(mcfg["batch_size"])
    out: dict[str, Any] = {}
    c = selection["classification"]
    spec_c = TrialSpec.from_dict(c)
    ref = resample_reference(data.rows(data.targets_train, None), spec_c.imbalance, random_state)
    matrix, metric = factory.build(spec_c)
    weights, class_weight = WEIGHTINGS[c["weighting"]]
    out["classifier"] = WeightedRatingClassifierKNN(
        metric, int(c["k"]), weights, class_weight, bs, eps
    ).fit(matrix[ref["row"].to_numpy()], ref["rating_class"].to_numpy())
    out["classifier_matrix"] = matrix

    r = selection["regression"]
    spec_r = TrialSpec.from_dict(r)
    ref_r = data.rows(data.targets_train, None)
    matrix_r, metric_r = factory.build(spec_r)
    out["regressor"] = WeightedRatingRegressorKNN(
        metric_r, int(r["k"]), WEIGHTINGS[r["weighting"]][0], bs, eps
    ).fit(matrix_r[ref_r["row"].to_numpy()], ref_r["avg_rating"].to_numpy())
    out["regressor_matrix"] = matrix_r
    return out


def validation_comparison(
    selection: Mapping[str, Any],
    cls_full: pd.DataFrame,
    reg_full: pd.DataFrame,
    data: ModelingData,
    reference: TrialSpec,
    prototype_k: int,
) -> tuple[pd.DataFrame, pd.DataFrame]:
    """Baselines vs the 1.10 prototype configuration vs the tuned models, full validation."""
    ref, ev = _phase_rows(data, "full")
    y_val = ev["rating_class"].to_numpy()
    maj = MajorityBaseline().fit(None, ref["rating_class"])
    rows = [
        {
            "model": "majority",
            **M.evaluate_classification(y_val, maj.predict(ev), data.labels, split="val"),
        }
    ]
    keep = ["split", "n_recipes", "accuracy", "balanced_accuracy", "macro_f1"]
    proto = cls_full[(cls_full["trial_id"] == reference.trial_id) & (cls_full["k"] == prototype_k)]
    for w in ("uniform", "distance"):
        hit = proto[proto["weighting"] == w]
        if len(hit):
            rows.append({"model": f"prototype_{w}"} | hit.iloc[0][keep].to_dict())
    c = selection["classification"]
    rows.append({"model": "tuned"} | {k: c[k] for k in keep})
    cls_cmp = pd.DataFrame(rows)
    cls_cmp["n_recipes"] = cls_cmp["n_recipes"].astype("int64")

    y_avg = ev["avg_rating"].to_numpy(dtype=np.float64)
    mean = MeanBaseline().fit(None, ref["avg_rating"])
    rrows = [{"model": "mean", **M.evaluate_regression(y_avg, mean.predict(ev), split="val")}]
    keep_r = ["split", "n_recipes", "mae", "rmse"]
    proto_r = reg_full[
        (reg_full["trial_id"] == reference.trial_id) & (reg_full["k"] == prototype_k)
    ]
    for w in ("uniform", "distance"):
        hit = proto_r[proto_r["weighting"] == w]
        if len(hit):
            rrows.append({"model": f"prototype_{w}"} | hit.iloc[0][keep_r].to_dict())
    r = selection["regression"]
    rrows.append({"model": "tuned"} | {k: r[k] for k in keep_r})
    reg_cmp = pd.DataFrame(rrows)
    reg_cmp["n_recipes"] = reg_cmp["n_recipes"].astype("int64")
    return cls_cmp, reg_cmp


# --------------------------------------------------------------------------- plots


def plot_k_curve(
    cls: pd.DataFrame, selected_trial: str | None = None, baseline: float | None = None
) -> Figure:
    """Validation macro-F1 against k: one line per trial (its best weighting)."""
    apply_style()
    fig, ax = plt.subplots(figsize=(9.5, 5.2))
    colors = [PALETTE[c] for c in ("primary", "accent", "neutral", "highlight", "muted")]
    for i, (trial, g) in enumerate(cls.groupby("trial_id", sort=False)):
        w = best_classification(g)["weighting"]
        line = g[g["weighting"] == w].sort_values("k")
        chosen = trial == selected_trial
        ax.plot(
            line["k"],
            line["macro_f1"],
            marker="o",
            markersize=3.5 if not chosen else 5,
            linewidth=2.6 if chosen else 1.3,
            color=PALETTE["secondary"] if chosen else colors[i % len(colors)],
            label=f"{trial} [{w}]" + (" (selected)" if chosen else ""),
        )
    if baseline is not None:
        ax.axhline(
            baseline,
            color=PALETTE["muted"],
            linestyle="--",
            linewidth=1.2,
            label="majority baseline",
        )
    ax.set_xlabel("k (neighbours)")
    ax.set_ylabel("macro-F1 (validation)")
    ax.set_title("Validation macro-F1 by k")
    ax.legend(fontsize=7.5, loc="best")
    fig.tight_layout()
    return fig


def plot_metric_comparison(cls_cmp: pd.DataFrame, reg_cmp: pd.DataFrame) -> Figure:
    """Grouped bars: classification metrics (left) and regression errors (right)."""
    apply_style()
    fig, (a1, a2) = plt.subplots(1, 2, figsize=(11.5, 4.8), gridspec_kw={"width_ratios": [3, 2]})
    colors = [PALETTE["muted"], PALETTE["neutral"], PALETTE["accent"], PALETTE["primary"]]
    for ax, df, mets, title in (
        (a1, cls_cmp, ["accuracy", "balanced_accuracy", "macro_f1"], "Classification"),
        (a2, reg_cmp, ["mae", "rmse"], "Regression (lower is better)"),
    ):
        x = np.arange(len(mets))
        width = 0.8 / len(df)
        for i, (_, row) in enumerate(df.iterrows()):
            vals = [float(row[m]) for m in mets]
            bars = ax.bar(
                x + i * width,
                vals,
                width,
                label=row["model"],
                color=colors[min(i, len(colors) - 1)]
                if row["model"] != "tuned"
                else PALETTE["secondary"],
            )
            ax.bar_label(bars, fmt="%.3f", fontsize=6.5, padding=1)
        ax.set_xticks(x + width * (len(df) - 1) / 2)
        ax.set_xticklabels(mets)
        ax.set_title(title)
        ax.legend(fontsize=7.5)
    fig.suptitle("Validation metrics: baselines vs prototype vs tuned kNN", fontweight="bold")
    fig.tight_layout()
    return fig


# --------------------------------------------------------------------------- the test run


def previous_test_runs(store: Any) -> list[str]:
    """``modeling`` versions that record a test-set evaluation (started or finished)."""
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
    """Open the 1.10 test guard for the duration of the block only, and log it."""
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
    factory: FeatureFactory,
    mcfg: Mapping[str, Any],
    random_state: int,
    inputs: Sequence[Any],
    schemas: Mapping[str, Any],
    *,
    allow_test: bool = False,
) -> Any:
    """Score the selected models on the TEST set exactly once and save the run.

    Args:
        allow_test: Must be ``True`` (explicit opt-in); otherwise the call is refused.

    Before anything is scored, a ``final_test_started`` version is written, so a crash or a
    failed save afterwards still counts as "test set used" (the results follow as ``final_test``).

    Raises:
        TestSetAccessError: ``allow_test`` is not set, or a ``modeling`` version already records a
            test evaluation (the test set is used once).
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
    models = build_models(selection, data, factory, mcfg, random_state)
    rows = test["row"].to_numpy()
    # data check of the 1.10 guard: the evaluated recipes must be exactly test recipes
    guard = {
        "recipe_ids": test["recipe_id"].to_numpy(),
        "held_out": M.HeldOutRecipes.from_targets(targets_test),
    }
    with _test_guard_unlocked("P2 final evaluation of the selected kNN models"):
        y_pred = models["classifier"].predict(models["classifier_matrix"][rows])
        y_true = test["rating_class"].to_numpy()
        cls = pd.DataFrame(
            [
                {
                    "model": "tuned_classifier",
                    **M.evaluate_classification(
                        y_true, y_pred, data.labels, split="test", allow_test=True, **guard
                    ),
                }
            ]
        )
        r_pred = models["regressor"].predict(models["regressor_matrix"][rows])
        reg = pd.DataFrame(
            [
                {
                    "model": "tuned_regressor",
                    **M.evaluate_regression(
                        test["avg_rating"].to_numpy(dtype=np.float64),
                        r_pred,
                        split="test",
                        allow_test=True,
                        **guard,
                    ),
                }
            ]
        )
    cm = M.confusion_matrix(y_true, y_pred, data.labels).stack().rename("count").reset_index()
    cm.insert(0, "model", "tuned_classifier")
    cm["count"] = cm["count"].astype("int64")
    for df in (cls, reg):
        df["n_recipes"] = df["n_recipes"].astype("int64")
    log = {
        "event": "test set evaluated once",
        "started_utc": started,
        "allow_test": True,
        "n_test_recipes": int(len(test)),
        "marker_version": marker.version,
        "selection": dict(selection),
    }
    logger.warning(
        "test set evaluated: %s", json.dumps({k: log[k] for k in ("started_utc", "n_test_recipes")})
    )
    objects = {
        "test_classification": cls,
        "test_regression": reg,
        "test_confusion": cm,
        "test_log": log,
        "selected_classifier": models["classifier"],
        "selected_regressor": models["regressor"],
    }
    return store.save(
        STAGE,
        objects,
        inputs=[*inputs, marker],
        params={"kind": "final_test", "test_evaluation": log},
        schemas={k: v for k, v in schemas.items() if k in objects},
    )


__all__ = [
    "STAGE",
    "FeatureFactory",
    "ModelingData",
    "TestRecipeLeakError",
    "TrialResult",
    "TrialSpec",
    "assert_not_test_recipes",
    "best_classification",
    "best_regression",
    "build_models",
    "final_test_evaluation",
    "grid_specs",
    "plot_k_curve",
    "plot_metric_comparison",
    "recommender_config",
    "refine_specs",
    "resample_reference",
    "run_grid",
    "run_trial",
    "save_trial",
    "selection_summary",
    "previous_test_runs",
    "validation_comparison",
]
