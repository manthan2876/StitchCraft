import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stitchcraft/core/localization/generated/app_localizations.dart';
import 'package:stitchcraft/core/theme/app_theme.dart';
import 'package:stitchcraft/core/services/localization_service.dart';
import 'package:stitchcraft/core/services/theme_service.dart';

// Onboarding
import 'package:stitchcraft/features/onboarding/screens/splash_screen.dart';
import 'package:stitchcraft/features/onboarding/screens/language_screen.dart';
import 'package:stitchcraft/features/onboarding/screens/onboarding_carousel_screen.dart';
import 'package:stitchcraft/features/auth/screens/login_screen.dart';
import 'package:stitchcraft/features/auth/screens/signup_screen.dart';
import 'package:stitchcraft/features/auth/screens/role_selection_screen.dart';
import 'package:stitchcraft/features/shop/screens/shop_setup_screen.dart';

// Dashboard
import 'package:stitchcraft/features/dashboard/screens/main_navigation_container.dart';
import 'package:stitchcraft/features/dashboard/screens/more_hub_screen.dart';

// Orders
import 'package:stitchcraft/features/orders/screens/new_order_screen.dart';
import 'package:stitchcraft/features/orders/screens/order_list_screen.dart';
import 'package:stitchcraft/features/orders/screens/deliveries_screen.dart';

import 'package:stitchcraft/core/services/notification_service.dart';

// Modules (/v1 only)
import 'package:stitchcraft/features/khata/screens/khata_screen.dart';
import 'package:stitchcraft/features/profile/screens/profile_screen.dart';
import 'package:stitchcraft/features/orders/screens/customer_list_screen.dart';
import 'package:stitchcraft/features/orders/screens/invoice_screen.dart';
import 'package:stitchcraft/features/orders/screens/order_details_screen.dart';
import 'package:stitchcraft/features/orders/screens/customer_details_screen.dart';
import 'package:stitchcraft/features/orders/screens/invoice_details_screen.dart';
import 'package:stitchcraft/features/shop/screens/shop_settings_screen.dart';
import 'package:stitchcraft/features/profile/screens/sync_status_screen.dart';
import 'package:stitchcraft/features/notifications/screens/notifications_screen.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:stitchcraft/core/config/app_env.dart';
import 'package:stitchcraft/core/services/auth_service.dart';
import 'package:stitchcraft/core/services/sync_service.dart';
import 'package:stitchcraft/core/services/sync_worker.dart';
import 'dart:async';
import 'dart:developer' as developer;
import 'package:stitchcraft/core/services/database_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  AppEnv.validate();

  await Supabase.initialize(
    url: AppEnv.supabaseUrl,
    publishableKey: AppEnv.supabaseAnonKey,
  );

  // Load localizations and theme before run
  await LocalizationService().loadLanguage();
  await ThemeService().loadTheme();

  final isMobile =
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  if (isMobile) {
    try {
      final notificationService = NotificationService();
      await notificationService.init();
    } catch (error, stackTrace) {
      developer.log(
        'Notification initialization failed',
        name: 'Startup',
        error: error,
        stackTrace: stackTrace,
      );
    }

    try {
      await SyncWorker.initialize();
      await SyncWorker.schedulePeriodicSync();
    } catch (error, stackTrace) {
      developer.log(
        'Background sync initialization failed',
        name: 'Startup',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  runApp(const StitchCraftApp());
}

class StitchCraftApp extends StatefulWidget {
  const StitchCraftApp({super.key});

  @override
  State<StitchCraftApp> createState() => _StitchCraftAppState();
}

class _StitchCraftAppState extends State<StitchCraftApp>
    with WidgetsBindingObserver {
  bool _isBackgroundSyncRunning = false;
  Timer? _periodicSyncTimer;
  StreamSubscription<void>? _orderSyncSub;
  StreamSubscription<void>? _customerSyncSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _triggerForegroundSync();
      _startPeriodicSync();
    });
    _orderSyncSub = DatabaseService.orderSignal.stream.listen((_) {
      SyncService.scheduleAutoSync();
    });
    _customerSyncSub = DatabaseService.customerSignal.stream.listen((_) {
      SyncService.scheduleAutoSync();
    });
  }

  void _startPeriodicSync() {
    _periodicSyncTimer?.cancel();
    _periodicSyncTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => _triggerForegroundSync(),
    );
  }

  void _stopPeriodicSync() {
    _periodicSyncTimer?.cancel();
    _periodicSyncTimer = null;
  }

  @override
  void dispose() {
    _stopPeriodicSync();
    _orderSyncSub?.cancel();
    _customerSyncSub?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _triggerForegroundSync();
      _startPeriodicSync();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _stopPeriodicSync();
    }
  }

  Future<void> _triggerForegroundSync() async {
    if (_isBackgroundSyncRunning) return;
    _isBackgroundSyncRunning = true;
    try {
      final token = await AuthService().getToken();
      if (token == null || token.isEmpty) return;
      await SyncService().syncAll();
    } catch (e) {
      developer.log(
        'Foreground sync skipped/deferred: $e',
        name: 'OfflineFirst',
      );
    } finally {
      _isBackgroundSyncRunning = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = LocalizationService();

    return ValueListenableBuilder<Locale>(
      valueListenable: loc.localeNotifier,
      builder: (context, currentLocale, child) {
        return ValueListenableBuilder<ThemeMode>(
          valueListenable: ThemeService().themeNotifier,
          builder: (context, currentThemeMode, child) {
            return MaterialApp(
              navigatorKey: NotificationService.navigatorKey,
              title: 'StitchCraft',
              debugShowCheckedModeBanner: false,
              theme: AppTheme.lightTheme,
              darkTheme: AppTheme.masterjiTheme,
              themeMode: currentThemeMode,
              initialRoute: '/',
              locale: currentLocale,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              routes: {
                '/': (context) => const SplashScreen(),
                '/language': (context) => const LanguageSelectionScreen(),
                '/onboarding': (context) => const OnboardingCarouselScreen(),
                '/login': (context) => const LoginScreen(),
                '/signup': (context) => const SignupScreen(),
                '/role_selection': (context) => const RoleSelectionScreen(),
                '/shop_setup': (context) => const ShopSetupScreen(),
                '/home': (context) => const MainNavigationContainer(),
                '/more': (context) => const MoreHubScreen(),

                // Unified Order Creation (matches web NewOrder.jsx)
                '/create_order': (context) => const NewOrderScreen(),

                // Modules (/v1 only)
                '/khata': (context) => const KhataScreen(initialTabIndex: 0),
                '/profile': (context) => const ProfileScreen(),
                '/customers': (context) => const CustomerListScreen(),
                '/order_details': (context) => const OrderDetailsScreen(),
                '/customer_details': (context) => const CustomerDetailsScreen(),
                '/invoice_details': (context) => const InvoiceDetailsScreen(),
                '/orders_pending': (context) => const OrderListScreen(
                  title: 'Pending Orders',
                  statusFilter: 'pending',
                ),
                '/deliveries': (context) => const DeliveriesScreen(),
                '/invoices': (context) => const InvoiceScreen(),
                '/payments': (context) => const KhataScreen(initialTabIndex: 1),
                '/shop_settings': (context) => const ShopSettingsScreen(),
                '/sync_status': (context) => const SyncStatusScreen(),
                '/notifications': (context) => const NotificationsScreen(),
              },
            );
          },
        );
      },
    );
  }
}
