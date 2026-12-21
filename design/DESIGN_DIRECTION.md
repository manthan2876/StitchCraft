# StitchCraft Mobile UI Audit & Design Direction

**Status:** Phase 1 proposal — awaiting approval

**Scope:** Flutter mobile UI and motion only. No application code or behavior has been changed.

## 1. App and users

StitchCraft is a Flutter/Dart, offline-first management app for Indian tailor shops and boutiques. It supports the daily workflow from customer and measurement capture through garment production, payments, delivery, inventory, repairs, and shop administration. The mobile app uses Supabase-backed services, encrypted local storage, and background synchronization; a shop should remain usable when its connection is unreliable.

The app serves **owners, managers, staff, and karigars/tailors**. Owners and managers oversee orders, money, staff, and shop setup; staff handle customer-facing tasks such as payments and delivery; karigars need a direct view of assigned work. English, Gujarati, and Hindi are supported. The interface therefore needs to be legible at a glance on a busy workshop floor, clear about due work and local-versus-synced data, and robust to longer translated labels and larger system text.

Navigation is organized around a five-destination bottom bar — Home, Orders, Customers, Udhar, and More — with a central create-order action. The More hub exposes role-dependent workshop, money, delivery, and account destinations. New orders use a five-step flow; order states run from Incoming through Delivered. These are strong product-specific foundations to preserve.

## 2. Current UI audit

### Evidence reviewed

Read the Flutter entry point, theme, shared widgets, navigation, dashboard, order list, profile, role selection, and More hub. Reviewed captures from `mobile-audit/screenshots`, including:

- [Dashboard capture](../mobile-audit/screenshots/dashboard_live_001_app_start.png)
- [Order list at large system text](../mobile-audit/screenshots/large_font_review_010_large_font_orders.png)
- [New-customer order step](../mobile-audit/screenshots/order_form_validation_003_new_customer_empty.png)
- [Profile](../mobile-audit/screenshots/profile_scroll_004_profile_after_12s.png)
- [More hub](../mobile-audit/screenshots/more_workshop_001_app_start.png)

The screenshot set includes several device, navigation, offline, and accessibility probes; some captures reflect different app states and text scales, so observations below distinguish code patterns from a single screenshot.

### Colour and contrast

- The app starts in dark mode by default. The current base is blue-black (`#101828`), cards are blue-slate (`#1A2231`), and the main action is a vivid blue-violet (`#465FFF`); white and cool gray carry most text.
- Green, amber, red, and several additional blue/teal/purple values are used for business states. Some status colors are defined in the shared state widget, while other colors are repeated directly in feature screens. Legacy aliases also obscure semantic intent.
- The result is a recognisable palette, but not a consistently enforced one: there are multiple near-identical surfaces and several one-off state colors. Bright blue-violet is used for navigation, selection, and unrelated actions, so it does not have one clear meaning.
- On the dark theme, the shared muted text color `#98A2B3` against `#101828` measures **6.89:1**. The audited secondary text pair is readable; the larger issue is the number of ad hoc colors and the need to verify every semantic pair, especially on tinted status surfaces.
- The dashboard screenshot draws attention first to the large app title and saturated time-range control, then to three oversized action rows and the large “Start New Order” button. A second create-order action is also present in the center of the bottom bar. The accent and duplicate actions compete with the actual urgency and money figures.
- No obvious purple-to-blue gradient, emoji iconography, or stock illustration appeared in the captures reviewed. The generic-template cues are instead the default-feeling Material 3 controls, repeated rounded cards, broad soft shadows, translucent blurred navigation, and the same bright accent applied almost everywhere.

### Typography

- `AppTheme` applies Outfit across both light and dark themes. It defines a basic scale, but screens also create their own `TextStyle`s and frequently add bold weights or override sizes.
- App-bar titles are centered and bold at 24sp; section titles, cards, form labels, and status values often compete at similarly prominent sizes and weights. The hierarchy is frequently loud rather than editorial.
- The large-text order capture shows status filters extending beyond the viewport and a truncated bottom-navigation label. The redesign should keep user text scaling intact and make these layouts adapt rather than solve overflow by shrinking text.
- Gujarati and Hindi are supported, but the display font is not deliberately paired with a script-aware typography plan.

### Layout, shape, elevation, and icons

