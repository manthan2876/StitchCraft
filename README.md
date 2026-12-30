# StitchCraft

StitchCraft is an offline-capable tailor shop application for customers, households, measurements, garment types, orders, garments, payments, and public invoices.

## Repository layout

| Component | Directory | Technology |
|---|---|---|
| API | [`services/api/`](services/api/) | Node.js 22, Express 5, Supabase |
| Web app | [`apps/web/`](apps/web/) | React 19, Vite |
| Mobile app | [`apps/mobile/`](apps/mobile/) | Flutter, encrypted SQLite |
| Database | [`supabase/`](supabase/) | PostgreSQL migrations and RLS tests |
| API contracts | [`contracts/`](contracts/) | OpenAPI JSON and YAML |

## Current architecture

- API base path: `/v1`
- Supabase is the authentication, PostgreSQL, and Storage provider.
- The current database schema is `stitchcraft_v3`.
- The web app and mobile app use the Supabase bearer token with the API.
- Mobile writes an offline outbox and synchronizes through `POST /v1/sync/push` and `GET /v1/sync/changes`.
- Orders, payments, garment balances, and tenant data are isolated through the v3 schema and RLS.

## Quick start

Prerequisites: Node.js 22+, npm, Flutter/Dart compatible with [`apps/mobile/pubspec.yaml`](apps/mobile/pubspec.yaml), and a configured Supabase project.

### API

```bash
cd services/api
npm ci
cp .env.example .env
npm run dev
npm test
```

### Web

```bash
cd apps/web
npm ci
cp .env.example .env
npm run dev
npm run build
```

Set `VITE_API_URL` to `http://localhost:5000/v1` for local development.

### Mobile

```bash
cd apps/mobile
cp env/env.example.json env/dev.json
flutter pub get
flutter run --dart-define-from-file=env/dev.json
flutter analyze
flutter test
```

Before running against Supabase, apply the migrations in [`supabase/migrations/`](supabase/migrations/) in filename order and configure the local environment files. Local environment and signing files must not be committed.

## Documentation

- [Documentation index](docs/README.md)
- [Development](docs/DEVELOPMENT.md)
- [Architecture](docs/ARCHITECTURE.md)
- [Data model](docs/DATA_MODEL.md)
- [Deployment](docs/DEPLOYMENT.md)
- [Testing](docs/TESTING.md)
- [Troubleshooting](docs/TROUBLESHOOTING.md)
- [Security and environment](docs/SECURITY_ENV.md)
- [Contributing](CONTRIBUTING.md)
- [Security policy](SECURITY.md)

## License

No license has been declared. Do not redistribute or reuse the source without permission from the project owner.
