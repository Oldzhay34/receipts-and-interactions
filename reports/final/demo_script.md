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

The app asks for an account before anything else, and it does not print the recommendation mode;
the mode is visible through the texts below. Tabs at the bottom: **Discover**, **Favorites**,
**History**, **Account**.

| # | Time | Screen | Action | Narration (key point) |
|---|---|---|---|---|
| 1 | 0:00–0:20 | Title slide or app splash | — | "Ingredient-based recipe recommendations with kNN on Food.com, personalised by your own ratings." |
| 2 | 0:20–0:50 | Sign-in screen ("Sign in to get recipes for what is in your kitchen.") → **Create an account** | Enter name, e-mail, password (masked); tap **Create account** | Password rules; argon2id hashing on the server; access and refresh tokens (JWT) kept in secure storage. |
| 3 | 0:50–1:30 | **Discover** tab (page title "Recipes", field "What do you have?") | Type `chi…` → pick *chicken* from the suggestions; add *garlic*, *onion*; leave **Preparation time** on *Any*; tap **Find recipes**. Take a screenshot of the first five results. | Suggestions come from the normalised ingredient vocabulary. Each card shows the match, a rating with an *estimated* badge when the recipe has few reviews, and *Missing N* ingredients. The line "Rate recipes you like and the list will be tailored to you." means this account has no ratings yet (cold start: popularity is mixed in). |
| 4 | 1:30–2:00 | Recipe detail | Open the first result; scroll ingredients, preparation time, nutrition, steps | Ingredients you entered are ticked; the rest are what you are missing. |
| 5 | 2:00–2:40 | Recipe detail ×2 | Under **Your rating** give 5★ to two recipes from the list | Each rating and the taste-profile update are saved in one transaction. |
| 6 | 2:40–3:20 | **Discover** tab | Tap **Find recipes** again with the same ingredients; put the scene 3 screenshot next to it in the edit | The cold-start line is gone and the rated recipes carry *You rated 5*: the list is now personalised. The order changes because candidates similar to the recipes rated 5★ move up. |
| 7 | 3:20–3:40 | Recipe detail → **Favorites** | Tap ♥ on one recipe; open **Favorites** | The detail keeps your rating and favourite state; the favourites list is paged. |
| 8 | 3:40–3:55 | **History** | Open **History** | The two ratings of scene 5, newest first. |
| 9 | 3:55–4:15 | Accessibility | Switch to dark theme and the largest system font; open the list | Glass surfaces fall back to opaque ones; text scales; touch targets stay at least 44 pt. |
| 10 | 4:15–4:45 | **Account** → **Delete account** | Confirm in the "Delete account?" dialog; then try to sign in with the same e-mail and password | Deletion removes the user, ratings, favourites and profile in one transaction; the sign-in is refused. |
| 11 | 4:45–5:30 | Browser `http://localhost:8000/docs` + terminal | `POST /recommend` without a token → `"mode": "not_personalized"`; then `python -m pytest e2e -q` | Signed-out requests get the non-personalised ranking (the app itself always signs in first). The same journey, the crash-in-the-middle checks and the client–contract check run as automated tests. |
| 12 | 5:30–6:00 | Final report | Scroll to the test-set tables and the architecture diagram | Test set evaluated once; every number has its source file next to it. |

## Fallbacks

* If the backend cannot load the model, `/recommend` answers 503: stop, fix the artefact folder,
  restart; do not record with a mock.
* If the emulator cannot reach the server: `--host 0.0.0.0` and the firewall rule in
  `backend/README.md` §4.
* If the order does not visibly change in scene 6, rate a third recipe from a different cuisine
  and rerun the query; say on screen that the change depends on how close the rated recipes are to
  the candidates.