- A 16dp padding and a 56dp primary-button height are established in the theme, but individual screens add their own 8/12/16/24/32dp spacing, so repeated groups do not always share rhythm.
- Radius values range from about 10dp through 24dp across controls, fields, cards, chips, and navigation. `NeoCard` uses 12dp with a shadow; the theme’s cards use 16dp with a border and elevation; other screens build their own cards and containers.
- Shadows appear on many surfaces, including list cards and the bottom bar. The blurred floating navigation reads as a fashionable overlay rather than a workbench tool and consumes attention at the bottom of already dense screens.
- Icons are mostly Material filled/rounded/outlined variants, with occasional differing weights and treatments. They are semantic and familiar, but no consistent icon stroke or role-specific accent rule is apparent.
- Tap targets and large-text behavior need a systematic pass. The theme sets a 48dp minimum target constant, but a constant alone does not guarantee every custom tab, icon, or navigation item meets it.

### Visual hierarchy on key screens

- **Home/dashboard:** The title “StitchCraft Dashboard” and toolbar actions dominate. The weekly selector is active while a separate “TODAY” heading remains prominent; the period selector applies to Cash Flow, not this task list. Three large due/late/collection rows are followed by a duplicate create-order CTA, then a chart that can show empty axes with no data.
- **Orders:** Search, a long horizontal status-filter strip, and order cards form the main hierarchy. The capture shows an ambiguous numeric date (for example, `3/11/2026`), an order ID styled like an avatar, filters clipping at increased text, and a truncated Customers navigation label.
- **New order:** The title carries “1 of 5,” but the progress is easy to miss. Existing/New Customer are a toggle while Walk-in is a separate outlined action; the phone field and next action are visually isolated from a clear progress model. The flow is understandable, but repeated large rounded surfaces make it feel heavier than a paper job ticket.
- **More hub:** The page title “Settings & Hub” and the filler line “Everything else for your shop” do not identify the destination. Sections group workshop, money/delivery, and account links, but every row repeats an icon badge, chevron, card, and divider. Sync is another list destination rather than a concise current status.
- **Profile:** Profile and More share the same vague “Settings & Hub” title. A captured profile shows a top-bar initial that differs from the profile avatar, empty-looking fields with inconsistent labels, and a red logout icon beside the identity block.

### Components and consistency

- Reusable pieces already exist: `CustomAppBar`, `NeoCard`, `PrimaryButton`, `PrimaryNextAction`, `StatusBadge`, `PendingChip`, and shared empty/error/loading views.
- They coexist with direct `Card`, `ElevatedButton`/`FilledButton`, inline status chips, custom `Container` cards, and screen-specific empty/error states. Their radius, padding, elevation, colors, and text treatment are not always aligned.
- Dialogs and bottom sheets also have screen-level styles. The profile screen, for example, supplies its own dialog colors and success/error snack-bar colors rather than consistently deriving them from a semantic component.
- Existing shared pieces are a good base to consolidate around; they should not require any business-logic or data-flow changes in a visual pass.

### Motion and generic-template signals

- Motion is sparse and not governed by a shared language. There is a short onboarding transition and an animated measurement control; most navigation relies on default route behavior, while loading is generally a circular spinner.
- There is no consistent list entrance, page relationship, press response, or reduced-motion policy apparent in the reviewed screens. Sync feedback is mostly conveyed through a spinner and a snack bar.
- The strongest generic cues are repeated high-radius cards with shadows, oversized centered app-bar titles, the blue-violet accent on nearly every control, and a blurred floating bottom bar. These cues can be replaced without changing the app’s familiar workflows.

## 3. Proposed design direction: **The Tailor’s Ledger**

### Concept and mood

Make the app feel like a paper job ticket at a tailor’s counter: paper, ink, chalk marks, measuring tape, and indigo dye translated into a capable mobile tool. It should feel calm, tactile, and dependable — not vintage, ornamental, or like a literal skeuomorphic notebook. Keep surfaces flat, use hairlines instead of shadows, and let due work, money, and the next production step lead.

The first-run default is light mode for workshop daylight and phone glare. Keep dark mode as an option with a warm charcoal base (`#1C1A17`), not blue-black. Preserve a user’s explicit light/dark choice and the system-theme option; do not force light mode again after the preference is set. The indigo accent has one job: identify tappable primary actions. It does not color navigation selection, status, or a separate brand treatment.

### Palette

Use the following as the only colors for the light palette. Indigo is action-only. There are exactly three status hues — late, done, and pending — and all other production stages use neutral ink labels and rules. Status is always named in text and not conveyed by color alone.

