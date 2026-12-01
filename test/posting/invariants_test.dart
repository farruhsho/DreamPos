// Invariant registry (lib/core/db/invariants.dart, SA §11.2): a healthy
// database reports nothing; each v7 invariant reports a hand-made violation;
// the v8 entries never run on v7; AGG is SyncAggregates.verifyAll unchanged.
// I-10 (deterministic effect ids, no effect_id column on v7) is a pure
// property of EffectKey / ReversalId.
import 'dart:math';

import 'package:drift/drift.dart' show Variable, driftRuntimeOptions;
import 'package:dreampos/core/db/aggregates.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/db/invariants.dart';
import 'package:dreampos/core/ids/effect_key.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/modules/m02_onboarding/data/demo_seed.dart';
import 'package:dreampos/modules/m03_access/domain/auth_service.dart';
import 'package:dreampos/modules/m14_shifts/domain/shift_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers.dart';
import 'property/scenario.dart';
import '../support/catalog_builders.dart';

void main() {
  late AppDatabase db;

  /// A small world with every kind of document: two sales (one voided, one
  /// partly returned to the customer's account — within the open debt since
  /// Э0, §22 #2(c)), a receipt and its reversal,
  /// a cancelled supplier payment, a voided gift card sale, a closed shift.
  setUp(() async {
    const seed = 424242;
    final steps = <Cmd>[
      Checkout(Who.owner, lines: [(0, 2), (1, 1)], pay: 'debt', customer: 0)..commandId = '$seed-s1',
      Checkout(Who.owner, lines: [(0, 1)], pay: 'bonus', customer: 0)..commandId = '$seed-s2',
      VoidCmd(Who.owner, sale: 1),
      ReturnCmd(Who.owner, sale: 0, mask: 1, quarters: 2, method: 'debt')..commandId = '$seed-r1',
      Receipt(Who.owner, lines: [(0, 5, 300, 0)], supplier: 0)..commandId = '$seed-g1',
      ReverseReceipt(Who.owner, receipt: 0),
      SupplierPay(Who.owner, supplier: 0, amount: 1000, method: 'card', overpay: true)..commandId = '$seed-p1',
      CancelSupplierPay(Who.owner, payment: 0),
      GiftSell(Who.owner, code: 'INVTEST01', amount: 5000, method: 'cash')..commandId = '$seed-gc1',
      GiftVoid(Who.owner, sale: 0),
      CloseShift(Who.owner, diff: 0),
      OpenShift(Who.owner, opening: 0)..commandId = '$seed-sh',
    ];
    db = memoryDb();
    final result = await runScenario(seed,
        cmds: steps,
        db: db,
        fixed: Setup.of(products: const [
          ProductSpec(price: 1000, cost: 600, kg: false, track: true, minus: false, vat: 12, warranty: 0, stock: 20),
          ProductSpec(price: 400, cost: 250, kg: false, track: true, minus: false, vat: 0, warranty: 0, stock: 10),
        ], customers: const [
          (limit: 300000, pct: 0, bonus: 3000),
        ]));
    expect(result.failure, isNull, reason: result.trace);
    expect(result.log.where((l) => l.outcome.startsWith('refused') || l.outcome == 'noop'), isEmpty,
        reason: result.trace);
  });
  tearDown(() => db.close());

  Future<List<String>> idsOf(String invariant) async =>
      [for (final v in (await Invariants.verifyAll(db, only: {invariant})).violations) '${v.table}:${v.detail}'];

  Future<String> one(String sql) async => (await db.customSelect(sql).getSingle()).data.values.first! as String;

  test('a healthy database: every v7 invariant runs and reports nothing', () async {
    final r = await Invariants.verifyAll(db);
    expect(r.findings, isEmpty, reason: '$r');
    expect(r.ran, containsAll(['AGG', 'I-1', 'I-1c', 'I-4', 'I-6', 'I-8a', 'I-9', 'I-11', 'I-2b']));
    // E5 G1b: the database is v8, so the v8 checks run too (their bodies come
    // with the v8 journals, G6/G9c; was: never run on v7).
    expect(r.ran, containsAll(['I-2', 'I-5', 'I-7', 'I-12']));
    expect(db.schemaVersion, 8);
  });

  test('the demo data reports nothing', () async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final demo = memoryDb();
    addTearDown(demo.close);
    final owner = await AuthService(demo).createUser(name: 'Owner', role: Role.owner, pin: '2580');
    await DemoSeeder(demo).seed(ownerId: owner.id);
    await ShiftService(demo).open(userId: owner.id, openingCash: 1000);
    final r = await Invariants.verifyAll(demo);
    expect(r.findings, isEmpty, reason: '$r');
  });

  test('AGG is SyncAggregates.verifyAll; I-1 and I-1c see a broken stock', () async {
    // E5 G4: the v8 journal and its `stock_balances` cache
    final p = await one("SELECT product_id FROM stock_movements WHERE doc_type = 'sales' AND type = 'sale' LIMIT 1");
    await db.customStatement('UPDATE stock_balances SET qty_on_hand = qty_on_hand + 1 WHERE variant_id = ?', [p]);
    final agg = await SyncAggregates.verifyAll(db);
    expect(await idsOf('AGG'), [for (final m in agg) '${m.table}:${m.column}: cached=${m.cached} derived=${m.derived}']);
    expect(await idsOf('I-1'), hasLength(1));
    final m = await one('SELECT id FROM stock_movements WHERE product_id = \'$p\' ORDER BY rowid DESC LIMIT 1');
    await db.customStatement('UPDATE stock_movements SET qty_after = qty_after + 5 WHERE id = ?', [m]);
    expect(await idsOf('I-1c'), isNotEmpty);
  });

  test('I-4: a void, a reversal, a cancel and a gift card void must sum to zero', () async {
    final voided = await one("SELECT id FROM sales WHERE status = 'voided'");
    final p = await one('SELECT product_id FROM sale_items WHERE sale_id = \'$voided\'');
    await insertRawMovement(db, id: 'x1', productId: p, type: 'sale_void', qty: 1, qtyAfter: 0, docType: 'sales', docId: voided);
    final receipt = await one("SELECT id FROM goods_receipts WHERE status = 'reversed'");
    // E5 G5: the journal rows carry their document (`doc_id`); a v8 reversal
    // is the antipode (its rows have the antipode's id)
    await db.customStatement(
        "DELETE FROM supplier_ledger WHERE kind = 'receipt_reversal' AND (doc_id = ? OR doc_id IN "
        '(SELECT id FROM goods_receipts WHERE reversal_of = ?))',
        [receipt, receipt]);
    final pay = await one('SELECT id FROM supplier_payments WHERE cancelled_at IS NOT NULL');
    await db.customStatement("UPDATE supplier_ledger SET amount = amount + 1 WHERE doc_id = ? AND kind = 'payment_cancel'", [pay]);
    await db.customStatement("UPDATE gift_cards SET balance = 10 WHERE code = 'INVTEST01'");
    expect(await idsOf('I-4'), [
      'sales:stock sale + void = 1.0',
      startsWith('goods_receipts:supplier receipt + reversal = '),
      'supplier_payments:payment + cancel = 1',
      'gift_card_sales:voided: card balance=10 status=blocked',
    ]);
  });

  test('I-6: effects need a posted document; a held sale and a draft count have none', () async {
    final sale = await one("SELECT id FROM sales WHERE status = 'partially_returned' OR status = 'returned'");
    final count = '00000000-0000-4000-8000-00000000c001';
    await db.customStatement(
        "INSERT INTO inventory_counts (id, number, status) VALUES (?, 99, 'draft')", [count]);
    final p = await one('SELECT id FROM products LIMIT 1');
    await insertRawMovement(db,
        id: 'x2', productId: p, type: 'inventory', qty: 0, qtyAfter: 0, docType: 'inventory_counts', docId: count);
    expect(await idsOf('I-6'), isNot(contains(startsWith('sale_payments'))));
    await db.customStatement("UPDATE sales SET status = 'held' WHERE id = ?", [sale]);
    final found = await idsOf('I-6');
    expect(found, containsAll([
      'stock_movements:sale/void movement without a posted sale',
      'stock_movements:count movement without a completed count',
      'customer_ledger:sale/void entry without a posted sale',
      'sale_payments:payment without a posted sale',
      'returns:return of a sale that is held or missing',
    ]));
  });

  test('I-8a: returned quantity and refunds are bounded by the sale', () async {
    final item = await one('SELECT sale_item_id FROM return_items LIMIT 1');
    await db.customStatement('UPDATE return_items SET qty = qty + 100 WHERE sale_item_id = ?', [item]);
    await db.customStatement('UPDATE sales SET refunded_total = total + 1 WHERE id = (SELECT sale_id FROM sale_items WHERE id = ?)', [item]);
    expect(await idsOf('I-8a'), [startsWith('sale_items:returned '), startsWith('sales:refunded ')]);
  });

  test('I-9: card balance within nominal; negative debt only from a void (OQ-I9; returns: Э0 §22 #2(c))', () async {
    // The debt return in setUp stayed within the open debt (1 200 on debt,
    // 1 000 refunded): a return never takes the debt below zero since Э0.
    final c = await one('SELECT id FROM customers LIMIT 1');
    Future<int> debt() async =>
        (await db.customSelect('SELECT debt_balance FROM customers WHERE id = ?', variables: [Variable.withString(c)]).getSingle())
            .read<int>('debt_balance');
    expect(await debt(), 200);
    expect(await idsOf('I-9'), isEmpty);
    // A void of a sale whose debt was already paid may still go below zero
    // (OQ-I9, OQ-E0-12) …
    await db.customStatement(
        "INSERT INTO customer_ledger (id, customer_id, kind, amount, balance_after, ref_type) VALUES ('x3', ?, 'debt_adjust', -500, -300, 'void')",
        [c]);
    await db.customStatement('UPDATE customers SET debt_balance = debt_balance - 500 WHERE id = ?', [c]);
    expect(await idsOf('I-9'), isEmpty);
    // … a return refunded to debt no longer may (it was accepted until Э0).
    await db.customStatement(
        "INSERT INTO customer_ledger (id, customer_id, kind, amount, balance_after, ref_type) VALUES ('x5', ?, 'debt_adjust', -100, -400, 'return')",
        [c]);
    await db.customStatement('UPDATE customers SET debt_balance = debt_balance - 100 WHERE id = ?', [c]);
    expect(await idsOf('I-9'), [startsWith('customers:debt went to -400 by debt_adjust/return')]);
    await db.customStatement("DELETE FROM customer_ledger WHERE id = 'x5'");
    await db.customStatement('UPDATE customers SET debt_balance = debt_balance + 100 WHERE id = ?', [c]);
    await db.customStatement(
        "INSERT INTO customer_ledger (id, customer_id, kind, amount, balance_after) VALUES ('x4', ?, 'debt_payment', -100000, -100000)",
        [c]);
    await db.customStatement('UPDATE customers SET debt_balance = debt_balance - 100000 WHERE id = ?', [c]);
    await db.customStatement("UPDATE gift_cards SET initial_amount = 1, balance = 2 WHERE code = 'INVTEST01'");
    expect(await idsOf('I-9'), [startsWith('gift_cards:balance 2'), startsWith('customers:debt went to ')]);
  });

  test('I-11: document totals equal their lines and payments; money columns are INTEGER', () async {
    expect(await idsOf('I-11'), isEmpty);
    final sale = await one("SELECT id FROM sales WHERE status = 'voided'");
    await db.customStatement('UPDATE sale_items SET total = total + 1 WHERE id = (SELECT id FROM sale_items WHERE sale_id = ? LIMIT 1)', [sale]);
    await db.customStatement('UPDATE returns SET total = total + 1');
    await db.customStatement('UPDATE gift_card_sales SET amount = amount + 1');
    await db.customStatement('UPDATE goods_receipts SET total = total + 1');
    final found = await idsOf('I-11');
    expect(found, containsAll([
      startsWith('sales:total '),
      startsWith('returns:total '),
      startsWith('gift_card_sales:nominal '),
      startsWith('goods_receipts:total '),
    ]));
  });

  test('I-2b: a closed shift keeps the expected cash its report gives', () async {
    final s = await one("SELECT id FROM shifts WHERE status = 'closed'");
    await db.customStatement('UPDATE shifts SET expected_cash = expected_cash + 7 WHERE id = ?', [s]);
    expect(await idsOf('I-2b'), [startsWith('shifts:expected_cash at close')]);
  });

  test('report-only findings do not fail; register replaces by id', () async {
    Invariants.register(FnInvariant('T-1', 'test', (_) async => [const InvariantViolation('T-1', 't', '1', 'x')],
        reportOnly: true));
    addTearDown(() => Invariants.register(FnInvariant('T-1', 'test', (_) async => const [])));
    final r = await Invariants.verifyAll(db, only: {'T-1'});
    expect(r.isClean, isTrue);
    expect(r.notes.single.reportOnly, isTrue);
    Invariants.register(FnInvariant('T-1', 'test', (_) async => const []));
    expect(Invariants.all.where((i) => i.id == 'T-1'), hasLength(1));
  });

  group('I-10 (pure: v7 stores no effect_id)', () {
    test('effect keys are deterministic, distinct per part and sub; reversal ids are stable', () {
      final r = Random(10);
      final docs = DocTypes.documents.toList()..sort();
      final kinds = (EffectKinds.all.toList()..sort()).where((k) => !k.startsWith('gl.')).toList();
      final seen = <String, String>{};
      for (var i = 0; i < 2000; i++) {
        final doc = docs[r.nextInt(docs.length)];
        final id = 'doc-${r.nextInt(50)}';
        final kind = kinds[r.nextInt(kinds.length)];
        final line = r.nextInt(5);
        final sub = r.nextBool() ? null : r.nextInt(3);
        final name = '$doc:$id:$kind:$line:$sub';
        final key = effectKey(doc, id, kind, line, sub);
        expect(effectKey(doc, id, kind, line, sub), key);
        final prior = seen[key];
        expect(prior == null || prior == name, isTrue, reason: '$key: $prior vs $name');
        seen[key] = name;
        expect(reversalId(doc, id), reversalId(doc, id));
        expect(reversalId(doc, id), isNot(key));
      }
      // A mirror has no mirror («сторно сторно запрещено»).
      expect(() => mirrorOf(mirrorOf(kinds.first)), throwsArgumentError);
    });
  });
}
