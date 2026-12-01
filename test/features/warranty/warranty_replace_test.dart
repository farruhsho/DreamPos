// CANON §22 #10 (ROADMAP §7.1 row 10, ПР-ИЛ-11, BL M23 п. 4, OQ-E0-11): a
// warranty replacement is one transaction with the movement that issues the
// unit; without that movement nothing is saved.
import 'package:drift/drift.dart' show Value;
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/registries/effect_kinds.g.dart';
import 'package:dreampos/core/registries/error_codes.g.dart';
import 'package:dreampos/domain/errors.dart';
import 'package:dreampos/modules/m06_stock/domain/stock_service.dart';
import 'package:dreampos/modules/m23_service/data/warranty_repository.dart';
import 'package:dreampos/modules/m23_service/domain/warranty_logic.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';
import '../../support/catalog_builders.dart';

void main() {
  late Fixture f;
  late WarrantyRepository repo;
  setUp(() async {
    f = await Fixture.create();
    repo = WarrantyRepository(f.db);
  });
  tearDown(() => f.db.close());

  Future<WarrantyClaim> claimOf(Product p) => repo.createClaim(productId: p.id, problem: 'Не включается', userId: f.owner.id);
  Future<WarrantyClaim> reloadClaim(WarrantyClaim c) =>
      (f.db.select(f.db.warrantyClaims)..where((w) => w.id.equals(c.id))).getSingle();
  Future<List<StockMovement>> moves(Product p) =>
      (f.db.select(f.db.stockMovements)..where((m) => m.productId.equals(p.id))).get();
  Future<void> replace(WarrantyClaim c, {AppDatabase? db}) => WarrantyRepository(db ?? f.db).changeStatus(
      claimId: c.id, to: WStatus.replaced, userId: f.owner.id, note: 'Замена', stock: StockService(db ?? f.db));

  Future<void> expectRefused(Future<void> Function() run, {String? code, String? message}) async {
    try {
      await run();
      fail('expected a refusal');
    } on BusinessException catch (e) {
      if (code != null) expect(e.code, code);
      if (message != null) expect(e.message, startsWith(message));
    }
  }

  test('zero stock: refused, status unchanged — even with allow_negative_stock', () async {
    await f.db.setSetting('allow_negative_stock', '1');
    final p = await f.product('Телефон', stock: 0);
    final c = await claimOf(p);
    await expectRefused(() => replace(c), code: ErrorCodes.replacementStock, message: 'Нет товара для замены: остаток 0');
    expect((await reloadClaim(c)).status, WStatus.received);
    expect(await moves(p), isEmpty);
    expect((await stockOf(f.db, p.id)), 0);
  });

  test('less than one unit (0.5) is refused as well', () async {
    final p = await f.product('Кабель', stock: 0.5);
    final c = await claimOf(p);
    await expectRefused(() => replace(c), code: ErrorCodes.replacementStock);
    expect((await reloadClaim(c)).status, WStatus.received);
  });

  test('a product without stock tracking is refused', () async {
    final p = await f.product('Услуга', stock: 5);
    await updateProduct(f.db, p.id, values: ProductsCompanion(trackStock: Value(false)));
    final c = await claimOf(p);
    await expectRefused(() => replace(c), code: ErrorCodes.replacementStock);
    expect((await reloadClaim(c)).status, WStatus.received);
    expect(await moves(p), isEmpty);
  });

  test('with stock: one write-off movement and the status together; other statuses move nothing', () async {
    final p = await f.product('Наушники', stock: 3);
    final c = await claimOf(p);
    await repo.changeStatus(claimId: c.id, to: WStatus.inRepair, userId: f.owner.id, stock: StockService(f.db));
    expect(await moves(p), isEmpty);
    await replace(c);
    final c2 = await reloadClaim(c);
    expect(c2.status, WStatus.replaced);
    final m = (await moves(p)).single;
    expect(m.id, effectId(LegacyEffectKinds.warrantyReplacement, c.id));
    expect(m.qty, -1);
    expect(m.type, 'writeoff');
    expect((await stockOf(f.db, p.id)), 2);
    final audit = await (f.db.select(f.db.auditLog)..where((a) => a.action.equals('warranty.status'))).get();
    expect(audit.last.details, contains('списана 1 ед.'));
  });

  test('a replacement repeated is refused and does not write off twice', () async {
    final p = await f.product('Часы', stock: 3);
    final c = await claimOf(p);
    await replace(c);
    await expectRefused(() => replace(c));
    expect(await moves(p), hasLength(1));
    expect((await stockOf(f.db, p.id)), 2);
  });

  test('on a second register whose write-off was pulled already: status only, no second write-off', () async {
    // The other register replaced and wrote the unit off; its movement is
    // here (pulled), the claim header not yet — and the stock is now 0.
    final p = await f.product('Планшет', stock: 0);
    final c = await claimOf(p);
    await insertRawMovement(f.db,
        id: effectId(LegacyEffectKinds.warrantyReplacement, c.id),
        productId: p.id,
        type: 'writeoff',
        qty: -1,
        qtyAfter: 0,
        docType: 'warranty_claims',
        docId: c.id,
        reasonCode: 'warranty_replacement');
    await replace(c);
    expect((await reloadClaim(c)).status, WStatus.replaced);
    expect(await moves(p), hasLength(1));
    expect((await stockOf(f.db, p.id)), 0);
  });

  test('a claim without a product is refused', () async {
    final p = await f.product('Ноутбук', stock: 3);
    final c = await claimOf(p);
    await (f.db.update(f.db.warrantyClaims)..where((w) => w.id.equals(c.id)))
        .write(const WarrantyClaimsCompanion(productId: Value(null)));
    await expectRefused(() => replace(c));
    expect((await reloadClaim(c)).status, WStatus.received);
  });
}
