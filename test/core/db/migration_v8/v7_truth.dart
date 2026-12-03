// «v7 truth» of a fixture (E5_SCHEMA_FREEZE §6 «Сравнение с истиной v7»,
// DEVELOPMENT_ROADMAP §6.9): the business totals a shop sees, computed by the
// v7 code (main @ 5a58850) on a v7 file. The fixture generator
// (test/fixtures/v7/GENERATOR.dart.txt) records them in
// test/fixtures/v7/<fixture>.truth.json; fixtures_test.dart recomputes them on
// the loaded fixture (guards the generator); after the v7 → v8 migration the
// same totals computed by the v8 code must be equal (later E5 groups switch the
// readers of this file to v8, the expected values never change). E5 G3: the
// retail / wholesale prices are read from the price register
// (`price_list_current` as the POS reads them, CatalogReads; a deleted
// product: its last price row) and the reference carts take the POS price.
//
// Business dates use the fixture's fixed country offset (`tz_offset_s` of the
// context), never the machine time zone; «now» is the fixture's `as_of`.
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:dreampos/core/db/aggregates.dart';
import 'package:dreampos/core/db/catalog_reads.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/money.dart';
import 'package:dreampos/domain/errors.dart';
import 'package:dreampos/modules/m03_access/domain/auth_service.dart';
import 'package:dreampos/core/access/role_model.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/registries/permission_catalog.g.dart';
import 'package:dreampos/modules/m03_access/domain/access_records.dart';
import 'package:dreampos/modules/m03_access/domain/permission_resolver.dart';
import 'package:dreampos/modules/m06_stock/domain/stock_service.dart';
import 'package:dreampos/modules/m07_purchasing/application/purchasing_logic.dart';
import 'package:dreampos/modules/m08_pos/domain/sale_service.dart';
import 'package:dreampos/modules/m10_crm/data/customer_repo.dart';
import 'package:dreampos/modules/m10_crm/domain/customer_logic.dart';
import 'package:dreampos/modules/m14_shifts/domain/shift_service.dart';
import 'package:dreampos/modules/m16_staff/domain/staff_logic.dart';
import 'package:dreampos/modules/m17_analytics/data/period.dart';
import 'package:dreampos/modules/m17_analytics/data/report_queries.dart';

/// Inputs of a truth: the moment, the country offset and the reference carts.
final class TruthContext {
  TruthContext({
    required this.asOf,
    required this.tzOffsetS,
    this.country = 'UZ',
    this.thisRegister,
    this.pins = const [],
    this.carts = const [],
  });

  factory TruthContext.fromJson(Map<String, Object?> j) => TruthContext(
        asOf: DateTime.parse(j['as_of']! as String),
        tzOffsetS: j['tz_offset_s']! as int,
        country: j['country']! as String,
        thisRegister: j['this_register'] as String?,
        pins: [for (final p in j['pins']! as List) p as String],
        carts: [for (final c in j['carts']! as List) RefCart.fromJson((c as Map).cast())],
      );

  /// «Now» of every date-dependent figure (overdue, locks, periods).
  final DateTime asOf;

  /// Fixed UTC offset of the fixture's country, seconds (UZ 18000, KG 21600).
  final int tzOffsetS;
  final String country;

  /// SharedPreferences `register_id` of the device (DB §4.3 P3); null on a
  /// back-office computer.
  final String? thisRegister;

  /// PINs whose login outcome is part of the truth (duplicate PINs, locks).
  final List<String> pins;
  final List<RefCart> carts;

  Map<String, Object?> toJson() => {
        'as_of': asOf.toUtc().toIso8601String(),
        'tz_offset_s': tzOffsetS,
        'country': country,
        'this_register': thisRegister,
        'pins': pins,
        'carts': [for (final c in carts) c.toJson()],
      };
}

/// A reference cart priced by the v7 pricing (`SaleService.quote`).
final class RefCart {
  const RefCart(this.name, this.lines,
      {this.customerId, this.promoCode, this.orderPct = 0, this.orderAmount = 0, this.rounding = false});

