// Invariant registry of the posting engine (SYSTEM_ARCHITECTURE §11.2
// «Инварианты движка проведения», DEVELOPMENT_ROADMAP §7 «Э4»): named,
// read-only checks over the whole database. It generalises
// `SyncAggregates.verifyAll` (the cache check, registered here as `AGG`
// without copying its logic); that method and its callers (the «Проверка
// целостности» screen, the v5 migration) are unchanged.
//
// Which SA §11.2 invariants run on schema v7 (plan_invariants §1):
//
// | id    | v7 part checked here                                              | not on v7 (TODO(E5))          |
// |-------|-------------------------------------------------------------------|-------------------------------|
// | AGG   | every derived cache = its ledger / documents (aggregates.dart)    |                               |
// | I-1   | v8 (E5 G4): stock_balances (qty_on_hand, value) = Σ stock_movements |                             |
// |       | (qty, cost_amount) per (warehouse, variant, batch); the sign of     |                               |
// |       | cost_amount follows qty (cost_adjustment rows: qty = 0)             |                               |
// | I-1c  | the running qty_after chain of each product (single register)   |                               |
// | I-4   | document + its reversal sum to zero in stock, customer and        | money / GL half               |
// |       | supplier ledgers; a voided gift card sale leaves balance 0, blocked |                             |
// | I-6   | no effect or line row without its (posted or reversed) document;  |                               |
// |       | held sales, draft / cancelled counts have no effects              |                               |
// | I-8a  | extra: returned qty ≤ sold per line; refunded total ≤ sale total  | I-8 per payment (Э9)          |
// | I-9   | gift card balance ∈ [0, nominal]; customer debt ≥ 0 unless every  |                               |
// |       | step below zero was a void (OQ-I9; returns: Э0 §22 #2(c))         |                               |
// | I-11  | money columns are INTEGER; document totals = Σ lines (cash        |                               |
// |       | rounding is spread into the line discounts) = Σ payments          |                               |
// | I-2b  | registered by M14: closed shift expected_cash = its report        | I-2 money_movements           |
//
// I-3 (a repeated command changes nothing) is a property of commands, not of
// a state: the property tests check it (test/posting/property/). I-2, I-5,
// I-7, I-12 need v8 tables; they are listed with `sinceSchema: 8` and never
// run on a v7 database. I-10 (deterministic effect ids) has a pure test
// only: v7 stores no effect_id. I-8 belongs to Э9.
//
// Violation texts are developer diagnostics (tests, logs), not UI text.
import 'package:drift/drift.dart';

import 'database.dart';
import 'aggregates.dart';
import 'stock_store.dart';

/// One broken invariant on one row / document.
final class InvariantViolation {
  const InvariantViolation(this.invariant, this.table, this.id, this.detail, {this.reportOnly = false});

  /// Invariant id: `I-1`, `AGG`, …
  final String invariant;
  final String table;
  final String id;
  final String detail;

  /// A finding that is logged but not (yet) a failure: a check not confirmed
  /// on today's data, or behaviour documented as intended (see its detail).
  final bool reportOnly;

  @override
  String toString() => '$invariant $table[$id]: $detail${reportOnly ? ' (report only)' : ''}';
}

/// A named read-only check of a whole database.
abstract class Invariant {
  const Invariant();

  /// `I-1`, `AGG`, … (SA §11.2 numbering; letters for v7 parts and extras).
  String get id;

  /// Where the invariant is defined (developer reference).
  String get doc;

  /// First schema version that has the tables the check reads.
  int get sinceSchema => 7;

  /// Every finding of this check is report-only.
  bool get reportOnly => false;

  Future<List<InvariantViolation>> check(AppDatabase db);
}

/// An invariant given by a function.
final class FnInvariant extends Invariant {
  const FnInvariant(this.id, this.doc, this._check, {this.sinceSchema = 7, this.reportOnly = false});

  @override
  final String id;
  @override
  final String doc;
  @override
  final int sinceSchema;
  @override
  final bool reportOnly;
  final Future<List<InvariantViolation>> Function(AppDatabase db) _check;

  @override
  Future<List<InvariantViolation>> check(AppDatabase db) => _check(db);
}

