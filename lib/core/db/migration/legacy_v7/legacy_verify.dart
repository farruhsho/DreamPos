// `SyncAggregates.verifyAll` of v7 (lib/core/db/aggregates.dart at main
// @ 5a58850), frozen as raw SQL on the v7 columns (E5 G1a, E5_SCHEMA_FREEZE
// §4 P2a, DB §8.1 п. 5). It returns the same mismatch list, in the same
// order, as the v7 Dart code; test/core/db/migration_v8/legacy_equivalence_test.dart
// proves it on every v7 fixture. Used by the v5 normalisation of the frozen
// upgrade chain (legacy_normalize.dart) and, from E5 G1b on, by P2a (the
// «расхождения v7 до переноса» section of the migration report and the base
// of the check classification, E5_SCHEMA_FREEZE §6.1).
//
// Frozen: never change a query here; the v8 checks live in the v8 code.
import 'legacy_sql.dart';

/// One cache of a v7 file whose stored value differs from the value derived
/// from its ledger / documents (`AggregateMismatch` of v7).
final class LegacyMismatch {
  const LegacyMismatch(this.table, this.id, this.column, this.cached, this.derived);

  final String table;
  final String id;
  final String column;
  final Object? cached;
  final Object? derived;

  /// Caches whose ledger the v5 normalisation appends a difference row to.
  bool get ledgerBacked => switch ((table, column)) {
        ('products', 'stock_qty') ||
        ('customers', 'debt_balance') ||
        ('customers', 'bonus_balance') ||
        ('suppliers', 'balance') =>
          true,
        _ => false,
      };

  @override
  String toString() => '$table.$column[$id]: cached=$cached derived=$derived';

  @override
  bool operator ==(Object other) =>
      other is LegacyMismatch &&
      other.table == table &&
      other.id == id &&
      other.column == column &&
      other.cached == cached &&
      other.derived == derived;

  @override
  int get hashCode => Object.hash(table, id, column, cached, derived);
}

const _debtKinds = "('debt_sale', 'debt_payment', 'debt_adjust')";
const _bonusKinds = "('bonus_earn', 'bonus_spend', 'bonus_adjust')";

const legacyStockSql = 'SELECT t.id, t.stock_qty AS cached, '
    '(SELECT COALESCE(SUM(m.qty), 0.0) FROM stock_movements m '
    'WHERE m.product_id = t.id AND m.deleted_at IS NULL) AS derived FROM products t';

const legacyCustomersSql = 'SELECT t.id, t.debt_balance AS debt, t.bonus_balance AS bonus, '
    '(SELECT COALESCE(SUM(l.amount), 0) FROM customer_ledger l WHERE l.customer_id = t.id '
    'AND l.deleted_at IS NULL AND l.kind IN $_debtKinds) AS d_debt, '
    '(SELECT COALESCE(SUM(l.amount), 0) FROM customer_ledger l WHERE l.customer_id = t.id '
    'AND l.deleted_at IS NULL AND l.kind IN $_bonusKinds) AS d_bonus FROM customers t';

const legacySuppliersSql = 'SELECT t.id, t.balance AS cached, (SELECT COALESCE(SUM(l.amount), 0) FROM supplier_ledger l '
    'WHERE l.supplier_id = t.id AND l.deleted_at IS NULL) AS derived FROM suppliers t';

