class PhoneNumberUtils {
  static String? normalizePhMobile(String raw) {
    var digits = raw.replaceAll(RegExp(r'\D'), '');
    if (digits.startsWith('63')) digits = digits.substring(2);
    if (digits.startsWith('0')) digits = digits.substring(1);
    return RegExp(r'^9\d{9}$').hasMatch(digits) ? '+63$digits' : null;
  }
}
