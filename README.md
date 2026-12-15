# Food.com ingredient-based recipe recommender (kNN)

CME 4403 term project. A user enters the ingredients they have; the system recommends recipes
that use them, estimates each recipe's rating, and personalises the ranking with the user's own
ratings. Data: `RAW_recipes.csv` and `RAW_interactions.csv` from the Food.com dataset only.

| Part | Folder | What it is |
|---|---|---|
| Pipeline | `src/recsys/`, `notebooks/`, `config/config.yaml` | Loading, cleaning, features, splits, kNN and decision-tree models, personalisation; every stage writes a versioned artefact (`outputs/<stage>/vN/` + manifest) |
| Backend | `backend/` | FastAPI service that serves the selected model; contract in `api/openapi.json` |
| Mobile | `mobile/` | Flutter client (Riverpod, go_router, Dio) |
| Integration tests | `e2e/` | User journey, transaction (crash-in-the-middle) tests, client–contract check, report token check |
| Reports | `reports/` | Phase 1 report (`reports/sections/`, `reports/build_report.py`); final report, demo script and presentation outline (`reports/final/`) |

## Setup

Python 3.11+ in a virtual environment, from the repository root:

```bash
pip install -r requirements.txt -e .
pip install -e "backend[dev]"
```

The data and all pipeline outputs live under one folder, `DATA_ROOT` (the shared Drive folder in
Colab; `data/sample` for a small local run). Raw CSVs go to `DATA_ROOT/raw/`.

## Running the pipeline

Run the notebooks in order in Colab (`00_setup` first, it mounts Drive and sets `DATA_ROOT`):
`01`–`10` (Phase 1 analysis and preprocessing), `20_modeling` (kNN grid, selection, one test run),
`21_decision_tree` (decision-tree grid, selection, one test run; the second model family),
`30_personalization` (served model, then one test run). Notebooks only call `src/recsys`; the
test set is evaluated once per stage and a lock refuses a second run.

## Running the application

* Backend: `backend/README.md` (which artefact versions to copy, `.env`, `uvicorn`).
* Mobile: `mobile/README.md` (platform folders, `flutter run --dart-define=API_BASE_URL=...`).

## Tests

```bash
python -m pytest tests                 # pipeline (fixtures and data/sample)
python -m pytest backend/tests         # API
python -m pytest e2e                   # end to end, transactions, contract, report tokens
cd mobile && flutter test              # Flutter widgets and goldens
```

`E2E_DATA_ROOT=<DATA_ROOT> python -m pytest e2e` also runs the user journey on the real served
model. `python -m e2e.flutter_contract --mobile mobile` prints which endpoints and fields the
Flutter client uses and any mismatch with `api/openapi.json`.

## Final report

`reports/final/report_template.md` contains no typed numbers; each value is a token that names its
artefact. Build the report from the shared outputs:

```bash
python reports/final/build_final_report.py --outputs <DATA_ROOT>/outputs --strict
```

It writes `reports/final/Final_Report.md` (each number followed by its source file) and
`Final_Report_sources.csv`.