| Role | Token name | Hex | Use |
|---|---|---:|---|
| Action | Indigo | `#2B3A67` | Primary tappable actions only |
| Surface | Paper | `#F6F2EA` | Light-mode screen background |
| Card | Ticket white | `#FFFFFF` | Work tickets and grouped content |
| Border | Hairline | `#E2DBCD` | Card/input outlines and separators |
| Text | Ink | `#1F1B16` | Main copy, labels, and ₹ figures |
| Late / error | Madder red | `#B3372B` | Late status and critical error marker |
| Done / success | Workshop green | `#2F6B4F` | Done status and successful result marker |
| Pending / warning | Ochre | `#A8741A` | Pending status and attention marker |
| Dark background | Warm charcoal | `#1C1A17` | Dark-mode screen background |
| Dark card | Charcoal ticket | `#27241F` | Dark-mode work tickets |
| Dark border | Warm rule | `#4A443A` | Dark-mode borders |
| Dark action | Light indigo | `#A9B6DD` | Dark-mode primary actions; use warm charcoal text |
| Dark primary text | Paper text | `#F6F2EA` | Main dark-mode text |
| Dark secondary text | Soft parchment | `#C2B9A8` | Secondary dark-mode text |

Use the madder/green/ochre hues as status markers and pair them with neutral text. In particular, ochre is not body text: it measures below 4.5:1 on light paper and white cards. Keep ₹ amounts in ink, including balances and collections; use madder only to identify late items. In dark mode, keep status labels in paper text and use the three hues for the small marker/icon, since those status hues do not provide text contrast on warm charcoal.

**Contrast check:** Ratios use WCAG relative luminance. Ink on Paper is **15.33:1** and on Ticket white **17.12:1**. Indigo on Paper is **9.88:1**, and white text on an Indigo action is **11.03:1**. Madder red and Workshop green are **5.38:1** and **5.64:1** on Paper, and **6.00:1** and **6.29:1** on Ticket white; ochre is **3.63:1** and **4.06:1**, so it must not be used for small text on those surfaces. Dark secondary text (`#C2B9A8`) on Warm charcoal is **8.93:1**. Light indigo (`#A9B6DD`) on the dark ticket is **7.67:1**, and charcoal text on the light-indigo action is **8.62:1**. Recheck all actual text/background pairings, including disabled and tinted states, during implementation.

### Typography

- **Latin UI:** Inter regular/medium for a calm, compact work interface.
- **Gujarati and Devanagari:** Noto Sans Gujarati and Noto Sans Devanagari, selected by locale. Use matching regular/medium weights and avoid synthetic bold where possible.
- Use Inter for Latin and Noto Sans Gujarati/Devanagari for the respective scripts. Bundle the font files in the app; all three languages must render correctly on a fresh installation with no internet connection and without runtime font downloads. No new font package is proposed.
- Keep the hierarchy quiet: page title **20sp semibold**, body **16sp regular**, section label **12sp medium** (small-caps treatment only where the script supports it), and bold reserved for key values/one key label per screen. Use tabular figures for rupee values and dates so columns line up. Let content wrap and respect system text scaling.

### Shape, spacing, and icon language

- **Spacing scale:** 4, 8, 16, 24dp. Use these tokens consistently for screen gutters, field groups, and section breaks.
- **Shape:** Use 8dp for controls and 12dp for cards, plus a full-pill shape only where it improves compact chips or segmented controls. Use white ticket cards with a 1dp hairline on light mode. Remove shadows throughout; use border and surface contrast to separate content.
- **Navigation:** A flat bottom bar with a hairline top border. Keep one global create-order action in the bar; remove the duplicate “Start New Order” action on the dashboard. Use ink/weight/rule rather than indigo to show the selected destination. Let labels wrap or stack at larger text scales; never shrink text to fit.
- **App bars:** Left-align titles at about 20sp semibold. Use destination-specific titles (“More”, “Profile”) instead of the shared “Settings & Hub”.
- **Controls:** Enforce 48dp minimum targets in the shared styled control, not only in a constant. Use the same 8dp control radius and a clear, quiet focus/error state.
- **Interaction states:** Standardize disabled controls, focused inputs, selected filters, expanded/collapsed sections, destructive actions, and long-press feedback where long-press is already supported. Do not introduce new long-press behavior in this visual pass.
- **Icons:** Use one consistent outlined Material icon family. Remove repeated circular icon badges from More rows; pair status markers with explicit text, and do not use emoji or decorative stock illustrations.

### Reusable component architecture

Create one source of truth for the visual system. A suitable target organization is:

```text
lib/core/design_system/
  tokens/       colors, typography, spacing, shapes, motion
  components/   app button, card, input, status badge, sync indicator,
                loading/empty/error/offline/success states
  navigation/   bottom navigation
```

