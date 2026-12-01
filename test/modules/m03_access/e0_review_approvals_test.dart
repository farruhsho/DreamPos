// Э0 review fixes around POS-13 approvals (ROADMAP §7.1 rows 1 and 14):
//  - a PIN shared by two active users does not approve in the name of
//    whichever comes first (verifyApprover = loginWithPin, D-025);
//  - a cashier's price change is approved per line by a grant that covers
//    it; an expired grant asks POS-13 again (approval_required);
//  - `discount.override` names only the approver of a grant this command
//    consumed, never the cart's display-only `discountApprovedBy`.
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/registries/audit_codes.g.dart';
import 'package:dreampos/core/registries/effect_kinds.g.dart' show DocTypes;
import 'package:dreampos/core/registries/error_codes.g.dart';
import 'package:dreampos/core/registries/permission_catalog.g.dart';
import 'package:dreampos/domain/errors.dart';
import 'package:dreampos/domain/posting/command_context.dart';
import 'package:dreampos/domain/posting/session_snapshots.dart';
import 'package:dreampos/modules/m03_access/domain/access_rules.dart';
import 'package:dreampos/modules/m03_access/domain/auth_service.dart';
import 'package:dreampos/modules/m03_access/domain/permission_guard.dart';
import 'package:dreampos/modules/m03_access/domain/pin.dart';
import 'package:dreampos/modules/m08_pos/domain/sale_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';

const ownerPin = '2580', cashierPin = '4826';

