// E5 G3 — the product card on the v8 catalog (DB §3.3.5, §3.3.9, §3.3.11,
// §3.3.12, §3.5.2): the card writes the default variant, the primary barcode,
// the price rows of the register with `price_list_current` and the default
// supplier link, and keeps the v7 columns as mirrors; the POS lookup reads
// the barcodes (1.x internal codes, scale labels) and the current prices;
// receipts write their retail price into the register; two registers
// resolve barcode / SKU / brand collisions on the v8 rows.
import 'package:drift/drift.dart' show Value, Variable, driftRuntimeOptions;
import 'package:dreampos/core/db/catalog_store.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/ids/effect_key.dart' show normKey;
import 'package:dreampos/core/money.dart';
import 'package:dreampos/domain/errors.dart';
import 'package:dreampos/modules/m04_catalog/data/products_repo.dart';
import 'package:dreampos/modules/m04_catalog/domain/product_logic.dart';
import 'package:dreampos/modules/m06_stock/domain/stock_service.dart';
import 'package:dreampos/modules/m07_purchasing/domain/receipt_service.dart';
import 'package:dreampos/modules/m07_purchasing/domain/supplier_service.dart';
import 'package:dreampos/modules/m08_pos/application/scan_lookup.dart';
import 'package:dreampos/modules/m22_data/data/sync_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../core/sync/sync_harness.dart';
import '../../helpers.dart';
import '../../support/catalog_builders.dart';

Future<List<Map<String, Object?>>> _rows(AppDatabase db, String q, [List<Object?> args = const []]) async =>
    [for (final r in await db.customSelect(q, variables: [for (final a in args) Variable(a)]).get()) r.data];

