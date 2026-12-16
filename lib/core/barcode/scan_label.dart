/// Several codes read at once: a phone box label (pure Dart, no Flutter).
///
/// A smartphone box carries, a few centimetres apart, the product barcode
/// (EAN-13 / UPC), IMEI 1 and IMEI 2 (15 digits, Luhn, Code 128, usually
/// with the same TAC and often consecutive), the S/N (letters and digits)
/// and sometimes model codes. A camera sees several of them at once; a USB
/// scanner's beam hits the neighbour. Every code is classified
/// ([classifyScanCode]) and the screen says what it expects ([ScanExpect]):
/// [pickScanCodes] takes the one code that fits, the whole phone (both
/// IMEIs and the product code: «Коробка целиком»), or asks the user to tap
/// one (docs/MOBILE.md, «Сканер: несколько кодов в кадре»).
library;

import 'scan_code.dart' show gs1Gtin;

/// What the screen that opened the scanner wants.
enum ScanExpect {
  /// Any code (a barcode field, a lookup by any code).
  any,

  /// A product: its barcode (EAN / UPC / a code of the catalog). The IMEI
  /// of a phone in stock stands for its product (the caller resolves it).
  product,

  /// A phone's IMEI (one phone: IMEI 1 and IMEI 2 of one label together).
  imei,

  /// A product's own barcode to write into its card: an IMEI (or the MEID
  /// next to it) is never taken — one phone's number is not a product code.
  barcode,
}

/// What a code looks like.
enum ScanCodeKind {
  /// EAN-13 / EAN-8 / UPC-A / GTIN-14 with a valid check digit, a GS1
  /// marking code, or a code the catalog knows.
  product,

  /// 15 digits with the Luhn check digit.
  imei,

  /// Letters and digits (a serial number «S/N», a model code).
  serial,

  /// Anything else (digits of another length, a QR text…).
  other,
}

final RegExp _separators = RegExp(r'[\s\-./]');
final RegExp _digitsOnly = RegExp(r'^\d+$');
final RegExp _alnum = RegExp(r'^[A-Za-z0-9]+$');
final RegExp _letter = RegExp(r'[A-Za-z]');
final RegExp _digit = RegExp(r'\d');

/// [raw] without the separators a label or a person adds (spaces, `-`, `.`,
/// `/`), as the IMEI check reads it.
String scanCodeDigits(String raw) => raw.replaceAll(_separators, '');

/// True when the last digit of [digits] is the GS1 check digit (EAN-8,
/// UPC-A, EAN-13, GTIN-14).
bool gs1CheckDigitValid(String digits) {
  if (!_digitsOnly.hasMatch(digits) || digits.length < 2) return false;
  var sum = 0;
  // from the right, the digit before the check digit weighs 3
  for (var i = 1; i < digits.length; i++) {
    final d = digits.codeUnitAt(digits.length - 1 - i) - 0x30;
    sum += i.isOdd ? d * 3 : d;
  }
  return (10 - sum % 10) % 10 == digits.codeUnitAt(digits.length - 1) - 0x30;
}

/// A retail product barcode: EAN-8, UPC-A, EAN-13 or GTIN-14 with a valid
/// check digit, or a GS1 marking code / Digital Link carrying a GTIN.
bool isProductBarcode(String raw) {
  final s = raw.trim();
  if (_digitsOnly.hasMatch(s)) {
    return (s.length == 8 || s.length == 12 || s.length == 13 || s.length == 14) && gs1CheckDigitValid(s);
  }
  return gs1Gtin(s) != null;
}

/// True when [digits] pass the Luhn check.
bool _luhn(String digits) {
  var sum = 0;
  for (var i = 0; i < digits.length; i++) {
    var d = digits.codeUnitAt(digits.length - 1 - i) - 0x30;
    if (i.isOdd) {
      d *= 2;
      if (d > 9) d -= 9;
    }
    sum += d;
  }
  return sum % 10 == 0;
}

