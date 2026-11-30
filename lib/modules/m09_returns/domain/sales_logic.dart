// Pure logic of the receipts module: filters, statuses, return preview and
// void eligibility. Mirrors the rules of SaleService so the UI can show the
// exact numbers/answers before calling the service.

import '../../../core/db/database.dart';
import '../../../core/money.dart';
import '../../../core/design/design.dart';
import '../../../l10n/l10n.dart';

// ------------------------------------------------------------------ statuses

const saleStatuses = ['completed', 'partially_returned', 'returned', 'voided'];

String saleStatusLabel(String s, [AppLocalizations? loc]) {
  final l = loc ?? L.current;
  return switch (s) {
    'completed' => l.salesStatusCompleted,
    'partially_returned' => l.salesStatusPartial,
    'returned' => l.salesStatusReturned,
    'voided' => l.commonVoided,
    'held' => l.salesStatusHeld,
    _ => s,
  };
}

/// Dream UI tone of a receipt status (POS-60): completed success, partial
/// return warning, fully returned info, voided neutral.
DdTone saleStatusTone(String s) => switch (s) {
  'completed' => DdTone.success,
  'partially_returned' => DdTone.warning,
  'returned' => DdTone.info,
  _ => DdTone.neutral,
};

// ------------------------------------------------------------------ period

enum Period {
  today,
  yesterday,
  week,
  month,
  all,
  custom;

  String labelIn(AppLocalizations l) => switch (this) {
    today => l.commonToday,
    yesterday => l.commonYesterday,
    week => l.salesPeriodWeek,
    month => l.commonMonth,
    all => l.salesPeriodAll,
    custom => l.salesPeriodCustom,
  };

  String get label => labelIn(L.current);
}

/// Half-open interval [from, to). Null bounds mean "unbounded".
class DateSpan {
  const DateSpan(this.from, this.to);
  final DateTime? from;
  final DateTime? to;

  @override
  bool operator ==(Object other) => other is DateSpan && other.from == from && other.to == to;
  @override
  int get hashCode => Object.hash(from, to);
}

DateSpan periodSpan(Period p, DateTime now, {DateSpan? custom}) {
  final today = DateTime(now.year, now.month, now.day);
  return switch (p) {
    Period.today => DateSpan(today, today.add(const Duration(days: 1))),
    Period.yesterday => DateSpan(today.subtract(const Duration(days: 1)), today),
    Period.week => DateSpan(today.subtract(const Duration(days: 6)), today.add(const Duration(days: 1))),
    Period.month => DateSpan(_monthAgo(today), today.add(const Duration(days: 1))),
    Period.all => const DateSpan(null, null),
    Period.custom => custom ?? DateSpan(today, today.add(const Duration(days: 1))),
  };
}

/// Same day one month earlier, clamped to the shorter month
/// (31 March -> 28/29 February, not 3 March).
DateTime _monthAgo(DateTime today) {
  final y = today.month == 1 ? today.year - 1 : today.year;
  final m = today.month == 1 ? 12 : today.month - 1;
  final lastDay = DateTime(y, m + 1, 0).day;
  return DateTime(y, m, today.day > lastDay ? lastDay : today.day);
}

String periodTitle(Period p, DateSpan? custom, [AppLocalizations? l]) {
  if (p != Period.custom || custom?.from == null) return p.labelIn(l ?? L.current);
  final from = custom!.from!;
  final to = custom.to!.subtract(const Duration(days: 1));
  String d(DateTime x) => '${x.day.toString().padLeft(2, '0')}.${x.month.toString().padLeft(2, '0')}';
  return from == to ? d(from) : '${d(from)} – ${d(to)}';
}

// ------------------------------------------------------------------ filters

class SalesFilter {
  const SalesFilter({
    this.period = Period.today,
    this.custom,
    this.status,
    this.method,
    this.cashierId,
    this.shiftId,
    this.query = '',
    this.limit = pageSize,
  });

  static const pageSize = 100;

  final Period period;
  final DateSpan? custom;
  final String? status;
  final String? method;
  final String? cashierId;

  /// Forced for users without "view all shifts".
  final String? shiftId;
  final String query;
  final int limit;

  DateSpan span(DateTime now) => periodSpan(period, now, custom: custom);