/// Result of [Invariants.verifyAll].
final class InvariantReport {
  InvariantReport(this.ran, this.findings);

  /// Ids of the invariants that ran.
  final List<String> ran;
  final List<InvariantViolation> findings;

  /// Findings that fail the check.
  List<InvariantViolation> get violations => [for (final f in findings) if (!f.reportOnly) f];

  /// Report-only findings.
  List<InvariantViolation> get notes => [for (final f in findings) if (f.reportOnly) f];

  bool get isClean => violations.isEmpty;

  @override
  String toString() => findings.isEmpty ? 'invariants ${ran.join(', ')}: clean' : findings.join('\n');
}

abstract final class Invariants {
  static final _registered = <String, Invariant>{};

  /// Checks of other modules (core may not import them, `core-no-upward`):
  /// the composition root registers them (lib/app/posting_setup.dart). A
  /// second registration with the same id replaces the first.
  static void register(Invariant invariant) => _registered[invariant.id] = invariant;

  /// Every invariant: the built-in ones, then the registered ones.
  static List<Invariant> get all => [..._builtIn, ..._registered.values];

  /// Runs every invariant whose [Invariant.sinceSchema] ≤ the schema of
  /// [db] (all of [only] when given). Read-only.
  static Future<InvariantReport> verifyAll(AppDatabase db, {Set<String>? only}) async {
    final ran = <String>[];
    final out = <InvariantViolation>[];
    for (final inv in all) {
      if (inv.sinceSchema > db.schemaVersion) continue;
      if (only != null && !only.contains(inv.id)) continue;
      ran.add(inv.id);
      for (final f in await inv.check(db)) {
        out.add(inv.reportOnly && !f.reportOnly
            ? InvariantViolation(f.invariant, f.table, f.id, f.detail, reportOnly: true)
            : f);
      }
    }
    return InvariantReport(ran, out);
  }
}

const _eps = 1e-6;
const _debtKinds = "('debt_sale', 'debt_payment', 'debt_adjust')";
const _bonusKinds = "('bonus_earn', 'bonus_spend', 'bonus_adjust')";

/// Money columns (minor units, D-004): INTEGER wherever they occur.
const moneyColumns = {
  'price', 'cost_price', 'wholesale_price', 'bonus_balance', 'debt_balance', 'debt_limit', 'total_spent', //
  'amount', 'balance_after', 'balance', 'initial_amount', 'paid', 'total', 'subtotal', 'discount_total',
  'cost_total', 'vat_total', 'paid_total', 'change_due', 'bonus_earned', 'refunded_total', 'unit_price',
  'unit_cost', 'discount', 'opening_cash', 'expected_cash', 'counted_cash', 'min_order_total', 'old_price',
  'new_price',
};

final List<Invariant> _builtIn = [
  FnInvariant('AGG', 'D-025, aggregates.dart', _aggregates),
  FnInvariant('I-1', 'SA §11.2 I-1 (v8: qty and value per key)', _stockQty),
  FnInvariant('I-1c', 'SA §11.2 I-1 (running qty_after chain)', _stockChain),
  FnInvariant('I-4', 'SA §11.2 I-4 (journals of v7; money/GL: TODO(E5))', _reversalsSumToZero),
  FnInvariant('I-6', 'SA §11.2 I-6', _noOrphanEffects),
  FnInvariant('I-8a', 'SA §11.2 I-8 (single-branch part)', _returnBounds),
  FnInvariant('I-9', 'SA §11.2 I-9, OQ-I9', _nonNegative),
  FnInvariant('I-11', 'SA §11.2 I-11, D-004, D-008, D-015', _moneyTotals),
  // v8 (never run on v7): TODO(E5) bodies with the v8 journals.
  FnInvariant('I-2', 'SA §11.2 I-2 (money_movements)', _v8Pending, sinceSchema: 8),
  FnInvariant('I-5', 'SA §11.2 I-5 (GL balanced, rebuild = incremental)', _v8Pending, sinceSchema: 8),
  FnInvariant('I-7', 'SA §11.2 I-7 (period locks)', _v8Pending, sinceSchema: 8),
  FnInvariant('I-12', 'SA §11.2 I-12 (closed period GL)', _v8Pending, sinceSchema: 8),
];

