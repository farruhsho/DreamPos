// IMEI numbers: input check and the deterministic ids of the IMEI tables
// (pure functions; storage and status rules: lib/core/db/imei_state.dart).
//
//  * An IMEI is 15 digits whose last digit is the Luhn check digit (DB
//    §3.4.6, INVENTORY_LOGIC §4.2; error `imei_invalid`). Spaces, dashes,
//    dots and slashes a box label or a person adds are dropped; any other
//    character makes it invalid. A 16-digit IMEISV (IMEI + software version,
//    no check digit) is refused with its own text. IMEI 2 (dual SIM) is
//    optional and may not equal IMEI 1.
//  * Stored and keyed as the 15 digits: `serial_no` = `serial_key` = digits
//    (main's norm() of a checked IMEI is the same string).
//  * Unit id = main's naturalId('serial', [product_id, serial_key]), so two
//    registers recording one phone offline write one row and the id carries
//    over to v8 `serial_units` unchanged.
//  * Event id = UUIDv5('imei_event:<doc_type>:<doc_line_id>:<unit_id>:<kind>'):
//    one document posted on two registers offline gives one event.
import '../../../../core/ids/effect_key.dart' show naturalId, uuid5Of;
import '../../../../core/registries/error_codes.g.dart';
import '../../../../domain/errors.dart';
import '../../../../l10n/l10n.dart';

/// Why an input is not an IMEI.
enum ImeiProblem {
  /// Nothing but separators.
  empty,

  /// Not 15 digits, a character other than a digit or separator, or a
  /// wrong check digit.
  invalid,

  /// 16 digits: an IMEISV (IMEI + software version) instead of the IMEI.
  imeisv,
}

abstract final class ImeiNumber {
  /// Number of digits of an IMEI.
  static const length = 15;

  static final _separators = RegExp(r'[\s\-./]');
  static final _digits = RegExp(r'^\d+$');

  /// [raw] without separators (spaces, `-`, `.`, `/`); may still contain
  /// other characters.
  static String strip(String raw) => raw.replaceAll(_separators, '');

  /// True when the last digit of [digits] is the Luhn check digit of the
  /// others.
  static bool luhnValid(String digits) {
    if (digits.isEmpty || !_digits.hasMatch(digits)) return false;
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

  /// The problem of [raw] as an IMEI, null when it is one.
  static ImeiProblem? problemOf(String raw) {
    final s = strip(raw);
    if (s.isEmpty) return ImeiProblem.empty;
    if (!_digits.hasMatch(s)) return ImeiProblem.invalid;
    if (s.length == 16) return ImeiProblem.imeisv;
    if (s.length != length || !luhnValid(s)) return ImeiProblem.invalid;
    return null;
  }

  /// True when [raw] is an IMEI.
  static bool isValid(String raw) => problemOf(raw) == null;

  /// The 15 digits of [raw]; throws `BusinessException` (`imei_invalid`)
  /// when it is not an IMEI.
  static String parse(String raw) {
    final p = problemOf(raw);
    if (p == null) return strip(raw);
    final shown = strip(raw).isEmpty ? raw.trim() : strip(raw);
    throw BusinessException(
        p == ImeiProblem.imeisv ? L.current.errImeiSv(shown) : L.current.errImeiInvalid(shown),
        code: ErrorCodes.imeiInvalid);
  }

  /// IMEI 1 and the optional IMEI 2 of one phone, checked: both valid, and
  /// IMEI 2 not equal to IMEI 1. A blank IMEI 2 is none.
  static ImeiPair parsePair(String imei1, [String? imei2]) {
    final a = parse(imei1);
    final raw2 = imei2 == null ? '' : strip(imei2);
    if (raw2.isEmpty) return ImeiPair(a);
    final b = parse(imei2!);
    if (b == a) throw BusinessException(L.current.errImeiSame, code: ErrorCodes.imeiInvalid);
    return ImeiPair(a, b);
  }

  /// [fourteen] digits (an IMEI without its check digit) with the Luhn
  /// check digit added.
  static String withCheckDigit(String fourteen) {
    var sum = 0;
    for (var i = 0; i < fourteen.length; i++) {
      var d = fourteen.codeUnitAt(fourteen.length - 1 - i) - 0x30;
      if (i.isEven) {
        d *= 2;
        if (d > 9) d -= 9;
      }
      sum += d;
    }
    return '$fourteen${(10 - sum % 10) % 10}';
  }

  /// The IMEI a lookup input may stand for besides itself: 14 digits (an
  /// IMEI printed without its check digit) → with it; 16 digits (an IMEISV:
  /// the IMEI's first 14 digits + a software version) → those 14 with the
  /// check digit. Null for anything else.
  static String? lookupImeiOf(String raw) {
    final s = strip(raw);
    if (!_digits.hasMatch(s) || (s.length != 14 && s.length != 16)) return null;
    return withCheckDigit(s.substring(0, 14));
  }

  /// The last [n] digits of an IMEI typed partly (for the «last digits»
  /// search): digits only, 4..14 of them, else null.
  static String? suffixQuery(String raw, {int min = 4}) {
    final s = strip(raw);
    if (!_digits.hasMatch(s) || s.length < min || s.length >= length) return null;
    return s;
  }
}

/// One phone's numbers (digits only).
class ImeiPair {
  const ImeiPair(this.imei1, [this.imei2]);
  final String imei1;
  final String? imei2;

  /// Both numbers (IMEI 2 when set).
  List<String> get keys => [imei1, ?imei2];

  @override
  bool operator ==(Object other) => other is ImeiPair && other.imei1 == imei1 && other.imei2 == imei2;

  @override
  int get hashCode => Object.hash(imei1, imei2);

  @override
  String toString() => imei2 == null ? imei1 : '$imei1/$imei2';
}

/// Id of the IMEI unit [serialKey] of [productId]: main's
/// `naturalId('serial', [product_id, serial_key])`.
String imeiUnitId(String productId, String serialKey) => naturalId('serial', [productId, serialKey]);

/// Id of the event [kind] of unit [unitId] on document line [docLineId] of
/// a [docType] document.
String imeiEventId(String docType, String docLineId, String unitId, String kind) =>
    uuid5Of('imei_event:$docType:$docLineId:$unitId:$kind');
