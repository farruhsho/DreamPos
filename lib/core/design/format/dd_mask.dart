// PII masks (ST-24, UI §8.11 / C.6). Shown without `customers.pii.view`,
// cashiers included; copy and export are unavailable in the masked state.
// Pure functions: no locale, no permissions (the caller decides).

/// The mask character (U+2022 BULLET).
const String ddMaskChar = '•';

/// Country codes kept visible by [ddMaskPhone], with the full digit count of
/// a number in that country. Only a code recognised here is shown: for any
/// other number the leading digits could be operator digits (ST-24).
const Map<String, int> _ddPhoneCountries = <String, int>{
  '998': 12, // Uzbekistan
  '996': 12, // Kyrgyzstan
  '7': 11, // Russia, Kazakhstan
};

/// Masks a phone number, keeping a known country code and the last two
/// digits; the operator code is never shown.
///
/// - Uzbek numbers (`998` + 9 digits, or 9 local digits):
///   `+998 •• ••• •• 67` (local: `•• ••• •• 67`).
/// - Other known country codes (996, 7): `+` + the code, the rest in groups
///   of three bullets, then the last two digits: `+7 ••• ••• •• 67`.
/// - Any other number: bullets in groups of three, then the last two digits.
/// - No digits: empty string.
String ddMaskPhone(String raw) {
  final digits = raw.replaceAll(RegExp(r'\D'), '');
  if (digits.isEmpty) return '';
  const b = ddMaskChar;
  if (digits.length <= 2) return b * 2;
  final last2 = digits.substring(digits.length - 2);
  if (digits.length == 12 && digits.startsWith('998')) {
    return '+998 ${b * 2} ${b * 3} ${b * 2} $last2';
  }
  if (digits.length == 9) return '${b * 2} ${b * 3} ${b * 2} $last2';
  String code = '';
  for (final MapEntry<String, int> e in _ddPhoneCountries.entries) {
    if (digits.length == e.value && digits.startsWith(e.key)) code = e.key;
  }
  final head = code.isEmpty ? '' : '+$code ';
  final hidden = digits.length - 2 - code.length;
  final groups = <String>[];
  for (var left = hidden; left > 0; left -= 3) {
    groups.add(b * (left >= 3 ? 3 : left));
  }
  return '$head${groups.join(' ')} $last2';
}

/// Masks an e-mail address: first character of the local part, the
/// top-level domain, bullets elsewhere: `a•••@•••.uz`.
///
/// Without `@` the whole value is hidden (`•••`); a domain without a dot
/// becomes `•••`.
String ddMaskEmail(String raw) {
  final v = raw.trim();
  const b3 = '$ddMaskChar$ddMaskChar$ddMaskChar';
  final at = v.lastIndexOf('@');
  if (at <= 0) return b3;
  final local = v.substring(0, at);
  final domain = v.substring(at + 1);
  final dot = domain.lastIndexOf('.');
  final tld = dot >= 0 && dot < domain.length - 1 ? domain.substring(dot) : '';
  return '${local.substring(0, 1)}$b3@$b3$tld';
}
