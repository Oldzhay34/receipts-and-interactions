# Ingredient-Based Recipe Recommendation with kNN — Final Report

CME 4403 · Food.com (RAW_recipes, RAW_interactions)

> Every number in this report is read from a versioned pipeline output by
> `reports/final/build_final_report.py`; the source file of each value follows it as an HTML
> comment and is listed in Appendix B. Detailed Phase 1 analysis (data quality, missing values,
> outliers, ingredients, visualisations, binning, scaling, sampling, kNN prototype) is in the
> Phase 1 report (`reports/Phase1_Report.docx`, built from `reports/sections/`); this report
> summarises it and adds modelling, personalisation, the application and its integration tests.

## 1. Problem and scope

A user types the ingredients they have; the system returns recipes that use them, each with an
estimated rating, and re-ranks the list with the user's own past ratings once they have rated
recipes. Only `RAW_recipes.csv` and `RAW_interactions.csv` are used; the preprocessed `PP_` files
and ready-made splits are not. The delivered system has three parts: a reproducible data and
model pipeline (`src/recsys`, notebooks 00–30), a FastAPI backend that serves the selected model
(`backend/`), and a Flutter mobile client (`mobile/`). They are bound together by one API contract
(`api/openapi.json`) and tested end to end (`e2e/`).

## 2. Data (Phase 1 summary)

