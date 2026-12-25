import 'dart:developer' as developer;
import 'package:url_launcher/url_launcher.dart';
import 'package:stitchcraft/core/utils/currency_utils.dart';
import 'package:stitchcraft/core/utils/phone_utils.dart';

class WhatsAppService {
  static final WhatsAppService _instance = WhatsAppService._internal();
  factory WhatsAppService() => _instance;
  WhatsAppService._internal();

  /// Normalizes a phone number into digits suitable for `https://wa.me/<phone>`.
  /// Returns `null` if the phone number is empty, invalid, or all zeros.
  static String? formatPhoneNumber(String phoneNumber) {
    final sanitized = PhoneUtils.sanitizePhoneNumber(phoneNumber);
    final digits = sanitized.replaceAll(RegExp(r'\D'), '');
    if (digits.length < 10 || RegExp(r'^0+$').hasMatch(digits)) {
      return null;
    }

    if (digits.length == 10) {
      return '91$digits';
    }
    if (digits.length == 11 && digits.startsWith('0')) {
      return '91${digits.substring(1)}';
    }
    return digits;
  }

  /// Builds a WhatsApp `wa.me` URI for the given phone number and optional message.
  /// Returns `null` if the phone number is invalid.
  static Uri? buildWhatsAppUri({
    required String phoneNumber,
    String? message,
  }) {
    final fullPhone = formatPhoneNumber(phoneNumber);
    if (fullPhone == null) return null;

    final trimmed = message?.trim() ?? '';
    if (trimmed.isEmpty) {
      return Uri.parse('https://wa.me/$fullPhone');
    }

    return Uri.parse(
      'https://wa.me/$fullPhone?text=${Uri.encodeComponent(trimmed)}',
    );
  }

  /// Shortens a UUID-like order ID for customer-facing messages.
  static String formatOrderRef(String orderId) {
    final trimmed = orderId.trim();
    if (trimmed.isEmpty) return '';
    // Keep short human-readable IDs (e.g. ORD-101, INV-12345) intact.
    if (trimmed.length <= 12) return trimmed;
    return trimmed.split('-').first.toUpperCase();
  }

  /// Opens WhatsApp with the specified phone number and message.
  /// Returns `true` if launched successfully, `false` otherwise.
  Future<bool> openWhatsApp({
    required String phoneNumber,
    String? message,
  }) async {
    try {
      final url = buildWhatsAppUri(phoneNumber: phoneNumber, message: message);
      if (url == null) {
        developer.log(
          'Invalid phone number for WhatsApp: $phoneNumber',
          name: 'WhatsAppService',
        );
        return false;
      }

      if (await canLaunchUrl(url)) {
        return await launchUrl(url, mode: LaunchMode.externalApplication);
      } else {
        developer.log(
          'Cannot launch WhatsApp URL: $url',
          name: 'WhatsAppService',
        );
        return false;
      }
    } catch (e) {
      developer.log('Error launching WhatsApp: $e', name: 'WhatsAppService');
      return false;
    }
  }

  /// Normalizes a locale/language code to a supported WhatsApp template language (`en`, `hi`, `gu`).
  static String normalizeLanguageCode(String? languageCode) {
    final code = (languageCode ?? 'en').trim().toLowerCase();
    if (code.startsWith('hi')) return 'hi';
    if (code.startsWith('gu')) return 'gu';
    return 'en';
  }

  /// Builds a simple greeting message in the requested language.
  static String buildGreetingMessage({
    String? customerName,
    String languageCode = 'en',
  }) {
    final lang = normalizeLanguageCode(languageCode);
    final name = customerName?.trim() ?? '';
    switch (lang) {
      case 'hi':
        return name.isNotEmpty
            ? 'नमस्ते $name, आशा है आप कुशल मंगल होंगे!'
            : 'नमस्ते, आशा है आप कुशल मंगल होंगे!';
      case 'gu':
        return name.isNotEmpty
            ? 'નમસ્તે $name, આશા છે કે તમે મજામાં હશો!'
            : 'નમસ્તે, આશા છે કે તમે મજામાં હશો!';
      default:
        return name.isNotEmpty
            ? 'Hello $name, hope you are doing well!'
            : 'Hello, hope you are doing well!';
    }
  }