  SalesFilter copyWith({
    Period? period,
    DateSpan? custom,
    String? Function()? status,
    String? Function()? method,
    String? Function()? cashierId,
    String? Function()? shiftId,
    String? query,
    int? limit,
  }) => SalesFilter(
    period: period ?? this.period,
    custom: custom ?? this.custom,
    status: status == null ? this.status : status(),
    method: method == null ? this.method : method(),
    cashierId: cashierId == null ? this.cashierId : cashierId(),
    shiftId: shiftId == null ? this.shiftId : shiftId(),
    query: query ?? this.query,
    limit:
        limit ??
        (period == null &&
                custom == null &&
                status == null &&
                method == null &&
                cashierId == null &&
                shiftId == null &&
                (query == null || query == this.query)
            ? this.limit
            : pageSize),
  );

  /// True when any filter besides the period is set.
  bool get hasFilters => query.isNotEmpty || status != null || method != null || cashierId != null;

  @override
  bool operator ==(Object other) =>
      other is SalesFilter &&
      other.period == period &&
      other.custom == custom &&
      other.status == status &&
      other.method == method &&
      other.cashierId == cashierId &&
      other.shiftId == shiftId &&
      other.query == query &&
      other.limit == limit;

  @override
  int get hashCode => Object.hash(period, custom, status, method, cashierId, shiftId, query, limit);
}

/// LIKE patterns for a user query. SQLite LIKE folds case only for ASCII, so
/// for Cyrillic we try the text as typed, lower-cased and capitalised.
List<String> likeVariants(String q) {
  final t = q.trim().replaceAll('%', '').replaceAll('_', '');
  if (t.isEmpty) return const [];
  final lower = t.toLowerCase();
  final cap = lower[0].toUpperCase() + lower.substring(1);
  return {t, lower, cap, t.toUpperCase()}.map((v) => '%$v%').toList();
}

// ------------------------------------------------------------------ returns

/// Refund for returning [qty] of [item] — exactly the rule SaleService uses
/// (D-009): proportional to the paid line total; the last unit returned
/// takes the rounding remainder.
int previewLineRefund(SaleItem item, double qty) {
  if (qty <= 0 || item.qty <= 0) return 0;
  final available = Qty.round(item.qty - item.returnedQty);
  final isLast = (available - qty).abs() < 1e-9;
  final alreadyRefunded = (item.total * item.returnedQty / item.qty).round();
  return isLast ? item.total - alreadyRefunded : (item.total * qty / item.qty).round();
}

double availableToReturn(SaleItem item) => Qty.round(item.qty - item.returnedQty);

/// Total refund for a selection {saleItemId: qty}.
int previewRefund(Iterable<SaleItem> items, Map<String, double> qty) {
  var total = 0;
  for (final it in items) {
    total += previewLineRefund(it, qty[it.id] ?? 0);
  }
  return total;
}

/// Bonus clawback the service will apply (informational).
int previewBonusClawback(Sale sale, int refundTotal, {required bool fully}) {
  if (sale.bonusEarned <= 0 || sale.total <= 0) return 0;
  return fully
      ? sale.bonusEarned - (sale.bonusEarned * sale.refundedTotal / sale.total).round()
      : (sale.bonusEarned * refundTotal / sale.total).round();
}

/// What method [method] may still refund in a receipt (CANON §22 #2(a)):
/// what it paid ([payments], applied amounts — cash is net of change) minus
/// the earlier returns of the receipt refunded by it ([returns], deleted
/// ones skipped); never below 0. ReturnPoster refunds more, or by a method
/// that did not pay, only with `pos.return.method_override`.
int refundableBy(List<SalePayment> payments, List<Return> returns, String method) {
  final paid = payments.where((p) => p.method == method).fold<int>(0, (a, p) => a + p.amount);
  final refunded =
      returns.where((r) => r.refundMethod == method && r.deletedAt == null).fold<int>(0, (a, r) => a + r.total);
  return paid - refunded > 0 ? paid - refunded : 0;
}

/// One refund method of the return wizard: what it may refund without an
/// approval, and whether a refund by it needs one (`pos.return.method_override`,
/// shown «с PIN»).
final class RefundOption {
  const RefundOption(this.method, this.refundable, {required this.needsApproval});
  final String method;
  final int refundable;
  final bool needsApproval;

  @override
  String toString() => 'RefundOption($method $refundable${needsApproval ? ' pin' : ''})';
}

/// Whether a refund to the gift card is possible for a receipt paid by
/// [payments]: exactly one gift card payment (OQ-E4-23).
bool canRefundToGiftCard(List<SalePayment> payments) => payments.where((p) => p.method == 'gift_card').length == 1;