| Quantity | Value |
|---|---|
| Recipes | {{num:exploration@v1/basic_counts#n_recipes|,d}} |
| Interactions (reviews) | {{num:exploration@v1/basic_counts#n_interactions|,d}} |
| Users | {{num:exploration@v1/basic_counts#n_users|,d}} |
| Recipe contributors | {{num:exploration@v1/basic_counts#n_contributors|,d}} |
| Duplicate interactions | {{num:exploration@v1/basic_counts#n_duplicate_interactions|,d}} |
| Recipes without any interaction | {{num:exploration@v1/basic_counts#n_recipes_without_interactions|,d}} |
| Reviews without stars (rating = 0) | {{num:exploration@v1/rating_counts?rating=0#count|,d}} |
| Share of 5-star ratings among rated reviews | {{num:exploration@v1/rating_counts?rating=5#share_of_rated|.1%}} |

Ratings are heavily skewed towards 5 stars, so accuracy alone is misleading: a majority-class
baseline is reported for every model and the classification metrics are macro-F1 and balanced
accuracy, with MAE / RMSE for the regression view. A rating of 0 means "reviewed without stars"
and is treated as missing, not as a bad rating.

**Preprocessing** (fitted on training data only, applied unchanged to validation and test):
rating 0 → missing; `minutes` = 0 → missing and imputed with group medians (main tag × number of
steps); invalid values (e.g. more than one year of cooking time) → missing; the upper tail of
skewed numeric columns clipped at the training 99th percentile and log-transformed; ingredient
strings normalised (lower case, cooking words removed, singular) and rare ingredients dropped;
numeric features min–max scaled. All steps are scikit-learn transformers chained in one pipeline
(`recsys.pipeline.build.PreprocessingPipeline`) whose fitted state is stored with the splits.

**Splits.** Two splits of the interactions, never of the recipe catalogue (every recipe stays
recommendable):

| Split | Train | Validation | Test |
|---|---|---|---|
| Grouped by recipe, stratified by rating class — recipes | {{num:splits@v5/split_summary?strategy=group_stratified&split=train#n_recipes|,d}} | {{num:splits@v5/split_summary?strategy=group_stratified&split=val#n_recipes|,d}} | {{num:splits@v5/split_summary?strategy=group_stratified&split=test#n_recipes|,d}} |
| Grouped — interactions | {{num:splits@v5/split_summary?strategy=group_stratified&split=train#n_interactions|,d}} | {{num:splits@v5/split_summary?strategy=group_stratified&split=val#n_interactions|,d}} | {{num:splits@v5/split_summary?strategy=group_stratified&split=test#n_interactions|,d}} |
| Per user by time (personalisation) — users | {{num:splits@v5/split_summary?strategy=temporal_user&split=train#n_users|,d}} | {{num:splits@v5/split_summary?strategy=temporal_user&split=val#n_users|,d}} | {{num:splits@v5/split_summary?strategy=temporal_user&split=test#n_users|,d}} |

The grouped split (source version {{ver:splits@v5}}) evaluates rating prediction for recipes the
model has never seen; the temporal split holds out each user's most recent interactions and
evaluates personalisation. Recipe averages, rating counts, clip bounds, bin edges, scalers and
user profiles are computed from training rows only.

## 3. Rating models (Phase 2)

kNN over recipes: a recipe's rating class (low / medium / high) and its average rating are
predicted from its k most similar training recipes. Distances: Jaccard or cosine on the binary
ingredient vector (Euclidean is not used and the binary vector is not normalised), optionally
combined with scaled numeric features (`distance/weighted_combined`). A grid over k, distance,
neighbour weighting (uniform, distance, inverse class frequency), numeric weight and imbalance
handling was run on the validation split, every trial stored as its own version.

**Selected on validation** (selection version {{ver:modeling@kind=selection}}):

| Task | Distance | k | Weighting | Validation score |
|---|---|---|---|---|
| Classification | {{num:modeling@kind=selection/selection#classification.distance}} | {{num:modeling@kind=selection/selection#classification.k}} | {{num:modeling@kind=selection/selection#classification.weighting}} | macro-F1 {{num:modeling@kind=selection/selection#classification.macro_f1|.4f}} |
| Regression | {{num:modeling@kind=selection/selection#regression.distance}} | {{num:modeling@kind=selection/selection#regression.k}} | {{num:modeling@kind=selection/selection#regression.weighting}} | MAE {{num:modeling@kind=selection/selection#regression.mae|.4f}} |

**Validation comparison** with the baselines and the Phase 1 prototype:

| Model | Accuracy | Balanced accuracy | Macro-F1 |
|---|---|---|---|
| Majority class | {{num:modeling@kind=selection/comparison_classification?model=majority#accuracy|.4f}} | {{num:modeling@kind=selection/comparison_classification?model=majority#balanced_accuracy|.4f}} | {{num:modeling@kind=selection/comparison_classification?model=majority#macro_f1|.4f}} |
| Prototype kNN (uniform) | {{num:modeling@kind=selection/comparison_classification?model=prototype_uniform#accuracy|.4f}} | {{num:modeling@kind=selection/comparison_classification?model=prototype_uniform#balanced_accuracy|.4f}} | {{num:modeling@kind=selection/comparison_classification?model=prototype_uniform#macro_f1|.4f}} |
| Tuned kNN | {{num:modeling@kind=selection/comparison_classification?model=tuned#accuracy|.4f}} | {{num:modeling@kind=selection/comparison_classification?model=tuned#balanced_accuracy|.4f}} | {{num:modeling@kind=selection/comparison_classification?model=tuned#macro_f1|.4f}} |

| Model | MAE | RMSE |
|---|---|---|
| Training mean | {{num:modeling@kind=selection/comparison_regression?model=mean#mae|.4f}} | {{num:modeling@kind=selection/comparison_regression?model=mean#rmse|.4f}} |
| Tuned kNN | {{num:modeling@kind=selection/comparison_regression?model=tuned#mae|.4f}} | {{num:modeling@kind=selection/comparison_regression?model=tuned#rmse|.4f}} |

**Test set — evaluated once** (final-test version {{ver:modeling@kind=final_test}}; the test lock
refuses a second run):

| Model | Recipes | Accuracy | Balanced accuracy | Macro-F1 | MAE | RMSE |
|---|---|---|---|---|---|---|
| Tuned kNN | {{num:modeling@kind=final_test/test_classification?model=tuned_classifier#n_recipes|,d}} | {{num:modeling@kind=final_test/test_classification?model=tuned_classifier#accuracy|.4f}} | {{num:modeling@kind=final_test/test_classification?model=tuned_classifier#balanced_accuracy|.4f}} | {{num:modeling@kind=final_test/test_classification?model=tuned_classifier#macro_f1|.4f}} | {{num:modeling@kind=final_test/test_regression?model=tuned_regressor#mae|.4f}} | {{num:modeling@kind=final_test/test_regression?model=tuned_regressor#rmse|.4f}} |

Confusion matrix of the test classification (rows = true class):

| True \ Predicted | low | medium | high |
|---|---|---|---|
| low | {{num:modeling@kind=final_test/test_confusion?true_label=low&pred_label=low#count|,d}} | {{num:modeling@kind=final_test/test_confusion?true_label=low&pred_label=medium#count|,d}} | {{num:modeling@kind=final_test/test_confusion?true_label=low&pred_label=high#count|,d}} |
| medium | {{num:modeling@kind=final_test/test_confusion?true_label=medium&pred_label=low#count|,d}} | {{num:modeling@kind=final_test/test_confusion?true_label=medium&pred_label=medium#count|,d}} | {{num:modeling@kind=final_test/test_confusion?true_label=medium&pred_label=high#count|,d}} |
| high | {{num:modeling@kind=final_test/test_confusion?true_label=high&pred_label=low#count|,d}} | {{num:modeling@kind=final_test/test_confusion?true_label=high&pred_label=medium#count|,d}} | {{num:modeling@kind=final_test/test_confusion?true_label=high&pred_label=high#count|,d}} |

Ingredients carry only weak information about how well a recipe is rated. The tuned classifier
beats the majority baseline on the class-balanced metrics (balanced accuracy and macro-F1), and its
test scores are close to its validation scores, so the selection did not overfit the validation
set. Its plain accuracy is lower than the majority baseline's, because the baseline always
predicts the dominant "high" class while the tuned model trades some of those hits for correct
"low" and "medium" predictions. The minority classes remain hard: most "low" and "medium" recipes
are still predicted as a higher class (first two rows of the confusion matrix). The selected
classifier uses very few neighbours (k above), which keeps rare classes visible but makes single
predictions noisy. For the regression view the tuned model is only slightly better than predicting
the training mean. For the application the model's role is therefore to *rank* by ingredient
similarity and to attach a rating estimate, not to be a precise rating predictor.

## 4. Personalisation (Phase 3)

The served recommender is a chain of three interchangeable `Recommender` implementations:

1. `KNNRecipeRecommender` — the ingredient kNN (candidate recipes for the query);
2. `ScoredRecommender` — hybrid score of similarity and a Bayesian-average rating
   (α = {{num:personalization@kind=model/manifest#params.personalization.score.alpha}},
   prior weight m = {{num:personalization@kind=model/manifest#params.personalization.score.bayes_m}});
3. `PersonalizedRecommender` — adds the similarity of each candidate to the user's taste profile
   (weighted mean ingredient and tag vector of the recipes the user rated 4 or 5;
   β = {{num:personalization@kind=model/manifest#params.personalization.recommender.beta}},
   tag weight {{num:personalization@kind=model/manifest#params.personalization.recommender.tag_weight}})
   and mixes in popularity for users without a profile (cold start).

Evaluation on the temporal split: for each user, a query is drawn from the held-out recipe
(query size {{num:personalization@kind=model/manifest#params.personalization.evaluation.query_size}}
ingredients) and the held-out recipes rated at least
{{num:personalization@kind=model/manifest#params.personalization.evaluation.relevant_min_rating}}
are the relevant items.

**Validation** (model version {{ver:personalization@kind=model}}, users evaluated:
{{num:personalization@kind=model/val_counts#n_evaluated_users|,d}}):

| System | Recall@10 | NDCG@10 | Hit rate@10 | Recall@20 | NDCG@20 |
|---|---|---|---|---|---|
| Not personalised | {{num:personalization@kind=model/val_summary?system=not_personalized&k=10#recall|.4f}} | {{num:personalization@kind=model/val_summary?system=not_personalized&k=10#ndcg|.4f}} | {{num:personalization@kind=model/val_summary?system=not_personalized&k=10#hit_rate|.4f}} | {{num:personalization@kind=model/val_summary?system=not_personalized&k=20#recall|.4f}} | {{num:personalization@kind=model/val_summary?system=not_personalized&k=20#ndcg|.4f}} |
| Personalised | {{num:personalization@kind=model/val_summary?system=personalized&k=10#recall|.4f}} | {{num:personalization@kind=model/val_summary?system=personalized&k=10#ndcg|.4f}} | {{num:personalization@kind=model/val_summary?system=personalized&k=10#hit_rate|.4f}} | {{num:personalization@kind=model/val_summary?system=personalized&k=20#recall|.4f}} | {{num:personalization@kind=model/val_summary?system=personalized&k=20#ndcg|.4f}} |

**Test — evaluated once** (version {{ver:personalization@kind=final_test}}, users evaluated:
{{num:personalization@kind=final_test/test_counts#n_evaluated_users|,d}}):

| System | Recall@10 | NDCG@10 | Hit rate@10 | Recall@20 | NDCG@20 |
|---|---|---|---|---|---|
| Not personalised | {{num:personalization@kind=final_test/test_summary?system=not_personalized&k=10#recall|.4f}} | {{num:personalization@kind=final_test/test_summary?system=not_personalized&k=10#ndcg|.4f}} | {{num:personalization@kind=final_test/test_summary?system=not_personalized&k=10#hit_rate|.4f}} | {{num:personalization@kind=final_test/test_summary?system=not_personalized&k=20#recall|.4f}} | {{num:personalization@kind=final_test/test_summary?system=not_personalized&k=20#ndcg|.4f}} |
| Personalised | {{num:personalization@kind=final_test/test_summary?system=personalized&k=10#recall|.4f}} | {{num:personalization@kind=final_test/test_summary?system=personalized&k=10#ndcg|.4f}} | {{num:personalization@kind=final_test/test_summary?system=personalized&k=10#hit_rate|.4f}} | {{num:personalization@kind=final_test/test_summary?system=personalized&k=20#recall|.4f}} | {{num:personalization@kind=final_test/test_summary?system=personalized&k=20#ndcg|.4f}} |

**Reading the numbers.** The temporal split holds out one interaction per user for validation and
one for test, so each evaluated user has exactly one relevant recipe and Recall@k equals the hit
rate. The evaluated users are a seeded random sample of at most
{{num:personalization@kind=model/manifest#params.personalization.evaluation.max_users|,d}} users
per split. The query is a few ingredients of that recipe; the recipe therefore contains the query,
but it competes with every other recipe that contains the same ingredients, and both systems place
it in the top 10 for fewer than half of the users. Both systems rank the same candidate pool, so
the difference between the two rows is the effect of the taste profile: the personalised ranking is
higher on every metric and at both cut-offs, on validation and again on the single test run, i.e.
the direction chosen on validation holds on unseen data.

## 5. System architecture

```mermaid
flowchart LR
  subgraph Pipeline["Data and model pipeline (Colab, src/recsys)"]
    RAW[RAW_recipes / RAW_interactions] --> LOAD[load + contracts]
    LOAD --> PRE[cleaning, outliers, ingredients,<br/>binning, scaling]
    PRE --> SPLIT[grouped + temporal splits<br/>fitted pipeline]
    SPLIT --> MOD[kNN grid, selection,<br/>one test run]
    SPLIT --> PERS[profiles, hybrid score,<br/>personalised evaluation]
  end
  STORE[(ArtifactStore<br/>outputs/stage/vN + manifest)]
  LOAD & PRE & SPLIT & MOD & PERS --> STORE
  subgraph Backend["FastAPI backend (backend/app)"]
    API[api routers] --> SVC[services]
    SVC --> PORTS[/ports: RecommenderProvider,<br/>RecipeCatalog, ProfileUpdater/]
    SVC --> UOW[/UnitOfWork + repositories/]
    PORTS --> PROV[ArtifactRecommenderProvider]
    UOW --> DB[(SQLite / PostgreSQL<br/>users, ratings, favorites,<br/>user_profiles)]
  end
  STORE -- personalization model version --> PROV
  CONTRACT[[api/openapi.json]]
  API -. generates .-> CONTRACT
  subgraph Mobile["Flutter client (mobile/lib)"]
    UI[presentation: pages, widgets] --> CTRL[Riverpod controllers]
    CTRL --> DOM[domain: entities, use cases]
    DOM --> DATA[data: repositories, DTOs, Dio]
  end
  DATA -- HTTPS + JWT --> API
  CONTRACT -. checked against .-> DATA
```

* **Pipeline.** Each notebook only calls `src/recsys`; each stage writes one atomic version under
  `outputs/<stage>/vN/` with a manifest (row counts, schema, sha256, git commit, inputs, params).
* **Backend.** Layers `api → services → ports / repositories`; the services depend on small
  protocols, not on SQLAlchemy or on the model classes. At start-up the newest `personalization`
  version of kind `model` and the exact `splits` / `loaded` versions recorded in its manifest are
  loaded (hashes compared). Endpoints: register, login, refresh, `GET/DELETE /me`,
  `POST /recommend`, `GET /recipes/{id}`, `GET /ingredients/suggest`, `POST /ratings`,
  `DELETE /ratings/{id}`, `GET /me/history`, `POST/DELETE /favorites/{id}`, `GET /me/favorites`.
  Passwords are hashed with argon2id; access and refresh tokens are JWTs.
* **Client.** Flutter with Riverpod, go_router and Dio; presentation / domain / data layers and the
  repository pattern; widgets only render state. Glass design system with opaque fallbacks for
  high contrast and reduced motion; 44 pt touch targets; Dynamic Type; light and dark themes;
  in-app account deletion.

## 6. Where SOLID is applied

| Principle | Where | How |
|---|---|---|
| Single responsibility | `recsys.cleaning.missing`, `recsys.cleaning.outliers`, `recsys.features.*`, `recsys.data.split`, `recsys.models.*`, `recsys.viz.*`; backend `api/`, `services/`, `repositories/`; Flutter `presentation/`, `domain/`, `data/` | One concern per module; computation and plotting are separate functions; notebooks contain no business logic; routers only translate HTTP, services hold the rules, repositories hold SQL. |
| Open / closed | `recsys.registry` (`@register(kind, name)`): imputers, outlier rules, distances, splitters, scalers, models; backend `RecommenderProvider` | A new method is a new registered class selected from `config/config.yaml`; changing the served model is a new artefact version, no API code changes. |
| Liskov substitution | scikit-learn transformers (`BaseEstimator` + `TransformerMixin`); `Recommender` protocol implemented by `KNNRecipeRecommender`, `ScoredRecommender`, `PersonalizedRecommender` | Any transformer drops into the pipeline; the API serves any `Recommender` (a backend test swaps in a plain recommender with only the base fields). |
| Interface segregation | `recsys.interfaces` (`Transformer`, `Splitter`, `DistanceMetric`, `Recommender`); backend `app.services.ports` (`RecipeCatalog`, `IngredientVocabulary`, `ProfileUpdater`, `RecommenderProvider`) and repository protocols | Small protocols; each service asks only for what it uses (the rating service never sees the vocabulary). |
| Dependency inversion | `load_config()` + `DATA_ROOT`; FastAPI dependencies built from `app.state`; `create_app(settings, uow_factory, limiter, provider)`; Riverpod providers in Flutter | Paths and parameters are injected; tests build the same app with another database, clock or model instead of patching globals. |

## 7. Where ACID is applied

| Property | Pipeline (`recsys.io.artifact_store`, `recsys.contracts`) | Application (`backend/app`) |
|---|---|---|
| Atomicity | A version is written to `<stage>/.tmp_<uuid>/`, re-hashed and moved to `vN` with `os.replace`; on any error the temp folder is removed. | One Unit of Work (one transaction) per request. A rating and the taste-profile update commit together; deleting a rating likewise; account deletion removes ratings, favourites, profile and user in one commit. |
| Consistency | Tables are validated against `contracts.py` schemas (columns, dtypes, ranges, uniqueness, split disjointness) before anything is written. | Request validation (Pydantic), database constraints (unique e-mail, one rating and one favourite per user and recipe), and a profile that disagrees with the stored ratings is rebuilt on the next read. |
| Isolation | Each stage writes only to its own folder and reads upstream versions; `random_state` fixed. | Concurrent ratings of one user are serialised by a lock on the user's row, so no rating is lost from the profile. |
| Durability | Versions are never overwritten; manifests record sha256, git commit, inputs and parameters; `LATEST` is updated atomically. | Committed rows persist in SQLite / PostgreSQL; nothing is written outside a commit. |

The end-to-end tests check the application column through the public API: a crash injected in
the middle of an account deletion, a rating, or a rating deletion leaves every table exactly as
before the request (`e2e/test_acid.py`), and a full user journey ends with no row of the deleted
user in any table while another user's data is untouched (`e2e/test_user_journey.py`).

## 8. Integration and testing

* **End to end** (`e2e/test_user_journey.py`): register → sign in → ingredient autocomplete →
  recommendations (without a token: refused with 401; signed in without ratings: cold start) → two
  5-star ratings → recommendations become personalised and their scores change → favourite →
  recipe detail shows the user's rating and favourite flag → history and favourites lists →
  account deletion → all of the user's rows are gone, old tokens and the password are rejected,
  and the e-mail can register again from zero. The scenario runs on a hand-made catalogue served
  by the real recommender classes and, with `E2E_DATA_ROOT`, on a real model version.
* **Contract** (`e2e/test_flutter_contract.py`): the committed `api/openapi.json` equals what the
  backend generates, and a static scan of the Flutter data layer checks every endpoint, query
  parameter, request key, response key (including nullability of non-null reads) and enum value
  the client uses against it.
* **Report** (`e2e/test_final_report.py`): every number token of this report resolves against
  outputs shaped like the pipeline's (stage, version kind, object, column).
* **Unit and component tests**: pipeline (`tests/`, on fixtures and `data/sample`), backend
  (`backend/tests/`), Flutter widget and golden tests (`mobile/test/`).

## 9. Limitations

* **Weak rating signal.** Ingredients explain little of a recipe's rating; macro-F1 stays far from
  1 and the minority classes are rarely predicted (Section 3).
* **Personalisation protocol.** The evaluation query comes from the target recipe's ingredients
  and each user has a single held-out recipe, so the metrics measure whether the profile moves a
  recipe the user is known to like up among recipes with the same ingredients, not discovery of
  new recipes; the gain is measured on a sample of users, without confidence intervals.
* **Jaccard on short lists.** Recipes with very few ingredients get extreme similarities; very
  common ingredients dominate binary overlap.
* **Serving data.** The served model refits ratings and popularity on all interactions; app users'
  profiles come from the API database, not from Food.com users, so there is no offline evaluation
  of real app users.
* **Operations.** The login rate limiter is in memory (one worker); refresh tokens cannot be
  revoked before expiry; PostgreSQL deployment, full-data start-up time and memory, and iOS /
  VoiceOver checks on a device are not yet measured.

## Appendix A. Reproducing the numbers

```bash
pip install -r requirements.txt -e .
python reports/final/build_final_report.py --outputs <DATA_ROOT>/outputs --strict
```

The builder resolves each token against the outputs folder, writes `Final_Report.md` and
`Final_Report_sources.csv`, and with `--strict` fails if any value cannot be read.
