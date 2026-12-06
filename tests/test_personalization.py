"""P3: score (Bayesian average + hybrid score), user profiles, personalised recommender, ranking
metrics, the temporal test-set guard and notebook 30 (fixtures + data/sample)."""

from __future__ import annotations

import ast
import json
import warnings
from collections.abc import Mapping, Sequence
from pathlib import Path
from typing import Any

import numpy as np
import pandas as pd
import pytest
from scipy import sparse

from recsys.config import REPO_ROOT, Config
from recsys.contracts import SchemaValidationError
from recsys.evaluation.metrics import TestSetAccessError
from recsys.evaluation.ranking_metrics import (
    HeldOutInteractions,
    check_ranking_split,
    evaluate_rankings,
    ndcg_at_k,
    per_user_metrics,
    precision_at_k,
    recall_at_k,
    summarize_metrics,
)
from recsys.interfaces import Recommendation, Recommender, SplitResult
from recsys.io import ArtifactStore, read_artifact_dir
from recsys.models.knn import RecipeRecommendation
from recsys.personalization.evaluation import (
    PersonalizationConfig,
    evaluation_cases,
    final_test_comparison,
    history_and_target,
    previous_test_runs,
)
from recsys.personalization.features import ItemFeatures, encode_tags, tag_vocabulary
from recsys.personalization.profile import (
    ProfileSet,
    UserProfile,
    UserProfileBuilder,
    profile_similarity,
)
from recsys.personalization.recommender import PersonalizedRecommender
from recsys.personalization.schemas import PERSONALIZATION_MODEL_SCHEMA, comparison_schemas
from recsys.ranking.score import (
    BayesianRating,
    HybridScorer,
    Popularity,
    ScoredRecommender,
    bayesian_average,
)

from .conftest import require_sample

NOTEBOOK = REPO_ROOT / "notebooks" / "30_personalization.ipynb"
NOTEBOOK_09 = REPO_ROOT / "notebooks" / "09_split.ipynb"
T0 = pd.Timestamp("2010-01-01")


def _day(n: int) -> pd.Timestamp:
    return T0 + pd.Timedelta(days=n)


# --------------------------------------------------------------------------- tiny catalogue
# 4 recipes, 3 ingredients (a, b, c), 2 tags (x, y).
IDS = [10, 20, 30, 40]
ING = sparse.csr_matrix(np.array([[1, 1, 0], [1, 0, 1], [0, 1, 1], [0, 0, 1]], dtype=np.float32))
TAGS = sparse.csr_matrix(np.array([[1, 0], [0, 1], [1, 1], [0, 1]], dtype=np.float32))


@pytest.fixture()
def items() -> ItemFeatures:
    return ItemFeatures(IDS, ING, TAGS, ["x", "y"])


@pytest.fixture()
def builder(items: ItemFeatures) -> UserProfileBuilder:
    return UserProfileBuilder(items, {4: 1.0, 5: 2.0})


def _inter(rows: list[tuple[int, int, int, int]]) -> pd.DataFrame:
    """(user, recipe, rating, day) rows."""
    return pd.DataFrame(
        {
            "user_id": [r[0] for r in rows],
            "recipe_id": [r[1] for r in rows],
            "rating": [r[2] for r in rows],
            "date": [_day(r[3]) for r in rows],
        }
    )


# --------------------------------------------------------------------------- score


def test_bayesian_average_formula_and_limits() -> None:
    out = bayesian_average(np.array([5.0, 5.0, 2.0]), np.array([1, 100, 0]), 4.0, 5)
    assert out[0] == pytest.approx((5 + 5 * 4) / 6)  # one rating: pulled towards C
    assert out[1] == pytest.approx((500 + 20) / 105)  # many ratings: keeps its mean
    assert out[2] == pytest.approx(4.0)  # no rating: the prior
    with pytest.raises(ValueError):
        bayesian_average(5.0, 0, 4.0, 0)
    with pytest.raises(ValueError):
        bayesian_average(5.0, 1, 4.0, -1)