This is a suggested organization, not a requirement to restructure the project. StitchCraft already has theme code under `lib/core/theme` and shared widgets under `lib/core/widgets`; extend or consolidate those in a small, reviewable way rather than moving unrelated files. The important invariant is one source of truth for tokens and reusable interaction patterns: screens should not introduce one-off colors, spacing, radii, or durations.

### Role-aware dashboard

Present the existing permitted data according to the signed-in role; do not change authorization, queries, or business rules to create a different dashboard.

| Role | Lead with |
|---|---|
| Owner | Today’s collections and outstanding Udhar, orders needing attention, monthly performance, and staff/workshop overview where the existing data is available |
| Manager / staff | Orders due today, deliveries, pending payments, and quick customer/order actions allowed by the existing role |
| Karigar | Assigned jobs, priority and due dates, current production stage, and completed/pending work |

Keep the same shared visual language, but prioritize the actions and information relevant to each role. Do not display empty or unauthorized data as though it were a zero value.

### Offline and synchronization communication

Provide one reusable sync indicator with a text label, icon, and timestamp where available. Do not rely on color, animation, or a snack bar alone.

| State | User-facing message |
|---|---|
| Saved locally | Saved on this device |
| Pending sync | Changes saved locally; waiting for connection |
| Syncing | Syncing changes |
| Synced | All changes synced; show last-sync time when known |
| Sync failed | Sync failed; changes remain saved locally when the existing storage state confirms this |
| Conflict detected | Review needed — show only if the existing sync layer reports a conflict |

Keep the indicator compact on operational screens and place the current summary near the top of More/Sync. Reuse existing pending counts, timestamps, failure state, and conflict signals; do not add sync logic, imply that a failed upload lost local data, or introduce a new conflict-resolution flow as part of this visual pass.

### Loading, empty, error, and partial-data states

Use shared, context-aware states across dashboard, orders, customers, inventory, invoices, deliveries, and other data screens.

| State | Expected behavior |
|---|---|
| Loading | Stable skeleton matching the final content layout; avoid a generic spinner when the screen content is known |
| Empty | Explain why there is no content and provide the relevant next action where one exists |
| Error | State what could not be loaded and offer retry when the operation is retryable |
| Offline | Show locally available information with a clear connection/sync status |
| Success | Give concise confirmation of the completed action |
| Partial data | Identify what is unavailable or unsynchronized without hiding the usable local data |

These are presentation states over existing results and errors; do not create success-shaped fallbacks or change data behavior.

### Financial presentation

Use the existing Indian-number grouping consistently (for example, **₹1,25,000**) for totals, outstanding and paid amounts, refunds, and summaries. Preserve applicable decimals and make negative/refund values explicit. Use tabular figures where supported. Never use color alone to distinguish paid, pending, overdue, or refund amounts; pair each with a label or icon.

### One signature detail

Use a **tape-measure tick pattern** on the five-segment new-order progress bar and the Cash Flow period selector. It is a single, useful motif that ties together tailoring and progress without adding decorative details to every component.

### Motion language

Motion should clarify a state change, action result, or relationship. Use a consistent ease-out curve, avoid bounce and decorative looping, and tune duration to purpose.

| Moment | Proposed behavior |
|---|---|
| Button feedback | 100–150ms press state plus immediate ripple |
| Small state changes | 150–200ms ease-out |
| Screen changes | 180–220ms ease-out fade/slide; no shared-element travel |
| First load/refresh | Use stable skeleton rows; animate only if useful and keep loading motion restrained |
| New list items | Brief fade/slide; avoid replaying on every rebuild or scroll |
| Sync | Show a small icon state change and a text/timestamp status, not only a snack bar |
| Reduced motion | Read the OS accessibility preference; remove slide/stagger and use a quick fade or immediate state change |

Keep animated pieces small, cache static children where appropriate, avoid animating large screen subtrees, and dispose any explicit controllers. No motion dependency is proposed.

### Screen-specific direction

