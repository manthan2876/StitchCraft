# StitchCraft Current Implementation Status

**Documentation snapshot:** `796ebe7ec5d1a2e4c5f7525f6bc78eefadc44da4` (`main`)  
**Previous audit baseline:** `95d43854ed9ec058a13d6c05d8a24e898fc404ce`  
**Scope:** Current source-code synchronization for the audit documents

## 1. What changed since the previous audit

The repository now includes six implementation phases beyond the previous audit:

1. **P0 workflow hardening:** role authentication, delivery-credit enforcement, ledger date handling, CSV escaping, SPA rewrites, CORS configuration, customer/order workflow corrections, and password recovery alignment.
2. **Offline sync foundation:** transactional mobile repository writes, durable mutation outbox, server idempotency, version checks, push/pull ordering, retry handling, and sync status reporting.
3. **Financial and inventory integrity:** centralized payment/refund operations, immutable inventory movements, stock validation, ledger integration, and reconciliation services.
4. **Authorization and security:** centralized permissions, route/resource checks, role-aware serializers, and stronger media access controls.
5. **Sync coverage:** canonical backend/mobile sync registries, dependency ordering, entity metadata, and coverage tests.
6. **Scalability and product fit:** relational scalability migration, dual-write support, query metrics, garment measurement templates, karigar wages, month-end reporting, and expanded order measurement flows.

The historical audit documents remain useful for rationale and prior findings, but statements describing the old implementation must be read with this status document.

## 2. Current architecture

### Backend

- Express 5 ESM API remains the business-logic boundary for web and mobile.
- Supabase `app_records` remains supported by the document adapter.
- Relational tables now have an additional scalability migration at `supabase/migrations/20261106180000_phase6_relational_scalability.sql`.
- New relational structures include `sync_mutations`, `inventory_movements`, and `shop_memberships`, plus typed columns and composite indexes.
- `dualWriteService.js` and `scripts/migrate_to_relational.js` support staged migration; this is not evidence that every runtime read has completed a relational cutover.
- `queryMetrics.js` records query behavior for migration/performance verification.

### Mobile

- SQLCipher local persistence and repository-based writes remain the offline foundation.
- `lib/core/config/sync_registry.dart` defines ten synchronized entity policies and upload priorities.
- Sync now covers dependency-aware metadata and status reporting, but mobile verification is not clean at this snapshot.

### Web

- The React dashboard retains existing operational, finance, customer, order, invoice, and staff surfaces.
- CSV generation now uses RFC 4180-compatible escaping and ledger date filtering.
- Vercel SPA rewrites are tested through the frontend test suite.

## 3. Current domain capabilities

### Garment templates and measurements

`stitchcraft-backend/services/garmentTemplateService.js` currently defines versioned schemas for:

- Shirt
- Pant/trousers
- Blouse
- Kurti/kameez
- Salwar/chudidar/palazzo
- Suit/safari/blazer
- Lehenga/skirt

Templates provide required fields, plausible numeric ranges, normalization, and validation. Unknown templates remain permissive so legacy/custom garment data is not rejected automatically.

### Karigar operations and reporting

- Karigar wage accrual and payout services are available through karigar routes.
- Month-end reporting is available through the reports route for owner and manager roles.
- Orders and customer measurement flows have been extended to use the broader garment-template model.

### Synchronization

The canonical registry represents:

`shop`, `customers`, `karigars`, `measurements`, `inventory`, `orders`, `repair_jobs`, `order_payments`, `expenses`, `inventory_movements`, and `deliveries` on the backend registry. The mobile registry currently defines the local entities it can process and does not include every backend-only event type.

Policies distinguish versioned records, versioned children, shop members, immutable events, and transactional movements. Payments and inventory movements are not ordinary last-write-wins records.

### Financial and inventory integrity

- Payment/refund operations are centralized in `financialService.js`.
- Inventory changes are represented as movements and exposed through movement/reconciliation endpoints.
- `reconciliationService.js` provides discrepancy checks; it does not silently rewrite financial history.

### Authorization and privacy

- `config/permissions.js` is the canonical permission registry.
- `authMiddleware.js` supports role and permission checks.
- `serializerService.js` filters role-sensitive response fields.
- Upload routes require authenticated access and owner/manager authorization for media deletion.

## 4. Verification performed for this snapshot

These commands were run from the project directories on 6 November 2026:

| Area | Command | Result |
|---|---|---|
| Backend | `cd stitchcraft-backend && npm test` | **150 tests passed, 0 failed, 55 suites** |
| Frontend | `cd stitchcraft-frontend && npm test` | **31 tests passed, 0 failed, 15 suites** |
| Frontend | `cd stitchcraft-frontend && npm run build` | **Passed; Vite production build completed** |
| Mobile | `cd stitchcraft-mobile && flutter analyze` | **Failed: 34 issues, including compile errors in `deliveries_screen.dart`** |
| Mobile | `cd stitchcraft-mobile && flutter test` | **Not reached because analysis failed** |

The mobile result is a current implementation defect, not an environment limitation for this snapshot. No claim is made that mobile builds or tests pass.

## 5. Remaining risks and documentation boundaries

1. The backend still uses a service-role Supabase client, so API authorization remains the primary tenant boundary.
2. The relational migration and dual-write services support staged migration; they do not prove that all runtime paths use typed relational tables.
3. Query metrics and migration verification need production-like volume and live Supabase validation.
4. External WhatsApp links, UPI intents, FCM delivery, and customer payment reconciliation remain external outcomes; link/intent generation is not confirmation of delivery or settlement.
5. Mobile delivery and sync screens require correction before claiming full mobile workflow parity.
6. Historical findings in the other audit documents should be marked fixed, superseded, or still open according to the current source, not copied forward as current facts.

## 6. Source map

- Backend routes: `stitchcraft-backend/routes/`
- Backend synchronization policy: `stitchcraft-backend/config/syncRegistry.js`
- Mobile synchronization policy: `stitchcraft-mobile/lib/core/config/sync_registry.dart`
- Financial services: `stitchcraft-backend/services/financialService.js`, `reconciliationService.js`
- Inventory services: `stitchcraft-backend/services/inventoryService.js`
- Authorization: `stitchcraft-backend/config/permissions.js`, `middleware/authMiddleware.js`
- Response privacy: `stitchcraft-backend/services/serializerService.js`
- Garment schemas: `stitchcraft-backend/services/garmentTemplateService.js`
- Relational migration: `supabase/migrations/20261106180000_phase6_relational_scalability.sql`
- Regression tests: `stitchcraft-backend/test/phase*.test.js`, `stitchcraft-frontend/test/`
