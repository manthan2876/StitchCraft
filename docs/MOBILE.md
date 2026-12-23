# Mobile Reference

Flutter mobile application for StitchCraft. Flutter (Dart SDK `^3.10.7`), Supabase Auth, encrypted SQLite (`sqflite_sqlcipher`), Workmanager background sync, WhatsApp, PDF printing, tri-lingual i18n (183 keys per language: `en`, `hi`, `gu`). Version `1.1.0+2`.

## Setup

```bash
cd stitchcraft-mobile
cp env/env.example.json env/dev.json
cp lib/firebase_options.dart.example lib/firebase_options.dart
flutter pub get
flutter run --dart-define-from-file=env/dev.json
flutter analyze
flutter test
```

`env/dev.json`:
```json
{
  "BACKEND_API_URL": "https://stitchcraft-backend.onrender.com/api",
  "SUPABASE_URL": "https://your-project.supabase.co",
  "SUPABASE_ANON_KEY": "replace-with-supabase-publishable-or-anon-key",
  "WEB_INVOICE_URL": "https://stitchcraft-swart.vercel.app"
}
```

Environment is injected at compile time via `--dart-define-from-file=env/dev.json`; no raw `.env` files are bundled in the APK. Local DB encryption is generated per-device and protected via `flutter_secure_storage` (Android Keystore / iOS Keychain). HTTP backend URLs are allowed only in debug; release builds reject non-HTTPS (enforced by `AppEnv.validate`).

Firebase (optional; local builds keep the example config):
- Android: `android/app/google-services.json`
- iOS: `ios/Runner/GoogleService-Info.plist` — no `ios/` directory is present in the repository tree
- Copy `lib/firebase_options.dart.example` → `lib/firebase_options.dart` and populate credentials
- On startup, Firebase, local notifications, and Workmanager initialize independently; a failure is logged and does not prevent launch

## Project structure

```
lib/
  main.dart                    # entry point: env config, Supabase + service init
  firebase_options.dart.example# Firebase platform config template
  l10n/                        # ARB sources: app_en.arb, app_hi.arb, app_gu.arb
  core/
    config/                    # api_config, app_env (validation), database_tables, sync_registry, theme
    localization/              # AppLocalizations + generated en/gu/hi (183 keys/language)
    models/                    # CustomerModel, OrderModel, MeasurementModel, UserModel,
                               # RepairJobModel, LiningItemModel, GalleryItemModel
    services/
      auth_service.dart            # Supabase auth + session persistence
      database_service.dart        # high-level DB orchestrator
      database/                    # SQLite extension mixins (customer, measurement, order, user, others)
      local_db_service.dart        # SQLCipher-encrypted SQLite (v5 schema, FK on)
      sync_service.dart            # REST bi-directional sync
      sync_worker.dart             # Workmanager callback (15 min)
      whatsapp_service.dart        # wa.me customer updates
      pdf_service.dart             # PDF generation + printing
      notification_service.dart    # local notifications + FCM handler
      profile_service.dart         # user profile + shop preferences
      localization_service.dart    # locale notifier (en/hi/gu)
      theme_service.dart           # theme mode notifier
      device_contacts_service.dart # device contacts
    theme/                     # app_theme.dart (Masterji Dark/Light), design_tokens.dart
    utils/                     # seeder, parsing_helpers, currency_utils, phone_utils
    widgets/                   # NeoCard, PrimaryButton, CustomAppBar, VoiceTextField,
                               # SyncIndicator, StateViews, RecordPaymentSheet, WizardProgress,
                               # AppSkeleton
  features/
    auth/            # LoginScreen, SignupScreen, RoleSelectionScreen, VerifyEmailSheet
    dashboard/       # MainNavigationContainer, DashboardScreen, MetricCard, DrawerMenu, ActionCard, LineChartPainter
    orders/          # 5-step create_order wizard + order/customer/invoice/delivery screens
    khata/           # KhataScreen, IncomeList, ExpensesList, UdharList
    shop/            # ShopHub, ShopSetup, ShopSettings, Karigars, KarigarDetails, Inventory, InventoryDetails
    repairs/         # RepairDashboard
    profile/         # ProfileScreen (profile/shops/settings/security tabs), SyncStatusScreen
    notifications/   # NotificationsScreen
    onboarding/      # SplashScreen, LanguageSelectionScreen, OnboardingCarouselScreen
test/
  unit_test.dart     # theming, phone, env, currency, user role, WhatsApp, theme service
  widget_test.dart   # NeoCard, SyncIndicator, CreateRepairTicketSheet, dashboard graph isolation,
                     # login/signup flows, khata, notifications, language switching
```

## Features

