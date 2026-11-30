// Support line under an error message (ST-23, UI §10.7 / C.5):
//   Код {ERR-Mxx-nnn} · {key} · запрос {request_id} · {время}
// e.g. «Код ERR-M19-202 · license_suspended · 27 нояб. 2026, 14:05».
// Shown in `caption`, `text-tertiary`. The request part only for errors
// returned by the cloud. No HTTP status or stack trace here: those go only
// to «Скопировать диагностику».
//
// The words («Код», «запрос») and the formatted time come in as parameters
// (lib/core/design has no l10n); see `designErrCodeWord` /
// `designErrRequestWord` in lib/l10n/src/design.

/// Separator between parts of the support line (U+00B7 with spaces).
const String ddSupportSeparator = ' · ';

final RegExp _errorCodeRe = RegExp(r'^ERR[-‑]M\d{2}[-‑]\d{3}$');

/// Whether [code] has the `ERR-Mxx-nnn` shape (ASCII or non-breaking hyphens).
bool ddIsErrorCode(String code) => _errorCodeRe.hasMatch(code);

/// Builds the one-line support reference.
///
/// - [codeWord]: localized «Код», prefixed to [code].
/// - [key]: machine error key (`license_suspended`), shown as is.
/// - [requestWord] + [requestId]: only for cloud errors; the part is
///   omitted when [requestId] is null or empty.
/// - [time]: already formatted in the branch time zone.
///
/// Empty or null optional parts are skipped, so the line never has a
/// dangling separator.
String ddSupportLine({
  required String codeWord,
  required String code,
  String? key,
  String? requestWord,
  String? requestId,
  String? time,
}) {
  final parts = <String>[
    '$codeWord $code',
    if (key != null && key.isNotEmpty) key,
    if (requestId != null && requestId.isNotEmpty)
      requestWord == null || requestWord.isEmpty ? requestId : '$requestWord $requestId',
    if (time != null && time.isNotEmpty) time,
  ];
  return parts.join(ddSupportSeparator);
}