  /// Builds localized status notification message using canonical backend stages.
  static String buildOrderUpdateMessage(
    String orderId,
    String status, {
    String? customerName,
    String? shopName,
    String? invoiceUrl,
    String languageCode = 'en',
  }) {
    final lang = normalizeLanguageCode(languageCode);
    final ref = formatOrderRef(orderId);
    final trimmedName = customerName?.trim() ?? '';
    final trimmedUrl = invoiceUrl?.trim() ?? '';
    final signOff = (shopName != null && shopName.trim().isNotEmpty)
        ? ' — ${shopName.trim()}'
        : '';
    final normalizedStatus = status.trim().toLowerCase();

    String appendUrl(String msg, String label) {
      if (trimmedUrl.isEmpty) return msg;
      return '$msg\n\n$label: $trimmedUrl';
    }

    if (lang == 'hi') {
      final greeting = trimmedName.isNotEmpty ? 'नमस्ते $trimmedName,' : 'नमस्ते!';
      String body;
      switch (normalizedStatus) {
        case 'incoming':
        case 'pending':
          body = '$greeting आपका ऑर्डर #$ref सफलतापूर्वक प्राप्त और बुक हो गया है। हमें चुनने के लिए धन्यवाद!$signOff';
          break;
        case 'measuring':
          body = '$greeting ऑर्डर #$ref का माप दर्ज कर हमारे मास्टरजी को भेज दिया गया है।$signOff';
          break;
        case 'cutting':
          body = 'ऑर्डर #$ref का अपडेट: कपड़े की कटिंग चल रही है।$signOff';
          break;
        case 'stitching':
          body = 'ऑर्डर #$ref का अपडेट: आपका परिधान हमारे वर्कशॉप में सिला जा रहा है।$signOff';
          break;
        case 'checking':
          body = 'ऑर्डर #$ref का अपडेट: आपका परिधान अंतिम फिनिशिंग और गुणवत्ता जांच में है।$signOff';
          break;
        case 'trial ready':
          body = '$greeting आपका ऑर्डर #$ref ट्रायल के लिए तैयार है। कृपया सुविधाजनक समय पर पधारें!$signOff';
          break;
        case 'ready':
        case 'ready to deliver':
          body = 'शुभ समाचार! आपका ऑर्डर #$ref ट्रायल / डिलीवरी के लिए तैयार है। कृपया हमारी दुकान पर पधारें!$signOff';
          break;
        case 'delivered':
          body = 'आपका ऑर्डर #$ref डिलीवर हो चुका है! आशा है आपको फिटिंग पसंद आएगी। फिर पधारें!$signOff';
          break;
        case 'cancelled':
          body = 'ऑर्डर #$ref का अपडेट: यह ऑर्डर रद्द कर दिया गया है। किसी भी जानकारी के लिए हमसे संपर्क करें।$signOff';
          break;
        default:
          body = 'ऑर्डर #$ref का अपडेट: स्थिति अब $status है।$signOff';
          break;
      }
      return appendUrl(body, 'बिल ऑनलाइन देखें');
    }

    if (lang == 'gu') {
      final greeting = trimmedName.isNotEmpty ? 'નમસ્તે $trimmedName,' : 'નમસ્તે!';
      String body;
      switch (normalizedStatus) {
        case 'incoming':
        case 'pending':
          body = '$greeting તમારો ઓર્ડર #$ref સફળતાપૂર્વક મળી ગયો છે અને બુક થઈ ગયો છે. અમને પસંદ કરવા બદલ આભાર!$signOff';
          break;
        case 'measuring':
          body = '$greeting ઓર્ડર #$ref નું માપ નોંધાઈ ગયું છે અને અમારા માસ્ટરજીને મોકલવામાં આવ્યું છે.$signOff';
          break;
        case 'cutting':
          body = 'ઓર્ડર #$ref અપડેટ: કાપડનું કટિંગ હાલ ચાલી રહ્યું છે.$signOff';
          break;
        case 'stitching':
          body = 'ઓર્ડર #$ref અપડેટ: તમારું વસ્ત્ર અમારા વર્કશોપમાં સિવાઈ રહ્યું છે.$signOff';
          break;
        case 'checking':
          body = 'ઓર્ડર #$ref અપડેટ: તમારું વસ્ત્ર અંતિમ ફિનિશિંગ અને ચેકિંગમાં છે.$signOff';
          break;
        case 'trial ready':
          body = '$greeting તમારો ઓર્ડર #$ref ટ્રાયલ માટે તૈયાર છે. કૃપા કરીને અનુકૂળ સમયે પધારો!$signOff';
          break;
        case 'ready':
        case 'ready to deliver':
          body = 'ખૂબ સરસ સમાચાર! તમારો ઓર્ડર #$ref ટ્રાયલ / ડિલિવરી માટે તૈયાર છે. કૃપા કરીને અમારી દુકાને પધારો!$signOff';
          break;
        case 'delivered':
          body = 'તમારો ઓર્ડર #$ref ડિલિવર થઈ ગયો છે! આશા છે કે તમને ફિટિંગ ગમશે. ફરી પધારજો!$signOff';
          break;
        case 'cancelled':
          body = 'ઓર્ડર #$ref અપડેટ: આ ઓર્ડર રદ કરવામાં આવ્યો છે. કોઈપણ પ્રશ્ન માટે અમારો સંપર્ક કરો.$signOff';
          break;
        default:
          body = 'ઓર્ડર #$ref અપડેટ: હાલની સ્થિતિ $status છે.$signOff';
          break;
      }
      return appendUrl(body, 'બિલ ઓનલાઈન જુઓ');
    }

    final greeting = trimmedName.isNotEmpty ? 'Namaste $trimmedName,' : 'Namaste!';
    String body;
    switch (normalizedStatus) {
      case 'incoming':
      case 'pending':
        body = '$greeting Your order #$ref has been received and booked successfully. Thank you for choosing us!$signOff';
        break;
      case 'measuring':
        body = '$greeting Your measurements for order #$ref have been recorded and sent to our masterji.$signOff';
        break;
      case 'cutting':
        body = 'Update on order #$ref: Fabric cutting is currently in progress.$signOff';
        break;
      case 'stitching':
        body = 'Update on order #$ref: Your garment is now being handcrafted in our workshop.$signOff';
        break;
      case 'checking':
        body = 'Update on order #$ref: Your garment has reached final finishing and quality inspection.$signOff';
        break;
      case 'trial ready':
        body = '$greeting Friendly update: your order #$ref is ready for trial. Please drop by when convenient!$signOff';
        break;
      case 'ready':
      case 'ready to deliver':
        body = 'Great news! Your order #$ref is ready for trial / pickup at our store. Please visit us!$signOff';
        break;
      case 'delivered':
        body = 'Your order #$ref has been delivered! We hope you love the fit. Please visit us again.$signOff';
        break;
      case 'cancelled':
        body = 'Update on order #$ref: This order has been cancelled. Please contact us if you have any questions.$signOff';
        break;
      default:
        body = 'Update on your order #$ref: Status is now $status.$signOff';
        break;
    }
    return appendUrl(body, 'View bill online');
  }

