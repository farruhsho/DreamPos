// Pure, explainable analytics: ABC classification and demand forecast.
import 'dart:math' as math;

import '../../../core/money.dart';
import '../../../core/reorder.dart';
import '../../../l10n/l10n.dart';
import 'report_queries.dart';

// ------------------------------------------------------------------ ABC

enum AbcClass {
  a('A'),
  b('B'),
  c('C');

  const AbcClass(this.label);
  final String label;

  String hintIn(AppLocalizations l) => switch (this) {
        AbcClass.a => l.repAbcHintA,
        AbcClass.b => l.repAbcHintB,
        AbcClass.c => l.repAbcHintC,
      };

  String get hint => hintIn(L.current);
}

/// ABC analysis by value (revenue).
///
/// Items are sorted by value descending; an item belongs to:
///  * A while the cumulative share of items ABOVE it is < 80%,
///  * B while that share is < 95%,
///  * C otherwise.
/// The "share above" rule guarantees the top seller is always A, and an item
/// that crosses the 80% line is still A (it makes the 80%). Items with zero or
/// negative value are always C.
Map<String, AbcClass> abcClassify(Iterable<MapEntry<String, int>> values,
    {double aShare = 0.80, double bShare = 0.95}) {
  final sorted = values.toList()..sort((x, y) => y.value.compareTo(x.value));
  final total = sorted.fold<int>(0, (s, e) => s + math.max(0, e.value));
  final out = <String, AbcClass>{};
  var cum = 0;
  for (final e in sorted) {
    if (e.value <= 0 || total == 0) {
      out[e.key] = AbcClass.c;
      continue;
    }
    final before = cum / total;
    out[e.key] = before < aShare - 1e-12
        ? AbcClass.a
        : before < bShare - 1e-12
            ? AbcClass.b
            : AbcClass.c;
    cum += e.value;
  }
  return out;
}

// ------------------------------------------------------------------ forecast

const forecastWindowDays = reorderLookbackDays;
const forecastMinWindowDays = reorderMinWindowDays;
const forecastRiskDays = 7;

class Forecast {
  const Forecast({
    required this.row,
    required this.windowDays,
    required this.avgDaily,
    required this.recentDaily,
    required this.daysOfCover,
    required this.stockoutDate,
    required this.reorderQty,
    required this.horizonDays,
    this.leadDays = defaultReorderLeadDays,
    this.target = 0,
  });

  final DemandRow row;
  /// Days the average was computed over (28, or product age for new items, min 7).
  final int windowDays;
  /// Average daily demand over [windowDays].
  final double avgDaily;
  /// Average daily demand over the last 7 days (trend hint, display only).
  final double recentDaily;
  /// Days the current stock lasts; null when there is no demand.
  final double? daysOfCover;
  final DateTime? stockoutDate;
  /// What «Автозаказ» suggests for this product ([reorderNeed]); 0 when
  /// nothing is to be ordered.
  final double reorderQty;
  /// T: days of stock to keep after the delivery.
  final int horizonDays;
  /// L: supplier lead time in days.
  final int leadDays;
  /// max(m, ceil(avg × (L + T))).
  final double target;

  bool get hasDemand => avgDaily > 0;
  bool get outOfStock => row.stock <= 0;
  /// Will run out within [forecastRiskDays].
  bool get atRisk => hasDemand && (daysOfCover ?? double.infinity) <= forecastRiskDays;
  /// Recent 7-day pace vs. the window average, in percent (+ = growing).
  double get trendPct => avgDaily == 0 ? 0 : (recentDaily - avgDaily) * 100 / avgDaily;
  int get reorderCost => (reorderQty * row.costPrice).round();
}

/// Demand forecast of one product: a thin adapter over [reorderNeed] (the
/// one auto-order formula, BL OP-M07-17, CANON §22 #13), so the forecast and
/// «Автозаказ» (M07 computeReorder) show the same quantity:
///   avg = net units sold in the last 28 days (returns by return date) /
///   window (product age clamped to 7…28), cover = stock / avg,
///   stockout = now + cover, reorder = need of [reorderNeed] with
///   L = [leadDays], T = [horizonDays], O = open purchase orders.
Forecast computeForecast(DemandRow r,
    {required DateTime now, int horizonDays = defaultReorderTargetDays, int leadDays = defaultReorderLeadDays}) {
  final res = reorderNeed(ReorderInputs(
    netSold: r.sold28,
    ageDays: now.difference(r.createdAt).inDays,
    stock: r.stock,
    minStock: r.minStock,
    onOrder: r.onOrder,
    leadDays: leadDays,
    targetDays: horizonDays,
    fractional: Qty.isFractional(r.unit),
  ));
  final recent = math.max(0.0, r.sold7) / forecastMinWindowDays;
  final cover = res.daysOfCover;
  final stockout = cover == null
      ? null
      : now.add(Duration(minutes: (cover * 24 * 60).round()));
  return Forecast(
    row: r,
    windowDays: res.windowDays,
    avgDaily: res.avgDaily,
    recentDaily: recent,
    daysOfCover: cover,
    stockoutDate: stockout,
    reorderQty: res.qty,
    horizonDays: horizonDays,
    leadDays: leadDays,
    target: res.target,
  );
}

/// Forecasts sorted by urgency: at-risk first (soonest stockout), then the rest.
List<Forecast> forecastAll(List<DemandRow> rows,
    {required DateTime now, int horizonDays = defaultReorderTargetDays, int leadDays = defaultReorderLeadDays}) {
  final list = [for (final r in rows) computeForecast(r, now: now, horizonDays: horizonDays, leadDays: leadDays)];
  list.sort((a, b) {
    final ca = a.daysOfCover ?? double.infinity;
    final cb = b.daysOfCover ?? double.infinity;
    final c = ca.compareTo(cb);
    if (c != 0) return c;
    return b.avgDaily.compareTo(a.avgDaily);
  });
  return list;
}
