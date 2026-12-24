import 'package:flutter_test/flutter_test.dart';
import 'package:stitchcraft/core/theme/app_theme.dart';
import 'package:stitchcraft/core/utils/phone_utils.dart';
import 'package:stitchcraft/core/utils/currency_utils.dart';
import 'package:stitchcraft/core/models/user_model.dart';
import 'package:stitchcraft/core/services/whatsapp_service.dart';
import 'package:stitchcraft/core/config/app_env.dart';
import 'package:stitchcraft/core/services/theme_service.dart';
import 'package:stitchcraft/core/theme/design_tokens.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

double _contrastRatio(Color foreground, Color background) {
  final first = foreground.computeLuminance();
  final second = background.computeLuminance();
  return (first > second ? first + 0.05 : second + 0.05) /
      (first > second ? second + 0.05 : first + 0.05);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AppTheme Unit Tests', () {
    test('Action and surface tokens match the approved palette', () {
      expect(AppTheme.actionIndigo, const Color(0xFF2B3A67));
      expect(AppTheme.paper, const Color(0xFFF6F2EA));
      expect(AppTheme.ticket, Colors.white);
      expect(AppTheme.hairline, const Color(0xFFE2DBCD));
      expect(AppTheme.ink, const Color(0xFF1F1B16));
    });

    test('Status tokens use only the approved three status hues', () {
      expect(AppTheme.late, const Color(0xFFB3372B));
      expect(AppTheme.done, const Color(0xFF2F6B4F));
      expect(AppTheme.pendingStatus, const Color(0xFFA8741A));
    });

    test('Dark theme uses warm charcoal surfaces', () {
      expect(AppTheme.darkBackground, const Color(0xFF1C1A17));
      expect(AppTheme.darkTicket, const Color(0xFF27241F));
      expect(AppTheme.darkHairline, const Color(0xFF4A443A));
    });

    test('Legacy semantic aliases point to current tokens', () {
      expect(AppTheme.brandPurple, AppTheme.actionIndigo);
      expect(AppTheme.navyBlue, AppTheme.deepBronze);
      expect(AppTheme.trustGreen, AppTheme.done);
      expect(AppTheme.pending, AppTheme.pendingStatus);
      expect(AppTheme.softWhite, AppTheme.ticket);
    });

    test('Theme surfaces and text meet contrast requirements', () {
      expect(
        _contrastRatio(AppTheme.ink, AppTheme.paper),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrastRatio(AppTheme.actionIndigo, AppTheme.paper),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrastRatio(Colors.white, AppTheme.actionIndigo),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrastRatio(AppTheme.darkMutedText, AppTheme.darkBackground),
        greaterThanOrEqualTo(4.5),
      );
      final darkPrimary = AppTheme.darkTheme.colorScheme.primary;
      final darkTextButtonForeground = AppTheme
          .darkTheme
          .textButtonTheme
          .style!
          .foregroundColor!
          .resolve({});
      expect(darkPrimary, const Color(0xFFA9B6DD));
      expect(
        _contrastRatio(darkPrimary, AppTheme.darkTicket),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrastRatio(AppTheme.darkTheme.colorScheme.onPrimary, darkPrimary),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrastRatio(darkTextButtonForeground!, AppTheme.darkTicket),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrastRatio(AppTheme.pendingStatus, AppTheme.paper),
        lessThan(4.5),
      );
    });

    test('Typography assets are bundled for offline use', () async {
      await rootBundle.load('assets/fonts/Inter-Variable.ttf');
      await rootBundle.load('assets/fonts/NotoSansGujarati-Variable.ttf');
      await rootBundle.load('assets/fonts/NotoSansDevanagari-Variable.ttf');
      expect(AppTheme.lightTheme.textTheme.bodyMedium?.fontFamily, 'Inter');
      expect(
        AppTheme.lightTheme.textTheme.bodyMedium?.fontFamilyFallback,
        containsAll(['NotoSansGujarati', 'NotoSansDevanagari']),
      );
    });
  });

  group('PhoneUtils Unit Tests', () {
    test('Sanitizes simple 10 digit number', () {
      expect(PhoneUtils.sanitizePhoneNumber('9876543210'), '9876543210');
    });

    test('Sanitizes spaces and dashes', () {
      expect(PhoneUtils.sanitizePhoneNumber('98765 43210'), '9876543210');
      expect(PhoneUtils.sanitizePhoneNumber('98765-43210'), '9876543210');
      expect(PhoneUtils.sanitizePhoneNumber('(987) 654-3210'), '9876543210');
    });

    test('Sanitizes Indian +91 and 0 prefix', () {
      expect(PhoneUtils.sanitizePhoneNumber('+91 98765 43210'), '9876543210');
      expect(PhoneUtils.sanitizePhoneNumber('+919876543210'), '9876543210');
      expect(PhoneUtils.sanitizePhoneNumber('09876543210'), '9876543210');
    });

    test('Handles empty phone number gracefully', () {
      expect(PhoneUtils.sanitizePhoneNumber(''), '');
    });
  });

  group('AppEnv Security & Config Tests', () {
    test('Enforces environment variable validation', () {
      if (AppEnv.supabaseUrl.isEmpty || AppEnv.backendApiUrl.isEmpty) {
        expect(() => AppEnv.validate(), throwsA(isA<StateError>()));
      } else {
        expect(() => AppEnv.validate(), returnsNormally);
      }
    });

    test('Rejects insecure release backend URLs', () {
      expect(
        () => AppEnv.validateValues(
          backendUrl: 'http://api.example.com',
          supabaseProjectUrl: 'https://project.supabase.co',
          supabaseKey: 'anon-key',
          isRelease: true,
        ),
        throwsA(isA<StateError>()),
      );
    });

    test('Accepts development HTTP backend URLs', () {
      expect(
        () => AppEnv.validateValues(
          backendUrl: 'http://10.0.2.2:5000/api',
          supabaseProjectUrl: 'https://project.supabase.co',
          supabaseKey: 'anon-key',
          isRelease: false,
        ),
        returnsNormally,
      );
    });

    test('Rejects non-HTTPS Supabase URLs', () {
      expect(
        () => AppEnv.validateValues(
          backendUrl: 'https://api.example.com',
          supabaseProjectUrl: 'http://project.example.com',
          supabaseKey: 'anon-key',
          isRelease: false,
        ),
        throwsA(isA<StateError>()),
      );
    });
  });

  group('CurrencyUtils Unit Tests', () {
    test('Formats standard INR with paise', () {
      expect(CurrencyUtils.formatINR(500), '₹500.00');
      expect(CurrencyUtils.formatINR(1250), '₹1,250.00');
    });

    test('Formats Indian lakh and crore number groupings correctly', () {
      expect(CurrencyUtils.formatINR(100000), '₹1,00,000.00');
      expect(CurrencyUtils.formatINR(1234567.50), '₹12,34,567.50');
      expect(CurrencyUtils.formatINR(10000000), '₹1,00,00,000.00');
    });

    test('Formats without decimals when showDecimals is false', () {
      expect(CurrencyUtils.formatINR(500, showDecimals: false), '₹500');
      expect(CurrencyUtils.formatINR(125000, showDecimals: false), '₹1,25,000');
    });

    test('Handles null and zero values safely', () {
      expect(CurrencyUtils.formatINR(null), '₹0.00');
      expect(CurrencyUtils.formatINR(0), '₹0.00');
    });

    test('Calculates balance accurately without negative results', () {
      expect(
        CurrencyUtils.calculateBalance(totalAmount: 1000, paidAmount: 400),
        600.0,
      );
      expect(
        CurrencyUtils.calculateBalance(totalAmount: 1000, paidAmount: 1000),
        0.0,
      );
      expect(
        CurrencyUtils.calculateBalance(totalAmount: 1000, paidAmount: 1200),
        0.0,
      );
    });
  });

  group('UserRole & Permission Gate Unit Tests', () {
    test('Role parsing from string handles variations and aliases', () {
      expect(UserRole.fromString('owner'), UserRole.owner);
      expect(UserRole.fromString('admin'), UserRole.admin);
      expect(UserRole.fromString('Owner'), UserRole.owner);
      expect(UserRole.fromString('manager'), UserRole.owner);
      expect(UserRole.fromString('karigar'), UserRole.owner);
      expect(UserRole.fromString('staff'), UserRole.owner);
      expect(UserRole.fromString('unknown_role'), UserRole.owner);
      expect(UserRole.fromString(null), UserRole.owner);
    });

    test(
      'Owner has full shop, staff, deletion, and financial capabilities',
      () {
        const role = UserRole.owner;
        expect(role.isOwner, true);
        expect(role.isAdmin, false);
        expect(role.canManageShop, true);
        expect(role.canDeleteShop, true);
        expect(role.canManageStaff, true);
        expect(role.canDeleteOrders, true);
        expect(role.canViewFinancials, true);
      },
    );

    test('Admin role has administrative and management access', () {
      const role = UserRole.admin;
      expect(role.isAdmin, true);
      expect(role.isOwner, false);
      expect(role.canManageShop, true);
      expect(role.canManageStaff, true);
      expect(role.canDeleteOrders, true);
      expect(role.canViewFinancials, true);
    });

    test('Legacy roles map cleanly to owner on mobile', () {
      expect(UserRole.manager, UserRole.owner);
      expect(UserRole.staff, UserRole.owner);
      expect(UserRole.karigar, UserRole.owner);
    });
  });

  group('WhatsAppService Message Formatting Tests', () {
    test('Generates canonical stage notifications for workshop lifecycle', () {
      final incoming = WhatsAppService.buildOrderUpdateMessage(
        'ORD-101',
        'Incoming',
      );
      expect(incoming.contains('#ORD-101'), true);
      expect(incoming.contains('received and booked'), true);

      final stitching = WhatsAppService.buildOrderUpdateMessage(
        'ORD-101',
        'Stitching',
      );
      expect(stitching.contains('#ORD-101'), true);
      expect(stitching.contains('handcrafted in our workshop'), true);

      final ready = WhatsAppService.buildOrderUpdateMessage('ORD-101', 'Ready');
      expect(ready.contains('#ORD-101'), true);
      expect(ready.contains('ready for trial / pickup'), true);

      final delivered = WhatsAppService.buildOrderUpdateMessage(
        'ORD-101',
        'Delivered',
      );
      expect(delivered.contains('#ORD-101'), true);
      expect(delivered.contains('delivered'), true);
    });

    test(
      'Generates gentle Udhar payment reminder message with formatted balance',
      () {
        final reminder = WhatsAppService.buildPaymentReminderMessage(
          customerName: 'Anil Kumar',
          orderId: 'ORD-202',
          balanceAmount: 1500,
        );
        expect(reminder.contains('Anil Kumar'), true);
        expect(reminder.contains('Order #ORD-202'), true);
        expect(reminder.contains('₹1,500.00'), true);
      },
    );
  });

  group('UX & Design System Tokens (DS-01 & DS-02)', () {
    test('Enforces counter-first touch target dimensions', () {
      expect(AppTheme.minTouchTarget, 48.0);
      expect(AppTheme.primaryButtonHeight, 56.0);
      expect(AppTheme.standardPadding, 16.0);
      expect(AppRadii.control, 8.0);
      expect(AppRadii.card, 12.0);
      final elevatedButtonMinimumSize = AppTheme
          .lightTheme
          .elevatedButtonTheme
          .style!
          .minimumSize!
          .resolve({});
      expect(elevatedButtonMinimumSize!.width, greaterThanOrEqualTo(48));
      expect(elevatedButtonMinimumSize.height, greaterThanOrEqualTo(48));
    });

    test('Semantic color tokens are properly defined', () {
      expect(AppTheme.primaryAction, AppTheme.actionIndigo);
      expect(AppTheme.success, AppTheme.done);
      expect(AppTheme.warning, AppTheme.pendingStatus);
      expect(AppTheme.danger, AppTheme.late);
    });
  });

  group('ThemeService', () {
    test(
      'Defaults to light and preserves explicit dark/system choices',
      () async {
        SharedPreferences.setMockInitialValues({});
        final service = ThemeService();

        await service.loadTheme();
        expect(service.themeNotifier.value, ThemeMode.light);

        await service.setThemeMode(ThemeMode.dark);
        await service.loadTheme();
        expect(service.themeNotifier.value, ThemeMode.dark);

        await service.setThemeMode(ThemeMode.system);
        await service.loadTheme();
        expect(service.themeNotifier.value, ThemeMode.system);
      },
    );
  });
}