// TODO(E5): the v8 checks (money_movements per account, GL debit = credit per
// document and period, period locks and GL checksums).
Future<List<InvariantViolation>> _v8Pending(AppDatabase db) async => const [];

Future<List<Map<String, Object?>>> _rows(AppDatabase db, String sql) async =>
    [for (final r in await db.customSelect(sql).get()) r.data];

double _d(Object? v) => (v as num?)?.toDouble() ?? 0;
int _i(Object? v) => (v as num?)?.toInt() ?? 0;

Future<List<InvariantViolation>> _aggregates(AppDatabase db) async => [
      for (final m in await SyncAggregates.verifyAll(db))
        InvariantViolation('AGG', m.table, m.id, '${m.column}: cached=${m.cached} derived=${m.derived}'),
    ];

/// I-1 v8 (E5 G4): every `stock_balances` key = Σ of its journal (qty and
/// value); a movement's value has the sign of its quantity, only a cost
/// adjustment moves value without quantity (DB §3.4.1 invariant 3).
Future<List<InvariantViolation>> _stockQty(AppDatabase db) async => [
      for (final m in await stockBalanceMismatches(DriftLegacySql(db)))
        InvariantViolation('I-1', 'stock_balances', m.key, '${m.column}=${m.cached} Σ movements=${m.derived}'),
      for (final r in await _rows(
          db,
          'SELECT id, type, qty, cost_amount FROM stock_movements WHERE deleted_at IS NULL AND ('
          "(qty = 0 AND type NOT IN ('cost_adjustment', 'cost_adjustment_reversal') AND cost_amount <> 0) OR "
          '(qty > 0 AND cost_amount < 0) OR (qty < 0 AND cost_amount > 0))'))
        InvariantViolation('I-1', 'stock_movements', r['id']! as String,
            'type=${r['type']} qty=${r['qty']} cost_amount=${r['cost_amount']} (sign)'),
    ];

double _round3(double q) => (q * 1000).roundToDouble() / 1000;

Future<List<InvariantViolation>> _stockChain(AppDatabase db) async {
  final rows = await _rows(
      db, 'SELECT id, product_id, qty, qty_after FROM stock_movements WHERE deleted_at IS NULL ORDER BY product_id, rowid');
  final out = <InvariantViolation>[];
  String? product;
  double? last;
  for (final r in rows) {
    final p = r['product_id']! as String;
    final after = _d(r['qty_after']);
    if (p == product && last != null && (_round3(last + _d(r['qty'])) - after).abs() > _eps) {
      out.add(InvariantViolation('I-1c', 'stock_movements', r['id']! as String,
          'qty_after=$after, previous $last + qty ${r['qty']}'));
    }
    product = p;
    last = after;
  }
  return out;
}

