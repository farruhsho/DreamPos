// Flutter-free text helpers (error text, plurals, dates), shared by the UI
// and by module domain/application/data code (SA §2.2: those layers may not
// import lib/core/widgets). Re-exported from lib/core/widgets/widgets.dart.
import '../domain/errors.dart';
import '../l10n/l10n.dart';

String errorText(Object e) {
  if (e is BusinessException) return e.message;
  final s = e.toString();
  if (s.contains('UNIQUE constraint failed')) {
    final l = L.current;
    if (s.contains('barcode')) return l.coreDuplicateBarcode;
    if (s.contains('card_number')) return l.coreDuplicateCard;
    if (s.contains('code')) return l.coreDuplicateCode;
    return l.coreDuplicateRecord;
  }
  return s.replaceFirst('Exception: ', '');
}

/// Russian plural: pluralRu(5, 'товар', 'товара', 'товаров') -> 'товаров'.
///
/// Deprecated for UI text: use ICU plural keys instead, e.g.
/// `context.l10n.commonReceiptsCount(n)` (-> «5 чеков» / «5 ta chek» / «5 receipts»).
/// Kept for existing callers and tests until every module is migrated.
String pluralRu(int n, String one, String few, String many) {
  final m10 = n.abs() % 10, m100 = n.abs() % 100;
  if (m10 == 1 && m100 != 11) return one;
  if (m10 >= 2 && m10 <= 4 && (m100 < 12 || m100 > 14)) return few;
  return many;
}

String formatDate(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';
String formatDateTime(DateTime d) =>
    '${formatDate(d)} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
String formatTime(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
