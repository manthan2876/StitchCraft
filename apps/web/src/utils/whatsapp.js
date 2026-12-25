import { formatCurrency } from './formatters.js';

/**
 * Normalizes a locale/language code to a supported WhatsApp template language (`en`, `hi`, `gu`).
 */
export const normalizeWhatsAppLanguage = (language) => {
  const code = String(language || 'en').trim().toLowerCase();
  if (code.startsWith('hi')) return 'hi';
  if (code.startsWith('gu')) return 'gu';
  return 'en';
};

/**
 * Normalizes a phone number into digits suitable for `https://wa.me/<phone>`.
 * Returns `null` when empty, shorter than 10 digits, or all zeros.
 */
export const formatWhatsAppPhone = (phone) => {
  if (!phone) return null;
  const digits = String(phone).replace(/\D/g, '');
  if (digits.length < 10 || /^0+$/.test(digits)) {
    return null;
  }
  if (digits.length === 10) {
    return `91${digits}`;
  }
  if (digits.length === 11 && digits.startsWith('0')) {
    return `91${digits.slice(1)}`;
  }
  return digits;
};

/**
 * Builds a `https://wa.me/<phone>` URL with an optional pre-filled message.
 * Returns `null` when the phone number is invalid.
 */
export const buildWhatsAppUrl = (phone, message = '') => {
  const formatted = formatWhatsAppPhone(phone);
  if (!formatted) return null;
  const trimmed = String(message ?? '').trim();
  if (!trimmed) {
    return `https://wa.me/${formatted}`;
  }
  return `https://wa.me/${formatted}?text=${encodeURIComponent(trimmed)}`;
};

/**
 * Opens WhatsApp Web/App safely in a new tab.
 * Returns `true` if a valid URL was opened, `false` otherwise.
 */
export const openWhatsApp = (phone, message = '') => {
  const url = buildWhatsAppUrl(phone, message);
  if (!url || typeof window === 'undefined') return false;
  window.open(url, '_blank', 'noopener,noreferrer');
  return true;
};

/**
 * Builds a greeting message in the requested language (`en`, `hi`, `gu`).
 */
export const buildGreetingMessage = ({
  customerName = 'Customer',
  language = 'en',
} = {}) => {
  const lang = normalizeWhatsAppLanguage(language);
  const name = String(customerName || '').trim();

  if (lang === 'hi') {
    return name
      ? `नमस्ते ${name}, आशा है आप कुशल मंगल होंगे!`
      : 'नमस्ते, आशा है आप कुशल मंगल होंगे!';
  }
  if (lang === 'gu') {
    return name
      ? `નમસ્તે ${name}, આશા છે કે તમે મજામાં હશો!`
      : 'નમસ્તે, આશા છે કે તમે મજામાં હશો!';
  }
  return name
    ? `Hello ${name}, hope you are doing well!`
    : 'Hello, hope you are doing well!';
};

/**
 * Builds a status-aware WhatsApp update message for an order in the requested language (`en`, `hi`, `gu`).
 */