Future<List<InvariantViolation>> _reversalsSumToZero(AppDatabase db) async {
  final out = <InvariantViolation>[];
  // Voided sales: sale + void.
  for (final r in await _rows(
      db,
      'SELECT s.id, '
      "(SELECT COALESCE(SUM(m.qty), 0) FROM stock_movements m WHERE m.doc_type = 'sales' AND m.doc_id = s.id AND m.type IN ('sale', 'sale_void') AND m.deleted_at IS NULL) AS q, "
      "(SELECT COALESCE(SUM(l.amount), 0) FROM customer_ledger l WHERE l.ref_id = s.id AND l.ref_type IN ('sale', 'void') AND l.kind IN $_debtKinds AND l.deleted_at IS NULL) AS d, "
      "(SELECT COALESCE(SUM(l.amount), 0) FROM customer_ledger l WHERE l.ref_id = s.id AND l.ref_type IN ('sale', 'void') AND l.kind IN $_bonusKinds AND l.deleted_at IS NULL) AS b "
      "FROM sales s WHERE s.status = 'voided' AND s.deleted_at IS NULL")) {
    final id = r['id']! as String;
    if (_d(r['q']).abs() > _eps) out.add(InvariantViolation('I-4', 'sales', id, 'stock sale + void = ${r['q']}'));
    if (_i(r['d']) != 0) out.add(InvariantViolation('I-4', 'sales', id, 'debt sale + void = ${r['d']}'));
    final b = _i(r['b']);
    if (b < 0) out.add(InvariantViolation('I-4', 'sales', id, 'bonus sale + void = $b (more taken back than given)'));
    // The void takes the earned bonus back only down to 0 (VoidPoster,
    // `max(0, …)`): the rest stays with the customer by design.
    if (b > 0) {
      out.add(InvariantViolation('I-4', 'sales', id, 'bonus sale + void = $b (claw-back clamped at 0)', reportOnly: true));
    }
  }
  // Reversed goods receipts: the receipt's effects and those of its antipode
  // (E5 G5, DB §1.8 п. 3; a v7 reversal is in place, on the receipt itself).
  const ofReceipt = "(x.doc_id = g.id OR x.doc_id IN (SELECT a.id FROM goods_receipts a WHERE a.reversal_of = g.id))";
  for (final r in await _rows(
      db,
      'SELECT g.id, '
      "(SELECT COALESCE(SUM(x.qty), 0) FROM stock_movements x WHERE x.doc_type = 'goods_receipts' AND $ofReceipt AND x.deleted_at IS NULL) AS q, "
      "(SELECT COALESCE(SUM(x.amount), 0) FROM supplier_ledger x WHERE x.doc_type = 'goods_receipts' AND $ofReceipt AND x.deleted_at IS NULL) AS s "
      "FROM goods_receipts g WHERE g.status = 'reversed' AND g.deleted_at IS NULL")) {
    final id = r['id']! as String;
    if (_d(r['q']).abs() > _eps) out.add(InvariantViolation('I-4', 'goods_receipts', id, 'stock receipt + reversal = ${r['q']}'));
    if (_i(r['s']) != 0) out.add(InvariantViolation('I-4', 'goods_receipts', id, 'supplier receipt + reversal = ${r['s']}'));
  }
  // Cancelled supplier payments.
  for (final r in await _rows(
      db,
      'SELECT p.id, '
      "(SELECT COALESCE(SUM(l.amount), 0) FROM supplier_ledger l WHERE l.doc_id = p.id AND l.doc_type = 'supplier_payments' AND l.deleted_at IS NULL) AS s "
      'FROM supplier_payments p WHERE p.cancelled_at IS NOT NULL AND p.deleted_at IS NULL')) {
    if (_i(r['s']) != 0) {
      out.add(InvariantViolation('I-4', 'supplier_payments', r['id']! as String, 'payment + cancel = ${r['s']}'));
    }
  }
  // Voided gift card sales: the card is emptied and blocked.
  for (final r in await _rows(
      db,
      'SELECT s.id, g.balance, g.status FROM gift_card_sales s JOIN gift_cards g ON g.id = s.gift_card_id '
      "WHERE s.status = 'voided' AND s.deleted_at IS NULL")) {
    if (_i(r['balance']) != 0 || r['status'] != 'blocked') {
      out.add(InvariantViolation(
          'I-4', 'gift_card_sales', r['id']! as String, 'voided: card balance=${r['balance']} status=${r['status']}'));
    }
  }
  return out;
}

