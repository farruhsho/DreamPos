// Self-check of the Э4 shadow-comparison harness (plan_engine §13.2–13.3):
// today's services against themselves must give no difference (the dump
// ignores random ids and timestamps), and a deliberately different "engine"
// side must be reported with every difference of every step.
import 'package:drift/drift.dart' hide isNull;
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/registries/audit_codes.g.dart';
import 'package:dreampos/domain/errors.dart';
import 'package:dreampos/modules/m07_purchasing/domain/supplier_service.dart';
import 'package:dreampos/modules/m08_pos/domain/sale_service.dart';
import 'package:dreampos/modules/m14_shifts/domain/shift_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers.dart';
import '../support/canonical_dump.dart';
import '../support/shadow_harness.dart';

const _owner = '00000000-0000-4000-8000-000000000001';
const _milk = '00000000-0000-4000-8000-000000000011';
const _bread = '00000000-0000-4000-8000-000000000012';
const _supplier = '00000000-0000-4000-8000-000000000021';

Future<void> _seed(AppDatabase db) async {
  await db.into(db.users).insert(UsersCompanion.insert(id: _owner, name: 'Owner', role: Role.owner.name, pinHash: 'h', pinSalt: 's'));
  await db.into(db.products).insert(ProductsCompanion.insert(
      id: _milk, name: 'Milk', price: 1000, costPrice: const Value(600), stockQty: const Value(10)));
  await db.into(db.products).insert(ProductsCompanion.insert(
      id: _bread, name: 'Bread', price: 400, costPrice: const Value(250), stockQty: const Value(5)));
  await db.into(db.suppliers).insert(SuppliersCompanion.insert(id: _supplier, name: 'Supplier', balance: const Value(5000)));
}

Future<String> _shiftId(AppDatabase db) async => (await ShiftService(db).currentShift())!.id;

List<ShadowStep> _scenario() => [
      ShadowStep.same('open shift', (db) => ShiftService(db).open(userId: _owner, openingCash: 10000),
          describe: (v) => 'shift #${(v! as Shift).number}'),
      ShadowStep.same('sale', (db) async {
        final r = await SaleService(db).checkout(CheckoutRequest(
          lines: [
            CheckoutLine(productId: _milk, qty: 2, unitPrice: 1000),
            CheckoutLine(productId: _bread, qty: 1, unitPrice: 400),
          ],
          payments: [PaymentInput('cash', 3000)],
          cashierId: _owner,
          shiftId: await _shiftId(db),
        ));
        return r;
      }, describe: (v) {
        final r = v! as CheckoutResult;
        return 'sale #${r.sale.number} change ${r.changeDue}';
      }),
      ShadowStep.same('partial return', (db) async {
        final sale = await db.select(db.sales).getSingle();
        final item = await (db.select(db.saleItems)..where((i) => i.productId.equals(_milk))).getSingle();
        return SaleService(db).returnItems(
            saleId: sale.id,
            lines: [ReturnLineInput(item.id, 1)],
            refundMethod: 'cash',
            userId: _owner,
            shiftId: await _shiftId(db));
      }, describe: (v) {
        final r = v! as Return;
        return 'return #${r.number} ${r.total}';
      }),
      ShadowStep.same('pay-out over the drawer (refused)', (db) async {
        await ShiftService(db).cashMovement(shiftId: await _shiftId(db), kind: 'pay_out', amount: 999999, userId: _owner);
        return null;
      }),
      ShadowStep.same('supplier payment', (db) => SupplierLedgerService(db).pay(
          supplierId: _supplier, amount: 1200, method: 'card', userId: _owner)),
      ShadowStep.same('cancel supplier payment (legacy effect id)', (db) async {
        final p = await db.select(db.supplierPayments).getSingle();
        await SupplierLedgerService(db).cancelPayment(p.id, reason: 'mistake', userId: _owner);
        return null;
      }),
    ];

void main() {
  test('legacy against itself: no difference', () async {
    final report = await runShadow(seed: _seed, steps: _scenario());
    expect(report.steps, hasLength(6));
    expect(report.isClean, isTrue, reason: report.toString());
    expect(report.steps[3].legacy.error, contains('BusinessException'));
  });

  test('the dump labels the legacy effect id from its source and relabels ids in text', () async {
    final db = memoryDb();
    addTearDown(db.close);
    await _seed(db);
    final keep = await allIds(db);
    for (final s in _scenario()) {
      try {
        await s.legacy(db);
      } on BusinessException catch (_) {}
    }
    final dump = await canonicalDump(db, keepIds: keep);
    final ledger = dump.tables['supplier_ledger']!;
    expect(ledger.map((r) => r.label), contains(startsWith('effect(payment_cancel,supplier_payments#')));
    final cancelAudit = dump.tables['audit_log']!.where((r) => r.cols['action'] == AuditCodes.supplierPaymentCancel);
    expect(cancelAudit.single.cols['details'], contains('supplier_payments#0'));
    final uuids = RegExp(r'[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}').allMatches(dump.toString());
    expect(uuids.map((m) => m[0]).where((id) => !keep.contains(id)), isEmpty);
  });

  test('every difference of every step is reported', () async {
    final steps = _scenario().take(2).toList()
      ..add(ShadowStep('pay-in', legacy: (db) async {
        await ShiftService(db).cashMovement(shiftId: await _shiftId(db), kind: 'pay_in', amount: 100, userId: _owner);
        return null;
      }, engine: (db) async {
        // Different amount and an extra audit row.
        await ShiftService(db).cashMovement(shiftId: await _shiftId(db), kind: 'pay_in', amount: 101, userId: _owner);
        await db.audit(AuditCodes.shiftOpen, userId: _owner);
        return null;
      }))
      ..add(ShadowStep('refusal on one side only', legacy: (db) async => null, engine: (db) async {
        throw BusinessException('nope', code: 'x');
      }));
    final report = await runShadow(seed: _seed, steps: steps);
    expect(report.isClean, isFalse);
    expect(report.failures.map((f) => f.index), [2, 3]);
    final diff = report.steps[2].diff.toString();
    expect(diff, contains('cash_movements:'));
    expect(diff, contains('amount=100'));
    expect(diff, contains('amount=101'));
    expect(diff, contains('audit_log:'));
    expect(report.steps[3].legacy, isNot(report.steps[3].engine));
    expect(report.steps[3].engine.error, contains('code: x'));
    // Step 3 still carries the step-2 difference: the dumps are compared in full.
    expect(report.steps[3].diff.isEmpty, isFalse);
  });

  test('a seed with random ids is rejected', () async {
    expect(
        () => runShadow(
            seed: (db) => db.into(db.suppliers).insert(SuppliersCompanion.insert(id: newId(), name: 'x')),
            steps: const []),
        throwsStateError);
  });
}
