# Independent cross-check

The integration work is done twice, by each team member in a separate session without looking at
the other's notes, and the results are compared here. A row is ticked only when both columns
agree; a disagreement is written under "Differences" and resolved before submission.

## How to run

```bash
pip install -r requirements.txt -e . -e "backend[dev]"
python -m pytest e2e -q                                            # scenarios, ACID, contract, report tokens
E2E_DATA_ROOT=<DATA_ROOT> python -m pytest e2e -q -k real_artefacts # journey on the served model
python -m e2e.flutter_contract --mobile mobile                      # client vs api/openapi.json
python reports/final/build_final_report.py --outputs <DATA_ROOT>/outputs --strict
```

## Checklist

| # | Check | Member A | Member B |
|---|---|---|---|
| 1 | `pytest e2e` — all pass, only the real-artefact test skipped without `E2E_DATA_ROOT` | | Pass: `python -m pytest e2e -q` → 16 passed, 1 skipped (real-artefact journey, no `E2E_DATA_ROOT`). Run in the cloud workspace on `main` @ `4acc3c8`. |
| 2 | Real-artefact journey passes on the served `personalization` model version (write the version) | | Pass (run locally by Eda on `main`, Windows, `E2E_DATA_ROOT=C:/Proje/recsys_data`): `python -m pytest e2e -q -k real_artefacts` → 1 passed. Model: `outputs/personalization/v1`, split: `outputs/splits/v5`. Warnings, not failures: `splits/v5` has no library versions recorded; `MinMaxScaler` was pickled with scikit-learn 1.6.1 and loaded with 1.9.1. |
| 3 | Contract scan: number of client calls, 0 problems, list of unused operations | | `main`'s `mobile/`: 13 client calls, 0 problems, unused: `DELETE /ratings/{recipe_id}`. PR #21 branch (`b/p5.4-polish`) `mobile/`: 17 client calls, 0 problems, same unused operation. OpenAPI 0.3.0. |
| 4 | Report build with `--strict`: 0 unresolved tokens; versions printed in the report (splits, modeling selection / final_test, personalization model / final_test) | | Partly pass (run locally by Eda on `main` with the shared Drive `outputs`): `build_final_report.py --outputs <Drive outputs> --strict` → "wrote …Final_Report.md (87 values, 0 unresolved)"; afterwards `git status --short` and `git diff --stat` were empty, so the rebuilt report is identical to the committed one. 87 matches the 87 rows of `Final_Report_sources.csv`. Not checked by the reviewer: the version lines inside the report. |
| 5 | Spot-check five numbers of `Final_Report.md` by opening their source files | | Pass (run locally by Eda against the Drive `outputs`, script picked 5 rows of `Final_Report_sources.csv` at random, seed 5, and re-read each source parquet): `personalization/v1/val_summary` not_personalized k=10 recall 0.4067 (file 0.40667); `modeling/v64/comparison_classification` prototype_uniform macro_f1 0.2996 (0.29965); `personalization/v1/val_summary` personalized k=20 recall 0.5147 (0.51467); `modeling/v64/comparison_regression` tuned mae 0.4545 (0.45448); `personalization/v3/test_summary` not_personalized k=10 ndcg 0.2752 (0.27521). All five equal the file value rounded to the report's format. |
| 6 | The modeling and personalization `final_test` versions are each the only one of their kind (test set used once) | | Pass (same local run, `manifest.json` `params.kind` of every version): `modeling` final_test = only `v66`; `personalization` final_test = only `v3`. |
| 7 | Manual app run: scenes 2–11 of `demo_script.md` work on the emulator | | Partly pass (run by Eda on the Android emulator, `main` with PR #21 merged @ `46298d8`): scenes 4, 6, 7, 8, 9, 10, 11 worked — register and sign-in, two recipes rated, rated recipes moved up (a recipe with a higher ingredient match was also among the top ones), favourite shows in Favourites, rated recipes show in History, dark theme and largest font fine, account deletion worked. Scene 2 cannot be done as written (the app requires sign-in first). Scenes 3 and 5 not tried. The *not personalised / cold start / personalised* badge of the script does not exist in the app (see Differences). |
| 8 | After account deletion in the app: the user's rows are gone from all four tables (`sqlite3 backend/recsys.db "select count(*) from users"` etc.) | | Not done by hand: scene 11 deletion worked in the app, but the `sqlite3` counts were not taken. Still covered by `e2e/test_acid.py::test_account_deletion_is_all_or_nothing` (passes). |
| 9 | `git diff --name-only main` of the integration branch lists only `e2e/`, `reports/final/`, `README.md` | | Pass for PR #23: its 16 files are all under `e2e/`, `reports/final/` or `README.md`. |

## Differences

Recorded by the second reviewer (Member B column), cloud workspace, `main` @ `4acc3c8`:

* **Independence:** the review was not blind. The reviewer had already read PR #22 and PR #23 in the same chat session before running the checklist (also against Constitution 7.1: the prompt was given in a window that had started with another prompt).
* **Demo vs main:** PR #21 is now merged (`46298d8`), so scenes 8–10 could be run.
* **Demo script vs app:** the app asks for register or sign-in before anything else, so scene 2 (recipes while signed out) and the *not personalised* mode cannot be shown. The script's mode badge (*not personalised / cold start / personalised*) is not in the app: with no high ratings the list shows the line "Rate recipes you like and the list will be tailored to you.", and rated recipes carry "You rated 5". `demo_script.md` scenes 2, 3, 5 and 7 should be reworded.
* **Client reads old detail data:** the Flutter client finds "your rating" and the favourite state by scanning `/me/history` and `/me/favorites`; it does not read `user_rating` / `is_favorite` of API 0.3.0 and does not use `DELETE /ratings/{recipe_id}`. It works, it is only extra requests.
* **PR text:** PR #22 and PR #23 were merged with the template left empty (no phase, no `git diff --name-only main`, no checklist).
* **Other checks that passed:** `python -m pytest backend/tests` 73 passed, 1 skipped (needs `RECSYS_SMOKE_DATA_ROOT`); `python -m pytest tests` 339 passed; `ruff check e2e reports backend` and `ruff format --check e2e reports` clean.
* **Run locally, not in the cloud:** rows 2, 4, 5, 6 and 7 were run by Eda on her machine and reported by her; the reviewer did not see the full terminal output.
* **Open:** row 8 `sqlite3` counts and scenes 3 and 5 of row 7; the Member A column is still empty, so no row is ticked.