/// `(table, label, SQL returning ids of offending rows)`.
const _orphanQueries = [
  ('stock_movements', 'sale/void movement without a posted sale',
      "SELECT m.id FROM stock_movements m WHERE m.doc_type = 'sales' AND NOT EXISTS "
          "(SELECT 1 FROM sales s WHERE s.id = m.doc_id AND s.status <> 'held')"),
  ('stock_movements', 'void movement of a sale that is not voided',
      "SELECT m.id FROM stock_movements m WHERE m.type = 'sale_void' AND NOT EXISTS "
          "(SELECT 1 FROM sales s WHERE s.id = m.doc_id AND s.status = 'voided')"),
  ('stock_movements', 'return movement without its return',
      "SELECT m.id FROM stock_movements m WHERE m.doc_type = 'returns' AND NOT EXISTS (SELECT 1 FROM returns r WHERE r.id = m.doc_id)"),
  ('stock_movements', 'receipt movement without a posted/reversed receipt',
      "SELECT m.id FROM stock_movements m WHERE m.doc_type = 'goods_receipts' AND NOT EXISTS "
          "(SELECT 1 FROM goods_receipts g WHERE g.id = m.doc_id AND g.status IN ('posted', 'reversed'))"),
  ('stock_movements', 'reversal movement of a receipt that is not reversed',
      "SELECT m.id FROM stock_movements m WHERE m.doc_type = 'goods_receipts' AND m.type = 'receipt_reversal' AND NOT EXISTS "
          "(SELECT 1 FROM goods_receipts g WHERE g.status = 'reversed' AND (g.id = m.doc_id OR g.id = "
          '(SELECT a.reversal_of FROM goods_receipts a WHERE a.id = m.doc_id)))'),
  ('stock_movements', 'count movement without a completed count',
      "SELECT m.id FROM stock_movements m WHERE m.doc_type = 'inventory_counts' AND NOT EXISTS "
          "(SELECT 1 FROM inventory_counts c WHERE c.id = m.doc_id AND c.status = 'completed')"),
  ('customer_ledger', 'sale/void entry without a posted sale',
      "SELECT l.id FROM customer_ledger l WHERE l.ref_type IN ('sale', 'void') AND NOT EXISTS "
          "(SELECT 1 FROM sales s WHERE s.id = l.ref_id AND s.status <> 'held')"),
  ('customer_ledger', 'void entry of a sale that is not voided',
      "SELECT l.id FROM customer_ledger l WHERE l.ref_type = 'void' AND NOT EXISTS "
          "(SELECT 1 FROM sales s WHERE s.id = l.ref_id AND s.status = 'voided')"),
  ('customer_ledger', 'return entry without its return',
      "SELECT l.id FROM customer_ledger l WHERE l.ref_type = 'return' AND NOT EXISTS (SELECT 1 FROM returns r WHERE r.id = l.ref_id)"),
  ('supplier_ledger', 'receipt entry without its receipt',
      "SELECT l.id FROM supplier_ledger l WHERE l.doc_type = 'goods_receipts' AND NOT EXISTS (SELECT 1 FROM goods_receipts g WHERE g.id = l.doc_id)"),
  ('supplier_ledger', 'receipt reversal entry of a receipt that is not reversed',
      "SELECT l.id FROM supplier_ledger l WHERE l.kind = 'receipt_reversal' AND NOT EXISTS "
          "(SELECT 1 FROM goods_receipts g WHERE g.status = 'reversed' AND (g.id = l.doc_id OR g.id = "
          '(SELECT a.reversal_of FROM goods_receipts a WHERE a.id = l.doc_id)))'),
  ('supplier_ledger', 'payment entry without its payment',
      "SELECT l.id FROM supplier_ledger l WHERE l.doc_type = 'supplier_payments' AND NOT EXISTS (SELECT 1 FROM supplier_payments p WHERE p.id = l.doc_id)"),
  ('supplier_ledger', 'payment cancel entry of a payment that is not cancelled',
      "SELECT l.id FROM supplier_ledger l WHERE l.kind = 'payment_cancel' AND NOT EXISTS "
          '(SELECT 1 FROM supplier_payments p WHERE p.id = l.doc_id AND p.cancelled_at IS NOT NULL)'),
  ('sale_items', 'line without its sale', 'SELECT i.id FROM sale_items i WHERE NOT EXISTS (SELECT 1 FROM sales s WHERE s.id = i.sale_id)'),
  ('sale_payments', 'payment without a posted sale',
      "SELECT p.id FROM sale_payments p WHERE NOT EXISTS (SELECT 1 FROM sales s WHERE s.id = p.sale_id AND s.status <> 'held')"),
  ('return_items', 'line without its return', 'SELECT i.id FROM return_items i WHERE NOT EXISTS (SELECT 1 FROM returns r WHERE r.id = i.return_id)'),
  ('returns', 'return of a sale that is held or missing',
      "SELECT r.id FROM returns r WHERE NOT EXISTS (SELECT 1 FROM sales s WHERE s.id = r.sale_id AND s.status <> 'held')"),
  ('goods_receipt_items', 'line without its receipt',
      'SELECT i.id FROM goods_receipt_items i WHERE NOT EXISTS (SELECT 1 FROM goods_receipts g WHERE g.id = i.receipt_id)'),
  ('gift_card_sale_payments', 'payment without its gift card sale',
      'SELECT p.id FROM gift_card_sale_payments p WHERE NOT EXISTS (SELECT 1 FROM gift_card_sales s WHERE s.id = p.sale_id)'),
  ('gift_card_sales', 'gift card sale without its card',
      'SELECT s.id FROM gift_card_sales s WHERE NOT EXISTS (SELECT 1 FROM gift_cards g WHERE g.id = s.gift_card_id)'),
  ('cash_movements', 'cash operation without its shift',
      'SELECT c.id FROM cash_movements c WHERE NOT EXISTS (SELECT 1 FROM shifts s WHERE s.id = c.shift_id)'),
  ('inventory_count_items', 'line without its count',
      'SELECT i.id FROM inventory_count_items i WHERE NOT EXISTS (SELECT 1 FROM inventory_counts c WHERE c.id = i.count_id)'),
];

