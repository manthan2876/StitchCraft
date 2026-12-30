# StitchCraft Web

React 19 and Vite web dashboard.

## Run

```bash
npm ci
cp .env.example .env
npm run dev
```

Set `VITE_API_URL=http://localhost:5000/v1`.

## Routes

- Authentication: `/login`, `/signup`, `/forgot-password`, `/reset-password`
- Dashboard: `/dashboard`
- Families: `/families`
- Customers: `/customers`
- Orders: `/orders`
- Payments: `/payments`
- Garment catalog: `/catalog`
- Public invoice: `/invoice/:id` or `/invoice/share/:id`
- Profile: `/profile`

## Checks

```bash
npm run lint
npm test
npm run build
npm run test:e2e
```

E2E tests require the Playwright environment documented in [testing](../../docs/TESTING.md).
