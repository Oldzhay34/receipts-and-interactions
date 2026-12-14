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
| Recipes | 231,637<!-- src: outputs/exploration/v1/basic_counts.parquet (n_recipes) --> |
| Interactions (reviews) | 1,132,367<!-- src: outputs/exploration/v1/basic_counts.parquet (n_interactions) --> |
| Users | 226,570<!-- src: outputs/exploration/v1/basic_counts.parquet (n_users) --> |
| Recipe contributors | 27,926<!-- src: outputs/exploration/v1/basic_counts.parquet (n_contributors) --> |
| Duplicate interactions | 0<!-- src: outputs/exploration/v1/basic_counts.parquet (n_duplicate_interactions) --> |
| Recipes without any interaction | 0<!-- src: outputs/exploration/v1/basic_counts.parquet (n_recipes_without_interactions) --> |
| Reviews without stars (rating = 0) | 60,847<!-- src: outputs/exploration/v1/rating_counts.parquet (rating=0 -> count) --> |
| Share of 5-star ratings among rated reviews | 76.2%<!-- src: outputs/exploration/v1/rating_counts.parquet (rating=5 -> share_of_rated) --> |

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
| Grouped by recipe, stratified by rating class — recipes | 162,145<!-- src: outputs/splits/v5/split_summary.parquet (strategy=group_stratified&split=train -> n_recipes) --> | 34,746<!-- src: outputs/splits/v5/split_summary.parquet (strategy=group_stratified&split=val -> n_recipes) --> | 34,746<!-- src: outputs/splits/v5/split_summary.parquet (strategy=group_stratified&split=test -> n_recipes) --> |
| Grouped — interactions | 797,681<!-- src: outputs/splits/v5/split_summary.parquet (strategy=group_stratified&split=train -> n_interactions) --> | 168,511<!-- src: outputs/splits/v5/split_summary.parquet (strategy=group_stratified&split=val -> n_interactions) --> | 166,175<!-- src: outputs/splits/v5/split_summary.parquet (strategy=group_stratified&split=test -> n_interactions) --> |
| Per user by time (personalisation) — users | 226,570<!-- src: outputs/splits/v5/split_summary.parquet (strategy=temporal_user&split=train -> n_users) --> | 23,086<!-- src: outputs/splits/v5/split_summary.parquet (strategy=temporal_user&split=val -> n_users) --> | 23,086<!-- src: outputs/splits/v5/split_summary.parquet (strategy=temporal_user&split=test -> n_users) --> |

The grouped split (source version v5) evaluates rating prediction for recipes the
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

**Selected on validation** (selection version v64):

| Task | Distance | k | Weighting | Validation score |
|---|---|---|---|---|
| Classification | jaccard<!-- src: outputs/modeling/v64/selection.json (classification.distance) --> | 1<!-- src: outputs/modeling/v64/selection.json (classification.k) --> | uniform<!-- src: outputs/modeling/v64/selection.json (classification.weighting) --> | macro-F1 0.3489<!-- src: outputs/modeling/v64/selection.json (classification.macro_f1) --> |
| Regression | weighted_combined<!-- src: outputs/modeling/v64/selection.json (regression.distance) --> | 50<!-- src: outputs/modeling/v64/selection.json (regression.k) --> | distance<!-- src: outputs/modeling/v64/selection.json (regression.weighting) --> | MAE 0.4545<!-- src: outputs/modeling/v64/selection.json (regression.mae) --> |

**Validation comparison** with the baselines and the Phase 1 prototype:

| Model | Accuracy | Balanced accuracy | Macro-F1 |
|---|---|---|---|
| Majority class | 0.6539<!-- src: outputs/modeling/v64/comparison_classification.parquet (model=majority -> accuracy) --> | 0.3333<!-- src: outputs/modeling/v64/comparison_classification.parquet (model=majority -> balanced_accuracy) --> | 0.2636<!-- src: outputs/modeling/v64/comparison_classification.parquet (model=majority -> macro_f1) --> |
| Prototype kNN (uniform) | 0.6420<!-- src: outputs/modeling/v64/comparison_classification.parquet (model=prototype_uniform -> accuracy) --> | 0.3409<!-- src: outputs/modeling/v64/comparison_classification.parquet (model=prototype_uniform -> balanced_accuracy) --> | 0.2996<!-- src: outputs/modeling/v64/comparison_classification.parquet (model=prototype_uniform -> macro_f1) --> |
| Tuned kNN | 0.5318<!-- src: outputs/modeling/v64/comparison_classification.parquet (model=tuned -> accuracy) --> | 0.3487<!-- src: outputs/modeling/v64/comparison_classification.parquet (model=tuned -> balanced_accuracy) --> | 0.3489<!-- src: outputs/modeling/v64/comparison_classification.parquet (model=tuned -> macro_f1) --> |