def test_bayesian_rating_ignores_zero_ratings_and_uses_fitted_data_only() -> None:
    train = _inter([(1, 10, 5, 0), (2, 10, 0, 0), (3, 20, 3, 0), (4, 20, 4, 0)])
    br = BayesianRating(m=2).fit(train)
    assert br.prior_mean_ == pytest.approx(4.0)  # (5 + 3 + 4) / 3, the 0 is "no stars"
    t = br.table_.set_index("recipe_id")
    assert t.loc[10, "n_ratings"] == 1
    assert t.loc[10, "bayes_rating"] == pytest.approx((5 + 2 * 4) / 3)
    assert np.isnan(br.get([30])[0])  # not rated in these interactions
    assert 10 in br and 30 not in br


def test_hybrid_scorer() -> None:
    s = HybridScorer(alpha=0.7)
    assert s.score(1.0, 5.0) == pytest.approx(1.0)
    assert s.score(0.0, 1.0) == pytest.approx(0.0)
    assert s.score(0.5, 3.0) == pytest.approx(0.7 * 0.5 + 0.3 * 0.5)
    with pytest.raises(ValueError):
        s.score(0.5, np.nan)
    with pytest.raises(ValueError):
        HybridScorer(alpha=1.5)


def test_popularity_is_log_scaled_and_zero_for_unknown() -> None:
    p = Popularity().fit(_inter([(1, 10, 5, 0), (2, 10, 0, 0), (3, 10, 4, 0), (1, 20, 5, 0)]))
    got = p.get([10, 20, 99])
    assert got[0] == pytest.approx(1.0)
    assert got[1] == pytest.approx(np.log1p(1) / np.log1p(3))
    assert got[2] == 0.0


class FakeInner:
    """Returns fixed candidates (best similarity first), like KNNRecipeRecommender."""

    def __init__(self, recs: Sequence[RecipeRecommendation]) -> None:
        self.recs = list(recs)
        self.calls: list[tuple[int, int | None]] = []

    def fit(self, recipes: pd.DataFrame, interactions: pd.DataFrame | None = None) -> FakeInner:
        return self

    def recommend(
        self,
        ingredients: Sequence[str],
        k: int = 10,
        user_id: int | None = None,
        filters: Mapping[str, Any] | None = None,
    ) -> list[Recommendation]:
        self.calls.append((k, user_id))
        return list(self.recs[:k])


def _rec(rid: int, sim: float, rating: float, estimated: bool = False) -> RecipeRecommendation:
    return RecipeRecommendation(
        recipe_id=rid,
        score=sim,
        distance=1 - sim,
        predicted_rating=rating,
        similarity=sim,
        rating_is_estimated=estimated,
    )


def test_scored_recommender_uses_bayes_for_rated_and_knn_estimate_for_unrated() -> None:
    inner = FakeInner([_rec(10, 0.9, 1.0), _rec(30, 0.5, 4.9, estimated=True), _rec(20, 0.5, 5.0)])
    ratings = BayesianRating(m=0).fit(_inter([(1, 10, 1, 0), (1, 20, 5, 0)]))
    sr = ScoredRecommender(inner, ratings, HybridScorer(alpha=0.5), candidate_pool=10)
    assert isinstance(sr, Recommender)
    out = sr.recommend(["a"], k=3)
    by_id = {r.recipe_id: r for r in out}
    assert by_id[10].predicted_rating == pytest.approx(1.0)  # Bayesian (m=0: own mean)
    assert by_id[30].predicted_rating == pytest.approx(4.9)  # kNN estimate kept
    assert by_id[10].score == pytest.approx(0.5 * 0.9 + 0.5 * 0.0)
    assert by_id[20].score == pytest.approx(0.5 * 0.5 + 0.5 * 1.0)
    assert [r.recipe_id for r in out] == [20, 30, 10]  # rating moves 20 and 30 above 10
    assert inner.calls[-1][0] == 10  # the candidate pool, not k
    assert all(isinstance(r, RecipeRecommendation) for r in out)  # fields kept