void main() {
  late Fixture f;
  late User cashier;
  late PermissionGuard guard;
  late DateTime clock;

  setUp(() async {
    SessionSnapshots.reset();
    f = await Fixture.create();
    cashier = await AuthService(f.db)
        .createUser(name: 'Кассир', role: Role.cashier, pin: cashierPin, maxDiscountPercent: 5);
    clock = DateTime.now();
    guard = PermissionGuard.install(f.db, PermissionGuard(f.db, clock: () => clock));
  });
  tearDown(() async {
    SessionSnapshots.reset();
    await f.db.close();
  });

  Future<List<AuditEntry>> audit(String action) =>
      (f.db.select(f.db.auditLog)..where((a) => a.action.equals(action))).get();

  group('POS-13 in PIN-only mode: a shared PIN', () {
    test('a cashier whose PIN equals a manager\'s does not approve as that manager', () async {
      // created on another register before they synced (D-025)
      final salt = PinHasher.newSalt();
      await f.db.into(f.db.users).insert(UsersCompanion.insert(
          id: newId(), name: 'Менеджер', role: 'manager', pinHash: PinHasher.hash(cashierPin, salt), pinSalt: salt));
      await expectLater(
          guard.approvals.verifyOnSite(pin: cashierPin, actorId: cashier.id, bases: const [
            ApprovalBasis(PermKeys.posDiscountManual, docType: DocTypes.sales, values: {'max_pct': 8, 'manual_amount': 800}),
          ]),
          throwsA(isA<BusinessException>().having((e) => e.code, 'code', ErrorCodes.pinConflict)));
      expect(guard.approvals.grants, isEmpty);
      expect(await audit(AuditCodes.authPinConflict), hasLength(1));
      // a unique PIN still approves
      final gs = await guard.approvals.verifyOnSite(pin: ownerPin, actorId: cashier.id, bases: const [
        ApprovalBasis(PermKeys.posDiscountManual, docType: DocTypes.sales, values: {'max_pct': 8, 'manual_amount': 800}),
      ]);
      expect(gs.single.approverId, f.owner.id);
    });
  });

  group('price changed by a cashier (pos.price.override, §7.1 row 14)', () {
    Future<List<String>> priceGrant(Map<String, Object> values) async => [
          for (final g in await guard.approvals.verifyOnSite(pin: ownerPin, actorId: cashier.id, bases: [
            ApprovalBasis(PermKeys.posPriceOverride, docType: DocTypes.sales, values: values),
          ]))
            g.id,
        ];

    test('two edited lines, grants in any order: each line consumes the grant that covers it', () async {
      final a = await f.product('Хлеб', price: 1000, stock: 10);
      final b = await f.product('Молоко', price: 1000, stock: 10);
      // line B's grant (30 %) first, then line A's (10 %)
      final ids = [
        ...await priceGrant({'max_decrease_pct': 30.0, 'allow_increase': false}),
        ...await priceGrant({'max_decrease_pct': 10.0, 'allow_increase': false}),
      ];
      final res = await SaleService(f.db).checkout(
          CheckoutRequest(
            lines: [
              CheckoutLine(productId: a.id, qty: 1, unitPrice: 900, basePrice: 1000, priceEditedBy: cashier.id),
              CheckoutLine(productId: b.id, qty: 1, unitPrice: 700, basePrice: 1000, priceEditedBy: cashier.id),
            ],
            payments: [PaymentInput('cash', 1600)],
            cashierId: cashier.id,
            shiftId: f.shift.id,
          ),
          ctx: CommandContext(Actor.user(cashier.id), approvalIds: ids));
      expect(res.sale.total, 1600);
      expect(ids.every((id) => guard.approvals.grant(id)!.consumed), isTrue);
      final consumed = await audit(AuditCodes.approvalConsumed);
      expect(consumed, hasLength(2));
      expect(consumed.every((r) => r.details!.startsWith('${PermKeys.posPriceOverride} approved_by=${f.owner.id}')),
          isTrue);
    });

    test('an expired price grant asks POS-13 again instead of refusing the sale', () async {
      final p = await f.product('Хлеб', price: 1000, stock: 10);
      final ids = await priceGrant({'max_decrease_pct': 20.0, 'allow_increase': false});
      clock = clock.add(const Duration(minutes: 10));
      final req = CheckoutRequest(
        lines: [CheckoutLine(productId: p.id, qty: 1, unitPrice: 800, basePrice: 1000, priceEditedBy: cashier.id)],
        payments: [PaymentInput('cash', 800)],
        cashierId: cashier.id,
        shiftId: f.shift.id,
      );
      await expectLater(
          SaleService(f.db).checkout(req, ctx: CommandContext(Actor.user(cashier.id), now: clock, approvalIds: ids)),
          throwsA(isA<ApprovalRequiredException>()
              .having((e) => e.bases.single.key, 'key', PermKeys.posPriceOverride)
              .having((e) => (e.bases.single.values['max_decrease_pct'] as num).toDouble(), 'pct', closeTo(20, 1e-9))));
      final again = await priceGrant({'max_decrease_pct': 20.0, 'allow_increase': false});
      final res = await SaleService(f.db).checkout(req,
          ctx: CommandContext(Actor.user(cashier.id), now: clock, approvalIds: [...ids, ...again]));
      expect(res.sale.total, 800);
      expect(guard.approvals.grant(again.single)!.consumed, isTrue);
    });
  });

  group('discount.override names only the approver of this command', () {
    test('a discount lowered under the cashier\'s limit after the PIN: no override row, no approved_by', () async {
      final p = await f.product('Лампа', price: 10000, stock: 10);
      // the manager approved 15 % for this cart ...
      final gs = await guard.approvals.verifyOnSite(pin: ownerPin, actorId: cashier.id, bases: const [
        ApprovalBasis(PermKeys.posDiscountManual, docType: DocTypes.sales, values: {'max_pct': 15, 'manual_amount': 1500}),
      ]);
      // ... the cashier lowered it to 3 % (own limit 5 %); the cart still
      // carries the approver as display data
      final res = await SaleService(f.db).checkout(
          CheckoutRequest(
            lines: [CheckoutLine(productId: p.id, qty: 1, unitPrice: 10000, manualDiscount: 300)],
            payments: [PaymentInput('cash', 9700)],
            cashierId: cashier.id,
            shiftId: f.shift.id,
            discountApprovedBy: f.owner.id,
          ),
          ctx: CommandContext(Actor.user(cashier.id), approvalIds: [for (final g in gs) g.id]));
      expect(res.sale.total, 9700);
      expect(gs.single.consumed, isFalse);
      expect(await audit('discount.override'), isEmpty);
      expect(await audit(AuditCodes.approvalConsumed), isEmpty);
      final rows = await (f.db.select(f.db.auditLog)..where((a) => a.entityId.equals(res.sale.id))).get();
      expect(rows.where((r) => (r.details ?? '').contains('approved_by=')), isEmpty);
    });
  });
}
