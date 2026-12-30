# Deployment

## API - Render

[`render.yaml`](../render.yaml) starts `services/api/src/server.js` and checks `/v1/health`.

Required production variables:

- `NODE_ENV=production`
- `SUPABASE_URL`
- `SUPABASE_SERVICE_ROLE_KEY`
- `CLIENT_URL` or `ALLOWED_ORIGINS`
- `UPLOAD_BUCKETS`

Optional: `FIREBASE_SERVICE_ACCOUNT`.

## Web - Vercel

The web app requires:

- `VITE_API_URL=https://<api-host>/v1`
- `VITE_SUPABASE_URL`
- `VITE_SUPABASE_ANON_KEY`

The root [`vercel.json`](../vercel.json) rewrites routes to `index.html`. Configure the Vercel project root to `apps/web` or adjust the build configuration so Vite receives the web directory and environment.

## Database

Apply migrations in filename order, then verify RLS and sync behavior against a staging project. The v3 migration set also contains an intentionally destructive old-schema drop migration; review it before production use and take a backup first.

## Android

```bash
cd apps/mobile
flutter build apk --release --dart-define-from-file=env/prod.json
flutter build appbundle --release --dart-define-from-file=env/prod.json
```

Production builds require `android/key.properties`, HTTPS API configuration, and optional production Firebase files.
