# Demo — screen-recording script

Target length: 5–6 minutes. One continuous recording of the Android emulator (or a phone mirrored
with scrcpy) plus two short cuts to a terminal. No numbers are spoken that are not on screen; model
results are shown from the final report (`reports/final/Final_Report.md`), not quoted from memory.

## Before recording

1. Copy the served artefacts as described in `backend/README.md` §2 (newest `personalization`
   version of kind `model`, plus the `splits` and `loaded` versions in its manifest).
2. Start a clean backend so the demo account does not exist yet:
   ```bash
   cd backend
   del recsys.db          # default DATABASE_URL (sqlite:///./recsys.db); rm on macOS/Linux
   alembic upgrade head
   uvicorn app.main:app --host 0.0.0.0 --port 8000
   ```
3. Open `http://localhost:8000/docs` and run `POST /recommend` once with `["chicken"]`: a 200 answer means the model is loaded (503 means it is not).
4. Start the app: `flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8000` (`mobile/README.md`).
5. Emulator: light theme, system font size default, notifications silenced, recording at 1080p.
6. Prepare the demo account: `demo@example.com`, a password typed only on screen.
7. Ingredient queries rehearsed beforehand (pick ones that return full lists on the served model):
   query A `chicken, garlic, onion`; query B `butter, lemon`.

## Scenes

| # | Time | Screen | Action | Narration (key point) |
|---|---|---|---|---|
| 1 | 0:00–0:20 | Title slide or app splash | — | "Ingredient-based recipe recommendations with kNN on Food.com, personalised by your own ratings." |
| 2 | 0:20–0:50 | Home / recommendations, signed out | Type `chi…` → pick *chicken* from autocomplete; add *garlic*, *onion*; tap **Find recipes** | Autocomplete uses the normalised ingredient vocabulary of the training data. The list is ranked by ingredient similarity and a smoothed rating; the badge says *not personalised*. |
| 3 | 0:50–1:20 | Recipe detail | Open the first result; scroll ingredients | Matched ingredients are highlighted; minutes, steps and the estimated rating come from the API. |
| 4 | 1:20–1:50 | Register | **Account → Register**: e-mail, password (shown masked) | Password rules, argon2id hashing on the server, JWT tokens kept in secure storage. |
| 5 | 1:50–2:10 | Recommendations, signed in | Run query A again | Badge now *cold start*: no ratings yet, so popularity is mixed in. |
| 6 | 2:10–2:50 | Recipe detail ×2 | Rate two recipes 5★ | Each rating and the taste-profile update are saved in one transaction. |
| 7 | 2:50–3:20 | Recommendations | Run query A again; compare with scene 5 | Badge *personalised*; the order changes because candidates similar to the recipes rated 5★ move up. |
| 8 | 3:20–3:40 | Recipe detail → Favourites | Tap ♥ on one recipe; open **Favourites** | Detail shows "your rating" and the favourite state; the favourites list is paged. |
| 9 | 3:40–3:55 | History | Open **History** | The ratings given in scene 6, newest first. |
| 10 | 3:55–4:15 | Accessibility | Switch to dark theme and the largest system font; open the list | Glass surfaces fall back to opaque ones; text scales; touch targets stay at least 44 pt. |
| 11 | 4:15–4:45 | Account → Delete account | Confirm deletion | Deletion removes the user, ratings, favourites and profile in one transaction; signing in again fails. |
| 12 | 4:45–5:30 | Terminal | `python -m pytest e2e -q` | The same journey, the crash-in-the-middle checks and the client–contract check run as automated tests. |
| 13 | 5:30–6:00 | Final report | Scroll to the test-set tables and the architecture diagram | Test set evaluated once; every number has its source file next to it. |

## Fallbacks

* If the backend cannot load the model, `/recommend` answers 503: stop, fix the artefact folder,
  restart; do not record with a mock.
* If the emulator cannot reach the server: `--host 0.0.0.0` and the firewall rule in
  `backend/README.md` §4.
* If the order does not visibly change in scene 7, rate a third recipe from a different cuisine
  and rerun the query; say on screen that the change depends on how close the rated recipes are to
  the candidates.
