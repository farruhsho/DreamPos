// CANON §22 #13 (Э0): reports on one data set give the same revenue; returns
// count on their own date everywhere; «Автозаказ» and the forecast give the
// same quantity for every product (one formula, lib/core/reorder.dart).
import 'package:drift/drift.dart' show Value, BooleanExpressionOperators;
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/reorder.dart';
import 'package:dreampos/modules/m03_access/domain/auth_service.dart';
import 'package:dreampos/modules/m04_catalog/data/products_repo.dart';
import 'package:dreampos/modules/m06_stock/domain/stock_service.dart';
import 'package:dreampos/modules/m07_purchasing/application/purchasing_logic.dart';
import 'package:dreampos/modules/m08_pos/domain/sale_service.dart';
import 'package:dreampos/modules/m11_marketing/domain/gift_card_service.dart';
import 'package:dreampos/modules/m14_shifts/domain/shift_logic.dart';
import 'package:dreampos/modules/m14_shifts/domain/shift_service.dart';
import 'package:dreampos/modules/m16_staff/domain/staff_logic.dart';
import 'package:dreampos/modules/m17_analytics/data/analytics.dart';
import 'package:dreampos/modules/m17_analytics/data/period.dart';
import 'package:dreampos/modules/m17_analytics/data/report_queries.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';