/// Gift card caches; the balance formula of v7 (aggregates.dart:417-427):
/// 0 when the card's sale document is voided, else initial − redeemed by
/// sales that are not voided + refunds to the card of those sales.
const legacyGiftCardsSql = 'SELECT t.id, t.balance, t.status, t.initial_amount, '
    "EXISTS (SELECT 1 FROM gift_card_sales s WHERE s.gift_card_id = t.id AND s.status = 'voided' "
    'AND s.deleted_at IS NULL) AS voided, '
    '(SELECT COALESCE(SUM(p.amount), 0) FROM sale_payments p JOIN sales s ON s.id = p.sale_id '
    "WHERE p.method = 'gift_card' AND p.gift_card_id = t.id AND s.status <> 'voided' "
    'AND p.deleted_at IS NULL AND s.deleted_at IS NULL) + '
    '(SELECT COALESCE(SUM(p.amount), 0) FROM sale_payments p JOIN sales s ON s.id = p.sale_id '
    "WHERE p.method = 'gift_card' AND p.reference = t.code AND p.gift_card_id IS NULL "
    "AND s.status <> 'voided' AND p.deleted_at IS NULL AND s.deleted_at IS NULL) AS redeemed, "
    '(SELECT COALESCE(SUM(r.total), 0) FROM returns r '
    "WHERE r.refund_method = 'gift_card' AND r.deleted_at IS NULL AND r.sale_id IN ("
    'SELECT p.sale_id FROM sale_payments p JOIN sales s ON s.id = p.sale_id '
    "WHERE p.method = 'gift_card' AND p.gift_card_id = t.id AND s.status <> 'voided' "
    'AND p.deleted_at IS NULL AND s.deleted_at IS NULL '
    'UNION SELECT p.sale_id FROM sale_payments p JOIN sales s ON s.id = p.sale_id '
    "WHERE p.method = 'gift_card' AND p.reference = t.code AND p.gift_card_id IS NULL "
    "AND s.status <> 'voided' AND p.deleted_at IS NULL AND s.deleted_at IS NULL)) AS returned "
    'FROM gift_cards t';

const legacyOrderPaidSql = 'SELECT t.id, t.paid AS cached, (SELECT COALESCE(SUM(p.amount), 0) FROM supplier_payments p '
    'WHERE p.order_id = t.id AND p.cancelled_at IS NULL AND p.deleted_at IS NULL) AS derived '
    'FROM purchase_orders t';

const legacyOrderItemsReceivedSql =
    'SELECT t.id, t.received_qty AS cached, (SELECT COALESCE(SUM(i.qty), 0.0) FROM goods_receipt_items i '
    "JOIN goods_receipts r ON r.id = i.receipt_id WHERE i.order_item_id = t.id AND r.status = 'posted' "
    'AND i.deleted_at IS NULL AND r.deleted_at IS NULL) AS derived FROM purchase_order_items t';

const legacySaleItemsReturnedSql = 'SELECT t.id, t.qty, t.returned_qty AS cached, s.status, '
    '(SELECT COALESCE(SUM(ri.qty), 0.0) FROM return_items ri WHERE ri.sale_item_id = t.id '
    'AND ri.deleted_at IS NULL) AS returned FROM sale_items t JOIN sales s ON s.id = t.sale_id';

const legacySalesSql = 'SELECT t.id, t.status, t.total, t.refunded_total, '
    '(SELECT COALESCE(SUM(r.total), 0) FROM returns r WHERE r.sale_id = t.id AND r.deleted_at IS NULL) '
    'AS refunded, '
    '(SELECT COUNT(*) FROM sale_items si JOIN return_items ri ON ri.sale_item_id = si.id '
    'WHERE si.sale_id = t.id AND ri.deleted_at IS NULL) AS return_lines, '
    '(SELECT COUNT(*) FROM sale_items si WHERE si.sale_id = t.id AND si.qty - '
    '(SELECT COALESCE(SUM(ri.qty), 0) FROM return_items ri WHERE ri.sale_item_id = si.id '
    'AND ri.deleted_at IS NULL) > 0.000000001) AS open_lines FROM sales t';

double _d(Object? v) => (v as num).toDouble();
int _i(Object? v) => (v as num).toInt();
String _s(Object? v) => v! as String;
bool _qtyDiffers(double a, double b) => (a - b).abs() > 1e-6;

/// Every cache mismatch of a v7 file (no writes); empty on a healthy file.
/// [stock] false leaves out the stock part (a file whose `products` lost its
/// v7 cache in the rebuild of E5 G4; the queries are unchanged).
Future<List<LegacyMismatch>> legacyVerifyAll(LegacySql db, {bool stock = true}) async => [
      if (stock) ...await _stock(db),
      ...await _customers(db),
      ...await _suppliers(db),
      ...await _giftCards(db),
      ...await _orderPaid(db),
      ...await _orderItemsReceived(db),
      ...await _saleItemsReturned(db),
      ...await _sales(db),
    ];

Future<List<LegacyMismatch>> _stock(LegacySql db) async => [
      for (final r in await db.select(legacyStockSql))
        if (_qtyDiffers(_d(r['cached']), legacyQtyRound(_d(r['derived']))))
          LegacyMismatch('products', _s(r['id']), 'stock_qty', _d(r['cached']), legacyQtyRound(_d(r['derived']))),
    ];