  /// Builds gentle payment reminder message in the requested language.
  static String buildPaymentReminderMessage({
    required String customerName,
    required String orderId,
    required double balanceAmount,
    String? shopName,
    String? invoiceUrl,
    String? invoiceNumber,
    String languageCode = 'en',
  }) {
    final lang = normalizeLanguageCode(languageCode);
    final formattedBalance = CurrencyUtils.formatINR(balanceAmount);
    final trimmedInvoice = invoiceNumber?.trim() ?? '';
    final trimmedShop = shopName?.trim() ?? '';
    final trimmedUrl = invoiceUrl?.trim() ?? '';
    final orderRef = formatOrderRef(orderId);

    if (lang == 'hi') {
      final ref = trimmedInvoice.isNotEmpty
          ? 'इनवॉइस $trimmedInvoice'
          : 'ऑर्डर #$orderRef';
      final shopClause = trimmedShop.isNotEmpty ? ' ($trimmedShop)' : '';
      final urlLine = trimmedUrl.isNotEmpty ? '\n\nबिल यहाँ देखें: $trimmedUrl' : '';
      final closing = trimmedShop.isNotEmpty ? 'धन्यवाद, $trimmedShop!' : 'धन्यवाद!';
      return 'नमस्ते $customerName, $ref$shopClause की बकाया राशि $formattedBalance के संबंध में यह एक विनम्र रिमाइंडर है। कृपया अपनी सुविधा अनुसार भुगतान करें।$urlLine\n\n$closing';
    }

    if (lang == 'gu') {
      final ref = trimmedInvoice.isNotEmpty
          ? 'ઇનવોઇસ $trimmedInvoice'
          : 'ઓર્ડર #$orderRef';
      final shopClause = trimmedShop.isNotEmpty ? ' ($trimmedShop)' : '';
      final urlLine = trimmedUrl.isNotEmpty ? '\n\nબિલ અહીં જુઓ: $trimmedUrl' : '';
      final closing = trimmedShop.isNotEmpty ? 'આભાર, $trimmedShop!' : 'આભાર!';
      return 'નમસ્તે $customerName, $ref$shopClause માટે તમારી બાકી રકમ $formattedBalance ની આ નમ્ર યાદ અપાવીએ છીએ. કૃપા કરીને તમારી અનુકૂળતાએ ચૂકવણી કરશો.$urlLine\n\n$closing';
    }

    final ref = trimmedInvoice.isNotEmpty
        ? 'invoice $trimmedInvoice'
        : 'Order #$orderRef';
    final shopClause = trimmedShop.isNotEmpty ? ' at $trimmedShop' : '';
    final urlLine = trimmedUrl.isNotEmpty ? '\n\nView bill: $trimmedUrl' : '';
    final closing = trimmedShop.isNotEmpty ? 'Thank you, $trimmedShop!' : 'Thank you!';

    return 'Namaste $customerName, this is a gentle reminder regarding your pending tailoring balance of $formattedBalance for $ref$shopClause. Kindly settle at your convenience.$urlLine\n\n$closing';
  }