void main() {
  late Fixture f;
  late SaleService sales;
  late Product a, b, c;
  late User manager;
  final now = DateTime.now();
  final day1 = now.subtract(const Duration(days: 3));
  final day2 = now.subtract(const Duration(days: 1));
  final period = ReportPeriod(DateTime(now.year, now.month, now.day - 10), DateTime(now.year, now.month, now.day + 1));

  Future<Sale> sell(List<(Product, double)> lines, {required String method, String? seller}) async {
    final total = lines.fold<int>(0, (s, l) => s + (l.$1.price * l.$2).round());
    final r = await sales.checkout(CheckoutRequest(
      lines: [for (final (p, q) in lines) CheckoutLine(productId: p.id, qty: q, unitPrice: p.price)],
      payments: [PaymentInput(method, total)],
      cashierId: f.owner.id,
      sellerId: seller,
      shiftId: f.shift.id,
      now: day1,
    ));
    return r.sale;
  }

  Future<void> giveBack(Sale s, Product p, {required String method, required bool restock}) async {
    final item = await (f.db.select(f.db.saleItems)
          ..where((i) => i.saleId.equals(s.id) & i.productId.equals(p.id)))
        .getSingle();
    await sales.returnItems(
      saleId: s.id,
      lines: [ReturnLineInput(item.id, 1)],
      refundMethod: method,
      userId: f.owner.id,
      shiftId: f.shift.id,
      restock: restock,
      now: day2,
    );
  }

  setUp(() async {
    f = await Fixture.create();
    sales = SaleService(f.db);
    manager = await AuthService(f.db).createUser(name: 'Manager', role: Role.manager, pin: '4826');
    a = await f.product('Молоко', price: 1000, cost: 600, stock: 30);
    b = await f.product('Сыр', price: 2500, cost: 1500, stock: 20);
    c = await f.product('Соль', price: 500, cost: 200, stock: 3);
    await (f.db.update(f.db.products)..where((p) => p.id.equals(c.id)))
        .write(const ProductsCompanion(minStock: Value(10)));

    // Day 1: a receipt with a seller, one without, one voided, a gift card.
    final s1 = await sell([(a, 3), (b, 1)], method: 'cash', seller: manager.id); // 5500
    final s2 = await sell([(a, 2)], method: 'card'); // 2000
    final s3 = await sell([(b, 1)], method: 'cash'); // 2500, voided
    await sales.voidSale(s3.id, userId: f.owner.id, reason: 'ошибка', shiftId: f.shift.id);
    await GiftCardService(f.db).sell(GiftCardSaleRequest(
      code: 'CONSIST001',
      amount: 5000,
      payments: const [GiftSalePaymentInput('cash', 5000)],
      cashierId: f.owner.id,
      shiftId: f.shift.id,
      now: day1,
    ));
    // Day 2: partial returns, with and without restock.
    await giveBack(s1, a, method: 'cash', restock: true); // 1000
    await giveBack(s1, b, method: 'cash', restock: false); // 2500
    await giveBack(s2, a, method: 'card', restock: true); // 1000
  });
  tearDown(() => f.db.close());

  const net = 5500 + 2000 - (1000 + 2500 + 1000);

  test('every report gives the same net revenue', () async {
    final summary = await salesSummaryQuery(f.db, period).getSingle();
    expect(summary.net, net, reason: 'sales report (and the dashboard: same summaryProvider query)');

    final days = await watchByDay(f.db, period).first;
    expect(days.fold<int>(0, (s, d) => s + d.net), net, reason: 'sales report by day / dashboard chart');

    final shifts = await (f.db.select(f.db.shifts)).get();
    var shiftNet = 0;
    for (final s in shifts) {
      shiftNet += (await ShiftService(f.db).report(s.id)).netRevenue;
    }
    expect(shiftNet, net, reason: 'Σ shift reports');

    final byCashier = await watchByStaff(f.db, period, StaffGrouping.cashier).first;
    expect(byCashier.fold<int>(0, (s, r) => s + r.net), net, reason: 'staff report by cashier');
    final bySeller = await watchByStaff(f.db, period, StaffGrouping.seller).first;
    expect(bySeller.fold<int>(0, (s, r) => s + r.net), net, reason: 'staff report by seller (no-seller row incl.)');

    final products = await byProductQuery(f.db, period).get();
    expect(products.fold<int>(0, (s, r) => s + r.revenue), net, reason: 'products report');

    final motivation = await computeMotivation(f.db, period.start, period.end);
    expect(motivation.fold<int>(0, (s, r) => s + r.netRevenue), net, reason: 'motivation (seller, else cashier)');
    // The return of s1 (seller = manager) lowers the manager, s2's the cashier.
    expect(motivation.firstWhere((r) => r.user.id == manager.id).netRevenue, 5500 - 3500);
    expect(motivation.firstWhere((r) => r.user.id == f.owner.id).netRevenue, 2000 - 1000);
  });

  test('gross profit: shift = sales report (restock respected)', () async {
    final summary = await salesSummaryQuery(f.db, period).getSingle();
    final fig = await ShiftFigures.load(f.db, f.shift.id);
    final rep = await ShiftService(f.db).report(f.shift.id);
    expect(fig.returnedCost, 1200, reason: 'two restocked units of A; the cheese stays off the shelf');
    expect(fig.grossProfit, summary.profit);
    expect(rep.grossProfit, summary.profit);
  });

  test('product card and forecast count the return on its own date', () async {
    final repo = ProductsRepo(f.db, StockService(f.db));
    // Window of the last 2 days: the sale (day 1) is out, the returns (day 2) in.
    final recent = await repo.watchStats(a.id, days: 2).first;
    expect(recent.soldQty, -2);
    expect(recent.revenue, -2000);
    final month = await repo.watchStats(a.id).first;
    expect(month.soldQty, 3);
    expect(month.revenue, 3000);

    // Forecast seen 7 days after day 1 (+1 h): its 7-day window holds the
    // returns but not the sales.
    final later = day1.add(const Duration(days: 7, hours: 1));
    final rows = await demandQuery(f.db, now: later).get();
    final ra = rows.firstWhere((r) => r.id == a.id);
    expect(ra.sold28, 3);
    expect(ra.sold7, -2);
    final rb = rows.firstWhere((r) => r.id == b.id);
    expect(rb.sold28, 0, reason: 'voided sale excluded, the other cheese came back');
  });

  test('«Автозаказ» and the forecast give the same quantity for every product', () async {
    final purchasing = PurchasingRepo(f.db, StockService(f.db));
    final supplier = await purchasing.saveSupplier(const SupplierInput(name: 'Поставщик'));
    await purchasing.saveDraftOrder(
        supplierId: supplier, lines: [PoLineInput(productId: a.id, qty: 5, unitCost: 600)]);
    await f.db.setSetting(reorderLeadDaysKey, '5');
    await f.db.setSetting(reorderTargetDaysKey, '10');

    final at = DateTime.now();
    final suggestions = await purchasing.reorderSuggestions(now: at);
    final forecasts = forecastAll(await demandQuery(f.db, now: at).get(), now: at, horizonDays: 10, leadDays: 5);
    expect(forecasts, hasLength(3));
    for (final fc in forecasts) {
      final s = suggestions.where((s) => s.product.id == fc.row.id).firstOrNull;
      expect(fc.reorderQty, s?.suggestedQty ?? 0, reason: fc.row.name);
      if (s != null) {
        expect(fc.avgDaily, s.avgDaily, reason: fc.row.name);
        expect(fc.target, s.target, reason: fc.row.name);
      }
    }
    expect(suggestions.map((s) => s.product.id), contains(c.id), reason: 'salt is below its minimum');
    expect(suggestions.firstWhere((s) => s.product.id == c.id).suggestedQty, 7);
  });
}
