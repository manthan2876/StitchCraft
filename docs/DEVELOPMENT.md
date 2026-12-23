# Development Guide

Local setup, environment configuration, development workflow, coding conventions, and pull-request guidelines for StitchCraft.

## Prerequisites

- **Node.js**: `v22.x` or newer and npm (engines: `node >= 22.0.0` for backend)
- **Flutter SDK**: compatible with Dart constraint in `stitchcraft-mobile/pubspec.yaml` (`sdk: ^3.10.7`); Android SDK with device/emulator (API 21+) or iOS simulator with Xcode (macOS). The repository contains `android/` and `linux/` Flutter configs; no `ios/` directory is present in the tree.
- **Supabase project**: PostgreSQL, Auth, and Storage configured
- **Firebase project** (optional): only required for FCM push notifications

## Module setup

### 1. Backend — `stitchcraft-backend/`

```bash
cd stitchcraft-backend
npm ci
cp .env.example .env
# edit .env (see .env.example for required/optional keys)
npm run dev      # nodemon hot-reload, http://localhost:5000
npm start        # production server (node server.js)
npm run seed     # seed demo shop, karigars, orders
npm test         # node --test (57 tests, 18 suites)
```

Required `.env` values:
- `PORT` (default 5000), `NODE_ENV`
- `SUPABASE_URL` (absolute URL; must be `https://` in production)
- `SUPABASE_SERVICE_ROLE_KEY` (must be a service-role/secret key; anon keys rejected)
- `UPLOAD_BUCKETS` (default `profile-images,maap-images`)
- `CLIENT_URL` (required in production if `ALLOWED_ORIGINS` not set)
- Optional `FIREBASE_SERVICE_ACCOUNT` (JSON, for FCM)

Validation is fail-fast: `config/env.js` `validateRuntimeEnv()` throws on missing/invalid values at startup. In test runtime (`NODE_TEST_CONTEXT` set, non-production) placeholder values are accepted.

### 2. Frontend — `stitchcraft-frontend/`

```bash
cd stitchcraft-frontend
npm ci
cp .env.example .env
# edit .env (VITE_API_URL, VITE_SUPABASE_URL, VITE_SUPABASE_ANON_KEY)
npm run dev      # Vite dev server, http://localhost:5173 (HMR)
npm run lint     # eslint
npm test         # node --test "test/**/*.test.js"
npm run build    # vite build to dist/
npm run preview  # preview production build
```

`.env` variables are prefixed `VITE_` (and `NEXT_PUBLIC_` for Vercel–Supabase integration). Never prefix `SUPABASE_SERVICE_ROLE_KEY` or `SUPABASE_JWT_SECRET` with `VITE_`/`NEXT_PUBLIC_`.

### 3. Mobile — `stitchcraft-mobile/`

```bash
cd stitchcraft-mobile
cp env/env.example.json env/dev.json
cp lib/firebase_options.dart.example lib/firebase_options.dart
flutter pub get
flutter run --dart-define-from-file=env/dev.json
flutter analyze
flutter test
```

`env/dev.json` keys:
- `BACKEND_API_URL` — HTTP only for local development; release builds reject non-HTTPS
- `SUPABASE_URL`, `SUPABASE_ANON_KEY`
- `WEB_INVOICE_URL`

Firebase (optional, local build keeps the example config):
- Android: `android/app/google-services.json`
- iOS: `ios/Runner/GoogleService-Info.plist` (no `ios/` directory present in the tree)
- Copy `lib/firebase_options.dart.example` → `lib/firebase_options.dart` and populate credentials

Release builds require `android/key.properties` with production keystore values; `assembleRelease`/`bundleRelease` fail when it is missing (prevents debug-signed releases). Backend URL must be HTTPS for release.

## Environment files (never commit)

These must remain local and are ignored by Git:
- `stitchcraft-backend/.env`
- `stitchcraft-frontend/.env`
- `stitchcraft-mobile/env/dev.json`, `env/prod.json`
- `stitchcraft-mobile/lib/firebase_options.dart`
- `stitchcraft-mobile/android/app/google-services.json`
- `stitchcraft-mobile/ios/Runner/GoogleService-Info.plist` (if created)
- `android/key.properties` and production keystores

If a Firebase key is exposed, rotate/revoke it in Google/Firebase — removing the file alone does not invalidate an already-exposed key.

## Verification before a PR

Run every check for each module you changed (these are also the CI checks):

```bash
# Backend
(cd stitchcraft-backend && npm ci && npm test && find . -name node_modules -prune -o -type f -name '*.js' -print0 | xargs -0 -n1 node --check)

# Frontend
(cd stitchcraft-frontend && npm ci && npm run lint && npm test && npm run build)

# Mobile
(cd stitchcraft-mobile && cp env/env.example.json env/dev.json && cp lib/firebase_options.dart.example lib/firebase_options.dart && flutter pub get && flutter analyze && flutter test)
```

Note: `node --check` syntax-checks `.js` files only. `flutter analyze` runs Dart static analysis (CI uses `flutter analyze --no-fatal-infos` so Flutter 3.50 `material.dart` deprecation info notices are non-fatal, while warnings and errors remain fatal).

## Coding conventions

- **Backend**: ESM (`"type": "module"`), Node.js native test runner (`describe`/`it` from `node:test`, `assert`). Controllers return JSON with HTTP status codes; services hold business logic; validators in `middleware/validationMiddleware.js` and `utils/tableValidators.js`.
- **Frontend**: React 19 functional components, Vite, Tailwind CSS v4, React Router v7. ESLint config in `eslint.config.js`. i18n via `LanguageContext`/`useLanguage` with `t()`; keys synchronized across `en.json`/`gu.json`/`hi.json`.
- **Mobile**: Flutter/Dart. Feature-first layout under `lib/features/`, shared code under `lib/core/`. Localization via ARB files (`lib/l10n/`) + generated classes in `lib/core/localization/generated/` — do not hand-edit generated files; regenerate after editing ARB files. Access translated strings via `context.loc.<stringKey>`.
- **No comments in code** unless requested by the project (repo convention: code is self-documenting; existing code contains minimal comments).

## Pull requests

1. Check existing issues/PRs before starting substantial work.
2. Create a branch from `main`.
3. Make focused changes (single feature/bugfix/enhancement).
4. Run the verification commands above for every module changed; include the exact commands and output in the PR.
5. Use the pull request template (`.github/pull_request_template.md`).
6. Reference the related issue (e.g. `Fixes #21`).
7. Describe what changed, affected modules, and any migration/config requirements.
8. For security vulnerabilities, follow `SECURITY.md` (GitHub Private Vulnerability Reporting) — do not open a public issue.

## CI

All PRs run GitHub Actions workflows in `.github/workflows/` (CI + CodeQL). Dependabot and CodeQL run automatically. Backend `npm test` uses the Node.js native runner; frontend `npm test` runs `node --test "test/**/*.test.js"`; mobile CI runs `flutter analyze --no-fatal-infos` and `flutter test`.

## Release versions

- Backend: `1.1.0` (package.json)
- Frontend: `1.1.0` (package.json)
- Mobile: `1.1.0+2` (pubspec.yaml)

See `CHANGELOG.md` for release history.
