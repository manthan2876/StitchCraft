# Testing

## API

```bash
cd services/api
npm test
```

Use `npm run test:live` only for explicit live-Supabase verification. It requires credentials and may create or modify test data.

## Web

```bash
cd apps/web
npm run lint
npm test
npm run build
npm run test:e2e
```

The Playwright command requires `apps/.env.test` configuration and a running application.

## Mobile

```bash
cd apps/mobile
flutter analyze
flutter test
```

## Database

Run [`supabase/tests/v3_isolation_and_sync.sql`](../supabase/tests/v3_isolation_and_sync.sql) in a disposable or staging Supabase database after applying all v3 migrations.

## Release checks

Before merging release or migration work, verify:

- API tests pass
- Web lint/tests/build pass
- Mobile analysis/tests pass
- OpenAPI JSON and YAML remain valid
- Migrations are reviewed with backups
- Environment files and secrets are absent from the diff
