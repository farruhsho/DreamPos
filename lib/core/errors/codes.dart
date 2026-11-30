// Error codes (DEVELOPMENT_ROADMAP §3.1 row 2): the generated registry of
// DATABASE_SCHEMA §1.17 + BUSINESS_LOGIC §0.7 and the helper that maps any
// code v7 emits to its registry key.
import '../registries/error_codes.g.dart';

export '../registries/error_codes.g.dart';

/// Registry key of a `BusinessException.code`, or null for null/unknown codes.
///
/// Keys map to themselves; legacy codes to the key they stand for at their v7
/// sites ([LegacyErrorCodes.canonical]); synonyms of BL §0.7.4 to their key.
/// Legacy wins over a synonym of the same spelling: `shift` is emitted by v7
/// only at the supplier cash payment (shift_required), while the BL synonym
/// `shift` (shift_register) is never emitted.
String? errorKeyOf(String? code) {
  if (code == null) return null;
  if (ErrorCodes.all.contains(code)) return code;
  return LegacyErrorCodes.canonical[code] ?? ErrorCodes.synonyms[code];
}
