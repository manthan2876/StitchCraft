# StitchCraft mobile app: build document

Prepared with Claude, 29 December 2026

## 1. What we are building

A mobile app for an Indian tailor who serves many households. It must answer four questions quickly: what is due, what did each person order, what are their measurements, and who owes money.

**Only user:** the shop owner, using an Android phone at the counter, often interrupted, sometimes offline. Only the tailor uses the app.

**Targets to test with a real tailor**

- A repeat customer’s order is saved in under 1 minute.
- Today’s work is visible without any tap.
- A payment is recorded in 3 taps from the family page.
- Every core task works without internet.

## 2. Design principles

1. **One main button per screen.** Other actions look quieter.
2. **Family first.** One phone number can cover several people, each with their own measurements.
3. **Never type what the app knows.** Fill prices, totals, dates and measurements automatically.
4. **The same fact looks the same everywhere.** Status, balance and due date come from one source.
5. **Plain words.** Say Save order, not Lock to Ledger.

## 3. Look and feel

A warm “paper and ticket” style: flat cards, thin borders, one indigo accent.

### Colours

| Use | Light | Dark |
| --- | --- | --- |
| Background | #F6F2EA | #1C1A17 |
| Card | #FFFFFF | #28251F |
| Main text | #1E1B16 | #F4F0E8 |
| Secondary text | #5E584E | #C4BDB0 |
| Main button and links | #2C3A66 | #AEBBE8 |
| Text on main button | #FFFFFF | #17203F |
| Paid and ready | #216347 | #7FD0A8 |
| Pending | #8A5A00 | #F0C36A |
| Late and owed | #A8322A | #FF9A90 |

Colour never carries meaning alone: every status also has a word and an icon.

### Type and spacing

- **Fonts:** Inter, Noto Sans Gujarati and Noto Sans Devanagari, bundled for offline use.
- **Sizes:** screen title 22, section heading 18, body 16, secondary 14. Nothing smaller than 14.
- **Spacing:** steps of 4, 8, 12, 16 and 24. Screen edges 16, inside cards 12.
- **Shape:** corner radius 12, border 1, no shadows.
- **Touch targets:** at least 48 high.

### Shared components

Build these once and reuse them: primary button, secondary button, text field, search bar, filter chip, status badge, order row, family row, money summary, bottom sheet, empty state and confirmation dialog.

## 4. Navigation

Five items in the bottom bar: **Home, Orders, New (+), Families, Money**.

Settings opens from the avatar at the top of Home. It holds shop details, garment catalogue, language, theme, sync, password, data download, logout and account deletion. There is no separate More tab.

## 5. Screens

### 5.1 First run

Language (Gujarati selected), then sign up or log in, then shop setup: shop name, phone, address, UPI ID and garments per day (default 3). No fixed splash delay and no role selection.

### 5.2 Home

- Shop name and a sync indicator at the top.
- Three counts: Late, Due today, Ready to hand over. Each opens a filtered list.
- A list of late and today’s garments, each with one next-step button.
- The next 7 days with the number of garments on each. Full days are marked “Full”.
- One line for money to collect.
- Charts live in Money, not here.

### 5.3 Orders

- Search by family, person, phone or tag number.
- Filters: Open, Late, Today, Ready, Delivered.
- Each row shows person and family, garments, due date, status and balance.
- Sort open orders by due date, oldest first.

### 5.4 New order

Three short steps, with a draft saved automatically.

1. **Who:** search a family, pick the person. Add a new family or member from the same screen, or import a phone contact.
2. **What:** tap a garment from the catalogue. The price fills in. Add quantity, lining, fabric note, urgent, and either saved measurements or a sample (Maap) photo. “Repeat last order” copies the garments.
3. **When and money:** pick a date, seeing how full each day is. The total is calculated. Add an advance and choose Cash or UPI.

The button is **Save order**. A photo can be added later, and the order shows “Photo missing” until then. A full day gives a warning but still allows saving.

### 5.5 Order details

