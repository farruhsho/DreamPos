/// Business rule violation with a user-facing message in the UI language
/// (built with `L.current`, see docs/L10N.md).
class BusinessException implements Exception {
  BusinessException(this.message, {this.code, this.details = const {}});
  final String message;
  final String? code;

  /// Data of the refusal for the caller (e.g. `limit` of `limit_exceeded`).
  final Map<String, Object?> details;
  @override
  String toString() => message;
}
