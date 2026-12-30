# StitchCraft Mobile

Flutter/Android client using Supabase Auth and an encrypted local SQLite database.

## Run

```bash
cp env/env.example.json env/dev.json
flutter pub get
flutter run --dart-define-from-file=env/dev.json
```

Set `BACKEND_API_URL` to a `/v1` API base URL. Use HTTPS for release builds.

## Offline synchronization

- Writes are recorded in a local mutation outbox.
- Sync pushes use `POST /v1/sync/push`.
- Sync pulls use `GET /v1/sync/changes`.
- Android and local SQLite data are intended to remain recoverable; do not silently replace a database after migration failure.

## Checks

```bash
flutter analyze
flutter test
```

Release builds require a local Android keystore and `env/prod.json`. These and Firebase configuration files are intentionally ignored.
