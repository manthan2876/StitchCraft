# StitchCraft API

Node.js 22 and Express API for StitchCraft.

## Run

```bash
npm ci
cp .env.example .env
npm run dev
```

The server listens on `http://localhost:5000` by default. Public health endpoints are:

- `GET /v1/health`
- `GET /v1/ready`

The `/v1` router is the maintained API surface. `/v1/public/invoices/:token` is public; all other routes require a Supabase bearer token.

## Environment

Set `SUPABASE_URL`, `SUPABASE_SERVICE_ROLE_KEY`, `UPLOAD_BUCKETS`, and production CORS settings. See [the environment example](.env.example) and [security documentation](../../docs/SECURITY_ENV.md).

## Tests

```bash
npm test
npm run test:live
```

`test:live` requires a live Supabase environment. Never run it against production without intentional approval.

## Key locations

- Server: [`src/server.js`](src/server.js)
- Routes: [`src/routes/v1.js`](src/routes/v1.js)
- Controllers: [`src/controllers/v1/`](src/controllers/v1/)
- OpenAPI: [`../../contracts/openapi.yaml`](../../contracts/openapi.yaml)