# --------------------------------------------------------------------------- features


def test_tag_vocabulary_drops_rare_and_near_universal_tags() -> None:
    tags = [["all", "a"], ["all", "a"], ["all", "b"], ["all"]]
    vocab = tag_vocabulary(tags, min_count=2, max_df=0.75)
    assert vocab["tag"].tolist() == ["a"]  # "b" too rare, "all" in 100% of recipes
    m = encode_tags(tags, vocab["tag"].tolist())
    assert m.toarray().ravel().tolist() == [1, 1, 0, 0]


def test_item_features_lookup(items: ItemFeatures) -> None:
    assert items.rows([30, 10]).tolist() == [2, 0]
    assert items.contains([10, 99]).tolist() == [True, False]
    with pytest.raises(KeyError):
        items.rows([99])


# --------------------------------------------------------------------------- profiles


def test_profile_is_weighted_mean_of_liked_recipes(builder: UserProfileBuilder) -> None:
    hist = _inter([(1, 10, 5, 0), (1, 20, 4, 1), (1, 30, 2, 2), (1, 40, 0, 3)])
    p = builder.build(hist)[1]
    expected = (2 * ING[0].toarray() + 1 * ING[1].toarray()).ravel() / 3
    assert np.allclose(p.ingredients, expected)
    assert np.allclose(p.tags, (2 * TAGS[0].toarray() + TAGS[1].toarray()).ravel() / 3)
    assert (p.weight_sum, p.n_items) == (3.0, 2)
    assert p.last_date == _day(3)  # every interaction counts for the date


def test_profile_uses_only_the_past(builder: UserProfileBuilder) -> None:
    hist = _inter([(1, 10, 5, 0), (1, 30, 5, 10), (2, 40, 5, 0)])
    ps = builder.build(hist, as_of=_day(5))
    assert np.allclose(ps[1].ingredients, ING[0].toarray().ravel())  # day-10 rating excluded
    per_user = builder.build(hist, as_of={1: _day(0), 2: _day(1)})
    assert 1 not in per_user and 2 in per_user  # strictly before the cut-off
    with pytest.raises(KeyError):
        builder.build(hist, as_of={1: _day(5)})


def test_users_without_liked_recipes_have_no_profile(builder: UserProfileBuilder) -> None:
    ps = builder.build(_inter([(1, 10, 3, 0), (2, 10, 5, 0)]))
    assert list(ps) == [2]


def test_incremental_update_equals_batch_build(builder: UserProfileBuilder) -> None:
    rng = np.random.default_rng(42)
    rows = [(7, int(rng.choice(IDS)), int(rng.integers(0, 6)), d) for d in range(30)]
    hist = _inter(rows)
    batch = builder.build(hist)[7]
    p = builder.empty(7)
    for r in hist.to_dict("records"):
        p = builder.update(p, r)
    assert np.allclose(p.ingredients, batch.ingredients)
    assert np.allclose(p.tags, batch.tags)
    assert p.weight_sum == pytest.approx(batch.weight_sum)
    assert p.n_items == batch.n_items
    assert p.last_date == batch.last_date


def test_update_does_not_mutate_and_remove_undoes_it(builder: UserProfileBuilder) -> None:
    p0 = builder.build(_inter([(1, 10, 5, 0), (1, 20, 4, 1)]))[1]
    p1 = builder.update(p0, {"recipe_id": 30, "rating": 5, "date": _day(2)})
    assert p0.n_items == 2 and p1.n_items == 3
    back = builder.remove(p1, {"recipe_id": 30, "rating": 5})
    assert np.allclose(back.ingredients, p0.ingredients) and back.weight_sum == p0.weight_sum
    low = builder.update(p0, {"recipe_id": 30, "rating": 2, "date": _day(9)})
    assert np.array_equal(low.ingredients, p0.ingredients) and low.last_date == _day(9)
    with pytest.raises(KeyError):
        builder.update(p0, {"recipe_id": 99, "rating": 5})
    empty = builder.remove(
        builder.update(builder.empty(3), {"recipe_id": 10, "rating": 5}),
        {"recipe_id": 10, "rating": 5},
    )
    assert empty.is_empty and not empty.ingredients.any()