Future<List<InvariantViolation>> _noOrphanEffects(AppDatabase db) async => [
      for (final (table, label, sql) in _orphanQueries)
        for (final r in await _rows(db, sql)) InvariantViolation('I-6', table, r['id']! as String, label),
    ];

Future<List<InvariantViolation>> _returnBounds(AppDatabase db) async {
  final out = <InvariantViolation>[];
  for (final r in await _rows(
      db,
      'SELECT i.id, i.qty, (SELECT COALESCE(SUM(ri.qty), 0) FROM return_items ri WHERE ri.sale_item_id = i.id AND ri.deleted_at IS NULL) AS back '
      'FROM sale_items i WHERE i.deleted_at IS NULL')) {
    if (_d(r['back']) > _d(r['qty']) + _eps) {
      out.add(InvariantViolation('I-8a', 'sale_items', r['id']! as String, 'returned ${r['back']} > sold ${r['qty']}'));
    }
  }
  for (final r in await _rows(db, 'SELECT id, total, refunded_total FROM sales WHERE refunded_total > total AND deleted_at IS NULL')) {
    out.add(InvariantViolation('I-8a', 'sales', r['id']! as String, 'refunded ${r['refunded_total']} > total ${r['total']}'));
  }
  return out;
}

Future<List<InvariantViolation>> _nonNegative(AppDatabase db) async {
  final out = <InvariantViolation>[];
  for (final r in await _rows(
      db, 'SELECT id, balance, initial_amount FROM gift_cards WHERE (balance < 0 OR balance > initial_amount) AND deleted_at IS NULL')) {
    out.add(InvariantViolation('I-9', 'gift_cards', r['id']! as String, 'balance ${r['balance']} ∉ [0, ${r['initial_amount']}]'));
  }
  // Debt below zero is an advance only when every step that took it below
  // zero (or deeper) was a void of a sale paid partly on debt whose debt
  // was already paid (OQ-I9, OQ-E0-12). Since Э0 (CANON §22 #2(c)) a return
  // refunded to debt never goes below zero: ReturnPoster refuses it.
  final negative = await _rows(db, 'SELECT id FROM customers WHERE debt_balance < 0 AND deleted_at IS NULL');
  for (final c in negative) {
    final id = c['id']! as String;
    final entries = await db.customSelect(
        'SELECT id, kind, amount, ref_type FROM customer_ledger WHERE customer_id = ? AND kind IN $_debtKinds '
        'AND deleted_at IS NULL ORDER BY rowid',
        variables: [Variable.withString(id)]).get();
    var balance = 0;
    for (final e in entries) {
      final amount = e.read<int>('amount');
      final next = balance + amount;
      final refund = e.read<String>('kind') == 'debt_adjust' && e.readNullable<String>('ref_type') == 'void';
      if (next < 0 && next < balance && !refund) {
        out.add(InvariantViolation('I-9', 'customers', id,
            'debt went to $next by ${e.read<String>('kind')}/${e.readNullable<String>('ref_type')} ${e.read<String>('id')}'));
      }
      balance = next;
    }
  }
  for (final r in await _rows(db, 'SELECT id, bonus_balance FROM customers WHERE bonus_balance < 0 AND deleted_at IS NULL')) {
    out.add(InvariantViolation('I-9', 'customers', r['id']! as String, 'bonus balance ${r['bonus_balance']} < 0',
        reportOnly: true));
  }
  return out;
}

