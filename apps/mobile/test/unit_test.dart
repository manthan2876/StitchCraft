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
import 'package:material_ui/material_ui.dart';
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
      expect(AppTheme.actionIndigo, const Color(0xFF2C3A66));
      expect(AppTheme.paper, const Color(0xFFF6F2EA));
      expect(AppTheme.ticket, Colors.white);
      expect(AppTheme.hairline, const Color(0xFFE2DBCD));
      expect(AppTheme.ink, const Color(0xFF1E1B16));
    });

    test('Status tokens use only the approved three status hues', () {
      expect(AppTheme.late, const Color(0xFFA8322A));
      expect(AppTheme.done, const Color(0xFF216347));
      expect(AppTheme.pendingStatus, const Color(0xFF8A5A00));
    });

    test('Dark theme uses warm charcoal surfaces', () {
      expect(AppTheme.darkBackground, const Color(0xFF1C1A17));
      expect(AppTheme.darkTicket, const Color(0xFF28251F));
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
      expect(darkPrimary, const Color(0xFFAEBBE8));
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
        greaterThanOrEqualTo(4.5),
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
    test('Normalizes valid Indian and international phone numbers', () {
      expect(WhatsAppService.formatPhoneNumber('9876543210'), '919876543210');
      expect(
        WhatsAppService.formatPhoneNumber('+91 98765-43210'),
        '919876543210',
      );
      expect(WhatsAppService.formatPhoneNumber('09876543210'), '919876543210');
      expect(
        WhatsAppService.formatPhoneNumber('+44 7911 123456'),
        '447911123456',
      );
    });

    test('Rejects empty, short, or all-zero phone numbers', () {
      expect(WhatsAppService.formatPhoneNumber(''), isNull);
      expect(WhatsAppService.formatPhoneNumber('12345'), isNull);
      expect(WhatsAppService.formatPhoneNumber('0000000000'), isNull);
    });

    test('Builds clean wa.me URIs with and without message', () {
      final noMsg = WhatsAppService.buildWhatsAppUri(
        phoneNumber: '9876543210',
      );
      expect(noMsg.toString(), 'https://wa.me/919876543210');

      final withMsg = WhatsAppService.buildWhatsAppUri(
        phoneNumber: '+91 98765 43210',
        message: 'Hello world!',
      );
      expect(
        withMsg.toString(),
        'https://wa.me/919876543210?text=Hello%20world!',
      );

      expect(
        WhatsAppService.buildWhatsAppUri(phoneNumber: '0000000000'),
        isNull,
      );
    });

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

      final trialReady = WhatsAppService.buildOrderUpdateMessage(
        'ORD-101',
        'trial ready',
        customerName: 'Asha',
      );
      expect(trialReady.contains('Asha'), true);
      expect(trialReady.contains('ready for trial'), true);

      final ready = WhatsAppService.buildOrderUpdateMessage('ORD-101', 'Ready');
      expect(ready.contains('#ORD-101'), true);
      expect(ready.contains('ready for trial / pickup'), true);

      final delivered = WhatsAppService.buildOrderUpdateMessage(
        'ORD-101',
        'Delivered',
      );
      expect(delivered.contains('#ORD-101'), true);
      expect(delivered.contains('delivered'), true);

      final cancelled = WhatsAppService.buildOrderUpdateMessage(
        'ORD-101',
        'Cancelled',
      );
      expect(cancelled.contains('cancelled'), true);
    });

    test('Shortens UUID order references for readable messages', () {
      expect(
        WhatsAppService.formatOrderRef('a1b2c3d4-e5f6-7890-1234-567890abcdef'),
        'A1B2C3D4',
      );
      expect(WhatsAppService.formatOrderRef('ORD-101'), 'ORD-101');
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
        expect(reminder.contains('View bill:'), false);
      },
    );

    test('Omits empty optional fields in invoice messages', () {
      final msg = WhatsAppService.buildInvoiceMessage(
        customerName: 'Meera',
        invoiceNumber: 'INV-12345',
        shopName: 'Royal Tailors',
        stitchingPrice: 800,
        totalAmount: 800,
        paidAmount: 300,
        balanceAmount: 500,
        invoiceUrl: '',
        gstin: '   ',
        upiId: '',
      );
      expect(msg.contains('INV-12345'), true);
      expect(msg.contains('Royal Tailors'), true);
      expect(msg.contains('₹500.00'), true);
      expect(msg.contains('GSTIN:'), false);
      expect(msg.contains('UPI ID:'), false);
      expect(msg.contains('View bill online:'), false);
    });

    test('Generates localized Hindi and Gujarati WhatsApp messages', () {
      expect(
        WhatsAppService.buildGreetingMessage(
          customerName: 'Ravi',
          languageCode: 'hi',
        ),
        contains('नमस्ते Ravi'),
      );
      expect(
        WhatsAppService.buildGreetingMessage(
          customerName: 'Ravi',
          languageCode: 'gu',
        ),
        contains('નમસ્તે Ravi'),
      );

      final hiUpdate = WhatsAppService.buildOrderUpdateMessage(
        'ORD-301',
        'Ready',
        languageCode: 'hi',
      );
      expect(hiUpdate, contains('#ORD-301'));
      expect(hiUpdate, contains('तैयार'));

      final guUpdate = WhatsAppService.buildOrderUpdateMessage(
        'ORD-301',
        'Ready',
        languageCode: 'gu',
      );
      expect(guUpdate, contains('#ORD-301'));
      expect(guUpdate, contains('તૈયાર'));

      final hiReminder = WhatsAppService.buildPaymentReminderMessage(
        customerName: 'Ravi',
        orderId: 'ORD-301',
        balanceAmount: 450,
        languageCode: 'hi',
      );
      expect(hiReminder, contains('बकाया राशि'));
      expect(hiReminder, contains('₹450.00'));

      final guInvoice = WhatsAppService.buildInvoiceMessage(
        customerName: 'Ravi',
        invoiceNumber: 'INV-999',
        shopName: 'StitchCraft',
        stitchingPrice: 600,
        totalAmount: 600,
        paidAmount: 200,
        balanceAmount: 400,
        languageCode: 'gu',
      );
      expect(guInvoice, contains('સિલાઈ ચાર્જ'));
      expect(guInvoice, contains('બાકી રકમ'));

      const sampleUrl = 'https://stitchcraft.example/invoice/share/tok123';
      expect(
        WhatsAppService.buildOrderUpdateMessage(
          'ORD-301',
          'Ready',
          invoiceUrl: sampleUrl,
          languageCode: 'en',
        ),
        contains('View bill online: $sampleUrl'),
      );
      expect(
        WhatsAppService.buildOrderUpdateMessage(
          'ORD-301',
          'Ready',
          invoiceUrl: sampleUrl,
          languageCode: 'hi',
        ),
        contains('बिल ऑनलाइन देखें: $sampleUrl'),
      );
      expect(
        WhatsAppService.buildOrderUpdateMessage(
          'ORD-301',
          'Ready',
          invoiceUrl: sampleUrl,
          languageCode: 'gu',
        ),
        contains('બિલ ઓનલાઈન જુઓ: $sampleUrl'),
      );
    });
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