  factory RefCart.fromJson(Map<String, Object?> j) => RefCart(
        j['name']! as String,
        [
          for (final l in j['lines']! as List)
            (
              product: (l as Map)['product']! as String,
              qty: (l['qty']! as num).toDouble(),
              price: l['price'] as int?,
              manual: l['manual_discount']! as int,
            ),
        ],
        customerId: j['customer'] as String?,
        promoCode: j['promo_code'] as String?,
        orderPct: (j['order_pct']! as num).toDouble(),
        orderAmount: j['order_amount']! as int,
        rounding: j['rounding']! as bool,
      );

  final String name;

  /// price null = the product's catalog price.
  final List<({String product, double qty, int? price, int manual})> lines;
  final String? customerId;
  final String? promoCode;
  final double orderPct;
  final int orderAmount;
  final bool rounding;

  Map<String, Object?> toJson() => {
        'name': name,
        'lines': [
          for (final l in lines) {'product': l.product, 'qty': l.qty, 'price': l.price, 'manual_discount': l.manual},
        ],
        'customer': customerId,
        'promo_code': promoCode,
        'order_pct': orderPct,
        'order_amount': orderAmount,
        'rounding': rounding,
      };
}

Future<bool> _hasTable(AppDatabase db, String name) async => (await db
        .customSelect("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?", variables: [Variable(name)])
        .get())
    .isNotEmpty;

/// The price of product `p` in the list matching [listWhere]: the current
/// price (`price_list_current`) of a live product, the last price row of a
/// deleted one (its rows were deleted with it).
String _priceSql(String listWhere) {
  final list = '(SELECT id FROM price_lists WHERE $listWhere AND deleted_at IS NULL ORDER BY created_at, id LIMIT 1)';
  return 'CASE WHEN p.deleted_at IS NULL THEN ${CatalogSql.priceIn(list)} ELSE (SELECT i.price FROM price_list_items i '
      "WHERE i.price_list_id = $list AND i.variant_id = p.id AND i.unit_id IS NULL AND i.min_qty = 0 "
      'ORDER BY i.valid_from DESC, i.created_at DESC, i.id DESC LIMIT 1) END';
}

/// JSON with sorted keys (stable files, exact comparison).
String canonicalJson(Object? v) => const JsonEncoder.withIndent(' ').convert(_sorted(v));

Object? _sorted(Object? v) => switch (v) {
      Map() => {for (final k in (v.keys.map((k) => '$k').toList()..sort())) k: _sorted(v[k])},
      Iterable() => [for (final e in v) _sorted(e)],
      _ => v,
    };

final class _Rollback implements Exception {}

/// Counter series added by v8 (DB §5.0.3; not in the v7 truth).
const _v8Series = {'cost_adj', 'writeoff', 'supplier_payment', 'supplier_return', 'supplier_adj', 'cash_op'};

/// Runs [body] and rolls its writes back (`nextNumber`, PIN login).
Future<Object?> _dryRun(AppDatabase db, Future<Object?> Function() body) async {
  Object? out;
  try {
    await db.transaction(() async {
      try {
        out = await body();
      } on BusinessException catch (e) {
        out = 'error:${e.code ?? e.message}';
      }
      throw _Rollback();
    });
  } on _Rollback {
    // rolled back on purpose
  }
  return out;
}

int? _secs(Object? v) => v == null ? null : (v as num).toInt();

/// The v7 `_byDaySql` of lib/modules/m17_analytics/data/report_queries.dart
/// (valid sales by sale date, returns by return date) with the fixture's
/// fixed offset as ?3 instead of the machine offset.
const _byDaySql = '''
SELECT d, SUM(g) AS gross, SUM(rt) AS returns, SUM(c) AS cost, SUM(n) AS receipts, SUM(disc) AS discounts FROM (
  SELECT date(s.created_at + ?3, 'unixepoch') AS d, s.total AS g, 0 AS rt, s.cost_total AS c, 1 AS n, s.discount_total AS disc
    FROM sales s WHERE s.created_at >= ?1 AND s.created_at < ?2 AND $validSale
  UNION ALL
  SELECT date(r.created_at + ?3, 'unixepoch'), 0, r.total,
         -CASE WHEN r.restock = 1 THEN COALESCE((SELECT SUM(ri.qty * si.unit_cost) FROM return_items ri
              JOIN sale_items si ON si.id = ri.sale_item_id WHERE ri.return_id = r.id), 0) ELSE 0 END,
         0, 0
    FROM returns r WHERE r.created_at >= ?1 AND r.created_at < ?2 AND r.deleted_at IS NULL
) GROUP BY d ORDER BY d
''';