Future<List<InvariantViolation>> _moneyTotals(AppDatabase db) async {
  final out = <InvariantViolation>[];
  // Type clause: money columns are INTEGER.
  for (final t in db.allTables) {
    final name = t.actualTableName;
    for (final col in await _rows(db, 'PRAGMA table_info("$name")')) {
      final c = col['name']! as String;
      if (moneyColumns.contains(c) && (col['type']! as String).toUpperCase() != 'INTEGER') {
        out.add(InvariantViolation('I-11', name, c, 'money column of type ${col['type']}'));
      }
    }
  }
  // Sales: Σ lines = total = subtotal − discount = Σ applied payments.
  for (final r in await _rows(
      db,
      'SELECT s.id, s.total, s.subtotal, s.discount_total, s.paid_total, '
      '(SELECT COALESCE(SUM(i.total), 0) FROM sale_items i WHERE i.sale_id = s.id AND i.deleted_at IS NULL) AS lines, '
      '(SELECT COALESCE(SUM(p.amount), 0) FROM sale_payments p WHERE p.sale_id = s.id AND p.deleted_at IS NULL) AS pays '
      "FROM sales s WHERE s.status <> 'held' AND s.deleted_at IS NULL")) {
    final id = r['id']! as String;
    final total = _i(r['total']);
    if (_i(r['lines']) != total) out.add(InvariantViolation('I-11', 'sales', id, 'total $total ≠ Σ lines ${r['lines']}'));
    if (_i(r['subtotal']) - _i(r['discount_total']) != total) {
      out.add(InvariantViolation('I-11', 'sales', id, 'subtotal ${r['subtotal']} − discount ${r['discount_total']} ≠ total $total'));
    }
    if (_i(r['pays']) != total || _i(r['paid_total']) != total) {
      out.add(InvariantViolation('I-11', 'sales', id, 'total $total, paid_total ${r['paid_total']}, Σ payments ${r['pays']}'));
    }
  }
  for (final r in await _rows(
      db,
      'SELECT r.id, r.total, (SELECT COALESCE(SUM(i.amount), 0) FROM return_items i WHERE i.return_id = r.id AND i.deleted_at IS NULL) AS lines '
      'FROM returns r WHERE r.deleted_at IS NULL')) {
    if (_i(r['lines']) != _i(r['total'])) {
      out.add(InvariantViolation('I-11', 'returns', r['id']! as String, 'total ${r['total']} ≠ Σ lines ${r['lines']}'));
    }
  }
  for (final r in await _rows(
      db,
      'SELECT s.id, s.amount, (SELECT COALESCE(SUM(p.amount), 0) FROM gift_card_sale_payments p WHERE p.sale_id = s.id AND p.deleted_at IS NULL) AS pays '
      'FROM gift_card_sales s WHERE s.deleted_at IS NULL')) {
    if (_i(r['pays']) != _i(r['amount'])) {
      out.add(InvariantViolation('I-11', 'gift_card_sales', r['id']! as String, 'nominal ${r['amount']} ≠ Σ payments ${r['pays']}'));
    }
  }
  // Receipts: total = Σ round(qty × unit cost) per line (ReceiptLineInput.total).
  // The v5 opening receipts («Начальный остаток (синхронизация)») have
  // total 0 by design.
  final lines = <String, int>{};
  for (final r in await _rows(db, 'SELECT receipt_id, qty, unit_cost FROM goods_receipt_items WHERE deleted_at IS NULL')) {
    final id = r['receipt_id']! as String;
    lines[id] = (lines[id] ?? 0) + (_d(r['qty']) * _i(r['unit_cost'])).round();
  }
  // (an antipode has no lines: its total is the reversed receipt's, E5 G5)
  for (final r in await db
      .customSelect('SELECT id, total, note FROM goods_receipts WHERE deleted_at IS NULL AND reversal_of IS NULL')
      .get()) {
    final id = r.read<String>('id');
    if (r.readNullable<String>('note') == syncOpeningNote) continue;
    final sum = lines[id] ?? 0;
    if (sum != r.read<int>('total')) {
      out.add(InvariantViolation('I-11', 'goods_receipts', id, 'total ${r.read<int>('total')} ≠ Σ lines $sum'));
    }
  }
  return out;
}
