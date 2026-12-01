// UR §14.2 approval matrix (ROADMAP §7.1 row 1, CANON §22 #1/#14): for every
// approval-mode key a poster asks for, the same six rows —
//   (a) refused without the right and without a grant (approval_required,
//       the basis lists the key, nothing written);
//   (b) self-approval refused (approver_self, no grant);
//   (c) an approver without the right refused (approver_no_perm, no grant);
//   (d) success with an approver's PIN in the same command, audited
//       (`approval.consumed`, OQ-E0-05);
//   (e) a grant is consumed once;
//   (f) a grant withdrawn by `revokeFor` (sign-out, cashier switch) is not
//       usable.
// The grant is made from the bases of the refusal, as POS-13 does.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/registries/audit_codes.g.dart';
import 'package:dreampos/core/registries/error_codes.g.dart';
import 'package:dreampos/core/registries/permission_catalog.g.dart';
import 'package:dreampos/domain/posting/command_context.dart';
import 'package:dreampos/domain/posting/session_snapshots.dart';
import 'package:dreampos/modules/m03_access/domain/access_rules.dart';
import 'package:dreampos/modules/m03_access/domain/auth_service.dart';
import 'package:dreampos/modules/m03_access/domain/permission_guard.dart';
import 'package:dreampos/modules/m03_access/domain/permission_resolver.dart';
import 'package:dreampos/modules/m08_pos/domain/sale_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';

const ownerPin = '2580', cashierPin = '4826', storePin = '5937';

late Fixture f;
late User cashier, storekeeper;
late PermissionGuard guard;

/// One command of the cashier that needs [key]: [prepare] makes fresh
/// documents and returns the command, run with the given grant ids.
typedef _Command = Future<Object?> Function(List<String> approvalIds);

final class _Row {
  const _Row(this.key, this.prepare, {this.alsoNeeds = const []});
  final String key;
  final Future<_Command> Function() prepare;

  /// Keys the same command needs at the same time (RET-08: one PIN, N grants).
  final List<String> alsoNeeds;
}

CommandContext _ctx(List<String> ids) => CommandContext(Actor.user(cashier.id), approvalIds: ids);

Future<Sale> _ownerSale({int qty = 3, int price = 1000}) async {
  final p = await f.product('Товар ${DateTime.now().microsecondsSinceEpoch}', price: price, stock: 50);
  return (await SaleService(f.db).checkout(CheckoutRequest(
    lines: [CheckoutLine(productId: p.id, qty: qty.toDouble(), unitPrice: price)],
    payments: [PaymentInput('cash', qty * price)],
    cashierId: f.owner.id,
    shiftId: f.shift.id,
  )))
      .sale;
}

Future<SaleItem> _item(Sale s) => (f.db.select(f.db.saleItems)..where((i) => i.saleId.equals(s.id))).getSingle();

_Command _return(Sale s, SaleItem it, String method) => (ids) => SaleService(f.db).returnItems(
    saleId: s.id,
    lines: [ReturnLineInput(it.id, 1)],
    refundMethod: method,
    userId: cashier.id,
    shiftId: f.shift.id,
    reason: 'matrix',
    ctx: _ctx(ids));

final _rows = <_Row>[
  _Row(PermKeys.posDiscountManual, () async {
    final p = await f.product('Лампа ${DateTime.now().microsecondsSinceEpoch}', price: 10000, stock: 10);
    return (ids) => SaleService(f.db).checkout(
        CheckoutRequest(
          lines: [CheckoutLine(productId: p.id, qty: 1, unitPrice: 10000, manualDiscount: 800)],
          payments: [PaymentInput('cash', 9200)],
          cashierId: cashier.id,
          shiftId: f.shift.id,
        ),
        ctx: _ctx(ids));
  }),
  _Row(PermKeys.posReturnReceipt, () async {
    final s = await _ownerSale();
    return _return(s, await _item(s), 'cash');
  }),
  _Row(PermKeys.posReturnMethodOverride, () async {
    final s = await _ownerSale();
    return _return(s, await _item(s), 'transfer');
  }, alsoNeeds: [PermKeys.posReturnReceipt]),
  _Row(PermKeys.posVoid, () async {
    final s = await _ownerSale(qty: 1);
    return (ids) => SaleService(f.db)
        .voidSale(s.id, userId: cashier.id, reason: 'matrix', shiftId: f.shift.id, ctx: _ctx(ids));
  }),
  _Row(PermKeys.posSellDebt, () async {
    final p = await f.product('Чайник ${DateTime.now().microsecondsSinceEpoch}', price: 5000, stock: 10);
    final c = await f.customer('Должник ${DateTime.now().microsecondsSinceEpoch}', debtLimit: 100000);
    return (ids) => SaleService(f.db).checkout(
        CheckoutRequest(
          lines: [CheckoutLine(productId: p.id, qty: 1, unitPrice: 5000)],
          payments: [PaymentInput('debt', 5000)],
          cashierId: cashier.id,
          shiftId: f.shift.id,
          customerId: c.id,
        ),
        ctx: _ctx(ids));
  }),
  _Row(PermKeys.posPriceOverride, () async {
    final p = await f.product('Хлеб ${DateTime.now().microsecondsSinceEpoch}', price: 1000, stock: 10);
    return (ids) => SaleService(f.db).checkout(
        CheckoutRequest(
          lines: [
            CheckoutLine(productId: p.id, qty: 1, unitPrice: 800, basePrice: 1000, priceEditedBy: cashier.id),
          ],
          payments: [PaymentInput('cash', 800)],
          cashierId: cashier.id,
          shiftId: f.shift.id,
        ),
        ctx: _ctx(ids));
  }),
];

