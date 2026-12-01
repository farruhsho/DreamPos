// Self-check of the golden comparison (E5 G1a, test/support/golden_harness.dart;
// replaces the Э4 legacy-vs-legacy self-check of the shadow harness): the
// recorded golden of a scenario is reproduced; a deliberately different step
// or seed is reported with every difference; the canonical dump (still used
// by the property tests and the frozen-chain tests) labels effect ids from
// their source and relabels ids in text.
import 'package:drift/drift.dart' hide isNull;
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/registries/audit_codes.g.dart';
import 'package:dreampos/domain/errors.dart';
import 'package:dreampos/domain/posting/command_context.dart';
import 'package:dreampos/modules/m07_purchasing/domain/supplier_service.dart';
import 'package:dreampos/modules/m08_pos/domain/sale_service.dart';
import 'package:dreampos/modules/m14_shifts/domain/shift_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers.dart';
import '../support/canonical_dump.dart';
import '../support/golden_harness.dart';
import 'pos_shadow_fixtures.dart';

GoldenStep _ctxCheckout({double qty = 1}) {
  final r = sale([line(milk, qty, 1000)], [PaymentInput('cash', (qty * 1000).round())], cashier: managerId, orderPct: 25);
  final ctx = CommandContext(Actor.user(managerId), now: now);
  return GoldenStep('checkout with ctx', (db) => SaleService(db).checkout(r, ctx: ctx), describe: describeCheckout);
}

void main() {
  test('the recorded golden is reproduced', () async {
    final report = await runGolden(golden: 'pos_ctx', seed: seedPos, steps: [_ctxCheckout()]);
    expect(report.isClean, isTrue, reason: '$report');
  });

  test('every difference of a step is reported (outcome and facts)', () async {
    final report = await runGolden(golden: 'pos_ctx', seed: seedPos, steps: [
      GoldenStep('checkout with ctx', (db) async {
        await _ctxCheckout(qty: 2).run(db);
        await db.audit(AuditCodes.shiftOpen, userId: ownerId);
        return null;
      }),
    ]);
    expect(report.isClean, isFalse);
    final text = '$report';
    expect(text, contains('outcome: golden ok(sale #1'));
    expect(text, contains('doc.sales.#1'));
    expect(text, contains('audit'));
    expect(text, contains('product.$milk'));
  });

  test('a refusal where the golden posted is reported', () async {
    final report = await runGolden(golden: 'pos_ctx', seed: seedPos, steps: [
      GoldenStep('checkout with ctx', (db) async => throw BusinessException('nope', code: 'x')),
    ]);
    expect(report.isClean, isFalse);
    expect(report.steps.single.outcome.error, contains('code: x'));
    expect(report.steps.single.factDiffs, isNotEmpty);
  });

  test('a different seed is reported', () async {
    final report = await runGolden(
        golden: 'pos_ctx',
        seed: (db) async {
          await seedPos(db);
          await db.into(db.suppliers).insert(SuppliersCompanion.insert(id: '00000000-0000-4000-8000-0000000000aa', name: 'x'));
        },
        steps: [_ctxCheckout()]);
    expect(report.seedDiffs, isNotEmpty);
  });

  test('a scenario that does not match the golden steps is refused', () async {
    expect(() => runGolden(golden: 'pos_ctx', seed: seedPos, steps: const []), throwsStateError);
    expect(() => runGolden(golden: 'pos_ctx', seed: seedPos, steps: [GoldenStep('other name', (db) async => null)]),
        throwsStateError);
  });

  test('the dump labels the legacy effect id from its source and relabels ids in text', () async {
    const owner = '00000000-0000-4000-8000-000000000001';
    const supplier = '00000000-0000-4000-8000-000000000021';
    final db = memoryDb();
    addTearDown(db.close);
    await db.into(db.users).insert(UsersCompanion.insert(id: owner, name: 'Owner', role: Role.owner.name, pinHash: 'h', pinSalt: 's'));
    await db.into(db.suppliers).insert(SuppliersCompanion.insert(id: supplier, name: 'Supplier', balance: const Value(5000)));
    final keep = await allIds(db);
    await ShiftService(db).open(userId: owner, openingCash: 10000);
    await SupplierLedgerService(db).pay(supplierId: supplier, amount: 1200, method: 'card', userId: owner);
    final p = await db.select(db.supplierPayments).getSingle();
    await SupplierLedgerService(db).cancelPayment(p.id, reason: 'mistake', userId: owner);
    final dump = await canonicalDump(db, keepIds: keep);
    final ledger = dump.tables['supplier_ledger']!;
    expect(ledger.map((r) => r.label), contains(startsWith('effect(payment_cancel,supplier_payments#')));
    final cancelAudit = dump.tables['audit_log']!.where((r) => r.cols['action'] == AuditCodes.supplierPaymentCancel);
    expect(cancelAudit.single.cols['details'], contains('supplier_payments#0'));
    final uuids = RegExp(r'[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}').allMatches(dump.toString());
    expect(uuids.map((m) => m[0]).where((id) => !keep.contains(id)), isEmpty);
  });
}