def test_profile_bytes_round_trip_and_profile_set_objects(builder: UserProfileBuilder) -> None:
    ps = builder.build(_inter([(1, 10, 5, 0), (2, 20, 4, 1), (2, 30, 5, 2)]))
    p = ps[2]
    q = UserProfile.from_bytes(p.to_bytes())
    assert q.user_id == 2 and np.allclose(q.ingredients, p.ingredients)
    assert q.last_date == p.last_date and q.n_items == p.n_items
    again = ProfileSet.from_objects(ps.objects())
    assert np.allclose(again[2].tags, p.tags) and list(again) == [1, 2]
    from recsys.contracts import validate

    validate(ps.index, PERSONALIZATION_MODEL_SCHEMA["profile_index"])


def test_profile_similarity(builder: UserProfileBuilder, items: ItemFeatures) -> None:
    p = builder.build(_inter([(1, 10, 5, 0)]))[1]  # ingredients a, b; tag x
    sim = profile_similarity(p, items, [10, 40], tag_weight=0.0)
    assert sim[0] == pytest.approx(1.0) and sim[1] == pytest.approx(0.0)
    assert ((0 <= sim) & (sim <= 1)).all()
    assert not profile_similarity(builder.empty(5), items, [10], 0.3).any()


# --------------------------------------------------------------------------- personalised


def _personalized(builder: UserProfileBuilder, items: ItemFeatures, inner: Any):
    profiles = builder.build(_inter([(1, 40, 5, 0)]))  # user 1 likes recipe 40 (ingredient c)
    pop = Popularity().fit(_inter([(9, 20, 5, 0), (8, 20, 5, 0), (7, 10, 5, 0)]))
    return PersonalizedRecommender(inner, profiles, items, pop, 0.5, 0.5, 0.0, candidate_pool=10)


def test_personalized_is_a_transparent_decorator(builder, items) -> None:
    inner = FakeInner([_rec(10, 0.9, 4.0), _rec(20, 0.8, 4.0), _rec(30, 0.7, 4.0)])
    pr = _personalized(builder, items, inner)
    assert isinstance(pr, Recommender)
    assert pr.recommend(["a"], k=2) == inner.recommend(["a"], k=2)  # no user: unchanged
    assert pr.mode(None) == "not_personalized"


def test_profile_reranks_towards_the_users_taste(builder, items) -> None:
    inner = FakeInner([_rec(10, 0.9, 4.0), _rec(20, 0.8, 4.0), _rec(30, 0.7, 4.0)])
    pr = _personalized(builder, items, inner)
    assert pr.mode(1) == "personalized"
    out = pr.recommend(["a"], k=3, user_id=1)
    # recipes 20 and 30 contain c (liked); 10 does not
    assert [r.recipe_id for r in out][-1] == 10
    assert len(pr.recommend(["a"], k=1, user_id=1)) == 1


def test_cold_start_uses_popularity(builder, items) -> None:
    inner = FakeInner([_rec(10, 0.6, 4.0), _rec(30, 0.6, 4.0), _rec(20, 0.6, 4.0)])
    pr = _personalized(builder, items, inner)
    assert pr.mode(12345) == "cold_start"
    out = pr.recommend(["a"], k=3, user_id=12345)
    assert [r.recipe_id for r in out] == [20, 10, 30]  # 2 visits, 1 visit, 0 visits


# --------------------------------------------------------------------------- ranking metrics


def test_ranking_metrics_by_hand() -> None:
    ranked, rel = [5, 1, 7, 2], {1, 2, 9}
    assert precision_at_k(ranked, rel, 2) == pytest.approx(0.5)
    assert recall_at_k(ranked, rel, 4) == pytest.approx(2 / 3)
    dcg = 1 / np.log2(3) + 1 / np.log2(5)
    idcg = 1 + 1 / np.log2(3) + 1 / np.log2(4)
    assert ndcg_at_k(ranked, rel, 4) == pytest.approx(dcg / idcg)
    assert ndcg_at_k([1], {1}, 5) == pytest.approx(1.0)
    assert precision_at_k([1], {1}, 5) == pytest.approx(0.2)  # short list: misses
    with pytest.raises(ValueError):
        recall_at_k(ranked, set(), 3)
    with pytest.raises(ValueError):
        ndcg_at_k(ranked, rel, 0)


