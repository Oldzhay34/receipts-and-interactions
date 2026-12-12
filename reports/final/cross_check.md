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
| 1 | `pytest e2e` — all pass, only the real-artefact test skipped without `E2E_DATA_ROOT` | | |
| 2 | Real-artefact journey passes on the served `personalization` model version (write the version) | | |
| 3 | Contract scan: number of client calls, 0 problems, list of unused operations | | |
| 4 | Report build with `--strict`: 0 unresolved tokens; versions printed in the report (splits, modeling selection / final_test, personalization model / final_test) | | |
| 5 | Spot-check five numbers of `Final_Report.md` by opening their source files | | |
| 6 | The modeling and personalization `final_test` versions are each the only one of their kind (test set used once) | | |
| 7 | Manual app run: scenes 2–11 of `demo_script.md` work on the emulator | | |
| 8 | After account deletion in the app: the user's rows are gone from all four tables (`sqlite3 backend/recsys.db "select count(*) from users"` etc.) | | |
| 9 | `git diff --name-only main` of the integration branch lists only `e2e/`, `reports/final/`, `README.md` | | |

## Differences

_None recorded yet._
