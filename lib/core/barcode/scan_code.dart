/// Scanned-code normalisation (pure Dart, no Flutter).
///
/// The same product can arrive in several spellings depending on the
/// scanner (plan_final G10):
///
/// - the phone camera (ML Kit) reports UPC-A as 12 digits, while most HID
///   scanners send it as EAN-13 with a leading `0` (and the catalog may hold
///   either);
/// - GS1 DataMatrix marking codes (Uzbek «Asl belgisi», Russian «Честный
///   знак») carry `01<GTIN-14>21<serial>…`, optionally behind a symbology
///   identifier (`]d2`, `]Q3`, `]C1`) or an FNC1/GS character;
/// - a GTIN-14 of a retail item is the EAN-13 (or EAN-8) with leading zeros;
/// - a GS1 Digital Link QR (`https://…/01/<GTIN-14>/21/…`) carries the GTIN
///   in its path.
///
/// [scanCodeCandidates] lists the spellings to try, the raw (trimmed) code
/// first, so an exact match always wins and existing lookups do not change.
library;

/// Group separator (FNC1 in GS1 element strings as ML Kit returns them).
const String _gs = '\u001d';

final RegExp _digits = RegExp(r'^\d+$');
final RegExp _symbologyId = RegExp(r'^\][A-Za-z][0-9]');
final RegExp _digitalLink = RegExp(r'/01/(\d{14})(?:[/?#]|$)');

/// The spellings of [raw] to look up, most specific first, without
/// duplicates. Empty for a blank code.
List<String> scanCodeCandidates(String raw) {
  final out = <String>[];
  void add(String s) {
    if (s.isNotEmpty && !out.contains(s)) out.add(s);
  }

  final trimmed = raw.trim();
  if (trimmed.isEmpty) return out;
  add(trimmed);

  var code = trimmed;
  if (_symbologyId.hasMatch(code)) code = code.substring(3);
  while (code.startsWith(_gs)) {
    code = code.substring(1);
  }
  code = code.trim();
  add(code);

  final gtin = gs1Gtin(code);
  if (gtin != null) {
    for (final v in _gtinVariants(gtin)) {
      add(v);
    }
  } else if (_digits.hasMatch(code)) {
    for (final v in _gtinVariants(code)) {
      add(v);
    }
  }
  return out;
}

/// GTIN-14 of a GS1 element string that starts with AI 01
/// (`01` + 14 digits), or of a GS1 Digital Link URL; null otherwise.
String? gs1Gtin(String code) {
  var c = code;
  if (_symbologyId.hasMatch(c)) c = c.substring(3);
  while (c.startsWith(_gs)) {
    c = c.substring(1);
  }
  if (c.length >= 16 && c.startsWith('01')) {
    final g = c.substring(2, 16);
    // A plain 16-digit number is not a GS1 string: AI 01 must be followed
    // by more AIs (21 serial, 17 expiry …) or by a separator.
    final rest = c.substring(16);
    if (_digits.hasMatch(g) && rest.isNotEmpty) return g;
  }
  final m = _digitalLink.firstMatch(c);
  return m?.group(1);
}

/// Equivalent retail spellings of a numeric GTIN: GTIN-14 -> EAN-13 (one
/// leading 0) -> UPC-A (two leading 0) and EAN-8 (six leading 0); a 12-digit
/// UPC-A -> EAN-13 with a leading 0; an EAN-13 with a leading 0 -> UPC-A.
List<String> _gtinVariants(String d) {
  final out = <String>[d];
  var s = d;
  if (s.length == 14) {
    if (s.startsWith('000000')) out.add(s.substring(6)); // EAN-8
    if (s.startsWith('0')) {
      s = s.substring(1);
      out.add(s);
    }
  }
  if (s.length == 13 && s.startsWith('0')) {
    out.add(s.substring(1)); // UPC-A
  } else if (s.length == 12) {
    out.add('0$s'); // EAN-13
  }
  return out;
}