/// Row counts of every table (a refused command writes nothing).
Future<Map<String, int>> _counts() async {
  final out = <String, int>{};
  final tables = await f.db.customSelect("SELECT name FROM sqlite_master WHERE type = 'table'").get();
  for (final t in tables) {
    final name = t.read<String>('name');
    if (name.startsWith('sqlite_')) continue;
    out[name] = (await f.db.customSelect('SELECT COUNT(*) AS c FROM "$name"').getSingle()).read<int>('c');
  }
  return out;
}

/// Runs [cmd] without grants and returns the bases of its refusal.
Future<List<ApprovalBasis>> _basesOf(_Command cmd) async {
  try {
    await cmd(const []);
  } on ApprovalRequiredException catch (e) {
    return e.bases;
  }
  fail('expected approval_required');
}

Matcher _denied(String code) => throwsA(isA<AccessDeniedException>().having((e) => e.code, 'code', code));

void main() {
  setUp(() async {
    SessionSnapshots.reset();
    f = await Fixture.create();
    final auth = AuthService(f.db);
    cashier = await auth.createUser(name: 'Кассир', role: Role.cashier, pin: cashierPin, maxDiscountPercent: 5);
    storekeeper = await auth.createUser(name: 'Кладовщик', role: Role.storekeeper, pin: storePin);
    // The cashier's debt limit 0: a debt sale is over it («П+Л»).
    guard = PermissionGuard.install(
        f.db,
        PermissionGuard(f.db,
            resolver: LegacyRolePermissionResolver(f.db, limitsOverride: {
              'cashier': {'pos.sell.debt.max_amount': 0},
            })));
  });
  tearDown(() async {
    SessionSnapshots.reset();
    await f.db.close();
  });

  test('the matrix covers every approval key the posters ask the cashier for', () {
    expect({for (final r in _rows) r.key}, {
      PermKeys.posDiscountManual,
      PermKeys.posReturnReceipt,
      PermKeys.posReturnMethodOverride,
      PermKeys.posVoid,
      PermKeys.posSellDebt,
      PermKeys.posPriceOverride,
    });
    for (final r in _rows) {
      expect(permissionSpec(r.key)?.approval, isNot(PermApproval.none), reason: r.key);
    }
  });

  for (final row in _rows) {
    group(row.key, () {
      test('(a) refused without the right and without a grant; nothing written', () async {
        final cmd = await row.prepare();
        final before = await _counts();
        final bases = await _basesOf(cmd);
        expect(bases.map((b) => b.key), containsAll([row.key, ...row.alsoNeeds]));
        expect(await _counts(), before);
      });

      test('(b) self-approval is refused (approver_self), no grant', () async {
        final bases = await _basesOf(await row.prepare());
        await expectLater(
            guard.approvals.verifyOnSite(pin: cashierPin, actorId: cashier.id, bases: bases), _denied(ErrorCodes.approverSelf));
        expect(guard.approvals.grants, isEmpty);
      });

      test('(c) an approver without the right is refused (approver_no_perm), no grant', () async {
        final bases = await _basesOf(await row.prepare());
        await expectLater(guard.approvals.verifyOnSite(pin: storePin, actorId: cashier.id, bases: bases),
            _denied(ErrorCodes.approverNoPerm));
        expect(guard.approvals.grants, isEmpty);
      });

      test('(d) success with the approver\'s PIN in the same command; (e) consumed once', () async {
        final cmd = await row.prepare();
        final bases = await _basesOf(cmd);
        final grants = await guard.approvals.verifyOnSite(pin: ownerPin, actorId: cashier.id, bases: bases);
        expect(grants, hasLength(bases.length));
        final ids = [for (final g in grants) g.id];
        final auditBefore = (await f.db.select(f.db.auditLog).get()).length;
        await cmd(ids);
        expect(grants.every((g) => g.consumed), isTrue);
        final added = (await f.db.select(f.db.auditLog).get()).skip(auditBefore).toList();
        final consumed = added.where((a) => a.action == AuditCodes.approvalConsumed).toList();
        expect(consumed, hasLength(bases.length), reason: added.map((a) => a.action).join(', '));
        for (final a in consumed) {
          expect(a.userId, cashier.id);
          expect(a.details, contains('approved_by=${f.owner.id}'));
        }
        expect(consumed.map((a) => a.details!.split(' ').first), containsAll([row.key, ...row.alsoNeeds]));
        // (e) the same grants on a fresh command of the same kind
        final again = await row.prepare();
        final before = await _counts();
        await expectLater(
            again(ids),
            throwsA(isA<AccessDeniedException>().having(
                (e) => e.code, 'code', anyOf(ErrorCodes.approvalInvalid, ErrorCodes.approvalRequired))));
        expect(await _counts(), before);
      });

      test('(f) a grant withdrawn by revokeFor (sign-out) is not usable', () async {
        final cmd = await row.prepare();
        final grants =
            await guard.approvals.verifyOnSite(pin: ownerPin, actorId: cashier.id, bases: await _basesOf(cmd));
        guard.approvals.revokeFor(cashier.id);
        expect(grants.every((g) => g.revoked), isTrue);
        final before = await _counts();
        await expectLater(
            cmd([for (final g in grants) g.id]),
            throwsA(isA<AccessDeniedException>().having(
                (e) => e.code, 'code', anyOf(ErrorCodes.approvalInvalid, ErrorCodes.approvalRequired))));
        expect(await _counts(), before);
        expect(grants.every((g) => !g.consumed), isTrue);
      });
    });
  }

  test('return and void audit rows name the approver (approved_by=, OQ-E0-05)', () async {
    final s = await _ownerSale();
    final ret = _return(s, await _item(s), 'cash');
    final g1 = await guard.approvals.verifyOnSite(pin: ownerPin, actorId: cashier.id, bases: await _basesOf(ret));
    await ret([for (final g in g1) g.id]);
    final r = await (f.db.select(f.db.auditLog)..where((a) => a.action.equals(AuditCodes.saleReturn))).getSingle();
    expect(r.details, endsWith(' approved_by=${f.owner.id}'));

    final v = await _ownerSale(qty: 1);
    Future<void> voidIt(List<String> ids) => SaleService(f.db)
        .voidSale(v.id, userId: cashier.id, reason: 'ошибка', shiftId: f.shift.id, ctx: _ctx(ids));
    final g2 = await guard.approvals.verifyOnSite(pin: ownerPin, actorId: cashier.id, bases: await _basesOf(voidIt));
    await voidIt([for (final g in g2) g.id]);
    final vr = await (f.db.select(f.db.auditLog)..where((a) => a.action.equals(AuditCodes.saleVoid))).getSingle();
    expect(vr.details, 'ошибка approved_by=${f.owner.id}');

    // the owner's own void: no approval, no approver in the details
    final w = await _ownerSale(qty: 1);
    await SaleService(f.db).voidSale(w.id, userId: f.owner.id, reason: 'сам', shiftId: f.shift.id);
    final own = await (f.db.select(f.db.auditLog)
          ..where((a) => a.action.equals(AuditCodes.saleVoid) & a.entityId.equals(w.id)))
        .getSingle();
    expect(own.details, 'сам');
  });

  test('revoke(ids) withdraws only those grants; a consumed grant stays consumed', () async {
    final s = await _ownerSale();
    final it = await _item(s);
    final a = await guard.approvals.verifyOnSite(
        pin: ownerPin, actorId: cashier.id, bases: await _basesOf(_return(s, it, 'cash')));
    final b = await guard.approvals.verifyOnSite(
        pin: ownerPin, actorId: cashier.id, bases: await _basesOf(_return(s, it, 'cash')));
    guard.approvals.revoke([a.single.id]);
    expect(a.single.revoked, isTrue);
    expect(b.single.revoked, isFalse);
    expect(guard.approvals.isLive(a.single.id, actorId: cashier.id), isFalse);
    expect(guard.approvals.isLive(b.single.id, actorId: cashier.id), isTrue);
    expect(guard.approvals.isLive(b.single.id, actorId: f.owner.id), isFalse);
    await _return(s, it, 'cash')([b.single.id]);
    guard.approvals.revoke([b.single.id]);
    expect(b.single.consumed, isTrue);
    expect(b.single.revoked, isFalse);
  });
}