export const buildOrderUpdateMessage = ({
  customerName = 'Customer',
  orderId = '',
  status = '',
  balanceAmount = 0,
  invoiceUrl = '',
  language = 'en',
} = {}) => {
  const lang = normalizeWhatsAppLanguage(language);
  const name = String(customerName || 'Customer').trim();
  const ref = String(orderId || '').trim();
  const normalizedStatus = String(status || '').trim().toLowerCase();
  const numericBalance = Number(balanceAmount) || 0;
  const trimmedUrl = String(invoiceUrl || '').trim();

  const appendExtras = (body, balanceLabel, urlLabel) => {
    const parts = [body];
    if (numericBalance > 0.01 && normalizedStatus !== 'cancelled') {
      parts.push(`${balanceLabel}: ${formatCurrency(numericBalance)}.`);
    }
    if (trimmedUrl) {
      parts.push(`${urlLabel}: ${trimmedUrl}`);
    }
    return parts.join('\n\n');
  };

  let body;
  if (lang === 'hi') {
    const orderLabel = ref ? `ऑर्डर #${ref}` : 'आपका सिलाई ऑर्डर';
    switch (normalizedStatus) {
      case 'pending':
      case 'incoming':
        body = `नमस्ते ${name}, आपका ${orderLabel} सफलतापूर्वक प्राप्त और बुक हो गया है। हमें चुनने के लिए धन्यवाद!`;
        break;
      case 'measuring':
        body = `नमस्ते ${name}, ${orderLabel} का माप दर्ज कर हमारे मास्टरजी को भेज दिया गया है।`;
        break;
      case 'cutting':
        body = `नमस्ते ${name}, ${orderLabel} का अपडेट: कपड़े की कटिंग चल रही है।`;
        break;
      case 'stitching':
        body = `नमस्ते ${name}, ${orderLabel} का अपडेट: आपका परिधान हमारे वर्कशॉप में सिला जा रहा है।`;
        break;
      case 'checking':
        body = `नमस्ते ${name}, ${orderLabel} का अपडेट: आपका परिधान अंतिम फिनिशिंग और गुणवत्ता जांच में है।`;
        break;
      case 'ready':
      case 'ready to deliver':
        body = `नमस्ते ${name}, शुभ समाचार! आपका ${orderLabel} ट्रायल / डिलीवरी के लिए तैयार है। कृपया हमारी दुकान पर पधारें!`;
        break;
      case 'delivered':
        body = `नमस्ते ${name}, आपका ${orderLabel} डिलीवर हो चुका है! आशा है आपको फिटिंग पसंद आएगी। फिर पधारें!`;
        break;
      case 'cancelled':
        body = `नमस्ते ${name}, ${orderLabel} का अपडेट: यह ऑर्डर रद्द कर दिया गया है। किसी भी जानकारी के लिए हमसे संपर्क करें।`;
        break;
      default:
        body = `नमस्ते ${name}, ${orderLabel} का अपडेट: स्थिति अब ${status || 'प्रगति में'} है।`;
        break;
    }
    return appendExtras(body, 'शेष राशि', 'बिल ऑनलाइन देखें');
  }

  if (lang === 'gu') {
    const orderLabel = ref ? `ઓર્ડર #${ref}` : 'તમારો સિલાઈ ઓર્ડર';
    switch (normalizedStatus) {
      case 'pending':
      case 'incoming':
        body = `નમસ્તે ${name}, તમારો ${orderLabel} સફળતાપૂર્વક મળી ગયો છે અને બુક થઈ ગયો છે. અમને પસંદ કરવા બદલ આભાર!`;
        break;
      case 'measuring':
        body = `નમસ્તે ${name}, ${orderLabel} નું માપ નોંધાઈ ગયું છે અને અમારા માસ્ટરજીને મોકલવામાં આવ્યું છે.`;
        break;
      case 'cutting':
        body = `નમસ્તે ${name}, ${orderLabel} અપડેટ: કાપડનું કટિંગ હાલ ચાલી રહ્યું છે.`;
        break;
      case 'stitching':
        body = `નમસ્તે ${name}, ${orderLabel} અપડેટ: તમારું વસ્ત્ર અમારા વર્કશોપમાં સિવાઈ રહ્યું છે.`;
        break;
      case 'checking':
        body = `નમસ્તે ${name}, ${orderLabel} અપડેટ: તમારું વસ્ત્ર અંતિમ ફિનિશિંગ અને ચેકિંગમાં છે.`;
        break;
      case 'ready':
      case 'ready to deliver':
        body = `નમસ્તે ${name}, ખૂબ સરસ સમાચાર! તમારો ${orderLabel} ટ્રાયલ / ડિલિવરી માટે તૈયાર છે. કૃપા કરીને અમારી દુકાને પધારો!`;
        break;
      case 'delivered':
        body = `નમસ્તે ${name}, તમારો ${orderLabel} ડિલિવર થઈ ગયો છે! આશા છે કે તમને ફિટિંગ ગમશે. ફરી પધારજો!`;
        break;
      case 'cancelled':
        body = `નમસ્તે ${name}, ${orderLabel} અપડેટ: આ ઓર્ડર રદ કરવામાં આવ્યો છે. કોઈપણ પ્રશ્ન માટે અમારો સંપર્ક કરો.`;
        break;
      default:
        body = `નમસ્તે ${name}, ${orderLabel} અપડેટ: હાલની સ્થિતિ ${status || 'પ્રગતિમાં'} છે.`;
        break;
    }
    return appendExtras(body, 'બાકી રકમ', 'બિલ ઓનલાઈન જુઓ');
  }

  const orderLabel = ref ? `order #${ref}` : 'your tailoring order';
  switch (normalizedStatus) {
    case 'pending':
    case 'incoming':
      body = `Namaste ${name}, your ${orderLabel} has been received and booked successfully. Thank you for choosing us!`;
      break;
    case 'measuring':
      body = `Namaste ${name}, your measurements for ${orderLabel} have been recorded and sent to our masterji.`;
      break;
    case 'cutting':
      body = `Namaste ${name}, update on ${orderLabel}: fabric cutting is currently in progress.`;
      break;
    case 'stitching':
      body = `Namaste ${name}, update on ${orderLabel}: your garment is now being handcrafted in our workshop.`;
      break;
    case 'checking':
      body = `Namaste ${name}, update on ${orderLabel}: your garment has reached final finishing and quality inspection.`;
      break;
    case 'ready':
    case 'ready to deliver':
      body = `Namaste ${name}, great news! Your ${orderLabel} is ready for trial / pickup at our store. Please visit us!`;
      break;
    case 'delivered':
      body = `Namaste ${name}, your ${orderLabel} has been delivered! We hope you love the fit. Please visit us again.`;
      break;
    case 'cancelled':
      body = `Namaste ${name}, update on ${orderLabel}: this order has been cancelled. Please contact us if you have any questions.`;
      break;
    default:
      body = `Namaste ${name}, update on ${orderLabel}: status is now ${status || 'in progress'}.`;
      break;
  }

  return appendExtras(body, 'Pending balance', 'View bill online');
};