/// The 15 digits of [raw] when it is an IMEI (separators dropped), else
/// null. The same rule as the IMEI screens (`ImeiNumber.isValid`).
String? imeiDigitsOf(String raw) {
  final s = scanCodeDigits(raw);
  return s.length == 15 && _digitsOnly.hasMatch(s) && _luhn(s) ? s : null;
}

/// Looks like a serial number: letters and digits, 6..24 characters.
bool looksLikeSerial(String raw) {
  final s = raw.trim();
  return s.length >= 6 && s.length <= 24 && _alnum.hasMatch(s) && _letter.hasMatch(s) && _digit.hasMatch(s);
}

/// What [raw] looks like; [known]: the catalog has a product with this code
/// (a product code even when it is not an EAN). An IMEI stays an IMEI.
ScanCodeKind classifyScanCode(String raw, {bool known = false}) {
  if (imeiDigitsOf(raw) != null) return ScanCodeKind.imei;
  if (known || isProductBarcode(raw)) return ScanCodeKind.product;
  if (looksLikeSerial(raw)) return ScanCodeKind.serial;
  return ScanCodeKind.other;
}

/// Two IMEIs of one dual-SIM phone as a label shows them: different, with
/// the same TAC (the first 8 digits: the model).
bool sameImeiPhone(String a, String b) => a != b && a.length == 15 && b.length == 15 && a.substring(0, 8) == b.substring(0, 8);

/// The MEID of a CDMA-capable phone as its box prints it next to the IMEI:
/// the first 14 digits of IMEI 1 (no check digit). Its 14 digits may pass
/// the GTIN-14 check by chance — it is never a product code.
bool isMeidOf(String code, Iterable<String> imeis) {
  final c = code.trim();
  if (c.length != 14 || !_digitsOnly.hasMatch(c)) return false;
  return imeis.any((i) => (imeiDigitsOf(i) ?? '').startsWith(c));
}

/// The product codes among [codes] (each trimmed, once): not an IMEI, not
/// the MEID of an IMEI in view, and an EAN / UPC / GTIN or a code the
/// catalog knows ([known]).
List<String> _productCodes(List<String> codes, Set<String> known) {
  final imeis = [for (final c in codes) ?imeiDigitsOf(c)];
  return [
    for (final c in codes)
      if (imeiDigitsOf(c) == null &&
          (known.contains(c) || (isProductBarcode(c) && !isMeidOf(c, imeis))))
        c,
  ];
}

/// Two IMEIs with the same TAC whose numbers (without the check digit)
/// follow each other: IMEI 1 and IMEI 2 of one phone as most makers number
/// them (two phones of one batch differ by 2 and more).
bool consecutiveImeis(String a, String b) {
  if (!sameImeiPhone(a, b)) return false;
  final x = int.tryParse(a.substring(8, 14));
  final y = int.tryParse(b.substring(8, 14));
  return x != null && y != null && (x - y).abs() == 1;
}

/// The two IMEIs of one phone in their usual order (the smaller number is
/// IMEI 1).
(String, String) orderImeiPair(String a, String b) => a.compareTo(b) <= 0 ? (a, b) : (b, a);

/// What was read at once, ready for the screen: [primary] is the code the
/// screen handles (a screen that knows only single codes takes it alone);
/// [products] the product codes seen with it, [imeis] the phone's IMEIs (1
/// or 2, IMEI 1 first; empty when the IMEIs in view belong to several
/// phones), [codes] every code in view.
class ScanLabel {
  const ScanLabel._(this.primary, this.codes, this.products, this.imeis, {this.seenBefore = const {}});

  /// One code (a USB scanner, a typed code, a frame with one code).
  factory ScanLabel.single(String code, {bool known = false}) {
    final c = code.trim();
    final imei = imeiDigitsOf(c);
    return ScanLabel._(c, [c], [if (imei == null && (known || isProductBarcode(c))) c], [?imei]);
  }

