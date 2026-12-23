# StitchCraft documentation index

This folder contains the project documentation for new contributors and end users. Every claim in these documents is based on the actual source code; anything that could not be verified from the code is marked as uncertain and listed in [`GAPS.md`](./GAPS.md).

## Documentation set

| Document | Audience | Contents |
|---|---|---|
| [`ARCHITECTURE.md`](./ARCHITECTURE.md) | Contributors, operators | System boundaries, modules, data flows, validation pipeline, security architecture |
| [`DEVELOPMENT.md`](./DEVELOPMENT.md) | Contributors | Local setup, environment files, dev workflow, coding conventions, PR guidelines |
| [`BACKEND.md`](./BACKEND.md) | Contributors, integrators | Backend API routes, auth, rate limits, validation, data patterns |
| [`FRONTEND.md`](./FRONTEND.md) | Contributors | Pages, components, contexts, hooks, i18n, build |
| [`MOBILE.md`](./MOBILE.md) | Contributors, release engineers | Flutter architecture, features, offline/sync, environment, build & release |
| [`DATA_MODEL.md`](./DATA_MODEL.md) | Contributors, operators | Supabase schema, collections, relationships, migration status |
| [`DEPLOYMENT.md`](./DEPLOYMENT.md) | Operators | Render backend, Vercel frontend, env vars, health checks |
| [`TESTING.md`](./TESTING.md) | Contributors, QA | Test strategy, commands per module, known coverage gaps |
| [`TROUBLESHOOTING.md`](./TROUBLESHOOTING.md) | Contributors, end users | Common issues, fixes, FAQ |
| [`SECURITY_ENV.md`](./SECURITY_ENV.md) | Contributors, operators | Security expectations, environment variable reference |
| [`GAPS.md`](./GAPS.md) | Everyone | Unverified claims, missing info, recommended follow-ups |

## Project-level documents (root)

- [`README.md`](../README.md) — project overview and quick start
- [`CONTRIBUTING.md`](../CONTRIBUTING.md) — contribution workflow and PR template
- [`SECURITY.md`](../SECURITY.md) — vulnerability reporting and security expectations
- [`CHANGELOG.md`](../CHANGELOG.md) — release history (latest: v1.1.0, 2026-12-10)

## Terminology

- **Masterji** — Indian tailor / shop owner (the primary user persona).
- **Karigar** — artisan/tailor who performs stitching work (role: `karigar` or alias `tailor`).
- **Udhar** — pending customer balance / dues tracked in the khata ledger.
- **Khata** — shop income/expense ledger.
- **Astar / lining** — fabric lining inventory item tracked with stock deduction during production.
- **Shop** — a tenant branch; every operational record is scoped by `shopId`.
- **Share token** — opaque token used for public guest invoices (no login required).

## Status notes

- The `docs/` folder did not exist in the repository; this set was created from source-code analysis. References in the root `README.md` to `docs/PROJECT_REQUIREMENTS.md`, `docs/PROJECT_ANALYSIS.md`, `docs/PROJECT_IMPROVEMENT_PLAN.md`, `docs/DEVELOPMENT.md`, and `docs/ARCHITECTURE.md` previously pointed to files that did not exist; this set provides `ARCHITECTURE.md` and `DEVELOPMENT.md`. The three `PROJECT_*.md` files remain absent — see [`GAPS.md`](./GAPS.md).
- Module READMEs already exist for [`stitchcraft-backend/`](./stitchcraft-backend/README.md), [`stitchcraft-frontend/`](./stitchcraft-frontend/README.md), and [`stitchcraft-mobile/`](./stitchcraft-mobile/README.md). This docs set summarizes and cross-references them rather than duplicating their full contents.
