# Presentation outline

12 slides, about 12 minutes plus the demo video. Every number on a slide is copied from the built
final report (`reports/final/Final_Report.md`) together with its source file in the speaker notes.

| # | Slide | Content | Source |
|---|---|---|---|
| 1 | Title | Ingredient-based recipe recommendation with kNN; team, course | — |
| 2 | Problem | "What can I cook with what I have?" — input ingredients, output ranked recipes with an estimated rating, personalised after a few ratings | Report §1 |
| 3 | Data | Recipes, interactions, users; rating distribution (5-star skew, rating 0 = no stars) | Report §2 table; Phase 1 figures |
| 4 | Preprocessing | Missing values, outliers, ingredient normalisation, binning, scaling — all fitted on train only, one scikit-learn pipeline | Report §2; Phase 1 report |
| 5 | Splits | Grouped-by-recipe stratified split for rating prediction; per-user temporal split for personalisation; leakage rules | Report §2 split table |
| 6 | kNN models | Jaccard / cosine on binary ingredient vectors, weighted combined distance; grid on validation; selected configuration | Report §3 "Selected on validation" |
| 7 | Results | Validation vs baselines; **test set evaluated once**; confusion matrix; honest reading (weak rating signal) | Report §3 tables |
| 8 | Personalisation | kNN → hybrid score → taste profile; cold start; Recall / NDCG / hit rate, validation and test; protocol caveat | Report §4 |
| 9 | Architecture | Mermaid diagram: pipeline → artefact store → FastAPI → Flutter; one API contract | Report §5 |
| 10 | SOLID and ACID | Two tables, one example each: registry (open/closed), `Recommender` protocol (Liskov), one transaction for rating + profile and for account deletion | Report §6, §7 |
| 11 | Demo | Video (`demo_script.md`) | — |
| 12 | Testing and limitations | E2E journey, crash-in-the-middle tests, contract check; limitations list; future work | Report §8, §9 |

## Speaker notes to prepare

* For slides 3, 7 and 8: read each number from `Final_Report.md` and paste its HTML source comment
  into the notes, so a question about any number can be answered with the file it came from.
* Slide 7: state that the test numbers were produced by a single run guarded by the test lock.
* Slide 8: explain why recall is high for both systems (query drawn from the held-out recipe).
