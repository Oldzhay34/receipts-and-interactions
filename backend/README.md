# Backend: Food.com recipe recommender API

FastAPI + SQLAlchemy + Alembic. The API contract used by the Flutter client is
[`api/openapi.json`](../api/openapi.json) (regenerate with `python -m app.export_openapi`).
The recommender is the `recsys` package of this repository, loaded from the pipeline's artefacts.

Colab is not suitable for a persistent API server (sessions stop, no stable public address).
Run the API on your own machine for development and demos, or on a hosting service.

## 1. Install (once)

From the repository root, in a Python 3.11+ virtual environment:

```bash
pip install -e .                    # the recsys package (ML code)
pip install -e "backend[dev]"       # the API (+ pytest, ruff); add [postgres] for PostgreSQL
```

## 2. Artefacts the API needs

The API serves the newest `personalization` version of kind `model` (written by
`notebooks/30_personalization.ipynb`, section 2) and the `splits` and `loaded` versions recorded in
its manifest. Copy these folders from the shared Drive (`CME4403/data/outputs/`) to a local
folder, keeping the layout:

```
<RECSYS_DATA_ROOT>/outputs/personalization/vN/   (and the LATEST file)
<RECSYS_DATA_ROOT>/outputs/splits/vM/
<RECSYS_DATA_ROOT>/outputs/loaded/vK/
```

**Which `personalization` version to copy:** not necessarily the one `LATEST` points to. The
notebook's last section writes a `final_test` version (test-set comparison, no model) after the
model, so `LATEST` usually names that one. Open `manifest.json` of each `vN` and copy the newest
one whose `params.kind` is `"model"`, together with the `splits` / `loaded` versions listed in its
`inputs`. If only a `final_test` version is present, startup fails with
`no 'personalization' version of kind 'model'`.

At startup the API checks that the `splits` / `loaded` manifests are the ones the model was built
from and refuses to start otherwise. The pickled 1.9 pipeline is checked against the installed
library versions; `RECSYS_ON_VERSION_MISMATCH=warn` turns the refusal into a warning.

## 3. Configure

Copy `.env.example` (repository root) to `.env` and set at least `JWT_SECRET` and
`RECSYS_DATA_ROOT`. Without `RECSYS_DATA_ROOT` the API still starts (auth works), but the
recommendation, recipe, rating and favorite endpoints answer `503`.

## 4. Run locally (demo on a phone or emulator)

```bash
cd backend
alembic upgrade head                                   # create / migrate the database
uvicorn app.main:app --host 0.0.0.0 --port 8000        # 0.0.0.0: reachable from the LAN
```

* Interactive docs: http://localhost:8000/docs
* Android emulator: the host machine is `http://10.0.2.2:8000`. Start the server with
  `--host 0.0.0.0` (as above); with the default `127.0.0.1` the emulator cannot reach it.
* Windows firewall: allow inbound TCP 8000 once, in an administrator PowerShell:
  `New-NetFirewallRule -DisplayName "recsys api 8000" -Direction Inbound -Protocol TCP -LocalPort 8000 -Action Allow`
* iOS simulator: `http://localhost:8000`.
* Physical phone: same Wi-Fi network as the computer, `http://<computer's LAN IP>:8000`
  (`ipconfig` on Windows, `ipconfig getifaddr en0` on macOS); allow port 8000 in the firewall.

## 5. Free hosting (public demo)

Any service that runs a Python web process or a Docker image works. Before choosing one, check
its current free-tier limits; these change often:

* **Memory**: the whole catalogue, the ingredient matrix and all interactions are held in RAM.
  This has not been measured on the full data (only on the 5,000-recipe local sample); measure it
  locally first, e.g. in the Task Manager while the server runs.
* **Disk**: the artefact folders of section 2 must be uploaded with the app or mounted.
* **Database**: free instances often lose local files on restart, so use a hosted PostgreSQL
  (`DATABASE_URL=postgresql+psycopg://...`, install `backend[postgres]`) instead of SQLite.
* **Single process**: the login rate limiter is in memory; run one worker.

Start command: `alembic upgrade head && uvicorn app.main:app --host 0.0.0.0 --port $PORT`
(the working directory must be `backend/`). Set the variables of `.env.example` in the
service's dashboard. Never commit `.env`.

## 6. Tests

```bash
cd backend
pytest -q            # tiny hand-made catalogue, temporary SQLite databases
ruff check . && ruff format --check .
```

`RECSYS_SMOKE_DATA_ROOT=<a DATA_ROOT with a personalization model version> pytest -q` also runs a
smoke test against real artefacts.