- **Dashboard:** Use the shop name or a short greeting instead of “StitchCraft Dashboard”. Move Today/Weekly/Monthly into the Cash Flow card, where the period selection belongs. Replace the three oversized rows with a role-aware “Needs attention” list: lead with collection money for owners, identify the customer when available, and replace zero-count due/late rows with “Nothing due today”. Give managers/staff a due-work and delivery focus, and karigars an assigned-jobs focus. When there is no chart data, show a concise empty message instead of empty axes. Keep the one global create-order action in navigation.
- **Orders:** Format dates as `3 Nov`, not ambiguous numeric dates. Lead each ticket with customer name, garment, delivery date, current production stage, and payment status; show assigned karigar when relevant and permitted. Demote the order number to a small ticket tag. Adapt card details to role and available data rather than showing every field to everyone. Replace the long clipping filter strip with a few counted filters and a filter sheet. Allow labels to wrap at large text. Keep the Customers navigation label readable on two lines rather than shrinking it.
- **New order:** Use one three-way Existing/New/Walk-in customer segmented control. Replace the easy-to-miss “1 of 5” title-only cue with a thin five-segment progress bar; use one sticky bottom primary action. Give phone input a numeric keyboard and a `+91` prefix, retaining the existing contact and validation behavior.
- **More and Profile:** Remove “Everything else for your shop”; use plain outlined row icons and small section labels. Put sync recency at the top as a status line, not a destination row. Give More and Profile distinct titles. Use one canonical profile identity and show an avatar only once per view. Prefill profile fields where profile data is available and use one consistent field style. Move Logout to the bottom as a labelled, confirmed text action.

## 4. Accessibility acceptance criteria

- Verify WCAG 2.2 AA contrast for text and controls: at least **4.5:1** for normal text, **3:1** for large text and applicable non-text control boundaries/indicators. Verify actual component states, not only base palette pairs.
- Provide interactive targets of at least **48 × 48dp** and accessible focus indicators.
- Support up to **200% system text scaling** without clipping text or making controls inaccessible; do not fix overflow by shrinking text.
- Give icon-only buttons screen-reader labels. Expose order status and payment state with meaningful semantic labels as well as visible text.
- Respect reduced motion and do not use color or animation as the sole status signal.
- Test English, Gujarati, and Hindi at normal and large text sizes, including real labels and longer translations. Check wrapping and vertical layout in each script.
- Check small and large device layouts, including the 360 × 640dp target used in the audit plan.

## 5. Implementation safeguards

This is a UI and interaction pass only. The redesign must not change:

- Database schemas, API contracts, Supabase queries, or RPC functions.
- Authentication, authorization, tenant scope, or role permissions.
- Offline storage, synchronization logic, conflict handling, or business calculations.
- Order workflow behavior or existing functionality, including features not prominent in the new design.

Additionally:

1. Keep all existing navigation destinations reachable and preserve existing role gates.
2. Keep behavior and data flow unchanged; present role-specific views only from data and permissions already provided.
3. Ensure a shared-widget change does not regress another module that uses it.
4. Do not add a dependency without asking first; prefer Flutter’s built-in widgets/animation APIs and existing packages.
5. Preserve the Tailor’s Ledger identity; do not drift into generic Material dashboard patterns, glassmorphism, widespread gradients, decorative animation, excessive rounded cards, or unnecessary charts.
6. Capture a before screenshot before each screen group, then compare before/after for missing actions or information, navigation changes, overflow, unexpected layout shifts, and light/dark inconsistencies. If Appium and a device are available, save captures under `design/screenshots`.
7. Recheck redesigned groups at small and large device sizes, all three locales, offline/sync states, and 200% text scaling.
8. **Definition of done for each group:** Flutter analyzer passes; relevant existing tests pass; no functionality is removed or business logic changed; all supported roles and online/offline states are checked; English, Gujarati, and Hindi are checked; screenshots and behavior are reviewed and approved.
9. Make small, reviewable changes and pause for review after each group before continuing.

## 6. Prioritized redesign sequence

**Prerequisite:** Define the shared theme tokens and widgets first — palette, type, spacing, radius, buttons, cards, status, and flat navigation.

Screen priority is inferred from the default navigation and core business workflows documented in the app; no screen-usage analytics were available.

1. **Dashboard and role-aware presentation** — owner, manager/staff, and karigar priorities using existing permissions/data.
2. **Orders and order details** — ticket hierarchy, unambiguous date, filters, status, payment information, and large-text support.
3. **New order** — segmented customer mode, progress bar, phone input, and sticky action.
4. **Customers, Udhar, and payments** — customer records, balances, payment history, and transaction states.
5. **Production and delivery** — karigar jobs, workshop stages, repairs, and delivery workflows.
6. **More, Profile, administration, and sync status** — distinct page identity, sync messaging, consistent fields, and safe Logout.
7. **Inventory, invoices, notifications, and remaining destinations** — complete secondary modules.
8. **Final validation** — multilingual, offline, accessibility, device-size, and regression testing.

Use a review checkpoint after each group; do not begin the next group until the current one is reviewed.

## Approval checkpoint

This is a proposal only. No app implementation changes have been made. Review and approve the direction before implementation begins.