  /// Builds the label of [codes] seen together, around [primary].
  factory ScanLabel.of(String primary, Iterable<String> codes, {Set<String> known = const {}}) {
    final all = <String>[];
    for (final c in [primary, ...codes]) {
      final t = c.trim();
      if (t.isNotEmpty && !all.contains(t)) all.add(t);
    }
    final p = primary.trim();
    final products = _productCodes(all, known);
    final imeis = _phoneImeis(all, around: imeiDigitsOf(p));
    return ScanLabel._(p, List.unmodifiable(all), List.unmodifiable(products), List.unmodifiable(imeis));
  }

  /// The camera read this label again with more of it in view (the box's
  /// barcode first, its IMEIs a moment later): [seenBefore] are its codes
  /// handled already. A screen that counts or adds a unit per label adds
  /// none for it — it only completes the unit handled before.
  ScanLabel completing(Set<String> seenBefore) =>
      ScanLabel._(primary, codes, products, imeis, seenBefore: Set.unmodifiable(seenBefore));

  final String primary;
  final List<String> codes;
  final List<String> products;
  final List<String> imeis;

  /// Codes of this label the camera handled a moment ago (see
  /// [completing]); empty for a new label.
  final Set<String> seenBefore;

  /// Part of this label was handled a moment ago: it completes that scan.
  bool get completes => seenBefore.isNotEmpty;

  /// [primary] itself was handled a moment ago: a screen that takes only
  /// the code has nothing new to do.
  bool get repeatsPrimary => seenBefore.contains(primary);

  /// The two [imeis] surely belong to one phone (their numbers follow each
  /// other). False for two numbers of the same model that do not: they may
  /// be IMEI 1 and IMEI 2 of a maker that numbers them apart, or the IMEIs
  /// of two boxes side by side — a screen that records the pair asks.
  bool get imeisSure => imeis.length < 2 || consecutiveImeis(imeis[0], imeis[1]);

  /// The product code of the label (null: none, or several).
  String? get product => products.length == 1 ? products.single : null;

  /// Codes that are neither a product code nor an IMEI (S/N, model…).
  List<String> get others => [
        for (final c in codes)
          if (!products.contains(c) && imeiDigitsOf(c) == null) c,
      ];

  /// More than one code was read at once.
  bool get isLabel => codes.length > 1;

  @override
  String toString() => 'ScanLabel($primary; products=$products imeis=$imeis codes=$codes)';
}

/// The IMEIs of one phone among [codes]: one IMEI alone; two with the same
/// TAC (IMEI 1 first); [around] (a chosen IMEI) and its one partner. Empty
/// when the IMEIs belong to several phones.
List<String> _phoneImeis(List<String> codes, {String? around}) {
  final imeis = <String>[];
  for (final c in codes) {
    final d = imeiDigitsOf(c);
    if (d != null && !imeis.contains(d)) imeis.add(d);
  }
  if (around != null) {
    final same = imeis.where((x) => sameImeiPhone(x, around)).toList();
    // the one partner: the only one with its TAC, else the consecutive one
    final partner = same.length == 1 ? same.single : same.where((x) => consecutiveImeis(x, around)).singleOrNull;
    if (partner == null) return [around];
    final (a, b) = orderImeiPair(around, partner);
    return [a, b];
  }
  if (imeis.length == 1) return imeis;
  if (imeis.length == 2 && sameImeiPhone(imeis[0], imeis[1])) {
    final (a, b) = orderImeiPair(imeis[0], imeis[1]);
    return [a, b];
  }
  return const [];
}

/// What to do with the codes of one camera frame.
sealed class ScanPick {
  const ScanPick();
}

/// Nothing to take.
class ScanPickNone extends ScanPick {
  const ScanPickNone();
}

/// Several codes, no IMEI among them, where an IMEI is expected: the page
/// says to point at the IMEI.
class ScanPickNoImei extends ScanPick {
  const ScanPickNoImei();
}

/// Only IMEIs where a product's own barcode is expected
/// ([ScanExpect.barcode]): the page says to point at the product barcode.
class ScanPickNoProduct extends ScanPick {
  const ScanPickNoProduct();
}