  /// Builds detailed invoice share message in the requested language, omitting blank optional fields.
  static String buildInvoiceMessage({
    required String customerName,
    required String invoiceNumber,
    required String shopName,
    required double stitchingPrice,
    required double totalAmount,
    required double paidAmount,
    required double balanceAmount,
    String? materialBreakdown,
    String? gstin,
    String? upiId,
    String? invoiceUrl,
    String languageCode = 'en',
  }) {
    final lang = normalizeLanguageCode(languageCode);
    final buffer = StringBuffer();

    if (lang == 'hi') {
      buffer.writeln(
        'नमस्ते $customerName, यहाँ $shopName पर आपके सिलाई ऑर्डर का इनवॉइस $invoiceNumber है।',
      );
    } else if (lang == 'gu') {
      buffer.writeln(
        'નમસ્તે $customerName, અહીં $shopName તરફથી તમારા ઓર્ડરનું ઇનવોઇસ $invoiceNumber છે.',
      );
    } else {
      buffer.writeln(
        'Hello $customerName, here is the invoice $invoiceNumber for your tailoring order at $shopName.',
      );
    }

    if (gstin != null && gstin.trim().isNotEmpty) {
      buffer.writeln('GSTIN: ${gstin.trim()}');
    }
    if (upiId != null && upiId.trim().isNotEmpty) {
      buffer.writeln('UPI ID: ${upiId.trim()}');
    }

    buffer.writeln();
    if (lang == 'hi') {
      buffer.writeln('• सिलाई शुल्क: ${CurrencyUtils.formatINR(stitchingPrice)}');
      if (materialBreakdown != null && materialBreakdown.trim().isNotEmpty) {
        buffer.writeln(materialBreakdown.trim());
      }
      buffer.writeln('कुल बिल राशि: ${CurrencyUtils.formatINR(totalAmount)}');
      buffer.writeln('भुगतान किया: ${CurrencyUtils.formatINR(paidAmount)}');
      buffer.writeln('शेष राशि: ${CurrencyUtils.formatINR(balanceAmount)}');
      if (invoiceUrl != null && invoiceUrl.trim().isNotEmpty) {
        buffer.writeln();
        buffer.writeln('बिल ऑनलाइन देखें: ${invoiceUrl.trim()}');
      }
      buffer.writeln();
      buffer.write('$shopName चुनने के लिए धन्यवाद!');
    } else if (lang == 'gu') {
      buffer.writeln('• સિલાઈ ચાર્જ: ${CurrencyUtils.formatINR(stitchingPrice)}');
      if (materialBreakdown != null && materialBreakdown.trim().isNotEmpty) {
        buffer.writeln(materialBreakdown.trim());
      }
      buffer.writeln('કુલ બિલ રકમ: ${CurrencyUtils.formatINR(totalAmount)}');
      buffer.writeln('ચૂકવેલ: ${CurrencyUtils.formatINR(paidAmount)}');
      buffer.writeln('બાકી રકમ: ${CurrencyUtils.formatINR(balanceAmount)}');
      if (invoiceUrl != null && invoiceUrl.trim().isNotEmpty) {
        buffer.writeln();
        buffer.writeln('બિલ ઓનલાઈન જુઓ: ${invoiceUrl.trim()}');
      }
      buffer.writeln();
      buffer.write('$shopName પસંદ કરવા બદલ આભાર!');
    } else {
      buffer.writeln('• Stitching Service: ${CurrencyUtils.formatINR(stitchingPrice)}');
      if (materialBreakdown != null && materialBreakdown.trim().isNotEmpty) {
        buffer.writeln(materialBreakdown.trim());
      }
      buffer.writeln('Total Bill Amount: ${CurrencyUtils.formatINR(totalAmount)}');
      buffer.writeln('Paid: ${CurrencyUtils.formatINR(paidAmount)}');
      buffer.writeln('Balance Due: ${CurrencyUtils.formatINR(balanceAmount)}');
      if (invoiceUrl != null && invoiceUrl.trim().isNotEmpty) {
        buffer.writeln();
        buffer.writeln('View bill online: ${invoiceUrl.trim()}');
      }
      buffer.writeln();
      buffer.write('Thank you for choosing $shopName!');
    }

    return buffer.toString();
  }

