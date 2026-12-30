# Security and environment

Never commit service-role keys, publishable keys copied into server environments, Firebase credentials, signing keys, customer exports, or local database files.

## API environment

See [`services/api/.env.example`](../services/api/.env.example).

| Variable | Purpose |
|---|---|
| `NODE_ENV` | Use `production` for deployed environments |
| `PORT` | HTTP port, default `5000` |
| `SUPABASE_URL` | Supabase project URL |
| `SUPABASE_SERVICE_ROLE_KEY` | Server-only service-role or secret key |
| `UPLOAD_BUCKETS` | Allowed Storage buckets |
| `CLIENT_URL` | Primary web origin in production |
| `ALLOWED_ORIGINS` | Additional comma-separated web origins |
| `FIREBASE_SERVICE_ACCOUNT` | Optional Firebase Admin SDK JSON |

The API rejects anon/publishable keys in `SUPABASE_SERVICE_ROLE_KEY` and rejects missing CORS configuration in production.

## Web environment

See [`apps/web/.env.example`](../apps/web/.env.example).

| Variable | Purpose |
|---|---|
| `VITE_API_URL` | API base, normally `<host>/v1` |
| `VITE_SUPABASE_URL` | Supabase project URL |
| `VITE_SUPABASE_ANON_KEY` | Browser publishable/anon key |

Do not expose `SUPABASE_SERVICE_ROLE_KEY` to Vite.

## Mobile environment

See [`apps/mobile/env/env.example.json`](../apps/mobile/env/env.example.json).

Use HTTPS in release builds. Local `env/dev.json`, `env/prod.json`, Firebase platform files, and Android signing files are ignored.

## Security controls

- Supabase bearer authentication and server-side shop resolution
- Helmet and CORS controls
- Route-specific and global rate limiting
- Per-user Supabase clients
- Atomic sync mutation RPC
- Signed upload/view URLs
- Public invoice token hashing and expiration
- 30-day account purge scheduling