void main() {
  late Fixture f;
  late ProductsRepo repo;

  setUp(() async {
    Money.currency = const CurrencyConfig();
    f = await Fixture.create();
    repo = ProductsRepo(f.db);
  });
  tearDown(() => f.db.close());

  test('a new product: default variant, barcode, retail and wholesale price, supplier; no v7 columns', () async {
    await f.db.into(f.db.suppliers).insert(SuppliersCompanion.insert(id: 'sup-1', name: 'Оптовик'));
    final id = await repo.saveProduct(
        ProductDraft(
            name: 'Сыр', price: 9500, wholesalePrice: 8000, sku: 'S-1', barcode: '4006381333931', unit: 'kg',
            supplierId: 'sup-1', costPrice: 7000, minStock: 2),
        userId: f.owner.id);
    final v = (await _rows(f.db, 'SELECT * FROM product_variants WHERE product_id = ?', [id])).single;
    expect([v['id'], v['is_default'], v['sku'], v['last_cost'], v['min_stock']], [id, 1, 'S-1', 7000, 2.0]);
    final b = (await _rows(f.db, 'SELECT * FROM barcodes WHERE variant_id = ?', [id])).single;
    expect([b['code'], b['symbology'], b['kind'], b['is_primary']], ['4006381333931', 'ean13', 'manufacturer', 1]);
    final prices = await _rows(f.db, 'SELECT i.price, l.code FROM price_list_items i JOIN price_lists l '
        'ON l.id = i.price_list_id WHERE i.variant_id = ? ORDER BY l.code', [id]);
    expect([for (final p in prices) [p['code'], p['price']]], [
      ['retail', 9500],
      ['wholesale', 8000]
    ]);
    expect((await _rows(f.db, "SELECT is_active FROM price_lists WHERE code = 'wholesale'")).single['is_active'], 1);
    final link = (await _rows(f.db, 'SELECT * FROM product_suppliers WHERE product_id = ?', [id])).single;
    expect([link['supplier_id'], link['is_default'], link['id']], ['sup-1', 1, CatalogIds.productSupplier(id, 'sup-1')]);
    // E5 G4 (was: «the mirrors are written»): `products` has no v7 columns
    // any more, the values live only in the v8 rows above
    final m = (await _rows(f.db, 'SELECT is_weighted FROM products WHERE id = ?', [id])).single;
    expect(m, {'is_weighted': 1});
    final cols = {for (final r in await _rows(f.db, "SELECT name FROM pragma_table_info('products')", [])) r['name']};
    expect(cols.intersection({'price', 'wholesale_price', 'sku', 'barcode', 'supplier_id', 'stock_qty', 'cost_price', 'min_stock'}),
        isEmpty);
    final p = (await repo.reads.byId(id))!;
    expect([p.price, p.wholesalePrice, p.sku, p.barcode, p.supplierId], [9500, 8000, 'S-1', '4006381333931', 'sup-1']);
  });

  test('a price change appends a register row and updates the current price; the newest edit wins', () async {
    final p0 = await repo.saveProduct(ProductDraft(name: 'Чай', price: 1000), userId: f.owner.id);
    var p = (await repo.reads.byId(p0))!;
    for (final price in [1200, 1300, 1250]) {
      await repo.saveProduct(ProductDraft.fromProduct(p)..price = price, existing: p, userId: f.owner.id);
      p = (await repo.reads.byId(p0))!;
      expect(p.price, price);
    }
    final items = await _rows(f.db, 'SELECT price FROM price_list_items WHERE variant_id = ? AND price_list_id = '
        '$defaultPriceListSql', [p0]);
    expect(items, hasLength(4), reason: 'append-only: every change is a row');
    expect(await priceOf(f.db, p0), 1250);
    final n = await repo.applyPrices({p0: 1400}, userId: f.owner.id);
    expect(n, 1);
    expect((await repo.reads.byId(p0))!.price, 1400);
    // the cache equals the rule (verifyAll)
    expect(await priceCurrentMismatches(DriftLegacySql(f.db), nowS: DateTime.now().millisecondsSinceEpoch ~/ 1000),
        isEmpty);
  });

  test('barcode and SKU edits replace the barcode row / variant SKU; a deleted product frees its barcode', () async {
    final id = await repo.saveProduct(ProductDraft(name: 'A', price: 100, barcode: '4006381333931', sku: 'A-1'));
    var p = (await repo.reads.byId(id))!;
    await repo.saveProduct(ProductDraft.fromProduct(p)
      ..barcode = '4600000000017'
      ..sku = 'A-2', existing: p);
    p = (await repo.reads.byId(id))!;
    expect([p.barcode, p.sku], ['4600000000017', 'A-2']);
    final codes = await _rows(f.db, 'SELECT code, deleted_at FROM barcodes WHERE variant_id = ? ORDER BY code', [id]);
    expect([for (final c in codes) [c['code'], c['deleted_at'] == null]], [
      ['4006381333931', false],
      ['4600000000017', true]
    ]);
    expect(await repo.isBarcodeTaken('4006381333931'), isFalse);
    expect(() => repo.saveProduct(ProductDraft(name: 'B', price: 1, barcode: '4600000000017')),
        throwsA(isA<BusinessException>()));
    await repo.deleteProduct(id);
    expect(await repo.isBarcodeTaken('4600000000017'), isFalse);
    await repo.saveProduct(ProductDraft(name: 'B', price: 1, barcode: '4600000000017'));
    expect(await repo.isBarcodeTaken('4600000000017'), isTrue);
  });

  test('the next internal code and the SKU suggestion read the v8 rows', () async {
    await insertProduct(f.db, name: 'X', barcode: '2000000000015', sku: '00042');
    expect(await repo.nextInternalBarcode(), Ean13.internal(2));
    expect(await repo.suggestSku(), '00043');
  });

  test('POS lookup: barcode (1.x internal code), SKU, a scale label by PLU; POS price from the register', () async {
    final legacy = await insertProduct(f.db, name: 'Рис', unit: 'kg', price: 26000, barcode: '2000000000022');
    final sku = await insertProduct(f.db, name: 'Мука', price: 17000, sku: 'M-2', wholesale: 15000);
    expect((await lookupScan(f.db, '2000000000022'))!.product.id, legacy.id);
    expect((await lookupScan(f.db, 'M-2'))!.product.id, sku.id);
    expect(await lookupScan(f.db, '9999999999994'), isNull);
    // a scale label: template 22 + PLU (5) + grams (5) + check digit
    await f.db.customStatement('UPDATE product_variants SET plu_code = 123 WHERE id = ?', [legacy.id]);
    await f.db.setSetting('scale_barcode_templates_json',
        '[{"prefix":"22","code_len":5,"value":"weight_g","value_len":5,"check_digit":true}]');
    const body = '220012301250'; // prefix 22, PLU 00123, 1250 g
    final code = '$body${_check(body)}';
    final hit = (await lookupScan(f.db, code))!;
    expect([hit.product.id, hit.weightQty], [legacy.id, 1.25]);
    expect(await posPriceOf(f.db, sku.id), 17000);
    expect(await posPriceOf(f.db, sku.id, wholesale: true), 15000);
  });

  test('a receipt with a new retail price writes a goods_receipts price row; the reversal restores it', () async {
    final p = await f.product('Сок', price: 1000, stock: 0);
    final receipts = ReceiptService(f.db, StockService(f.db), SupplierLedgerService(f.db));
    final id = (await receipts.post(
            lines: [ReceiptLineInput(productId: p.id, qty: 5, unitCost: 600, newPrice: 1300)], userId: f.owner.id))
        .id;
    expect(await priceOf(f.db, p.id), 1300);
    final row = (await _rows(f.db, "SELECT * FROM price_list_items WHERE doc_type = 'goods_receipts'")).single;
    expect([row['doc_id'], row['price'], row['line_no']], [id, 1300, 1]);
    await receipts.reverse(id, reason: 'ошибка', userId: f.owner.id);
    expect(await priceOf(f.db, p.id), 1000);
  });

  group('two registers (DB §4.7 п. 2)', () {
    setUp(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

    test('barcode: the losing barcode row is soft-deleted; SKU: the loser gets NULL', () async {
      final ds = await cluster(2);
      final a = ds[0], b = ds[1];
      final pa = await a.product('Товар A', barcode: '4600000000017');
      await updateProduct(a.db, pa.id, sku: Value('SKU-1'));
      await Future<void>.delayed(const Duration(milliseconds: 5));
      final pb = await b.product('Товар B', barcode: '4600000000017');
      await updateProduct(b.db, pb.id, sku: Value('SKU-1'));
      await a.syncNow();
      await b.syncNow();
      await a.syncNow();
      for (final d in ds) {
        expect((await d.productById(pa.id)).barcode, isNull, reason: d.name);
        expect((await d.productById(pb.id)).barcode, '4600000000017', reason: d.name);
        expect((await d.productById(pa.id)).sku, isNull, reason: d.name);
        expect((await d.productById(pb.id)).sku, 'SKU-1', reason: d.name);
        final lost = await _rows(d.db, 'SELECT deleted_at FROM barcodes WHERE variant_id = ?', [pa.id]);
        expect(lost.single['deleted_at'], isNotNull);
        final kinds = [for (final c in await d.db.select(d.db.syncConflicts).get()) c.kind];
        expect(kinds, containsAll([SyncConflictKind.uniqueBarcode, SyncConflictKind.uniqueSku]));
      }
    });

    test('brand: the loser is renamed «… (2)» with its key recomputed', () async {
      final ds = await cluster(2);
      final a = ds[0], b = ds[1];
      Future<void> brand(SyncDevice d, String id) => d.db.customStatement(
          'INSERT INTO brands (id, name, name_key) VALUES (?, ?, ?)', [id, 'Coca-Cola', normKey('Coca-Cola')]);
      await brand(a, 'brand-a');
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await brand(b, 'brand-b');
      await a.syncNow();
      await b.syncNow();
      await a.syncNow();
      // the loser (lower version) is renamed; both registers agree
      final seen = <String>[];
      for (final d in ds) {
        final rows = await _rows(d.db, 'SELECT id, name, name_key FROM brands ORDER BY id');
        expect({for (final r in rows) r['name']}, {'Coca-Cola', 'Coca-Cola (2)'}, reason: d.name);
        for (final r in rows) {
          expect(r['name_key'], normKey(r['name']! as String));
        }
        seen.add(rows.map((r) => '${r['id']}=${r['name']}').join(';'));
      }
      expect(seen.toSet(), hasLength(1));
    });

    test('a price edit on one register reaches the other (register rows + price_list_current)', () async {
      final ds = await cluster(2);
      final a = ds[0], b = ds[1];
      final p = await a.product('Сахар', price: 1000);
      await syncAll(ds);
      expect((await b.productById(p.id)).price, 1000);
      await updateProduct(a.db, p.id, price: Value(1100));
      await syncAll(ds);
      expect((await b.productById(p.id)).price, 1100);
      expect(await priceCurrentMismatches(DriftLegacySql(b.db), nowS: DateTime.now().millisecondsSinceEpoch ~/ 1000),
          isEmpty);
    });
  });
}

int _check(String twelve) {
  var sum = 0;
  for (var i = 0; i < 12; i++) {
    final d = twelve.codeUnitAt(i) - 48;
    sum += i.isEven ? d : d * 3;
  }
  return (10 - sum % 10) % 10;
}
