// One auto-order / forecast formula (BL OP-M07-17, CANON §22 #13, stage Э0):
// «Автозаказ» (M07 computeReorder) and the demand forecast (M17
// computeForecast) are thin adapters over [reorderNeed], so one product gets
// one recommendation everywhere. Pure Dart: no database, no Flutter.
//
// What v7 can feed it (no stock history, no reserves, no product_suppliers
// lead time, no stock_norms):
//   N   = clamp(product age in days, 7, [reorderLookbackDays] = 28)
//         (no N_eff: v7 keeps no daily closing stock, so «days without stock»
//         cannot be counted);
//   avg = max(0, sold − returned in the window, returns by return date) / N;
//   L   = setting [reorderLeadDaysKey] (default [defaultReorderLeadDays] = 3,
//         OQ-E0-07);
//   T   = setting [reorderTargetDaysKey] (default 14);
//   A   = stock on hand (v7 has no reserve); a negative stock counts as 0 only
//         for the days of cover;
//   O   = remainder of open purchase orders (v7: draft + ordered);
//   m   = min stock.
//   target = max(m, ceil_u(avg × (L + T))); need = target − A − O.
// The decision «suggest» is taken only on need > 0 (BL step 5), never on the
// cover, and never when there is neither demand nor a minimum.
import 'dart:math' as math;

/// Days of sales the average is taken over (BL `purchasing.reorder_lookback_days`).
const reorderLookbackDays = 28;

/// Shortest window for a new product (BL step 1).
const reorderMinWindowDays = 7;

/// Setting: supplier lead time in days, L (BL `purchasing.default_lead_days`).
const reorderLeadDaysKey = 'purchasing_default_lead_days';

/// L when the setting is absent: 3 days (BL step 3, INVENTORY_LOGIC §13.6
/// p.2; owner question OQ-E0-07).
const defaultReorderLeadDays = 3;

/// Setting: days of stock to keep after the delivery, T («Запас на, дней»).
const reorderTargetDaysKey = 'reorder_target_days';

/// T when the setting is absent.
const defaultReorderTargetDays = 14;

/// Parses a stored day count; [fallback] when absent, not a number or < 0.
int parseReorderDays(String? stored, int fallback, {int min = 0}) {
  final v = int.tryParse(stored?.trim() ?? '');
  return v == null || v < min ? fallback : v;
}

/// Inputs of one product.
final class ReorderInputs {
  const ReorderInputs({
    required this.netSold,
    required this.ageDays,
    required this.stock,
    required this.minStock,
    this.onOrder = 0,
    this.leadDays = defaultReorderLeadDays,
    this.targetDays = defaultReorderTargetDays,
    this.lookbackDays = reorderLookbackDays,
    this.fractional = false,
  });

  /// Sold − returned in the lookback window (sales by sale date, returns by
  /// return date), in the product unit. May be negative.
  final double netSold;

  /// Whole days since the product was created.
  final int ageDays;

  /// A: stock on hand (may be negative).
  final double stock;

  /// m: minimum stock (0 = none).
  final double minStock;

  /// O: still to come on open purchase orders.
  final double onOrder;

  /// L: supplier lead time in days.
  final int leadDays;

  /// T: days of stock to keep.
  final int targetDays;

  /// Upper bound of the window N.
  final int lookbackDays;

  /// Weighed / measured unit (kg, l, m…): rounded to 0.001, else whole units.
  final bool fractional;
}

/// The recommendation with the figures that explain it.
final class ReorderResult {
  const ReorderResult({
    required this.windowDays,
    required this.avgDaily,
    required this.daysOfCover,
    required this.target,
    required this.need,
    required this.suggest,
  });

  /// N: days the average was taken over.
  final int windowDays;

  /// avg: units per day.
  final double avgDaily;

  /// max(0, A) / avg; null when there is no demand.
  final double? daysOfCover;

  /// max(m, ceil_u(avg × (L + T))).
  final double target;

  /// target − A − O, rounded to the unit (may be ≤ 0).
  final double need;

  /// need > 0 and there is demand or a minimum.
  final bool suggest;

  /// What to order: [need] when suggested, else 0.
  double get qty => suggest ? need : 0;
}

const _eps = 1e-9;

/// Rounds [v] up to the unit: whole units, or 0.001 for fractional units.
double ceilUnit(double v, {required bool fractional}) =>
    fractional ? ((v * 1000) - _eps).ceilToDouble() / 1000 : (v - _eps).ceilToDouble();

double _roundQty(double v) => (v * 1000).roundToDouble() / 1000;

/// BL OP-M07-17 on v7 (see the file header).
ReorderResult reorderNeed(ReorderInputs i) {
  final upper = math.max(reorderMinWindowDays, i.lookbackDays);
  final n = i.ageDays.clamp(reorderMinWindowDays, upper);
  final avg = math.max(0.0, i.netSold) / n;
  final cover = avg > 0 ? math.max(0.0, i.stock) / avg : null;
  final m = math.max(0.0, i.minStock);
  final horizon = math.max(0, i.leadDays) + math.max(0, i.targetDays);
  final byDemand = avg > 0 ? ceilUnit(avg * horizon, fractional: i.fractional) : 0.0;
  final target = math.max(m, byDemand);
  final raw = target - i.stock - math.max(0.0, i.onOrder);
  final need = i.fractional ? _roundQty(raw) : (raw > _eps ? ceilUnit(raw, fractional: false) : _roundQty(raw));
  final suggest = !(avg == 0 && m == 0) && need > _eps;
  return ReorderResult(
    windowDays: n,
    avgDaily: avg,
    daysOfCover: cover,
    target: target,
    need: need,
    suggest: suggest,
  );
}
