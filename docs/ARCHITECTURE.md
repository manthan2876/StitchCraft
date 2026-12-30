# Architecture

```mermaid
flowchart LR
  Web[Web - React] -->|Supabase JWT| API[Express /v1]
  Mobile[Mobile - Flutter] -->|JWT and offline outbox| API
  API --> Auth[Supabase Auth]
  API --> DB[(stitchcraft_v3 PostgreSQL)]
  API --> Storage[Supabase Storage]
  API --> Sync[apply_sync_mutation RPC]
  Sync --> DB
```

## Components

- `services/api`: Express REST API, tenant auth, validation, RPC calls, uploads, public invoice access.
- `apps/web`: React dashboard for families, customers, catalog, orders, payments, and profile.
- `apps/mobile`: Flutter client with SQLCipher-compatible local storage and an offline mutation outbox.
- `supabase`: PostgreSQL migrations, RLS policies, functions, views, and SQL tests.
- `contracts`: OpenAPI v1 contract.

## Request flow

1. The client authenticates through Supabase.
2. The client sends `Authorization: Bearer <access-token>`.
3. The API resolves the authenticated owner and shop.
4. Data reads and writes use the v3 schema and shop-scoped access.
5. Account and order mutations run through validated controllers or atomic PostgreSQL RPCs.
6. Public invoice reads use an opaque token and expose a deliberately reduced payload.

## Sync flow

The mobile and API sync contract is:

- `POST /v1/sync/push` submits idempotent mutation records in batches.
- `GET /v1/sync/changes?since=<seq>` retrieves cursor-based changes and tombstones.
- `apply_sync_mutation(...)` commits the domain mutation and sync response atomically.
- `mutation_outbox` and `sync_mutations` provide client and server-side idempotency.

## Storage

Media paths are stored on shops, garment types, and garments. The API provides signed upload and view URLs. Raw media files are not stored as a separate v3 garment-photo table.