Future<List<LegacyMismatch>> _customers(LegacySql db) async => [
      for (final r in await db.select(legacyCustomersSql)) ...[
        if (_i(r['debt']) != _i(r['d_debt']))
          LegacyMismatch('customers', _s(r['id']), 'debt_balance', _i(r['debt']), _i(r['d_debt'])),
        if (_i(r['bonus']) != _i(r['d_bonus']))
          LegacyMismatch('customers', _s(r['id']), 'bonus_balance', _i(r['bonus']), _i(r['d_bonus'])),
      ],
    ];

Future<List<LegacyMismatch>> _suppliers(LegacySql db) async => [
      for (final r in await db.select(legacySuppliersSql))
        if (_i(r['cached']) != _i(r['derived']))
          LegacyMismatch('suppliers', _s(r['id']), 'balance', _i(r['cached']), _i(r['derived'])),
    ];

/// The v7 gift card balance derived from one row of [legacyGiftCardsSql].
int legacyGiftBalance(Map<String, Object?> r) =>
    _i(r['voided']) == 1 ? 0 : _i(r['initial_amount']) - _i(r['redeemed']) + _i(r['returned']);

Future<List<LegacyMismatch>> _giftCards(LegacySql db) async {
  final out = <LegacyMismatch>[];
  for (final r in await db.select(legacyGiftCardsSql)) {
    final id = _s(r['id']);
    final voided = _i(r['voided']) == 1;
    final balance = legacyGiftBalance(r);
    final status = _s(r['status']);
    final dStatus = voided
        ? 'blocked'
        : (status == 'active' || status == 'used')
            ? (balance <= 0 ? 'used' : 'active')
            : status;
    if (_i(r['balance']) != balance) out.add(LegacyMismatch('gift_cards', id, 'balance', _i(r['balance']), balance));
    if (status != dStatus) out.add(LegacyMismatch('gift_cards', id, 'status', status, dStatus));
  }
  return out;
}

Future<List<LegacyMismatch>> _orderPaid(LegacySql db) async => [
      for (final r in await db.select(legacyOrderPaidSql))
        if (_i(r['cached']) != _i(r['derived']))
          LegacyMismatch('purchase_orders', _s(r['id']), 'paid', _i(r['cached']), _i(r['derived'])),
    ];

Future<List<LegacyMismatch>> _orderItemsReceived(LegacySql db) async => [
      for (final r in await db.select(legacyOrderItemsReceivedSql))
        if (_qtyDiffers(_d(r['cached']), legacyQtyRound(_d(r['derived']))))
          LegacyMismatch('purchase_order_items', _s(r['id']), 'received_qty', _d(r['cached']),
              legacyQtyRound(_d(r['derived']))),
    ];

Future<List<LegacyMismatch>> _saleItemsReturned(LegacySql db) async {
  final out = <LegacyMismatch>[];
  for (final r in await db.select(legacySaleItemsReturnedSql)) {
    final derived = _s(r['status']) == 'voided' ? _d(r['qty']) : legacyQtyRound(_d(r['returned']));
    if (_qtyDiffers(_d(r['cached']), derived)) {
      out.add(LegacyMismatch('sale_items', _s(r['id']), 'returned_qty', _d(r['cached']), derived));
    }
  }
  return out;
}

Future<List<LegacyMismatch>> _sales(LegacySql db) async {
  final out = <LegacyMismatch>[];
  for (final r in await db.select(legacySalesSql)) {
    final id = _s(r['id']);
    final status = _s(r['status']);
    final voided = status == 'voided';
    final refunded = voided ? _i(r['total']) : _i(r['refunded']);
    if (_i(r['refunded_total']) != refunded) {
      out.add(LegacyMismatch('sales', id, 'refunded_total', _i(r['refunded_total']), refunded));
    }
    final dStatus = (voided || status == 'held')
        ? status
        : _i(r['return_lines']) == 0
            ? 'completed'
            : _i(r['open_lines']) == 0
                ? 'returned'
                : 'partially_returned';
    if (status != dStatus) out.add(LegacyMismatch('sales', id, 'status', status, dStatus));
  }
  return out;
}
