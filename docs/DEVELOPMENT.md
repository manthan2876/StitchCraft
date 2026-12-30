# Development

## Prerequisites

- Node.js 22+ and npm
- Supabase project with Auth and PostgreSQL
- Flutter SDK compatible with the Dart constraint in `apps/mobile/pubspec.yaml`
- Android SDK for mobile development

## API

```bash
cd services/api
npm ci
cp .env.example .env
npm run dev
```

The API uses `/v1` as its base path. Required variables are documented in [`services/api/.env.example`](../services/api/.env.example).

## Web

```bash
cd apps/web
npm ci
cp .env.example .env
npm run dev
```

Use `VITE_API_URL=http://localhost:5000/v1` with the local API.

## Mobile

```bash
cd apps/mobile
cp env/env.example.json env/dev.json
flutter pub get
flutter run --dart-define-from-file=env/dev.json
```

Release builds require `env/prod.json` and local Android signing configuration. Firebase files are optional and must remain local.

## Database migrations

Apply [`supabase/migrations/`](../supabase/migrations/) in filename order through the Supabase CLI or Dashboard. Do not apply migrations in a production project until backups and migration review are complete.

SQL isolation and sync tests are in [`supabase/tests/v3_isolation_and_sync.sql`](../supabase/tests/v3_isolation_and_sync.sql).

## Verification

```bash
(cd services/api && npm ci && npm test)
(cd apps/web && npm ci && npm run lint && npm test && npm run build)
(cd apps/mobile && flutter pub get && flutter analyze && flutter test)
```

Run only the module checks affected by a change, and include the exact commands and results in a pull request.