| Model | MAE | RMSE |
|---|---|---|
| Training mean | 0.4625<!-- src: outputs/modeling/v64/comparison_regression.parquet (model=mean -> mae) --> | 0.6303<!-- src: outputs/modeling/v64/comparison_regression.parquet (model=mean -> rmse) --> |
| Tuned kNN | 0.4545<!-- src: outputs/modeling/v64/comparison_regression.parquet (model=tuned -> mae) --> | 0.6290<!-- src: outputs/modeling/v64/comparison_regression.parquet (model=tuned -> rmse) --> |

**Test set — evaluated once** (final-test version v66; the test lock
refuses a second run):

| Model | Recipes | Accuracy | Balanced accuracy | Macro-F1 | MAE | RMSE |
|---|---|---|---|---|---|---|
| Tuned kNN | 33,989<!-- src: outputs/modeling/v66/test_classification.parquet (model=tuned_classifier -> n_recipes) --> | 0.5348<!-- src: outputs/modeling/v66/test_classification.parquet (model=tuned_classifier -> accuracy) --> | 0.3502<!-- src: outputs/modeling/v66/test_classification.parquet (model=tuned_classifier -> balanced_accuracy) --> | 0.3504<!-- src: outputs/modeling/v66/test_classification.parquet (model=tuned_classifier -> macro_f1) --> | 0.4518<!-- src: outputs/modeling/v66/test_regression.parquet (model=tuned_regressor -> mae) --> | 0.6228<!-- src: outputs/modeling/v66/test_regression.parquet (model=tuned_regressor -> rmse) --> |

Confusion matrix of the test classification (rows = true class):

| True \ Predicted | low | medium | high |
|---|---|---|---|
| low | 159<!-- src: outputs/modeling/v66/test_confusion.parquet (true_label=low&pred_label=low -> count) --> | 658<!-- src: outputs/modeling/v66/test_confusion.parquet (true_label=low&pred_label=medium -> count) --> | 1,331<!-- src: outputs/modeling/v66/test_confusion.parquet (true_label=low&pred_label=high -> count) --> |
| medium | 579<!-- src: outputs/modeling/v66/test_confusion.parquet (true_label=medium&pred_label=low -> count) --> | 2,809<!-- src: outputs/modeling/v66/test_confusion.parquet (true_label=medium&pred_label=medium -> count) --> | 6,227<!-- src: outputs/modeling/v66/test_confusion.parquet (true_label=medium&pred_label=high -> count) --> |
| high | 1,191<!-- src: outputs/modeling/v66/test_confusion.parquet (true_label=high&pred_label=low -> count) --> | 5,826<!-- src: outputs/modeling/v66/test_confusion.parquet (true_label=high&pred_label=medium -> count) --> | 15,209<!-- src: outputs/modeling/v66/test_confusion.parquet (true_label=high&pred_label=high -> count) --> |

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
   (α = 0.7<!-- src: outputs/personalization/v1/manifest.json (params.personalization.score.alpha) -->,
   prior weight m = 5<!-- src: outputs/personalization/v1/manifest.json (params.personalization.score.bayes_m) -->);
3. `PersonalizedRecommender` — adds the similarity of each candidate to the user's taste profile
   (weighted mean ingredient and tag vector of the recipes the user rated 4 or 5;
   β = 0.3<!-- src: outputs/personalization/v1/manifest.json (params.personalization.recommender.beta) -->,
   tag weight 0.3<!-- src: outputs/personalization/v1/manifest.json (params.personalization.recommender.tag_weight) -->)
   and mixes in popularity for users without a profile (cold start).

Evaluation on the temporal split: for each user, a query is drawn from the held-out recipe
(query size 3<!-- src: outputs/personalization/v1/manifest.json (params.personalization.evaluation.query_size) -->
ingredients) and the held-out recipes rated at least
4<!-- src: outputs/personalization/v1/manifest.json (params.personalization.evaluation.relevant_min_rating) -->
are the relevant items.

**Validation** (model version v1, users evaluated:
3,000<!-- src: outputs/personalization/v1/val_counts.json (n_evaluated_users) -->):

