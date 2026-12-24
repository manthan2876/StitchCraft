# StitchCraft change and implementation plan

Dec 23, 2026 · @Manthan Govindbhai Kuvadiya

## 1. Executive summary

StitchCraft already has the four target parts: a React web app, a Flutter Android app, an Express API and Supabase. This is therefore a consolidation, not a rewrite. The main work is replacing the document-style database, shrinking the app to what a tailor working alone needs, and hardening it for release.

**Do these first, before any tailor’s real data goes in**

1. Move to Supabase publishable and secret keys. The [API keys guide](https://supabase.com/docs/guides/getting-started/api-keys) puts retirement of the old keys in early 2027, and its [migration guide](https://supabase.com/docs/guides/getting-started/migrating-to-new-api-keys) still says end of 2026.
2. Close the sync write holes, where a client can overwrite fields such as the shop ID.
3. Take a restorable backup and confirm Row Level Security is on in production.
4. Choose the permanent Android application ID.

| Area | Current state | Target state |
| --- | --- | --- |
| Data | One `app_records` table of JSON documents; typed tables mostly unused | Typed Postgres tables with foreign keys and constraints |
| Access control | API uses the service role key, which bypasses RLS; no RLS policies in the migrations | API queries as the signed-in user; RLS policies enforce shop ownership |
| Users | Owner, manager, staff and karigar roles | One owner per shop |
| Scope | Orders plus inventory, karigars, machines, delegation, deliveries, reports, ledger | Customers, garments, due dates, photos, money, reminders |
| Sync | Every pull downloads the whole shop; deletions do not propagate reliably | Changes since a cursor, with tombstones |
| Mobile | English default, placeholder app ID | Gujarati default, then English and Hindi; offline-first |
| Web | Full second client | Smaller companion: look up, correct, export |

**One reversal to accept knowingly.** The earlier product definition recommended on-device storage with Google Drive backup, no server and no web app. Your target stack replaces that, and this plan follows it. The cost is that a free app now carries hosting bills, personal customer data on your server and an outage risk. The offline-first rule stays: recording a garment must never wait for the network.

**How to read priorities.** **P0** must be done before real data. **P1** must be done before release to other tailors. **P2** is optional.

## 2. What the repository check found

These findings come from reading the public [StitchCraft repository](https://github.com/manthan2876/StitchCraft) at commit `863a953`, alongside the documents you attached. The 172 backend tests all passed. Web and Flutter tests and builds were not run, and nothing was changed in the repository.

| # | Finding | Consequence | Priority |
| --- | --- | --- | --- |
| F1 | Sync writes use `Object.assign` or spread the client payload for shop, karigar, measurement, inventory, repair and expense records | A client can set `shopId` or other protected fields | P0 |
| F2 | Shop updates through sync have no role check; sync routes only check sign-in | Permission rules differ between REST and sync | P0 |
| F3 | Sign-in matches a user by Supabase ID or, failing that, email | An unverified email could link to another account | P0 |
| F4 | Sync pull builds a `since` filter and never uses it | Full download on every background run | P1 |
| F5 | Pull leaves out repairs and hides soft-deleted customers | Other devices miss repairs and never learn of deletions | P1 |
| F6 | RLS was disabled by one migration and re-enabled by a later one; no policies exist | Production may be in either state if the last migration was not applied | P0 |
| F7 | Upload size and type checks run only if the client sends those values | The API check can be skipped; only bucket limits remain | P1 |
| F8 | Several handlers return the raw error message with status 500 | Internal detail leaks | P1 |
| F9 | Android ID is `com.example.stitchcraft` | Must change before a Play release | P0 |
| F10 | App asks for contact write access and exact alarms | Harder Play review for little benefit | P1 |
| F11 | Default language is English, although Gujarati, English and Hindi files exist | Wrong first screen for the target user | P1 |
| F12 | Web keeps its own copy of the token in `localStorage` and logs out on any 401 | Sessions can expire unexpectedly | P1 |
| F13 | CI uses `npm install` for the backend, an unpinned Flutter version, and no migration or release-build checks | Builds can differ from what was tested | P1 |
| F14 | Attached docs say 57 tests; the repository has 172 and extra routes such as refunds, public payment proof and sync | The docs cannot be used as the API contract | P1 |
| F15 | `npm audit` reports one moderate issue in the backend, none in web | Patch during hardening | P1 |

**Worth keeping.** Idempotency keys, version checks with 409 conflicts, the mobile outbox, SQLCipher with a device-held key, private buckets, rate limits, hashed share tokens and the existing test suite are sound foundations.

**Not determined.** The check did not cover production data, the live Supabase settings, deployed environment values, git history for leaked secrets, or app behaviour on a phone. The `docs/audit` folder in the repository was not reviewed.

## 3. Change inventory, product scope and UI/UX

The user is a household tailor, mostly working alone, mostly on women’s garments. Her problems in order are missed dates, mixed-up cloth and unpaid money. Anything that serves none of these should not be on screen.

### 3.1 Scope decisions

“Hide” means remove from navigation behind a flag and keep the data. Delete code only after one stable release.

| Current feature | Decision | Reason |
| --- | --- | --- |
| Customers, orders, payments | Keep, simplify | Core |
| Maap photo | Keep as the sample garment record, on by default, skippable | Most keep a sample; a forced photo slows entry |
| Measurements | Keep, optional | Only some tailors write them |
| Udhar / khata | Keep as a balance list | Unpaid money |
| Repairs | Fold into the garment’s alteration loop | One place to look |
| Deliveries | Fold into garment status | Duplicate record today |
| Invoice share link, UPI QR, WhatsApp | Keep | Payment follow-up without a gateway |
| Public payment-proof upload | Remove | Unauthenticated upload for little value |
| Lining (aster) | Keep as a price line; drop stock deduction | Charging matters, stock does not |
| Inventory, karigars, wages, machines, delegation, staff roles | Hide | Conflict with a solo tailor |
| Expense ledger, month-end reports, gallery | Hide | P2; revisit on request |

Confirm with your mother before hiding anything she already uses.

### 3.2 UI/UX tasks

- [ ] **P1** First run asks language, with Gujarati preselected; sign-in and shop name follow.
- [ ] **P1** Home shows Late, Today and Tomorrow. No charts.
- [ ] **P1** New garment in one screen: customer, type (blouse, dress, chaniyo, choini first), due date, sample photo, price and advance.
- [ ] **P1** Busy-day warning beside the date picker, based on the shop’s daily capacity. It warns and never blocks.
- [ ] **P1** Show a short tag number in large digits after saving, to write on the cloth and the sample.
- [ ] **P1** Four statuses (Pending, Stitching, Ready, Delivered), an urgent mark and a “came back for alteration” action.
- [ ] **P1** On delivery, remind her to return the sample and show the balance.
- [ ] **P1** Search by name, phone or tag number.
- [ ] **P1** WhatsApp click-to-chat with a prepared message; she presses send.
- [ ] **P1** Large touch targets, text that scales, icons with words, numbers and money in familiar formats.
- [ ] **P2** Voice notes, gallery, Hindi polish.

### 3.3 Where each change lands

| Area | Must change | Section |
| --- | --- | --- |
| Web and mobile structure | Feature folders, fewer screens, generated API client | 4, 8 |
| Backend services and API | Versioned API, typed tables, validation | 7, 8 |
| Authentication | Direct Supabase sign-in, no role logic | 6 |
| Database, storage, RLS | New schema, policies, verified uploads | 5, 6 |
| Environment, deployment | New keys, staging, backups | 9 |
| Migration | Copy, verify, switch | 10 |
| Testing | RLS, sync and device tests | 11 |

## 4. Target architecture and repository structure

Clients talk to Supabase only to sign in and to move files. All business data goes through Express, which keeps one set of rules for both clients.

*Diagram: All business data passes through Express (Target data paths)*

+ Flutter app (primary) · encrypted SQLite and outbox
+ React web (companion) · no local database
+ Express API /v1 · checks token, validates input
+ Supabase Auth
+ Postgres with RLS
+ Private Storage
+ Flutter app (primary) → Express API /v1
+ React web (companion) → Express API /v1
+ Express API /v1 → Postgres with RLS: user token
+ Flutter app (primary) ⇢ Supabase Auth: sign in (both clients)
+ React web (companion) ⇢ Private Storage: files move by signed URL

Keep one repository. Rename folders only in a separate commit with no other changes, because Render and Vercel settings point at the current names.

```text
StitchCraft/
  apps/
    web/src/
      app/            routes, providers, auth guard
      features/       today, garments, customers, money, settings
      shared/         ui, i18n (gu, en, hi), api client, utils
    mobile/lib/
      app/            startup, router, theme, PIN gate
      core/           db, sync, auth, storage, logging
      features/       today, garments, customers, money, settings
                      each with data/ domain/ ui/
      l10n/           app_gu.arb, app_en.arb, app_hi.arb
  services/
    api/src/
      config/         env validation, Supabase clients
      middleware/     auth, request id, validation, limits, errors
      modules/        me, shop, customers, orders, garments,
                      payments, uploads, share, sync, account
                      each with routes, schema, service, repository
      lib/            money, dates, logger
      app.js  server.js
    api/test/         unit, integration
  supabase/
    migrations/  tests/  seed.sql  config.toml
  contracts/openapi.json
  docs/
```

Rules that keep it clean:

- Only repository files query the database. Services hold business rules. Routes only parse and respond.
- Flutter screens read from SQLite, never directly from the API.
- Parked features move to a `legacy/` folder that the router does not import by default.
- **Optional:** TypeScript for web and API. Do it module by module after the schema move, not during it.

## 5. Supabase schema, relationships, indexes

A **garment**, not an order, is the unit that carries a tag, a due date and a status. Today an order holds an `items` array with a quantity, under a single status.

*Diagram: One shop owns everything, one garment is one tag (Proposed core tables)*

+ shops · owner\_id = auth user
+ customers · name, phone
+ orders · total in paise
+ garments · tag\_no, due\_date · status, urgent
+ payments · insert only
+ garment\_photos · cloth, sample, design
+ measurements · optional, per customer
+ Arrows point from one to many. Every table also carries shop\_id.
+ shops → customers
+ customers → orders
+ orders → garments
+ orders → payments
+ garments → garment\_photos
+ customers → measurements

### 5.1 Tables

| Table | Main columns (beyond the common set) | Constraints |
| --- | --- | --- |
| `profiles` | id (= auth.users.id), display\_name, language | language in gu, en, hi |
| `shops` | owner\_id, name, phone, address, upi\_id, daily\_capacity, logo\_path, change\_seq | owner\_id unique |
| `customers` | name, phone, notes | name not blank |
| `orders` | customer\_id, ordered\_on, total\_paise, notes, cancelled\_at | total >= 0 |
| `garments` | order\_id, tag\_no, garment\_type, due\_date, status, urgent, price\_paise, lining\_paise, alteration\_count, has\_sample, sample\_returned\_at, delivered\_at | status in pending, stitching, ready, delivered, cancelled |
| `measurements` | customer\_id, garment\_type, values (jsonb), taken\_on |  |
| `garment_photos` | garment\_id, kind, storage\_path | kind in cloth, sample, design |
| `payments` | order\_id, kind, amount\_paise, method, paid\_at, reverses\_id | amount > 0; never updated or deleted |
| `share_links` | order\_id, token\_hash, expires\_at, revoked\_at | token\_hash unique |
| `sync_mutations` | mutation\_id, request\_hash, response | primary key (shop\_id, mutation\_id) |

Common set on business tables: `id uuid` (created on the device), `shop_id`, `version`, `seq`, `created_at`, `updated_at`, `deleted_at`, `legacy_id`. Money is integer paise. Due dates are `date`, not timestamps, in Asia/Kolkata terms.

### 5.2 Core DDL pattern

```sql
create table public.shops (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null unique references auth.users(id),
  name text not null,
  daily_capacity int not null default 3 check (daily_capacity > 0),
  change_seq bigint not null default 0
);

create table public.garments (
  id uuid primary key,
  shop_id uuid not null references public.shops(id),
  order_id uuid not null,
  tag_no int not null check (tag_no > 0),
  garment_type text not null,
  due_date date not null,
  status text not null default 'pending'
    check (status in ('pending','stitching','ready','delivered','cancelled')),
  version int not null default 1,
  seq bigint not null default 0,
  deleted_at timestamptz,
  unique (shop_id, id),
  foreign key (shop_id, order_id) references public.orders (shop_id, id)
);
```

The composite foreign key stops a row in one shop pointing at a row in another. Apply the same pattern to every child table; each parent needs `unique (shop_id, id)`.

### 5.3 Indexes

```sql
create unique index on garments (shop_id, tag_no)
  where status not in ('delivered','cancelled') and deleted_at is null;
create index on garments (shop_id, due_date)
  where status in ('pending','stitching') and deleted_at is null;
create index on garments (shop_id, order_id);
create index on customers (shop_id, phone);
create index on orders (shop_id, customer_id);
create index on payments (shop_id, order_id);
-- plus (shop_id, seq) on every synced table
```

Add `pg_trgm` name search only if plain search proves slow.

### 5.4 Database functions

- `create_order(payload)`: order, garments and advance in one transaction. The supabase-js client cannot span statements in a transaction.
- `record_payment(payload)`: inserts once per mutation ID.
- Trigger `bump_seq`: increments `shops.change_seq` and stamps the row. The row lock orders writes per shop, so a sync cursor cannot skip a late commit.
- View `order_balances`, created with `security_invoker = true`: total minus payments, plus refunds. Never store a balance.

**Tag numbers.** Reuse the lowest free number. The phone assigns it offline. If the server finds a clash, it reports it and the tailor picks a new one; never renumber silently, because the number is already written on cloth.

## 6. Auth, permissions, RLS and storage

### 6.1 Roles

There is one application role, **owner**. The Postgres roles keep their usual meaning: `anon` gets nothing, `authenticated` gets rows of its own shop, and the secret key is for migrations, account deletion and the public invoice handler only. Remove `X-Shop-Id`, shop switching and role checks.

Before removing roles, count production users who are not owners. If any exist, decide with their owner what happens to them.

### 6.2 Policies

```sql
create function public.my_shop_id() returns uuid
language sql stable security definer set search_path = ''
as $$ select id from public.shops where owner_id = (select auth.uid()) $$;

alter table public.garments enable row level security;
grant select, insert, update on public.garments to authenticated;

create policy garments_own on public.garments
for all to authenticated
using (shop_id = (select public.my_shop_id()))
with check (shop_id = (select public.my_shop_id()));
```

| Table | authenticated may | Policy rule |
| --- | --- | --- |
| profiles | select, insert, update | id = auth.uid() |
| shops | select, insert, update | owner\_id = auth.uid() |
| customers, orders, garments, measurements, garment\_photos, share\_links | select, insert, update | own shop |
| payments, sync\_mutations | select, insert | own shop; no update or delete |
| app\_records, legacy tables | nothing | RLS on, no policy |

Deletion is a `deleted_at` update. Express creates a Supabase client carrying the caller’s token, so a missed filter in code cannot expose another shop.

### 6.3 Session flow

1. The client signs in with Supabase Auth directly. Keep email sign-in for existing users and add Google sign-in. Phone OTP suits tailors better but costs money per message and needs SMS setup, so treat it as P2.
2. The client calls `POST /v1/me/bootstrap`, which creates the profile and shop once and returns them.
3. Every API call sends `Authorization: Bearer <access token>`. Express verifies it and finds the shop by user ID only. Remove the email fallback after backfilling `supabaseId`.
4. On 401 the client refreshes once and retries, then asks for sign-in.

|  | Web | Mobile |
| --- | --- | --- |
| Session storage | supabase-js; delete the separate token copy | supabase\_flutter with a secure-storage adapter |
| App lock | none; sign out | device PIN, works offline |
| Expired while offline | n/a | app stays usable; sync pauses |
| Sign out | clear cached data | warn if the outbox is not empty, then wipe |

Keep the current Supabase project so existing user IDs and passwords survive. Set exact redirect URLs for web and the app’s deep link; prefer verified HTTPS app links over the custom schemes.

### 6.4 Storage buckets

Keep the existing names so old paths stay valid.

| Bucket | Holds | Rule |
| --- | --- | --- |
| `maap-images` | cloth, sample and design photos | private, JPEG/PNG/WebP, 5 MB after checking no existing file is larger |
| `profile-images` | shop logo | private, JPEG/PNG/WebP, 2 MB |

Path: `{shop_id}/{folder}/{uuid}.jpg`. On `storage.objects`, allow select and insert only when `(storage.foldername(name))[1] = public.my_shop_id()::text`. Grant no update; delete goes through the API.

### 6.5 Upload and download

1. The app compresses to about 1600 px JPEG, strips location data and saves locally. The garment is usable immediately.
2. When online: `POST /v1/uploads` with kind, type and size (all required). The API picks the path and returns a signed upload URL.
3. The client uploads, then calls `POST /v1/garments/{id}/photos` with the path.
4. The API confirms the object exists, checks its real size and type, and saves the row.
5. To view: `GET /v1/photos/{id}/url` returns a short-lived URL (15 minutes). The phone keeps its own cached copy.
6. A weekly job removes objects with no row after 24 hours.

## 7. API contracts, sync and error handling

All routes sit under `/v1`, take and return JSON, and need a bearer token unless marked public. Generate `contracts/openapi.json` from the validation schemas so web, mobile and server cannot drift.

### 7.1 Endpoints

| Method and path | Purpose | Key input |
| --- | --- | --- |
| GET /health (public) | liveness |  |
| POST /me/bootstrap | create profile and shop once | shopName, language |
| GET, PATCH /me | profile and shop | language, upiId, dailyCapacity |
| GET /today | late, today, tomorrow | date |
| GET /calendar/load | garments due per day | from, to |
| GET, POST /customers | search, create | q, cursor |
| GET, PATCH, DELETE /customers/{id} | detail, edit, soft delete | version |
| POST /orders | order with garments and advance | customerId, garments\[\], advancePaise |
| GET, PATCH /orders/{id} | detail, edit | version |
| GET /garments | filter and search | status, tag, q, cursor |
| PATCH /garments/{id} | status, date, urgent, sample returned | version |
| POST /garments/{id}/alteration | send back | dueDate |
| POST /orders/{id}/payments | advance, payment, refund | kind, amountPaise, method |
| GET /balances | who owes what | cursor |
| POST /uploads | signed upload URL | kind, mime, size |
| POST /garments/{id}/photos | attach upload | path, kind |
| GET /photos/{id}/url, DELETE /photos/{id} | view, remove |  |
| POST, DELETE /orders/{id}/share-link | create, revoke invoice link |  |
| GET /public/invoices/{token} (public) | read-only invoice |  |
| POST /sync/push, GET /sync/changes | offline sync | see 7.3 |
| GET /account/export | download all data |  |
| DELETE /account | delete account and files | recent sign-in |

`DELETE /account` must not rely on a password, because Google users have none. Ask for a fresh sign-in instead.

### 7.2 Example and data model

```json
POST /v1/orders
Idempotency-Key: 6f1c…
{
  "id": "0b9e…", "customerId": "91aa…",
  "totalPaise": 45000, "advancePaise": 20000, "method": "cash",
  "garments": [{ "id": "c4d2…", "type": "blouse", "tagNo": 14,
                 "dueDate": "2027-01-05", "hasSample": true }]
}
201 { "data": { "order": { … }, "garments": [ … ], "balancePaise": 25000 } }
```

API fields are camelCase; database columns are snake\_case; one mapper per module converts them.

### 7.3 Sync contract

- **Push:** up to 50 mutations: `{mutationId, entity, entityId, op, baseVersion, fields}`. Each returns `applied`, `duplicate`, `conflict` (with the server row) or `rejected` (with a code). One failure does not fail the batch.
- **Allow-list `fields` per entity.** Never accept shop\_id, owner, version or timestamps. This closes F1 and F2.
- Sync calls the same services as REST, so rules exist once.
- **Changes:** `GET /sync/changes?since=<seq>&limit=500` returns changed rows including tombstones, `nextSeq` and `hasMore`.
- **Conflicts:** payments only add. For a garment status or date, show both values and let her choose.

### 7.4 Error standard

```json
{ "error": { "code": "TAG_IN_USE", "message": "Tag 14 is already in use",
  "details": [{ "field": "tagNo" }], "requestId": "req_8f2" } }
```

| Status | Use |
| --- | --- |
| 400 / 422 | malformed / fails a rule |
| 401 / 403 | not signed in / not allowed |
| 404 | missing, or belongs to another shop |
| 409 | version conflict or tag in use |
| 429 | rate limit, with Retry-After |
| 500 | generic message only; detail goes to logs |

Clients translate by `code` into Gujarati, English or Hindi and never display server text. Retry only network errors, 429 and 5xx, with backoff.

### 7.5 Breaking changes

- `/api/*` becomes `/v1/*`.
- Server-side register, login and password routes give way to the Supabase SDK.
- Order status values change, and status moves from order to garment.
- Money changes from rupee numbers to paise.
- Duplicate refund and token-revoke aliases are removed.

Serve `/api` and `/v1` together until every installed app has updated.

## 8. Backend, Flutter and React change tasks

### 8.1 Express

- [ ] **P0** Field allow-lists on every write, sync included (F1, F2).
- [ ] **P0** Resolve users by Supabase ID only (F3).
- [ ] **P0** Switch to the secret key variable; keep it server-side.
- [ ] **P1** Schema validation on every route (zod).
- [ ] **P1** Central error handler and request IDs (F8).
- [ ] **P1** Repository layer over typed tables; retire `supabaseModel.js` and dual-write.
- [ ] **P1** Per-user client for tenant queries; secret-key client isolated in one file.
- [ ] **P1** Require upload type and size, and verify after upload (F7).
- [ ] **P1** Structured logs with names, phones and tokens redacted.
- [ ] **P1** Remove the public payment-proof route; unmount parked modules.

### 8.2 Flutter

- [ ] **P0** Permanent application ID, matching Firebase configuration and release keystore with an offline backup (F9).
- [ ] **P0** Never wipe or recreate the local database on an open error without keeping a copy.
- [ ] **P1** New local schema for garments, with a tested upgrade from version 9 that keeps unsent outbox items.
- [ ] **P1** Separate upload queue for photos, with retry.
- [ ] **P1** Sync by cursor, when the app opens or regains network; background sync is a bonus, since phones often kill it.
- [ ] **P1** Schedule local due-date reminders on the device.
- [ ] **P1** Gujarati default (F11); no hard-coded strings.
- [ ] **P1** Remove contact write and exact-alarm permissions; pick contacts with the system picker (F10).
- [ ] **P2** iOS. There is no `ios/` folder and the audience does not need it yet.

### 8.3 React

- [ ] **P1** Reduce to sign-in, today list, search, garment and customer detail, balances, settings, export and the public invoice.
- [ ] **P1** Generated API client; delete hand-built headers and the token copy (F12).
- [ ] **P1** Redirect to sign-in only after a failed refresh.
- [ ] **P1** Same language files and status words as mobile.
- [ ] **P2** Installable web app; TypeScript.

### 8.4 Dependencies and tooling

| Need | Recommendation |
| --- | --- |
| Validation and contract | zod with an OpenAPI generator |
| Logging | pino |
| API tests | existing Node runner plus supertest |
| Schema and RLS | Supabase CLI local stack, pgTAP tests |
| Web data fetching | TanStack Query |
| Mobile | keep provider, sqflite\_sqlcipher, supabase\_flutter; add flutter\_secure\_storage if absent |
| Crash reporting | Sentry or Crashlytics, with personal data scrubbed |
| Updates | Dependabot; commit lockfiles |

Do not change state management or the web framework during this migration.

## 9. Environment, deployment, CI/CD and tooling

### 9.1 Environment checklist

| Where | Variable | Secret | Action |
| --- | --- | --- | --- |
| API | NODE\_ENV, PORT | no | keep |
| API | SUPABASE\_URL | no | keep |
| API | SUPABASE\_SECRET\_KEY | **yes** | replaces SUPABASE\_SERVICE\_ROLE\_KEY |
| API | SUPABASE\_PUBLISHABLE\_KEY | no | new, for per-user clients |
| API | ALLOWED\_ORIGINS | no | merge CLIENT\_URL into it |
| API | PUBLIC\_WEB\_URL | no | new, for share links |
| API | UPLOAD\_BUCKETS | no | keep |
| API | FIREBASE\_SERVICE\_ACCOUNT | **yes** | only if push stays |
| Web | VITE\_API\_URL, VITE\_SUPABASE\_URL | no | keep; API URL gains /v1 |
| Web | VITE\_SUPABASE\_PUBLISHABLE\_KEY | no | replaces anon key; remove NEXT\_PUBLIC\_\* |
| Mobile | BACKEND\_API\_URL, SUPABASE\_URL, WEB\_INVOICE\_URL | no | keep |
| Mobile | SUPABASE\_PUBLISHABLE\_KEY | no | replaces SUPABASE\_ANON\_KEY |
| CI | keystore, keystore passwords, deploy tokens | **yes** | store in CI secrets |

Validate variables at startup and stop with a clear message if one is missing.

### 9.2 Environments and hosting

Run three environments: local (Supabase CLI), staging and production, each with its own project and keys. Production data never goes to the others without anonymising.

| Service | Risk on a free plan | Recommendation |
| --- | --- | --- |
| Supabase | [Pauses after a week of inactivity](https://supabase.com/docs/pricing); no automatic daily backups | Pro before other tailors depend on it; until then, scheduled `pg_dump` plus a copy of storage |
| Render | [Sleeps after 15 idle minutes, about a minute to wake](https://render.com/docs/free) | Acceptable while mobile is offline-first; upgrade if web feels broken |
| Vercel | Plan terms limit commercial use | Recheck if the app ever charges |

Database backups do not include storage files, so back up both. Test a restore once before launch and every quarter.

### 9.3 CI/CD

| Stage | Checks |
| --- | --- |
| Every pull request | `npm ci`, lint and tests for API and web; pinned Flutter version, analyze, test; migrations applied to an empty database; RLS tests; contract diff; CodeQL; dependency audit |
| Merge to main | Apply migrations to staging, deploy API and web, run smoke tests |
| Release tag | Manual approval; back up; production migration; deploy; build a signed Android bundle |

Turn off automatic production deploys on merge so migrations run before the code that needs them. Migrations only move forward; each one that drops something comes at least one release after the code stops using it.

### 9.4 Play release

A new personal developer account needs [a closed test with 12 testers for 14 consecutive days](https://support.google.com/googleplay/android-developer/answer/14151465) before production access. Recruit tailors early. You also need a privacy policy, a data safety form and an account deletion route.

## 10. Phased migration plan

*Diagram: Nothing old is deleted until the new path is proven (Migration phases)*

+ 0 Safety · fix holes
+ 1 Schema · new tables
+ 2 API v1 · beside /api
+ 3 Apps · tailor flows
+ 4 Cutover · move data
+ 5 Clean up · remove old
+ old store stays available through cutover, then read only
+ 0 Safety → 1 Schema
+ 1 Schema → 2 API v1
+ 2 API v1 → 3 Apps
+ 3 Apps → 4 Cutover
+ 4 Cutover → 5 Clean up

The phases are ordered by dependency. No dates are given, since team size and weekly hours are unknown.

| Phase | Work | Exit gate | Rollback |
| --- | --- | --- | --- |
| 0 Safety | Back up and test restore; new keys; F1 to F3 fixes; confirm RLS; count production rows and users; release identity | Fixes deployed; restore proven | Redeploy previous build |
| 1 Schema | New tables, policies, functions in a `v2` schema or with new names; pgTAP tests; migration script | Script passes on a copy of production | Drop the new tables |
| 2 API | `/v1` modules on new tables; OpenAPI; staging | Contract and integration tests pass | `/api` untouched |
| 3 Apps | Simplified Flutter and web against `/v1` on staging; your mother tests with sample data | She records, finds, finishes and bills a garment unaided | Keep old app installed |
| 4 Cutover | Freeze, back up, migrate, verify, switch | Verification queries match | Restore old routes and data |
| 5 Clean up | Remove `/api`, adapter, dual-write; archive then drop `app_records` | One stable month | Restore archive |

Turn dual-write off rather than building on it. It keeps two stores that can disagree, and a short freeze is enough at this size. Check the table names in phase 1: typed tables with the target names already exist, so decide whether to alter them or create new ones after seeing whether they hold rows.

### 10.1 Data mapping

| From (`app_records` collection) | To | Rule |
| --- | --- | --- |
| users, shops | profiles, shops | keep auth user ID; one shop per owner |
| customers | customers | normalise phone to +91 form; list duplicates, do not auto-merge |
| orders.items\[\] | orders, garments | one row per unit of quantity; assign tags to open ones |
| Incoming, Measuring | pending |  |
| Cutting, Stitching, Checking | stitching |  |
| Ready, Delivered, Cancelled | same |  |
| transactions and payment records | payments | find the authoritative source first; rupees × 100 |
| measurements | measurements | keep original keys in jsonb |
| repairs | garment alteration or a note | manual review if unlinked |
| maapImageUrl | garment\_photos, kind sample | verify each object exists |
| parked collections | archive | export per shop |

Reuse a source ID as the new ID when it is a valid UUID, which also keeps storage paths valid. Otherwise generate one and keep the old value in `legacy_id`.

### 10.2 Cutover checklist

- [ ] Every phone has synced and its outbox is empty.
- [ ] API is in read-only mode.
- [ ] Database and storage backed up.
- [ ] Script run; it is safe to run twice.
- [ ] Per shop, these match: customer count, open garments, total billed, total paid, balance, photo count.
- [ ] Updated app installed and first sync checked.
- [ ] Writes re-enabled; logs watched for a week.

If there is no real production data yet, skip the data move and start on the new schema. That removes most of the risk in this plan.

## 11. Testing and acceptance criteria

### 11.1 Test layers

| Layer | Must cover |
| --- | --- |
| Unit | money, balance, late and today rules across midnight IST, tag allocation, status changes |
| API integration | every endpoint: success, invalid input, other shop, repeat request |
| RLS (pgTAP) | for each table, a second user cannot read, write or reference the first user’s rows |
| Storage | cross-shop path, oversize, wrong type |
| Sync | offline create, app killed mid-push, duplicate, conflict, deletion, 500+ rows |
| Upgrade | install old app, create unsynced data, upgrade, nothing lost |
| Web end to end | sign in, find garment, record payment, open invoice |
| Device | a low-cost Android phone, airplane mode, large font, Gujarati |

Keep the 172 passing tests until the routes they cover are removed, and port their cases first.

### 11.2 Done when

**Security**

- [ ] A second account gets 404 or zero rows for every object of the first.
- [ ] No secret key in any client build or repository history.
- [ ] Sync cannot change shop\_id, version or another protected field.

**Data**

- [ ] Migration totals match for every shop.
- [ ] A full restore of database and files has been rehearsed.

**Product**

- [ ] A garment with photo and date is saved in under a minute, offline.
- [ ] The late and today list is correct with no network.
- [ ] Every screen reads correctly in Gujarati.
- [ ] Your mother runs real work on it for two weeks with no lost record and no missed date caused by the app.

**Operations**

- [ ] CI is green and production deploys only through the release step.
- [ ] Errors reach a place you check, with no names or phone numbers in them.
- [ ] Export and account deletion work from the app and the web.

### 11.3 Security and privacy notes

- You will hold customers’ names, phones, measurements and photos of their clothes. Collect nothing else, and do not require a photo.
- Ask camera and notification permission only when first needed.
- Share links: random token, stored hashed, expiring, revocable, with no measurements or photos on the page.
- Publish a short privacy policy in all three languages.
- India’s DPDP Rules 2025 bring [core duties into force in May 2027](https://it.delhi.gov.in/sites/default/files/IT/generic_multiple_files/annexure-i.pdf). Plan notice, consent, deletion and breach reporting now, and get legal advice before a wide release.

## 12. Risks, breaking changes, unknowns and optional work

### 12.1 Risks

| Risk | Effect | Mitigation |
| --- | --- | --- |
| Unsynced phone data lost during upgrade | Trust is gone | Sync before cutover; upgrade test; local copy kept |
| Money wrong after conversion | Disputes with customers | Per-shop totals; keep originals |
| Scope cut removes something in use | Daily work breaks | Hide first; ask before deleting |
| New app too slow to fill in | She returns to memory and paper | Time it with her in phase 3 |
| Old app versions still calling `/api` | Errors after cutover | Minimum-version check; overlap period |
| Free hosting pauses | Sync and web stop | Offline-first; paid plan before wider use |
| One developer, large plan | Stalls halfway | Ship phase 0 alone; keep each phase releasable |
| Lost signing key or account access | Cannot update the app | Offline backup, two-factor sign-in |

The breaking changes are listed in 7.5, plus a new application ID: Android treats it as a different app, so existing installs will not upgrade in place. Their unsynced data must reach the server before the switch.

### 12.2 Cannot be determined from the files

- Whether production holds real data, how much, and from how many users.
- Which migrations are applied, and the live RLS, bucket and auth settings.
- Which of payments, transactions and ledger entries is the true money record.
- Whether push notifications are in use.
- Whether web and Flutter tests and builds pass, and how the app behaves on a phone.
- Which hidden features anyone uses.
- Your hosting budget and time.

The first three decide how phase 1 is written. Answer them in phase 0.

### 12.3 Decisions for you

1. Accept server hosting in place of the earlier Drive-backup design.
2. Hide the parked features in 3.1.
3. The permanent application ID.
4. Email and Google sign-in first, phone OTP later.

### 12.4 Optional improvements (P2)

Phone OTP, voice notes, gallery, TypeScript, installable web app, iOS, on-device search by cloth photo, expense tracking. Start none of these before the acceptance list in 11.2 is met.
