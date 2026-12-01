// CANON §22 #13: the one auto-order / forecast formula (BL OP-M07-17 on v7).
import 'package:dreampos/core/reorder.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('reorderNeed', () {
    // BL example on v7: 90 sold, 6 returned in 28 days, L 3, T 14, min 10,
    // stock 40 (v7 has no reserve, so A = 40).
    const bl = ReorderInputs(netSold: 90 - 6, ageDays: 400, stock: 40, minStock: 10, leadDays: 3, targetDays: 14);

    test('BL example: avg 3/day, target 51, need 11', () {
      final r = reorderNeed(bl);
      expect(r.windowDays, 28);
      expect(r.avgDaily, 3);
      expect(r.daysOfCover, closeTo(40 / 3, 1e-9));
      expect(r.target, 51); // max(10, ceil(3 × 17))
      expect(r.need, 11); // 51 − 40 − 0
      expect(r.suggest, isTrue);
      expect(r.qty, 11);
    });

    test('BL example with 20 on order: covered, nothing to order', () {
      final r = reorderNeed(const ReorderInputs(
          netSold: 84, ageDays: 400, stock: 40, minStock: 10, onOrder: 20, leadDays: 3, targetDays: 14));
      expect(r.target, 51);
      expect(r.need, -9);
      expect(r.suggest, isFalse);
      expect(r.qty, 0);
    });

    test('window: product age clamped to 7…28 days', () {
      expect(reorderNeed(const ReorderInputs(netSold: 20, ageDays: 10, stock: 0, minStock: 0)).windowDays, 10);
      expect(reorderNeed(const ReorderInputs(netSold: 14, ageDays: 2, stock: 0, minStock: 0)).avgDaily, 2);
      expect(reorderNeed(const ReorderInputs(netSold: 56, ageDays: 1000, stock: 0, minStock: 0)).avgDaily, 2);
    });

    test('more returns than sales: no demand', () {
      final r = reorderNeed(const ReorderInputs(netSold: -3, ageDays: 100, stock: 5, minStock: 0));
      expect(r.avgDaily, 0);
      expect(r.daysOfCover, isNull);
      expect(r.suggest, isFalse);
    });

    test('no demand and no minimum: never suggested, even with negative stock', () {
      final r = reorderNeed(const ReorderInputs(netSold: 0, ageDays: 100, stock: -4, minStock: 0));
      expect(r.need, 4);
      expect(r.suggest, isFalse);
    });

    test('no demand with a minimum: tops up to the minimum', () {
      final r = reorderNeed(const ReorderInputs(netSold: 0, ageDays: 100, stock: 3, minStock: 10));
      expect(r.target, 10);
      expect(r.qty, 7);
    });

    test('negative stock counts as 0 for the cover, as is for the need', () {
      final r = reorderNeed(const ReorderInputs(netSold: 28, ageDays: 100, stock: -2, minStock: 0));
      expect(r.daysOfCover, 0);
      expect(r.target, 17);
      expect(r.need, 19);
    });

    test('rounding: pieces up to whole units, fractional units to 0.001', () {
      // 10 / 28 × 17 = 6.0714…
      final pcs = reorderNeed(const ReorderInputs(netSold: 10, ageDays: 100, stock: 0.5, minStock: 0));
      expect(pcs.target, 7);
      expect(pcs.need, 7, reason: '6.5 rounds up');
      final kg = reorderNeed(const ReorderInputs(netSold: 10, ageDays: 100, stock: 0.5, minStock: 0, fractional: true));
      expect(kg.target, 6.072);
      expect(kg.need, closeTo(5.572, 1e-9));
    });

    test('the decision is taken on the need, not on the cover', () {
      // Cover 13.3 days < L + T = 17 but 51 − 40 − 11 = 0: nothing to order.
      final r = reorderNeed(const ReorderInputs(netSold: 84, ageDays: 400, stock: 40, minStock: 10, onOrder: 11));
      expect(r.need, 0);
      expect(r.suggest, isFalse);
    });

    test('settings are parsed with defaults', () {
      expect(parseReorderDays(null, defaultReorderLeadDays), 3);
      expect(parseReorderDays('0', defaultReorderLeadDays), 0);
      expect(parseReorderDays('x', defaultReorderTargetDays, min: 1), 14);
      expect(parseReorderDays('0', defaultReorderTargetDays, min: 1), 14);
      expect(parseReorderDays(' 21 ', defaultReorderTargetDays, min: 1), 21);
    });
  });
}