/// Computes the v7 truth of [db].
Future<Map<String, Object?>> computeV7Truth(AppDatabase db, TruthContext ctx) async {
  final asOf = ctx.asOf;
  final end = asOf.add(const Duration(days: 1));
  Future<List<Map<String, Object?>>> q(String sql, [List<Object?> args = const []]) async =>
      [for (final r in await db.customSelect(sql, variables: [for (final a in args) Variable(a)]).get()) r.data];

  // ---- shifts: X/Z of every shift (closed) and expected cash (open)
  final shifts = <String, Object?>{};
  final shiftService = ShiftService(db);
  // E5 G6: step 5 gives every shift a register (DB §8.3 step 5); the v7
  // value of a shift whose register was missing or NULL is in the migration
  // report (`shift_register_fallback`), so the truth keeps the v7 value
  final v7Register = <String, Object?>{};
  for (final j in await q("SELECT errors_json AS e FROM import_jobs WHERE kind = 'migration_report' ORDER BY created_at, id")) {
    final m = jsonDecode('${j['e']}') as Map<String, Object?>;
    for (final item in (m['reconciliation'] as List? ?? const [])) {
      final i = (item as Map).cast<String, Object?>();
      if (i['code'] == 'shift_register_fallback') v7Register[i['shift']! as String] = i['v7_register'];
    }
  }
  for (final s in await q('SELECT id FROM shifts ORDER BY opened_at, id')) {
    final r = await shiftService.report(s['id']! as String);
    shifts[r.shift.id] = {
      'number': r.shift.number,
      'device_code': r.shift.deviceCode,
      'register_id': v7Register.containsKey(r.shift.id) ? v7Register[r.shift.id] : r.shift.registerId,
      'status': r.shift.status,
      'opening_cash': r.shift.openingCash,
      'stored_expected_cash': r.shift.expectedCash,
      'counted_cash': r.shift.countedCash,
      'sales_count': r.salesCount,
      'sales_total': r.salesTotal,
      'discount_total': r.discountTotal,
      'cost_total': r.costTotal,
      'by_method': r.byMethod,
      'returns_count': r.returnsCount,
      'returns_total': r.returnsTotal,
      'refunds_by_method': r.refundsByMethod,
      'returned_cost': r.returnedCost,
      'pay_in': r.payIn,
      'pay_out': r.payOut,
      'debt_collected_cash': r.debtCollectedCash,
      'debt_collected_non_cash': r.debtCollectedNonCash,
      'supplier_cash_paid': r.supplierCashPaid,
      'voided_count': r.voidedCount,
      'gift_sales_count': r.giftSalesCount,
      'gift_voids_count': r.giftVoidsCount,
      'gift_sales_by_method': r.giftSalesByMethod,
      'gift_refunds_by_method': r.giftRefundsByMethod,
      'net_revenue': r.netRevenue,
      'gross_profit': r.grossProfit,
      'expected_cash': r.expectedCash,
      'difference': r.difference,
    };
  }

  // ---- stock and prices per product, «Стоимость запаса»
  final products = <String, Object?>{};
  // v8 (E5 G3): the prices of the price register as the POS reads them
  final v8 = await _hasTable(db, 'price_list_current');
  final retailSql = v8 ? _priceSql("is_default = 1") : 'p.price';
  final wholesaleSql = v8 ? _priceSql("code = 'wholesale'") : 'p.wholesale_price';
  // v8 (E5 G4): the stock and its value of `stock_balances`, the cost price
  // of the product card (`product_variants.last_cost`)
  final v8Stock = await _hasTable(db, 'stock_balances');
  final stockSql = v8Stock
      ? '(SELECT ROUND(TOTAL(b.qty_on_hand), 3) FROM stock_balances b WHERE b.product_id = p.id) AS stock_qty, '
          '(SELECT v.last_cost FROM product_variants v WHERE v.id = p.id) AS cost_price, '
          '(SELECT CAST(TOTAL(b.value) AS INTEGER) FROM stock_balances b WHERE b.product_id = p.id) AS value'
      : 'p.stock_qty AS stock_qty, p.cost_price AS cost_price, NULL AS value';
  for (final p in await q('SELECT p.id AS id, p.name AS name, p.unit AS unit, p.track_stock AS track_stock, '
      '$stockSql, $retailSql AS price, $wholesaleSql AS wholesale_price, '
      'p.deleted_at AS deleted_at FROM products p ORDER BY p.id')) {
    final qty = (p['stock_qty']! as num).toDouble();
    final cost = (p['cost_price']! as num).toInt();
    products[p['id']! as String] = {
      'name': p['name'],
      'unit': p['unit'],
      'track_stock': p['track_stock'] == 1,
      'deleted': p['deleted_at'] != null,
      'qty': qty,
      'cost_price': cost,
      'value': (p['value'] as num?)?.toInt() ?? (qty * cost).round(),
      'price': p['price'],
      'wholesale_price': p['wholesale_price'],
    };
  }
  final stockValue = [
    for (final r in await watchStockValue(db).first)
      {
        'category': r.categoryName,
        'items': r.items,
        'qty': r.qty,
        'cost_value': r.costValue,
        'retail_value': r.retailValue,
      },
  ];

  // ---- reference carts (pricing, bonus earn/redeem with the max-redeem limit)
  final sales = SaleService(db);
  final loyalty = await LoyaltyConfig.load(db);
  final carts = <String, Object?>{};
  for (final c in ctx.carts) {
    final lines = <CheckoutLine>[];
    for (final l in c.lines) {
      final p = (await CatalogReads(db).byId(l.product))!;
      lines.add(CheckoutLine(productId: l.product, qty: l.qty, unitPrice: l.price ?? p.price, manualDiscount: l.manual));
    }
    final req = CheckoutRequest(
      lines: lines,
      payments: const [],
      cashierId: '',
      customerId: c.customerId,
      promoCode: c.promoCode,
      manualOrderDiscountPercent: c.orderPct,
      manualOrderDiscountAmount: c.orderAmount,
      applyCashRounding: c.rounding,
      now: asOf,
    );
    final r = await sales.quote(req);
    Map<String, Object?>? bonus;
    if (c.customerId != null) {
      final cu = await (db.select(db.customers)..where((t) => t.id.equals(c.customerId!))).getSingle();
      final maxRedeem = Money.percent(r.total, loyalty.maxRedeemPercent);
      final redeem = !loyalty.enabled ? 0 : (cu.bonusBalance < maxRedeem ? cu.bonusBalance : maxRedeem);
      bonus = {
        'enabled': loyalty.enabled,
        'balance': cu.bonusBalance,
        'max_redeem': maxRedeem,
        'redeem': redeem,
        'earned_without_redeem':
            loyalty.enabled && loyalty.earnPercent > 0 ? Money.percent(r.total, loyalty.earnPercent) : 0,
        'earned_with_redeem':
            loyalty.enabled && loyalty.earnPercent > 0 ? Money.percent(r.total - redeem, loyalty.earnPercent) : 0,
      };
    }
    carts[c.name] = {
      'subtotal': r.subtotal,
      'discount_total': r.discountTotal,
      'total': r.total,
      'vat_total': r.vatTotal,
      'rounding_discount': r.roundingDiscount,
      'applied_promotions': [...r.appliedPromotions]..sort(),
      'promo_code_valid': r.promoCodeValid,
      'lines': [
        for (final l in r.lines)
          {
            'product': l.line.productId,
            'auto': l.autoDiscount,
            'manual': l.manualDiscount,
            'order': l.orderDiscount,
            'total': l.total,
            'vat': l.vat,
          },
      ],
      'bonus': bonus,
    };
  }

  // ---- users: v7 permission set, discount limit, login outcome of PINs
  // (E5 G2a: read from the access tables by the v8 resolver. `role` is the
  // v7 role: an unknown v7 role was migrated as cashier and kept in its
  // `migration_v8` conflict; `keys` leave out the rights of the admin
  // template that 1.x has no feature for (UR §10.4 п. 2, OQ-E5-40); `limits`
  // are the two keys v7 capped with `max_discount_percent`, for a key the
  // user does not hold the stored value (personal exception or the role's,
  // 100 % = none).)
  final resolver = TablePermissionResolver(db, clock: () => asOf);
  final access = await AccessRecords(db, clock: () => asOf).all(at: asOf);
  final users = <String, Object?>{};
  for (final u in await q('SELECT id FROM users ORDER BY id')) {
    final id = u['id']! as String;
    final e = await resolver.resolve(id);
    final conflict = await q(
        "SELECT details FROM sync_conflicts WHERE kind = 'migration_v8' AND entity = 'users' AND entity_id = ?", [id]);
    final unknown = [
      for (final c in conflict)
        if ((jsonDecode(c['details']! as String) as Map)['reason'] == 'role_unknown')
          (jsonDecode(c['details']! as String) as Map)['role'] as String,
    ];
    final role = Role.parse(e.role!);
    final extras = templateExtrasOf1x(role);
    final limits = <String, Object?>{};
    for (final key in const [PermKeys.customersDiscountEdit, PermKeys.posDiscountManual]) {
      num? v;
      if (e.keys.contains(key)) {
        v = (e.limit(key, 'max_pct') as num?) ?? 100;
      } else {
        final o = await q(
            "SELECT params_json AS p FROM user_permission_overrides WHERE user_id = ? AND permission_key = ? "
            "AND effect = 'limit' AND branch_id IS NULL AND deleted_at IS NULL",
            [id, key]);
        v = o.isEmpty ? null : (jsonDecode(o.single['p']! as String) as Map)['max_pct'] as num?;
        v ??= 100; // no exception: the v7 value was the role's (100 % for a key the role does not hold)
      }
      limits['$key.max_pct'] = v.toDouble();
    }
    users[id] = {
      'name': e.name,
      'role': unknown.isNotEmpty ? unknown.first : e.role,
      'active': e.active,
      'locked': access[id]?.lockedAt(asOf) ?? false,
      'keys': [...e.keys.where((k) => !extras.contains(k))]..sort(),
      'limits': limits,
    };
  }
  final auth = AuthService(db);
  final pins = <String, Object?>{
    for (final pin in ctx.pins)
      pin: await _dryRun(db, () async => (await auth.loginWithPin(pin)).id),
  };

  // ---- customers: balances, statistics, overdue, credit, debt report
  final requiresLimit = await db.getSetting('debt_requires_limit') == '1';
  final allCustomers = await db.select(db.customers).get();
  final overdue = computeOverdue(
      await CustomerRepo(db).debtCharges(), {for (final c in allCustomers) c.id: c.debtBalance}, asOf);
  final customers = <String, Object?>{
    for (final c in allCustomers..sort((a, b) => a.id.compareTo(b.id)))
      c.id: {
        'name': c.name,
        'deleted': c.deletedAt != null,
        'debt': c.debtBalance,
        'bonus': c.bonusBalance,
        'total_spent': c.totalSpent,
        'visits': c.visits,
        'last_visit_at': c.lastVisitAt == null ? null : c.lastVisitAt!.millisecondsSinceEpoch ~/ 1000,
        'overdue': overdue[c.id] ?? 0,
        'debt_limit': c.debtLimit,
        // sale_poster.dart: limit > 0 caps the debt; 0 = no limit unless
        // debt_requires_limit = '1' (then no credit, CANON §22 #5).
        'credit': c.debtLimit > 0 ? 'limited' : (requiresLimit ? 'none' : 'unlimited'),
        'headroom': c.debtLimit > 0 ? c.debtLimit - c.debtBalance : null,
      },
  };
  final debt = await watchDebts(db, ReportPeriod(DateTime.utc(2000), end)).first;
  final debtReport = {
    'issued': debt.issued,
    'collected': debt.collected,
    'adjusted': debt.adjusted,
    'outstanding': debt.outstanding,
    'debtors': debt.debtors,
  };

  // ---- suppliers, purchase orders
  final suppliers = <String, Object?>{
    for (final s in await q('SELECT t.id, t.name, t.balance, t.deleted_at, (SELECT COALESCE(SUM(l.amount), 0) '
        'FROM supplier_ledger l WHERE l.supplier_id = t.id AND l.deleted_at IS NULL) AS ledger FROM suppliers t '
        'ORDER BY t.id'))
      s['id']! as String: {'name': s['name'], 'balance': s['balance'], 'ledger': s['ledger'], 'deleted': s['deleted_at'] != null},
  };
  final purchasing = PurchasingRepo(db, StockService(db));
  final orders = <String, Object?>{};
  for (final o in await q('SELECT id, number, device_code, status, total, paid FROM purchase_orders ORDER BY id')) {
    final id = o['id']! as String;
    orders[id] = {
      'number': o['number'],
      'device_code': o['device_code'],
      'status': o['status'],
      'total': o['total'],
      'paid': o['paid'],
      'received_value': await purchasing.receivedValue(id),
      'items': [
        for (final i in await q('SELECT product_id, qty, received_qty, unit_cost FROM purchase_order_items '
            'WHERE order_id = ? AND deleted_at IS NULL ORDER BY id', [id]))
          {'product': i['product_id'], 'qty': i['qty'], 'received_qty': i['received_qty'], 'unit_cost': i['unit_cost']},
      ],
    };
  }

  // ---- gift cards: cached balance and the v7 formula (aggregates.dart)
  final gifts = <String, Object?>{};
  for (final g in await q('${SyncAggregates.giftCardsSql} ORDER BY t.code')) {
    final full = (await q('SELECT code, expires_at FROM gift_cards WHERE id = ?', [g['id']])).single;
    final formula = g['voided'] == 1
        ? 0
        : (g['initial_amount']! as int) - (g['redeemed']! as num).toInt() + (g['returned']! as num).toInt();
    gifts[full['code']! as String] = {
      'id': g['id'],
      'initial': g['initial_amount'],
      'balance': g['balance'],
      'status': g['status'],
      'formula_balance': formula,
      'expires_at': _secs(full['expires_at']),
      'expired': full['expires_at'] != null && (full['expires_at']! as int) * 1000 < asOf.millisecondsSinceEpoch,
    };
  }

  // ---- sales by business day, commissions per month
  final byDay = <String, Object?>{
    for (final r in await q(_byDaySql, [0, end.millisecondsSinceEpoch ~/ 1000, ctx.tzOffsetS]))
      r['d']! as String: {
        'gross': r['gross'],
        'returns': r['returns'],
        'cost': r['cost'],
        'receipts': r['receipts'],
        'discounts': r['discounts'],
      },
  };
  final months = <String>{
    for (final r in await q("SELECT DISTINCT strftime('%Y-%m', created_at + ?, 'unixepoch') AS m FROM sales "
        "UNION SELECT DISTINCT strftime('%Y-%m', created_at + ?, 'unixepoch') FROM returns", [ctx.tzOffsetS, ctx.tzOffsetS]))
      r['m']! as String,
  }.toList()
    ..sort();
  final commissions = <String, Object?>{};
  for (final m in months) {
    final y = int.parse(m.substring(0, 4)), mo = int.parse(m.substring(5));
    final from = DateTime.utc(y, mo).subtract(Duration(seconds: ctx.tzOffsetS));
    final to = DateTime.utc(y, mo + 1).subtract(Duration(seconds: ctx.tzOffsetS));
    final rows = await computeMotivation(db, from, to);
    commissions[m] = {
      for (final r in rows)
        r.user.id: {
          'gross': r.grossRevenue,
          'refunds': r.refunds,
          'receipts': r.receipts,
          'net': r.netRevenue,
          'plan': r.plan,
          'commission': r.commission,
        },
    };
  }

  // ---- next number of every counter series of v7 (rolled back; the series
  // v8 adds — `cost_adj`, E5 G4, …, `cash_op`, E5 G6 — are not part of the
  // v7 truth, also when the migration stored their counter)
  final series = {
    for (final s in AppDatabase.numberedDocumentTables.keys)
      if (!_v8Series.contains(s)) s,
    for (final r in await q('SELECT name FROM counters'))
      if (!_v8Series.contains(r['name'])) r['name']! as String,
  }.toList()
    ..sort();
  final counters = <String, Object?>{for (final s in series) s: await _dryRun(db, () => db.nextNumber(s))};

  return {
    'shifts': shifts,
    'products': products,
    'stock_value': stockValue,
    'carts': carts,
    'users': users,
    'pin_logins': pins,
    'customers': customers,
    'debt_report': debtReport,
    'suppliers': suppliers,
    'purchase_orders': orders,
    'gift_cards': gifts,
    'sales_by_day': byDay,
    'commissions': commissions,
    'next_numbers': counters,
    'verify_all': [for (final m in await SyncAggregates.verifyAll(db)) '$m'],
  };
}