def test_metric_tables() -> None:
    per_user = per_user_metrics({1: [3, 4], 2: [9]}, {1: [4], 2: [8], 3: []}, [1, 2])
    assert per_user["user_id"].unique().tolist() == [1, 2]  # user 3 has nothing relevant
    s = summarize_metrics(per_user, "x", "val").set_index("k")
    assert s.loc[2, "recall"] == pytest.approx(0.5) and s.loc[1, "hit_rate"] == 0.0
    assert s.loc[2, "n_users"] == 2


def test_temporal_test_guard() -> None:
    held = HeldOutInteractions.from_frame(_inter([(1, 10, 5, 0), (2, 20, 5, 0)]))
    check_ranking_split("val", [(1, 20), (3, 10)], held)  # same recipes, other users: fine
    with pytest.raises(TestSetAccessError):
        check_ranking_split("val", [(1, 10)], held)
    with pytest.raises(TestSetAccessError):
        check_ranking_split("test", [(1, 10)], held)  # no allow_test
    with pytest.raises(TestSetAccessError):
        check_ranking_split("test", [(1, 10), (1, 20)], held, allow_test=True)
    check_ranking_split("test", [(1, 10), (2, 20)], held, allow_test=True)
    with pytest.raises(ValueError):
        check_ranking_split("train", [], held)
    summary, _ = evaluate_rankings({1: [10]}, {1: [10]}, [1], "x", "test", held, allow_test=True)
    assert summary["precision"].iloc[0] == 1.0


# --------------------------------------------------------------------------- protocol


def _pcfg(cfg: Config, **evaluation: Any) -> PersonalizationConfig:
    block = json.loads(json.dumps(cfg.section("personalization")))
    block["evaluation"].update(evaluation)
    return PersonalizationConfig.from_mapping(block)


def _temporal() -> SplitResult:
    train = _inter([(1, 10, 5, 0), (2, 20, 4, 0), (1, 20, 3, 1)])
    val = _inter([(1, 30, 5, 2), (2, 40, 2, 2)])
    test = _inter([(1, 40, 4, 3), (2, 10, 5, 3)])
    return SplitResult(train, val, test, "temporal_user")


def test_history_and_target_follow_time(cfg: Config) -> None:
    t = _temporal()
    hist, target = history_and_target(t, "test")
    assert len(hist) == 5 and target.equals(t.test)
    bad = SplitResult(t.train, _inter([(1, 30, 5, -5)]), t.test, "temporal_user")
    with pytest.raises(SchemaValidationError):
        history_and_target(bad, "val")
    with pytest.raises(ValueError):
        history_and_target(t, "train")


def test_evaluation_cases_relevance_and_queries(cfg: Config) -> None:
    catalogue = pd.DataFrame(
        {"id": IDS, "ingredients_filtered": [["a", "b"], ["a", "c"], ["b", "c", "d"], []]}
    )
    pcfg = _pcfg(cfg, query_size=2, relevant_min_rating=4, max_users=None)
    cases, counts = evaluation_cases(_temporal().val, catalogue, pcfg, 42)
    assert cases["user_id"].tolist() == [1]  # user 2's val rating is 2: not relevant
    assert counts == {"n_target_users": 2, "n_users_with_relevant": 1, "n_evaluated_users": 1}
    q = cases["query_items"].iloc[0]
    assert len(q) == 2 and set(q) <= {"b", "c", "d"}
    again, _ = evaluation_cases(_temporal().val, catalogue, pcfg, 42)
    assert again["query"].tolist() == cases["query"].tolist()  # seeded