| System | Recall@10 | NDCG@10 | Hit rate@10 | Recall@20 | NDCG@20 |
|---|---|---|---|---|---|
| Not personalised | 0.4067<!-- src: outputs/personalization/v1/val_summary.parquet (system=not_personalized&k=10 -> recall) --> | 0.2946<!-- src: outputs/personalization/v1/val_summary.parquet (system=not_personalized&k=10 -> ndcg) --> | 0.4067<!-- src: outputs/personalization/v1/val_summary.parquet (system=not_personalized&k=10 -> hit_rate) --> | 0.4797<!-- src: outputs/personalization/v1/val_summary.parquet (system=not_personalized&k=20 -> recall) --> | 0.3130<!-- src: outputs/personalization/v1/val_summary.parquet (system=not_personalized&k=20 -> ndcg) --> |
| Personalised | 0.4273<!-- src: outputs/personalization/v1/val_summary.parquet (system=personalized&k=10 -> recall) --> | 0.3135<!-- src: outputs/personalization/v1/val_summary.parquet (system=personalized&k=10 -> ndcg) --> | 0.4273<!-- src: outputs/personalization/v1/val_summary.parquet (system=personalized&k=10 -> hit_rate) --> | 0.5147<!-- src: outputs/personalization/v1/val_summary.parquet (system=personalized&k=20 -> recall) --> | 0.3356<!-- src: outputs/personalization/v1/val_summary.parquet (system=personalized&k=20 -> ndcg) --> |

**Test — evaluated once** (version v3, users evaluated:
3,000<!-- src: outputs/personalization/v3/test_counts.json (n_evaluated_users) -->):

| System | Recall@10 | NDCG@10 | Hit rate@10 | Recall@20 | NDCG@20 |
|---|---|---|---|---|---|
| Not personalised | 0.3920<!-- src: outputs/personalization/v3/test_summary.parquet (system=not_personalized&k=10 -> recall) --> | 0.2752<!-- src: outputs/personalization/v3/test_summary.parquet (system=not_personalized&k=10 -> ndcg) --> | 0.3920<!-- src: outputs/personalization/v3/test_summary.parquet (system=not_personalized&k=10 -> hit_rate) --> | 0.4607<!-- src: outputs/personalization/v3/test_summary.parquet (system=not_personalized&k=20 -> recall) --> | 0.2924<!-- src: outputs/personalization/v3/test_summary.parquet (system=not_personalized&k=20 -> ndcg) --> |
| Personalised | 0.4123<!-- src: outputs/personalization/v3/test_summary.parquet (system=personalized&k=10 -> recall) --> | 0.2924<!-- src: outputs/personalization/v3/test_summary.parquet (system=personalized&k=10 -> ndcg) --> | 0.4123<!-- src: outputs/personalization/v3/test_summary.parquet (system=personalized&k=10 -> hit_rate) --> | 0.5013<!-- src: outputs/personalization/v3/test_summary.parquet (system=personalized&k=20 -> recall) --> | 0.3147<!-- src: outputs/personalization/v3/test_summary.parquet (system=personalized&k=20 -> ndcg) --> |

**Reading the numbers.** The temporal split holds out one interaction per user for validation and
one for test, so each evaluated user has exactly one relevant recipe and Recall@k equals the hit
rate. The evaluated users are a seeded random sample of at most
3,000<!-- src: outputs/personalization/v1/manifest.json (params.personalization.evaluation.max_users) --> users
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

## Appendix B. Number sources