/// Take this.
class ScanPickOne extends ScanPick {
  const ScanPickOne(this.label);
  final ScanLabel label;
}

/// Several codes fit: the user taps one of [codes].
class ScanPickChoose extends ScanPick {
  const ScanPickChoose(this.codes);
  final List<String> codes;
}

/// The decision for the [seen] codes of one frame (each once, trimmed),
/// given what the screen [expect]s; [known]: codes the catalog has.
///
///  * one code: taken, whatever it is (the screen explains a wrong one);
///  * [ScanExpect.product]: the one product code (with the label's IMEIs);
///    none — the IMEIs of one phone (the screen finds its product); several
///    product codes, or IMEIs of several phones, or only unknown codes —
///    the user chooses;
///  * [ScanExpect.imei]: the IMEIs of one phone (IMEI 1 and 2, with the
///    product code); IMEIs of several phones — the user chooses; no IMEI —
///    [ScanPickNoImei];
///  * [ScanExpect.barcode]: the one product code (never an IMEI or a
///    MEID); several codes — the user chooses; only IMEIs —
///    [ScanPickNoProduct];
///  * [ScanExpect.any]: the user chooses.
ScanPick pickScanCodes(List<String> seen, ScanExpect expect, {Set<String> known = const {}}) {
  final codes = <String>[];
  for (final c in seen) {
    final t = c.trim();
    if (t.isNotEmpty && !codes.contains(t)) codes.add(t);
  }
  if (codes.isEmpty) return const ScanPickNone();
  if (codes.length == 1 && expect == ScanExpect.barcode && imeiDigitsOf(codes.single) != null) {
    return const ScanPickNoProduct();
  }
  if (codes.length == 1) return ScanPickOne(ScanLabel.of(codes.single, codes, known: known));
  final imeis = [for (final c in codes) if (imeiDigitsOf(c) != null) c];
  final products = _productCodes(codes, known);
  if (expect == ScanExpect.barcode) {
    // never a phone's number: a product code, else any other code to tap
    final rest = [for (final c in codes) if (imeiDigitsOf(c) == null && !isMeidOf(c, imeis)) c];
    if (products.length == 1) return ScanPickOne(ScanLabel.single(products.single, known: true));
    if (products.length > 1) return ScanPickChoose(products);
    if (rest.length == 1) return ScanPickOne(ScanLabel.single(rest.single, known: known.contains(rest.single)));
    if (rest.isNotEmpty) return ScanPickChoose(rest);
    return const ScanPickNoProduct();
  }
  final phone = _phoneImeis(imeis);
  ScanPick phonePick() {
    // the IMEI 1 of the phone (its code as read: the label keeps the digits)
    final first = imeis.firstWhere((c) => imeiDigitsOf(c) == phone.first);
    return ScanPickOne(ScanLabel.of(first, codes, known: known));
  }

  switch (expect) {
    case ScanExpect.any:
      return ScanPickChoose(codes);
    case ScanExpect.product:
      if (products.length == 1) return ScanPickOne(ScanLabel.of(products.single, codes, known: known));
      if (products.length > 1) return ScanPickChoose(products);
      if (phone.isNotEmpty) return phonePick();
      if (imeis.isNotEmpty) return ScanPickChoose(imeis);
      return ScanPickChoose(codes);
    case ScanExpect.imei:
      if (phone.isNotEmpty) return phonePick();
      if (imeis.isNotEmpty) return ScanPickChoose(imeis);
      return const ScanPickNoImei();
    case ScanExpect.barcode:
      throw StateError('handled above');
  }
}

/// The label of a code the user chose among [seen] (its IMEI partner and
/// the product code come along when they are unambiguous).
ScanLabel chosenScanLabel(String chosen, List<String> seen, {Set<String> known = const {}}) {
  final c = chosen.trim();
  if (imeiDigitsOf(c) == null) return ScanLabel.single(c, known: known.contains(c));
  return ScanLabel.of(c, seen, known: known);
}
