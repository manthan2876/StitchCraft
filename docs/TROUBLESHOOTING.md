# Troubleshooting

## API does not start

- Confirm `SUPABASE_URL` and `SUPABASE_SERVICE_ROLE_KEY` exist.
- Confirm the key is a Supabase service-role/secret key.
- Confirm `SUPABASE_URL` uses HTTPS in production.
- Set `CLIENT_URL` or `ALLOWED_ORIGINS` in production.

## Web calls fail with CORS or 401

- Set `VITE_API_URL` to the `/v1` API base.
- Ensure the web origin is allowed by `ALLOWED_ORIGINS` or `CLIENT_URL`.
- Confirm the Supabase session exists and has not expired.
- Retry login if the API returns an expired or invalid bearer token.

## Public invoice returns 410

The share link is expired or revoked. Create a new share link from the order.

## Sync conflicts

Reload the entity and compare `base_version` or `version`. Re-submit the mutation only after preserving or merging the conflict payload.

## Mobile database or sync failure

- Check the mobile `SyncStatusScreen` and local outbox.
- Verify the API base URL is `/v1`, not the legacy `/api` path.
- Confirm the Supabase user can access the same shop.
- Restore only from a known backup; do not delete the local database to hide migration failures.

## Migration problems

Stop before production rollout. Verify the migration order, restore from a backup if necessary, and run the v3 isolation/sync SQL tests in staging.