| # | Value | Source | Selection |
|---|---|---|---|
| 1 | 231,637 | `outputs/exploration/v1/basic_counts.parquet` | n_recipes |
| 2 | 1,132,367 | `outputs/exploration/v1/basic_counts.parquet` | n_interactions |
| 3 | 226,570 | `outputs/exploration/v1/basic_counts.parquet` | n_users |
| 4 | 27,926 | `outputs/exploration/v1/basic_counts.parquet` | n_contributors |
| 5 | 0 | `outputs/exploration/v1/basic_counts.parquet` | n_duplicate_interactions |
| 6 | 0 | `outputs/exploration/v1/basic_counts.parquet` | n_recipes_without_interactions |
| 7 | 60,847 | `outputs/exploration/v1/rating_counts.parquet` | rating=0 -> count |
| 8 | 76.2% | `outputs/exploration/v1/rating_counts.parquet` | rating=5 -> share_of_rated |
| 9 | 162,145 | `outputs/splits/v5/split_summary.parquet` | strategy=group_stratified&split=train -> n_recipes |
| 10 | 34,746 | `outputs/splits/v5/split_summary.parquet` | strategy=group_stratified&split=val -> n_recipes |
| 11 | 34,746 | `outputs/splits/v5/split_summary.parquet` | strategy=group_stratified&split=test -> n_recipes |
| 12 | 797,681 | `outputs/splits/v5/split_summary.parquet` | strategy=group_stratified&split=train -> n_interactions |
| 13 | 168,511 | `outputs/splits/v5/split_summary.parquet` | strategy=group_stratified&split=val -> n_interactions |
| 14 | 166,175 | `outputs/splits/v5/split_summary.parquet` | strategy=group_stratified&split=test -> n_interactions |
| 15 | 226,570 | `outputs/splits/v5/split_summary.parquet` | strategy=temporal_user&split=train -> n_users |
| 16 | 23,086 | `outputs/splits/v5/split_summary.parquet` | strategy=temporal_user&split=val -> n_users |
| 17 | 23,086 | `outputs/splits/v5/split_summary.parquet` | strategy=temporal_user&split=test -> n_users |
| 18 | jaccard | `outputs/modeling/v64/selection.json` | classification.distance |
| 19 | 1 | `outputs/modeling/v64/selection.json` | classification.k |
| 20 | uniform | `outputs/modeling/v64/selection.json` | classification.weighting |
| 21 | 0.3489 | `outputs/modeling/v64/selection.json` | classification.macro_f1 |
| 22 | weighted_combined | `outputs/modeling/v64/selection.json` | regression.distance |
| 23 | 50 | `outputs/modeling/v64/selection.json` | regression.k |
| 24 | distance | `outputs/modeling/v64/selection.json` | regression.weighting |
| 25 | 0.4545 | `outputs/modeling/v64/selection.json` | regression.mae |
| 26 | 0.6539 | `outputs/modeling/v64/comparison_classification.parquet` | model=majority -> accuracy |
| 27 | 0.3333 | `outputs/modeling/v64/comparison_classification.parquet` | model=majority -> balanced_accuracy |
| 28 | 0.2636 | `outputs/modeling/v64/comparison_classification.parquet` | model=majority -> macro_f1 |
| 29 | 0.6420 | `outputs/modeling/v64/comparison_classification.parquet` | model=prototype_uniform -> accuracy |
| 30 | 0.3409 | `outputs/modeling/v64/comparison_classification.parquet` | model=prototype_uniform -> balanced_accuracy |
| 31 | 0.2996 | `outputs/modeling/v64/comparison_classification.parquet` | model=prototype_uniform -> macro_f1 |
| 32 | 0.5318 | `outputs/modeling/v64/comparison_classification.parquet` | model=tuned -> accuracy |
| 33 | 0.3487 | `outputs/modeling/v64/comparison_classification.parquet` | model=tuned -> balanced_accuracy |
| 34 | 0.3489 | `outputs/modeling/v64/comparison_classification.parquet` | model=tuned -> macro_f1 |
| 35 | 0.4625 | `outputs/modeling/v64/comparison_regression.parquet` | model=mean -> mae |
| 36 | 0.6303 | `outputs/modeling/v64/comparison_regression.parquet` | model=mean -> rmse |
| 37 | 0.4545 | `outputs/modeling/v64/comparison_regression.parquet` | model=tuned -> mae |
| 38 | 0.6290 | `outputs/modeling/v64/comparison_regression.parquet` | model=tuned -> rmse |
| 39 | 33,989 | `outputs/modeling/v66/test_classification.parquet` | model=tuned_classifier -> n_recipes |
| 40 | 0.5348 | `outputs/modeling/v66/test_classification.parquet` | model=tuned_classifier -> accuracy |
| 41 | 0.3502 | `outputs/modeling/v66/test_classification.parquet` | model=tuned_classifier -> balanced_accuracy |
| 42 | 0.3504 | `outputs/modeling/v66/test_classification.parquet` | model=tuned_classifier -> macro_f1 |
| 43 | 0.4518 | `outputs/modeling/v66/test_regression.parquet` | model=tuned_regressor -> mae |
| 44 | 0.6228 | `outputs/modeling/v66/test_regression.parquet` | model=tuned_regressor -> rmse |
| 45 | 159 | `outputs/modeling/v66/test_confusion.parquet` | true_label=low&pred_label=low -> count |
| 46 | 658 | `outputs/modeling/v66/test_confusion.parquet` | true_label=low&pred_label=medium -> count |
| 47 | 1,331 | `outputs/modeling/v66/test_confusion.parquet` | true_label=low&pred_label=high -> count |
| 48 | 579 | `outputs/modeling/v66/test_confusion.parquet` | true_label=medium&pred_label=low -> count |
| 49 | 2,809 | `outputs/modeling/v66/test_confusion.parquet` | true_label=medium&pred_label=medium -> count |
| 50 | 6,227 | `outputs/modeling/v66/test_confusion.parquet` | true_label=medium&pred_label=high -> count |
| 51 | 1,191 | `outputs/modeling/v66/test_confusion.parquet` | true_label=high&pred_label=low -> count |
| 52 | 5,826 | `outputs/modeling/v66/test_confusion.parquet` | true_label=high&pred_label=medium -> count |
| 53 | 15,209 | `outputs/modeling/v66/test_confusion.parquet` | true_label=high&pred_label=high -> count |
| 54 | 0.7 | `outputs/personalization/v1/manifest.json` | params.personalization.score.alpha |
| 55 | 5 | `outputs/personalization/v1/manifest.json` | params.personalization.score.bayes_m |
| 56 | 0.3 | `outputs/personalization/v1/manifest.json` | params.personalization.recommender.beta |
| 57 | 0.3 | `outputs/personalization/v1/manifest.json` | params.personalization.recommender.tag_weight |
| 58 | 3 | `outputs/personalization/v1/manifest.json` | params.personalization.evaluation.query_size |
| 59 | 4 | `outputs/personalization/v1/manifest.json` | params.personalization.evaluation.relevant_min_rating |
| 60 | 3,000 | `outputs/personalization/v1/val_counts.json` | n_evaluated_users |
| 61 | 0.4067 | `outputs/personalization/v1/val_summary.parquet` | system=not_personalized&k=10 -> recall |
| 62 | 0.2946 | `outputs/personalization/v1/val_summary.parquet` | system=not_personalized&k=10 -> ndcg |
| 63 | 0.4067 | `outputs/personalization/v1/val_summary.parquet` | system=not_personalized&k=10 -> hit_rate |
| 64 | 0.4797 | `outputs/personalization/v1/val_summary.parquet` | system=not_personalized&k=20 -> recall |
| 65 | 0.3130 | `outputs/personalization/v1/val_summary.parquet` | system=not_personalized&k=20 -> ndcg |
| 66 | 0.4273 | `outputs/personalization/v1/val_summary.parquet` | system=personalized&k=10 -> recall |
| 67 | 0.3135 | `outputs/personalization/v1/val_summary.parquet` | system=personalized&k=10 -> ndcg |
| 68 | 0.4273 | `outputs/personalization/v1/val_summary.parquet` | system=personalized&k=10 -> hit_rate |
| 69 | 0.5147 | `outputs/personalization/v1/val_summary.parquet` | system=personalized&k=20 -> recall |
| 70 | 0.3356 | `outputs/personalization/v1/val_summary.parquet` | system=personalized&k=20 -> ndcg |
| 71 | 3,000 | `outputs/personalization/v3/test_counts.json` | n_evaluated_users |
| 72 | 0.3920 | `outputs/personalization/v3/test_summary.parquet` | system=not_personalized&k=10 -> recall |
| 73 | 0.2752 | `outputs/personalization/v3/test_summary.parquet` | system=not_personalized&k=10 -> ndcg |
| 74 | 0.3920 | `outputs/personalization/v3/test_summary.parquet` | system=not_personalized&k=10 -> hit_rate |
| 75 | 0.4607 | `outputs/personalization/v3/test_summary.parquet` | system=not_personalized&k=20 -> recall |
| 76 | 0.2924 | `outputs/personalization/v3/test_summary.parquet` | system=not_personalized&k=20 -> ndcg |
| 77 | 0.4123 | `outputs/personalization/v3/test_summary.parquet` | system=personalized&k=10 -> recall |
| 78 | 0.2924 | `outputs/personalization/v3/test_summary.parquet` | system=personalized&k=10 -> ndcg |
| 79 | 0.4123 | `outputs/personalization/v3/test_summary.parquet` | system=personalized&k=10 -> hit_rate |
| 80 | 0.5013 | `outputs/personalization/v3/test_summary.parquet` | system=personalized&k=20 -> recall |
| 81 | 0.3147 | `outputs/personalization/v3/test_summary.parquet` | system=personalized&k=20 -> ndcg |
| 82 | 3,000 | `outputs/personalization/v1/manifest.json` | params.personalization.evaluation.max_users |