- Person, family, order number and balance.
- One card per garment: tag number, due date, status, price, measurements or photo, and notes.
- One main button for the next step: Start stitching, Mark ready, then Mark delivered.
- When ready, offer a WhatsApp message.
- Secondary actions: Record payment and Share invoice.
- A menu holds Edit, Alteration, Cancel order and Delete.

### 5.6 Families

The list shows family name, area, members and balance. The family page has Call, WhatsApp, total balance, members, order history and one **New order** button.

The member page shows measurements by garment type, in inches, with date taken and earlier versions.

### 5.7 Money

- **To collect:** families with a balance, with Collect and Remind buttons.
- **History:** every payment and refund, grouped by day with a daily total.
- **Summary:** collected today, this week and this month.

Collecting opens a bottom sheet with the full balance filled in and Cash or UPI. Customers pay per order. Udhar is only occasional: an unpaid balance stays on its order until collected.

### 5.8 Invoice

Shop name, UPI ID, invoice number, customer, each garment with its price, payments, balance and a UPI QR code. Actions: Share on WhatsApp and Save PDF. An order with no items cannot produce an invoice.

### 5.9 Sync

Three states only: **Saved online**, **Waiting for internet (n changes)** and **Needs your attention (n)**. A conflict shows both versions in plain words and asks which to keep. Never show table names or IDs.

## 6. Rules that keep data correct

- Store money as whole paise. Total is the sum of garment price and lining.
- Balance is total minus payments, plus refunds. It is never typed.
- Block paying more than the balance.
- Store due dates as dates, not timestamps, and judge them in Indian time.
- A garment is late when its date has passed and it is not delivered or cancelled.
- Garment status runs Pending, Stitching, Ready, Delivered. An order shows the least advanced of its active garments.
- Each physical piece is one garment record with its own tag, even when quantity is more than 1.
- An alteration keeps the history, sets a new date and returns the garment to Pending.
- Ask before cancel or delete, and keep deleted records recoverable.

## 7. Data

| Record | Main fields |
| --- | --- |
| Shop | name, phone, address, UPI ID, daily capacity |
| Household (new) | family name, phone, address, area |
| Customer (member) | household, name, optional own phone |
| Measurement | member, garment type, values in inches, date |
| Catalogue item | name, price, measurement fields, sample image |
| Order | member, order number, date, notes |
| Garment | order, tag, type, due date, status, price, lining, urgent |
| Payment | order, amount, kind, method, time |
| Photo | garment, file, kind |

Every record also needs a shop ID, a version number and created, updated and deleted times.

## 8. Technical plan

Starting the app from scratch does not mean rebuilding the server. Recommended:

- **App:** Flutter, Android only. No iPhone version.
- **Local data:** encrypted SQLite. The screens read only from it.
- **Sync:** an outbox of changes with unique keys, retried until accepted.
- **Server:** keep the Express API and Supabase, add households, and add only the routes the app really calls.
- **Code layout:** folders by feature (orders, families, money, settings), with screens calling repositories and never the API directly.

New server work: a households table with a link from customers, household support in sync and export, and sync for catalogue items and photos.

## 9. Language and accessibility

- Gujarati (default), Hindi and English. No hard-coded text.
- Use one word per idea: Family, Customer, Order, Money, Udhar.
- Test every screen in Gujarati and with large system text.
- Text contrast of at least 4.5 to 1, and labels for screen readers.
- Show money and dates in Indian formats.

## 10. Build order

1. Design components, navigation and local database.
2. Families, members and measurements.
3. New order and order details.
4. Home and Orders.
5. Money and invoices.
6. Sync and conflicts.
7. A trial with one tailor, then fixes.

Later: expenses, inventory, voice input, tag scanning, due-date notifications and multiple shops.

## 11. Ready to release when

- The same balance and due date show on every screen.
- An order made offline appears once online, with no duplicate.
- Late, today and daily capacity are correct around midnight.
- No button leads to a missing feature.
- A tailor completes a new order and a payment without help.