def test_config_checks(cfg: Config) -> None:
    pcfg = PersonalizationConfig.from_mapping(cfg.section("personalization"))
    assert pcfg.ks == (5, 10, 20) and pcfg.rating_weights == {4: 1.0, 5: 2.0}
    block = json.loads(json.dumps(cfg.section("personalization")))
    block["score"]["candidate_pool"] = 3
    with pytest.raises(ValueError):
        PersonalizationConfig.from_mapping(block)


def test_comparison_schemas_only_allow_their_split() -> None:
    from recsys.contracts import validate

    df = pd.DataFrame(
        {
            "system": ["personalized"],
            "split": ["val"],
            "k": [5],
            "n_users": [3],
            "precision": [0.2],
            "recall": [1.0],
            "ndcg": [0.5],
            "hit_rate": [1.0],
        }
    )
    validate(df, comparison_schemas("val", "val")["val_summary"])
    with pytest.raises(SchemaValidationError):
        validate(df, comparison_schemas("test", "test")["test_summary"])


def test_final_test_needs_opt_in(store: ArtifactStore, cfg: Config) -> None:
    with pytest.raises(TestSetAccessError):
        final_test_comparison(store, None, _temporal(), pd.DataFrame(), _pcfg(cfg), 42, [], {})
    assert previous_test_runs(store) == []


# --------------------------------------------------------------------------- notebook


def _code_cells(path: Path) -> list[str]:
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
    test_cells = [src for src in cells[1:] if '"test"' in src]
    assert len(test_cells) == 1 and "allow_test=True" in test_cells[0]
    assert test_cells[0] is cells[-1]  # the test comparison is the last cell


def test_notebook_runs_on_sample(cfg: Config) -> None:
    """Run 09 (to create `splits`) and then 30 on the local sample."""
    import matplotlib

    matplotlib.use("Agg")
    art = read_artifact_dir(require_sample(), names=["recipes", "interactions"])
    cfg.raw["splits"]["dev_sample"]["n_recipes"] = 1000
    cfg.raw["personalization"]["evaluation"]["max_users"] = 200
    store = ArtifactStore.from_config(cfg)
    store.save("loaded", {"recipes": art["recipes"], "interactions": art["interactions"]})
    ns: dict[str, object] = {"CFG": cfg, "display": lambda *a, **k: None}
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        for path in (NOTEBOOK_09, NOTEBOOK):
            for src in _code_cells(path)[1:]:
                exec(compile(src, str(path), "exec"), ns)  # noqa: S102 - our own notebook
    versions = store.versions("personalization")
    assert versions == ["v1", "v2", "v3"]  # model, test marker, test results
    model = store.load("personalization", "v1")
    assert [i["stage"] for i in model.manifest["inputs"]] == ["splits", "loaded"]
    for name, schema in PERSONALIZATION_MODEL_SCHEMA.items():
        assert model.manifest["files"][name]["schema"] == schema.name
    assert set(model["val_summary"]["system"]) == {"not_personalized", "personalized"}
    assert set(model["val_summary"]["split"]) == {"val"}
    assert model["score_params"]["alpha"] == cfg.section("personalization")["score"]["alpha"]
    assert model["val_counts"]["n_evaluated_users"] == 200
    # the profiles were built from the validation history: no later interaction is in them
    temporal_val_first = ns["temporal"].val.groupby("user_id")["date"].min()
    idx = model["profile_index"].set_index("user_id")["last_date"]
    both = idx.index.intersection(temporal_val_first.index)
    assert (idx.loc[both] <= temporal_val_first.loc[both]).all()

    test = store.load("personalization", "v3")
    assert test.manifest["params"]["kind"] == "final_test"
    assert set(test["test_summary"]["split"]) == {"test"}
    assert store.load("personalization", "v2").manifest["params"]["kind"] == "final_test_started"
    with pytest.raises(TestSetAccessError):  # the test comparison runs only once
        exec(compile(_code_cells(NOTEBOOK)[-1], str(NOTEBOOK), "exec"), ns)  # noqa: S102