/// Refund methods offered in the wizard. With [payments], `gift_card` is
/// offered when one gift card paid the receipt.
List<String> refundMethodOptions({required bool hasCustomer, List<SalePayment>? payments}) => [
  'cash',
  'card',
  'transfer',
  if (hasCustomer) 'debt',
  if (hasCustomer) 'bonus',
  if (payments != null && canRefundToGiftCard(payments)) 'gift_card',
];

/// The wizard's refund methods for a refund of [total] (§22 #2(a)): first
/// the methods that may refund it without an approval (largest refundable
/// first), then the others marked [RefundOption.needsApproval]. `gift_card`
/// never needs an approval — it is offered only while its refundable amount
/// covers [total] (ReturnPoster refuses more).
List<RefundOption> refundOptions(List<SalePayment> payments, List<Return> returns,
    {required bool hasCustomer, required int total}) {
  final free = <RefundOption>[];
  final pin = <RefundOption>[];
  for (final m in refundMethodOptions(hasCustomer: hasCustomer, payments: payments)) {
    final r = refundableBy(payments, returns, m);
    final paid = payments.any((p) => p.method == m);
    if (m == 'gift_card') {
      if (r > 0 && total <= r) free.add(RefundOption(m, r, needsApproval: false));
    } else if (paid && r > 0 && total <= r) {
      free.add(RefundOption(m, r, needsApproval: false));
    } else {
      pin.add(RefundOption(m, r, needsApproval: true));
    }
  }
  free.sort((a, b) => b.refundable.compareTo(a.refundable));
  return [...free, ...pin];
}

/// The method that paid the largest part of the sale (if refundable),
/// otherwise cash. With [returns] (and [total]), the method with the
/// largest amount still refundable without an approval ([refundOptions]).
String defaultRefundMethod(List<SalePayment> payments,
    {required bool hasCustomer, List<Return>? returns, int total = 0}) {
  if (returns != null) {
    final first = refundOptions(payments, returns, hasCustomer: hasCustomer, total: total).firstOrNull;
    return first != null && !first.needsApproval ? first.method : 'cash';
  }
  final by = <String, int>{};
  for (final p in payments) {
    by[p.method] = (by[p.method] ?? 0) + p.amount;
  }
  final options = refundMethodOptions(hasCustomer: hasCustomer);
  final sorted = by.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  for (final e in sorted) {
    if (options.contains(e.key)) return e.key;
  }
  return 'cash';
}

String refundMethodHint(String m, [AppLocalizations? loc]) {
  final l = loc ?? L.current;
  return switch (m) {
    'cash' => l.salesRefundHintCash,
    'card' => l.salesRefundHintCard,
    'transfer' => l.salesRefundHintTransfer,
    'debt' => l.salesRefundHintDebt,
    'bonus' => l.salesRefundHintBonus,
    'gift_card' => l.salesRefundHintGiftCard,
    _ => '',
  };
}

/// Null if the return period is still open, otherwise a user message.
/// Mirrors SaleService.returnItems (`return_days`, default 14, 0 = no limit).
String? returnPeriodExpired(Sale sale, String? returnDaysSetting, DateTime now) {
  final days = int.tryParse(returnDaysSetting ?? '') ?? 14;
  if (days > 0 && now.difference(sale.createdAt).inDays > days) {
    return L.current.salesReturnPeriodExpired('$days');
  }
  return null;
}

bool canReturnStatus(String status) => status == 'completed' || status == 'partially_returned';

/// Null if the sale can be voided now, otherwise the reason why not.
/// Mirrors SaleService.voidSale.
String? voidBlockReason(Sale sale, Shift? currentShift) {
  if (sale.status == 'voided') return L.current.salesVoidAlready;
  if (sale.status != 'completed') return L.current.salesVoidOnlyNoReturns;
  if (sale.shiftId != null) {
    if (currentShift == null || currentShift.status != 'open') {
      return L.current.salesVoidShiftClosed;
    }
    if (currentShift.id != sale.shiftId) return L.current.salesVoidOtherShift;
  }
  return null;
}

/// Quick reason chips of the return wizard, in this order:
/// defect ([quickReasonDefect]), did not fit, cashier error, other ([quickReasonOther]).
List<String> quickReturnReasons([AppLocalizations? loc]) {
  final l = loc ?? L.current;
  return [l.salesReasonDefect, l.salesReasonNotFit, l.salesReasonCashierError, l.salesReasonOther];
}

/// Index of «Брак» in [quickReturnReasons] (turns restocking off).
const quickReasonDefect = 0;

/// Index of «Другое» in [quickReturnReasons] (clears the reason field).
const quickReasonOther = 3;