- **Authentication**: email/password with password visibility toggle, forgot/reset password dialogs, role selection, AES-encrypted local storage.
- **Onboarding**: splash → language picker → feature carousel → login/register → role & shop setup.
- **5-step order creation wizard** (bottom-bar `+` action):
  1. Customer selection (existing client or new profile)
  2. Garment selection (category, preset styles)
  3. Measurements (voice input via `VoiceTextField`, photo attachment)
  4. Material (fabric, lining/astar, karigar selection)
  5. Confirmation (pricing, advance payment, delivery date, urgency)
- **Order pipeline**: 8 stages from Incoming to Delivered; order list/details, customer list/details, invoice details, deliveries.
- **Khata ledger & Udhar**: offline-first AES-encrypted SQLite tracking income/expenses; Udhar pending-balance ledger with one-tap WhatsApp payment reminders.
- **Cloud sync**: `SyncStatusScreen` shows offline queues (orders, customers, expenses, inventory), last sync timestamps, failed mutation details, manual "Sync Now". Loss-aware sync: pending creates pushed, local deletions use authenticated DELETE, malformed responses surfaced, remote pulls never auto-delete local records.
- **Background sync**: `SyncWorker` registered at startup; one authenticated, connected periodic task every 15 minutes reconciling customers, orders, expenses, inventory; failed tasks return failure for platform retry.
- **Customer WhatsApp updates**: one-click order confirmations, trial-ready, delivery, balance reminders via `wa.me` (`url_launcher`).
- **Invoices & receipts**: generate/preview/print PDF (`pdf` + `printing`), share via system share sheet (`share_plus`).
- **Shop & karigar management**: karigars, fabric/aster inventory, repair jobs; multi-role access (`owner`, `manager`, `staff`, `karigar`). Sewing-machine maintenance is on the Web dashboard.
- **Localization**: runtime switching en/hi/gu via generated `AppLocalizations`; access strings via `context.loc.<stringKey>`.
- **Theme**: Masterji Dark/Light, 48 dp minimum touch target, status hues (late/done/pending).

## Local database

`sqflite_sqlcipher` 3.0.1, encrypted SQLite, per-device key in secure storage. Schema v5, foreign-key enforcement enabled. Database recovery/legacy-key migration failure preserves the existing database and raises an explicit error (no silent empty-DB recreation). Web storage is an in-memory compatibility store, not durable; Android/iOS are the supported offline-first targets.

## Build & release

```bash
# Android APK (release, Dart obfuscation)
flutter build apk --release --dart-define-from-file=env/prod.json --obfuscate --split-debug-info=build/symbols

# Android App Bundle (Google Play)
flutter build appbundle --release --dart-define-from-file=env/prod.json --obfuscate --split-debug-info=build/symbols
```

Before a release build:
1. Create `android/key.properties` locally with production keystore values.
2. Verify `BACKEND_API_URL` uses `https://`.
3. Provide production Firebase files when FCM is enabled.
4. Run `flutter analyze`, `flutter test`, and the release build.

`assembleRelease`/`bundleRelease` fail when `android/key.properties` is missing. R8 minification/resource shrinking enabled with `proguard-rules.pro`; `android:usesCleartextTraffic="false"`. No `ios/` directory present — iOS build not verified in this tree.

## Tests

`flutter test` runs unit + widget tests. Coverage: theme tokens/contrast, phone normalization, env validation (HTTPS-in-release rule), currency INR formatting (lakh/crore grouping), user role parsing/gates, WhatsApp message formatting, design-system touch targets, ThemeService persistence, NeoCard/SyncIndicator widgets, `CreateRepairTicketSheet` (input, back-button, focused TextField), dashboard weekly-graph isolation (own vs outsourced tailor payments), login/signup validation flows, verify-email sheet, khata FAB, notifications bell absence, settings/shop hub back button, language switching.

Device/backend validation still required for Firebase notifications, Workmanager execution, API contracts, and release signing.

## Dependencies of note

`http`, `provider`, `supabase_flutter` 2.16.0, `sqflite_sqlcipher` 3.0.1, `workmanager` 0.10.10, `url_launcher` 6.3.1, `firebase_messaging` 17.0.1, `flutter_local_notifications` 22.3.3, `pdf` 3.11.1, `printing` 5.13.2, `mobile_scanner` 7.5.0, `speech_to_text` 7.0.0, `flutter_image_compress` 2.3.0, `image_picker` 1.0.7, `flutter_secure_storage` 11.2.0, `share_plus` 13.3.1, `flutter_contacts` 2.6.0, `encrypt` 5.0.3, `uuid` 4.5.1, `fl_chart` 1.3.0, `google_fonts` 9.0.0, `flutter_animate` 4.2.0, `confetti` 0.8.0.

Note: some mobile README statements (e.g. `flutter_local_notifications` 18.0.1, `mobile_scanner` 5.0.10) differ from `pubspec.yaml`; `pubspec.yaml` is authoritative.

No formal API contract documentation or integration test suite exists for the mobile app; this reference is derived from source.