  /// Sends tailored order lifecycle updates using canonical backend stages.
  Future<bool> sendOrderUpdate(
    String phoneNumber,
    String orderId,
    String status, {
    String? customerName,
    String? shopName,
    String? invoiceUrl,
    String languageCode = 'en',
  }) async {
    final message = buildOrderUpdateMessage(
      orderId,
      status,
      customerName: customerName,
      shopName: shopName,
      invoiceUrl: invoiceUrl,
      languageCode: languageCode,
    );
    return await openWhatsApp(phoneNumber: phoneNumber, message: message);
  }

  /// Sends friendly payment and Udhar reminders.
  Future<bool> sendPaymentReminder({
    required String phoneNumber,
    required String customerName,
    required String orderId,
    required double balanceAmount,
    String? shopName,
    String? invoiceUrl,
    String? invoiceNumber,
    String languageCode = 'en',
  }) async {
    final message = buildPaymentReminderMessage(
      customerName: customerName,
      orderId: orderId,
      balanceAmount: balanceAmount,
      shopName: shopName,
      invoiceUrl: invoiceUrl,
      invoiceNumber: invoiceNumber,
      languageCode: languageCode,
    );
    return await openWhatsApp(phoneNumber: phoneNumber, message: message);
  }

  /// Sends a formatted invoice summary over WhatsApp.
  Future<bool> sendInvoice({
    required String phoneNumber,
    required String customerName,
    required String invoiceNumber,
    required String shopName,
    required double stitchingPrice,
    required double totalAmount,
    required double paidAmount,
    required double balanceAmount,
    String? materialBreakdown,
    String? gstin,
    String? upiId,
    String? invoiceUrl,
    String languageCode = 'en',
  }) async {
    final message = buildInvoiceMessage(
      customerName: customerName,
      invoiceNumber: invoiceNumber,
      shopName: shopName,
      stitchingPrice: stitchingPrice,
      totalAmount: totalAmount,
      paidAmount: paidAmount,
      balanceAmount: balanceAmount,
      materialBreakdown: materialBreakdown,
      gstin: gstin,
      upiId: upiId,
      invoiceUrl: invoiceUrl,
      languageCode: languageCode,
    );
    return await openWhatsApp(phoneNumber: phoneNumber, message: message);
  }
}
