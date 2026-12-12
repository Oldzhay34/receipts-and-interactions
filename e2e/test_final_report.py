"""The final report and the pipeline's artefacts agree: every token of
``reports/final/report_template.md`` resolves against outputs shaped like the pipeline's
(same stages, version kinds, object names and columns), and each value carries its source.

The values here are synthetic; the real numbers come from running the builder on the shared
DATA_ROOT (Appendix A of the report)."""

from __future__ import annotations

import importlib.util
import sys
from pathlib import Path
from types import ModuleType

import pandas as pd
import pytest

from recsys.io import ArtifactStore

REPO_ROOT = Path(__file__).resolve().parents[1]
BUILDER = REPO_ROOT / "reports" / "final" / "build_final_report.py"


def _builder() -> ModuleType:
    spec = importlib.util.spec_from_file_location("build_final_report", BUILDER)
    assert spec is not None and spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module  # dataclasses look their module up here
    spec.loader.exec_module(module)
    return module


def _summary(split: str) -> pd.DataFrame:
    rows = [
        {
            "system": system,
            "split": split,
            "k": k,
            "n_users": 7,
            "precision": 0.1,
            "recall": 0.5 + i / 100,
            "ndcg": 0.4,
            "hit_rate": 0.5,
        }
        for i, (system, k) in enumerate(
            (s, k) for s in ("not_personalized", "personalized") for k in (5, 10, 20)
        )
    ]
    return pd.DataFrame(rows)


PCFG = {
    "score": {"alpha": 0.7, "bayes_m": 5},
    "recommender": {"beta": 0.3, "gamma": 0.2, "tag_weight": 0.3},
    "evaluation": {"query_size": 3, "relevant_min_rating": 4, "max_users": 3000},
}
COUNTS = {"n_target_users": 9, "n_evaluated_users": 7, "n_personalized_users": 6}


@pytest.fixture()
def outputs(tmp_path: Path) -> Path:
    store = ArtifactStore(tmp_path / "outputs")
    store.save(
        "exploration",
        {
            "basic_counts": pd.DataFrame(
                [
                    {
                        "n_recipes": 1000,
                        "n_interactions": 5000,
                        "n_users": 800,
                        "n_contributors": 90,
                        "n_recipes_without_interactions": 0,
                        "n_duplicate_interactions": 0,
                    }
                ]
            ),
            "rating_counts": pd.DataFrame(
                {
                    "rating": [0, 1, 2, 3, 4, 5],
                    "count": [50, 10, 20, 30, 90, 800],
                    "share_of_rated": [None, 0.01, 0.02, 0.03, 0.09, 0.85],
                }
            ),
        },
    )
    split_rows = [
        {"strategy": s, "split": p, "n_recipes": 10, "n_interactions": 20, "n_users": 5}
        for s in ("group_stratified", "temporal_user")
        for p in ("train", "val", "test")
    ]
    for _ in range(5):  # the report cites splits v5
        store.save("splits", {"split_summary": pd.DataFrame(split_rows)})
    comparison_c = pd.DataFrame(
        {
            "model": ["majority", "prototype_uniform", "tuned"],
            "accuracy": [0.6, 0.6, 0.59],
            "balanced_accuracy": [1 / 3, 0.34, 0.36],
            "macro_f1": [0.26, 0.29, 0.36],
        }
    )
    comparison_r = pd.DataFrame(
        {"model": ["mean", "tuned"], "mae": [0.47, 0.46], "rmse": [0.63, 0.64]}
    )
    selection = {
        "classification": {"distance": "jaccard", "k": 3, "weighting": "uniform", "macro_f1": 0.36},
        "regression": {"distance": "jaccard", "k": 30, "weighting": "uniform", "mae": 0.46},
    }
    store.save(
        "modeling",
        {
            "selection": selection,
            "comparison_classification": comparison_c,
            "comparison_regression": comparison_r,
        },
        params={"kind": "selection"},
    )
    labels = ("low", "medium", "high")
    store.save(
        "modeling",
        {
            "test_classification": pd.DataFrame(
                [
                    {
                        "model": "tuned_classifier",
                        "n_recipes": 700,
                        "accuracy": 0.58,
                        "balanced_accuracy": 0.34,
                        "macro_f1": 0.33,
                    }
                ]
            ),
            "test_regression": pd.DataFrame(
                [{"model": "tuned_regressor", "n_recipes": 700, "mae": 0.44, "rmse": 0.59}]
            ),
            "test_confusion": pd.DataFrame(
                [
                    {"model": "tuned_classifier", "true_label": t, "pred_label": p, "count": 1}
                    for t in labels
                    for p in labels
                ]
            ),
        },
        params={"kind": "final_test"},
    )
    store.save(
        "personalization",
        {"val_summary": _summary("val"), "val_counts": COUNTS},
        params={"kind": "model", "personalization": PCFG},
    )
    store.save(
        "personalization",
        {"test_summary": _summary("test"), "test_counts": COUNTS},
        params={"kind": "final_test"},
    )
    return tmp_path / "outputs"


def test_every_token_of_the_report_resolves(outputs: Path) -> None:
    builder = _builder()
    template = builder.TEMPLATE.read_text(encoding="utf-8")
    result = builder.build(template, builder.OutputsReader(outputs))
    assert result.problems == []
    assert "{{" not in result.text  # no token left
    numbers = [s for s in result.sources if s.detail != "version"]
    assert len(numbers) == len(builder.TOKEN_RE.findall(template)) - sum(
        1 for m in builder.TOKEN_RE.finditer(template) if m.group("kind") == "ver"
    )
    assert all(s.path.startswith("outputs/") for s in result.sources)
    assert "1,000<!-- src: outputs/exploration/v1/basic_counts.parquet" in result.text
    assert "| 85.0%" in result.text  # share_of_rated of 5 stars, percent format
    assert "outputs/splits/v5/split_summary.parquet" in result.text
    assert "final-test version v2" in result.text  # kind=final_test is the newer modeling version


def test_an_unknown_source_is_reported_not_invented(outputs: Path) -> None:
    builder = _builder()
    result = builder.build(
        "x {{num:modeling@kind=final_test/test_classification?model=nope#macro_f1|.4f}} "
        "y {{num:exploration@v9/basic_counts#n_recipes}}",
        builder.OutputsReader(outputs),
    )
    assert len(result.problems) == 2
    assert "[n/a:" in result.text and "selects 0 rows" in result.problems[0]
    out = outputs.parent / "Final_Report.md"
    assert builder.main(["--outputs", str(outputs), "--out", str(out), "--strict"]) == 0
    assert out.with_name("Final_Report_sources.csv").is_file()
