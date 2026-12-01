// CANON §22 #9 (closes OQ-P5): a personal customer discount is set or changed
// only with customers.discount.edit and not above the editor's
// max_discount_percent (approval mode «none»: over the limit is refused).
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/registries/audit_codes.g.dart';
import 'package:dreampos/core/registries/error_codes.g.dart';
import 'package:dreampos/domain/errors.dart';
import 'package:dreampos/modules/m03_access/domain/auth_service.dart';
import 'package:dreampos/modules/m10_crm/data/customer_repo.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';

void main() {
  late Fixture f;
  late CustomerRepo repo;
  late User cashier, manager;

  setUp(() async {
    f = await Fixture.create();
    repo = CustomerRepo(f.db);
    final auth = AuthService(f.db);
    cashier = await auth.createUser(name: 'Cashier', role: Role.cashier, pin: '1357');
    manager = await auth.createUser(name: 'Manager', role: Role.manager, pin: '2468', maxDiscountPercent: 10);
  });
  tearDown(() => f.db.close());

  Matcher refusedWith(String limit) => throwsA(isA<BusinessException>()
      .having((e) => e.code, 'code', ErrorCodes.customerDiscountLimit)
      .having((e) => e.message, 'message', 'Скидка больше вашего лимита ($limit %)'));

  Future<List<AuditEntry>> terms() =>
      (f.db.select(f.db.auditLog)..where((a) => a.action.equals(AuditCodes.customerTerms))).get();

  test('cashier with a 0 % limit cannot give a discount', () async {
    await expectLater(repo.save(CustomerDraft(name: 'A', discountPercent: 5), userId: cashier.id), refusedWith('0'));
    expect(await f.db.select(f.db.customers).get(), isEmpty, reason: 'nothing written');
    // Without a discount the cashier still creates customers.
    final id = await repo.save(CustomerDraft(name: 'A'), userId: cashier.id);
    await expectLater(
        repo.save(CustomerDraft(id: id, name: 'A', discountPercent: 1), userId: cashier.id), refusedWith('0'));
    expect((await repo.byId(id))!.discountPercent, 0);
  });

  test('manager with a 10 % limit: 10 ok, 15 refused', () async {
    final id = await repo.save(CustomerDraft(name: 'B', discountPercent: 10), userId: manager.id);
    expect((await repo.byId(id))!.discountPercent, 10);
    await expectLater(
        repo.save(CustomerDraft(id: id, name: 'B', discountPercent: 15), userId: manager.id), refusedWith('10'));
    await expectLater(repo.save(CustomerDraft(name: 'C', discountPercent: 15), userId: manager.id), refusedWith('10'));
    expect((await repo.byId(id))!.discountPercent, 10);
  });

  test('owner (100 %) sets any discount', () async {
    final id = await repo.save(CustomerDraft(name: 'D', discountPercent: 100), userId: f.owner.id);
    expect((await repo.byId(id))!.discountPercent, 100);
  });

  test('other fields of a customer above the editor limit stay editable', () async {
    final id = await repo.save(CustomerDraft(name: 'E', discountPercent: 15), userId: f.owner.id);
    await repo.save(CustomerDraft(id: id, name: 'E renamed', phone: '+998901112233', discountPercent: 15),
        userId: manager.id);
    final c = (await repo.byId(id))!;
    expect(c.name, 'E renamed');
    expect(c.discountPercent, 15);
    // Lowering it within the limit is a change, and allowed.
    await repo.save(CustomerDraft(id: id, name: 'E renamed', discountPercent: 5), userId: manager.id);
    expect((await repo.byId(id))!.discountPercent, 5);
  });

  test('a discount change is audited as customer.terms', () async {
    final id = await repo.save(CustomerDraft(name: 'F', discountPercent: 7), userId: manager.id);
    await repo.save(CustomerDraft(id: id, name: 'F', discountPercent: 3), userId: manager.id);
    final rows = await terms();
    expect(rows, hasLength(2));
    expect(rows.every((r) => r.userId == manager.id && r.entityId == id), isTrue);
    expect(rows.map((r) => r.details), containsAll(<Matcher>[contains('discount=7.0'), contains('discount 7.0→3.0')]));
    // A refused change writes no audit row.
    await expectLater(repo.save(CustomerDraft(id: id, name: 'F', discountPercent: 50), userId: manager.id),
        throwsA(isA<BusinessException>()));
    expect(await terms(), hasLength(2));
  });
}
