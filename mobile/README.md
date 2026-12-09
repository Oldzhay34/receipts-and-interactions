# Food Recsys — mobile (Flutter)

Feature-first, layered client of the recommender API (`api/openapi.json`).

```
lib/
  app/                 root widget, routes, signed-in shell
  core/
    config/            --dart-define configuration
    network/           Dio clients, AuthInterceptor (bearer + refresh on 401), ApiException
    storage/           TokenStore (flutter_secure_storage)
    router/            auth guard (authRedirect) and router builder
    theme/             light/dark themes, GlassStyle (ThemeExtension)
    widgets/glass/     GlassSurface, GlassCard, GlassButton, GlassTextField, GlassChip, GlassNavBar
  features/<feature>/
    domain/            entities, repository interfaces, use cases (no Flutter/Dio/Riverpod)
    data/              DTOs, typed API client, repository implementations
    presentation/      pages (no business logic) + Riverpod notifiers
```

## First-time setup

The repository holds only `lib/`, `test/` and the project files. Generate the
platform folders once (existing files are kept):

```
cd mobile
flutter create --platforms=android,ios --org edu.cme4403 --project-name food_recsys .
git status   # lib/, test/, pubspec.yaml must be unchanged
flutter pub get
```

## Run

```
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8000
```

`10.0.2.2` is the host machine seen from the Android emulator (backend started
with `uvicorn app.main:create_app --factory --port 8000` in `backend/`). On an iOS
simulator use `http://127.0.0.1:8000`. iOS builds need macOS + Xcode.

## Check

```
flutter analyze
flutter test --update-goldens test/goldens   # first time only, then look at the PNGs
flutter test
```

Golden images are rendered with the test font and depend on the machine that
produced them; regenerate them (and review the diff) after an intended visual
change.

## Accounts and sign-in methods

Sign-in is **email + password only** (`/auth/register`, `/auth/login`). Accounts
can be deleted inside the app (Profile -> Delete account -> confirmation ->
`DELETE /me`), which App Store review guideline 5.1.1(v) requires for apps that
create accounts.

If a third-party sign-in (Google, Facebook, ...) is ever added, **Sign in with
Apple must be offered as well** (App Store review guideline 4.8), and the
account deletion flow must then also revoke the Apple token. Until then, no
Sign in with Apple capability is configured in the iOS project.
