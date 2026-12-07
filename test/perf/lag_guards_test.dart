// Guards of the lag fixes of 2026-12-06 (test/perf/lag_bench_test.dart has
// the numbers): each fix keeps the old results and keeps its speed-up.
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:dreampos/core/db/connection_io.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/db/sql_functions.dart';
import 'package:dreampos/core/money.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/core/widgets/pickers.dart';
import 'package:dreampos/features/pos/pos_providers.dart';
import 'package:dreampos/modules/m04_catalog/data/products_repo.dart';
import 'package:dreampos/modules/m04_catalog/domain/product_logic.dart';
import 'package:dreampos/modules/m06_stock/application/imei_providers.dart' show imeiChangesProvider;
import 'package:dreampos/modules/m08_pos/data/sales_queries.dart' show watchSaleDetail;
import 'package:dreampos/modules/m22_data/application/backup_service.dart';
import 'package:dreampos/modules/m06_stock/application/inventory_logic.dart' show InvIds, RowsWithProducts, invProductMapProvider, invProductsByIdProvider, withProducts;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart' show NumberFormat;
import 'package:path/path.dart' as p;

import '../core/sync/sync_harness.dart';
import '../helpers.dart';
import 'perf_data.dart';

void main() {
  group('like', () {
    test('likeMatcher matches exactly what likeToRegExp matches', () {
      final r = math.Random(3);
      const alphabet = ['а', 'Б', 'ё', 'Ё', 'ж', 'Ж', 'a', 'B', 'x', 'X', 'ß', 'S', 's', '1', ' ', '.', '\n', 'ў', 'Ң', 'ң'];
      String word(int n) => [for (var i = 0; i < n; i++) alphabet[r.nextInt(alphabet.length)]].join();
      String pattern() {
        final b = StringBuffer();
        for (var i = r.nextInt(5); i >= 0; i--) {
          b.write(switch (r.nextInt(6)) { 0 => '%', 1 => '_', 2 => '\\%', _ => word(1 + r.nextInt(2)) });
        }
        return b.toString();
      }

      var checked = 0;
      for (var i = 0; i < 600; i++) {
        final p = pattern();
        for (final esc in [null, '\\']) {
          final slow = likeToRegExp(p, escape: esc), fast = likeMatcher(p, escape: esc);
          for (var j = 0; j < 25; j++) {
            final v = word(r.nextInt(8));
            expect(fast.hasMatch(v), slow.hasMatch(v), reason: 'pattern "$p" escape $esc value "$v"');
            checked++;
          }
        }
      }
      for (final (p, v, want) in [
        ('%', '', true), ('%', 'abc', true), ('', '', true), ('', 'a', false), ('%%', 'x', true),
        ('%молоко%', 'Свежее МОЛОКО', true), ('мол%', 'Молоко', true), ('мол%', 'Смол', false),
        ('%ко', 'МОЛОКО', true), ('%ко', 'кот', false), ('_', 'ё', true), ('_', 'ёё', false),
      ]) {
        expect(likeMatcher(p).hasMatch(v), want, reason: '"$p" ~ "$v"');
        expect(likeToRegExp(p).hasMatch(v), want);
      }
      expect(checked, greaterThan(20000));
    });

    test('LIKE in SQL keeps its results (case-insensitive, NULL, three patterns per row)', () async {
      final db = memoryDb();
      addTearDown(db.close);
      for (final n in ['Молоко 2.5%', 'МОЛОКО топлёное', 'Кефир', 'Straße', 'STRASSE', 'iPhone 15']) {
        await db.into(db.products).insert(ProductsCompanion.insert(id: newId(), name: n, price: 1, sku: Value('S-$n')));
      }
      Future<int> n(String where) async =>
          (await db.customSelect('SELECT COUNT(*) AS n FROM products WHERE $where').getSingle()).read<int>('n');
      expect(await n("name LIKE '%молоко%'"), 2);
      expect(await n("name LIKE '%ТОПЛЁН%'"), 1);
      expect(await n("name LIKE 'iph%' OR sku LIKE '%кеф%' OR barcode LIKE 'x%'"), 2);
      expect(await n("name LIKE 'Молоко _.5\\%' ESCAPE '\\'"), 1);
      expect(await n("barcode LIKE '%'"), 0); // NULL LIKE: no row
    });
  });

  group('catalog search', () {
    test('likeVariants drops only variants that find the same rows', () {
      expect(likeVariants('мол'), ['мол']);
      expect(likeVariants('Мол'), ['Мол']);
      expect(likeVariants('iPhone'), ['iPhone']);
      bool same(String a, String b) =>
          a.length == b.length && RegExp('^${RegExp.escape(a)}\$', caseSensitive: false, unicode: true).hasMatch(b);
      for (final q in ['мол', 'ß', 'ŉ', 'İstanbul', 'ǅ', 'ﬃ', 'Straße', 'o\'zbek', 'ҚАЗ', 'ў']) {
        final all = caseVariants(q), kept = likeVariants(q);
        expect(kept.first, q);
        expect(all, containsAll(kept));
        for (final v in all) {
          // a dropped variant finds exactly the rows of a kept one
          expect(kept.any((k) => same(k, v)), isTrue, reason: '$q: $v');
        }
        for (var i = 0; i < kept.length; i++) {
          for (var j = i + 1; j < kept.length; j++) {
            expect(same(kept[i], kept[j]), isFalse);
          }
        }
      }
    });

    test('the catalog finds the same products as with every case variant', () async {
      final db = memoryDb();
      addTearDown(db.close);
      final names = ['Чехол iPhone', 'ЧЕХОЛ Samsung', 'чехол redmi', 'Straße 1', 'STRASSE 2', 'strasse 3', 'Кабель'];
      for (var i = 0; i < names.length; i++) {
        await db.into(db.products).insert(ProductsCompanion.insert(
            id: newId(), name: names[i], price: 1, sku: Value(i.isEven ? 'ЧХ-$i' : null), barcode: Value('46000$i')));
      }
      final repo = ProductsRepo(db);
      for (final q in ['чехол', 'ЧЕХОЛ', 'Чех', 'ß', 'ss', 'чх', '4600', 'redmi']) {
        final s = likeSafe(q);
        // the query before the fix: every case variant, sku twice
        final old = await (db.select(db.products)
              ..where((p) {
                Expression<bool> m = p.barcode.equals(s) | p.sku.like('%$s%') | p.barcode.like('%$s%');
                for (final v in caseVariants(s)) {
                  m = m | p.name.like('%$v%') | p.sku.like('%$v%');
                }
                return p.deletedAt.isNull() & p.isActive.equals(true) & m;
              }))
            .get();
        final now = await repo.listProducts(ProductQuery(search: q, limit: 0));
        expect({for (final p in now) p.id}, {for (final p in old) p.id}, reason: q);
      }
    });

    test('«Выбрать все» reads the same ids as the full list', () async {
      final db = memoryDb();
      addTearDown(db.close);
      final s = await seedPerfStore(db, size: PerfSize.small);
      final repo = ProductsRepo(db);
      for (final q in [
        const ProductQuery(),
        const ProductQuery(search: 'чехол'),
        const ProductQuery(addedDays: 7),
        ProductQuery(gap: ProductGap.noPhoto, withPhoto: perfPhotoIds(s)),
        const ProductQuery(stock: StockFilter.out),
        const ProductQuery(sort: ProductSort.price, descending: true),
        const ProductQuery(sort: ProductSort.margin),
      ]) {
        final all = await repo.listProducts(q.unlimited);
        expect(await repo.matchingIds(q), [for (final p in all) p.id]);
      }
    });
  });

  group('till search', () {
    test('the same products, in the same order and count, as before the fix', () async {
      final db = memoryDb();
      addTearDown(db.close);
      await seedPerfStore(db, size: const PerfSize(products: 600, categories: 10, sales: 20, imeiUnits: 5, syncedOutbox: 5));
      // ties (one name many times), digits in names / SKUs / barcodes, NULLs;
      // half of them in a category of their own
      await db.into(db.categories).insert(CategoriesCompanion.insert(id: 'cat-ties', name: 'Чехлы'));
      for (var i = 0; i < 12; i++) {
        await db.into(db.products).insert(ProductsCompanion.insert(
            id: newId(),
            name: i.isEven ? 'Чехол 12 Pro' : 'чехол 12 pro',
            categoryId: Value(i % 2 == 0 ? 'cat-ties' : null),
            price: 1,
            sku: Value(i % 3 == 0 ? null : 'A12-$i'),
            barcode: Value(i % 4 == 0 ? null : '4601234$i')));
      }
      final c = ProviderContainer(overrides: [databaseProvider.overrideWithValue(db)]);
      addTearDown(c.dispose);
      Future<T> read<T>(ProviderListenable<Future<T>> p) async {
        final sub = c.listen(p, (_, _) {});
        try {
          return await sub.read();
        } finally {
          sub.close();
        }
      }

      for (final q in ['чехол', 'ЧЕХОЛ 12', '12', '4601234', '2000000', '0', 'zz', '50%', 'a_b', '%', 'A12']) {
        // the queries before the fix (the index gave the order of ties)
        final like = '%${q.replaceAll('%', '').replaceAll('_', '')}%';
        Expression<bool> where($ProductsTable p) =>
            p.deletedAt.isNull() &
            p.isActive.equals(true) &
            (p.name.like(like) | p.sku.like(like) | p.barcode.equals(q) | p.barcode.like('$q%'));
        for (final (sort, desc) in [(PosSort.nameAsc, false), (PosSort.nameDesc, true)]) {
          for (final limit in [3, 7, 120]) {
            final old = await (db.select(db.products)
                  ..where(where)
                  ..orderBy([(p) => OrderingTerm(expression: p.name, mode: desc ? OrderingMode.desc : OrderingMode.asc)])
                  ..limit(limit))
                .get();
            final now = await read(posProductsProvider(posFilter(query: q, sort: sort, limit: limit)).future);
            expect([for (final p in now) p.id], [for (final p in old) p.id], reason: '"$q" $sort limit $limit');
            // with a category: the query as it was
            final oldCat = await (db.select(db.products)
                  ..where((p) => where(p) & p.categoryId.isIn(const ['cat-ties']))
                  ..orderBy([(p) => OrderingTerm(expression: p.name, mode: desc ? OrderingMode.desc : OrderingMode.asc)])
                  ..limit(limit))
                .get();
            final nowCat =
                await read(posProductsProvider(posFilter(query: q, categoryId: 'cat-ties', sort: sort, limit: limit)).future);
            expect([for (final p in nowCat) p.id], [for (final p in oldCat) p.id], reason: 'category "$q" $sort $limit');
          }
        }
        final oldCount = await (db.selectOnly(db.products)
              ..addColumns([countAll()])
              ..where(where(db.products)))
            .map((r) => r.read(countAll()))
            .getSingle();
        expect(await read(posProductCountProvider(posCountKey(posFilter(query: q))).future), oldCount, reason: q);
        // the product picker / «название + Enter»
        final oldPick = await (db.select(db.products)
              ..where((p) =>
                  p.deletedAt.isNull() &
                  p.isActive.equals(true) &
                  (p.name.like(like) | p.sku.equals(q.trim()) | p.barcode.equals(q.trim()) | p.sku.like(like)))
              ..orderBy([(p) => OrderingTerm.asc(p.name)])
              ..limit(5))
            .get();
        expect([for (final p in await searchProducts(db, q, limit: 5)) p.id], [for (final p in oldPick) p.id],
            reason: 'picker "$q"');
      }
    });
  });

  group('scan lookup', () {
    test('findByCode uses the indexes and finds the row the scan found', () async {
      final timing = TimingInterceptor();
      final db = AppDatabase(NativeDatabase.memory(setup: registerSqlFunctions).interceptWith(timing));
      addTearDown(db.close);
      await seedPerfStore(db, size: PerfSize.small);
      // what a scan runs (a hit, a miss with its other spellings): no
      // statement reads the whole products table
      timing.clear();
      await findByCode(db, '2000000000017');
      await findByCode(db, '012345678905');
      final sqls = {for (final e in timing.selects) e.sql};
      expect(sqls, isNotEmpty);
      for (final sql in sqls) {
        final plan = await queryPlan(db, sql, ['1']);
        expect(plan.where((s) => s.startsWith('SCAN products')), isEmpty, reason: '$sql\n${plan.join('\n')}');
        expect(plan.join('\n'), allOf(contains('ux_products_barcode'), contains('ix_products_sku')));
      }

      // one product has the code as its SKU (inserted first), another as
      // its barcode; a deleted one too: the first live row in table order
      Future<String> add(String name, {String? sku, String? barcode, bool deleted = false}) async {
        final id = newId();
        await db.into(db.products).insert(ProductsCompanion.insert(
            id: id,
            name: name,
            price: 1,
            sku: Value(sku),
            barcode: Value(barcode),
            deletedAt: Value(deleted ? DateTime(2026) : null)));
        return id;
      }

      await add('deleted', sku: 'CODE-1', deleted: true);
      final bySku = await add('by sku', sku: 'CODE-1');
      await add('by barcode', barcode: 'CODE-1');
      Future<Product?> old(String c) async => (await (db.select(db.products)
                ..where((p) => p.deletedAt.isNull() & (p.barcode.equals(c) | p.sku.equals(c)))
                ..limit(1))
              .get())
          .firstOrNull;
      expect((await findByCode(db, 'CODE-1'))!.id, bySku);
      expect((await findByCode(db, 'CODE-1'))!.id, (await old('CODE-1'))!.id);
      expect(await findByCode(db, 'NONE'), isNull);
      // UPC-A ↔ EAN-13: the other spelling is tried
      final ean = await add('ean', barcode: '0012345678905');
      expect((await findByCode(db, '012345678905'))!.id, ean);
    });
  });

  group('sync page', () {
    test('a page of own echoes wakes no live query; another till\'s sale wakes products and sales', () async {
      final devices = await cluster(2);
      addTearDown(() async {
        for (final d in devices) {
          await d.close();
        }
      });
      final [a, b] = devices;
      final p = await a.product('Товар', qty: 50);
      await syncAll(devices);

      final seen = <String>{};
      final sub = b.db.tableUpdates().listen((u) => seen.addAll(u.map((t) => t.table)));
      addTearDown(sub.cancel);

      // b sells, pushes, then pulls its own changes back
      await b.sell(p.id, 1);
      await b.syncNow();
      await pumpEventQueue();
      seen.clear();
      final echo = await b.syncNow();
      await pumpEventQueue();
      expect(echo.pulled, greaterThan(0), reason: 'the echo page came back');
      expect(seen.intersection({'products', 'sales', 'sale_items', 'customers', 'imei_units'}), isEmpty,
          reason: 'own echoes changed nothing: $seen');

      // a's sale reaches b: stock and the sale change there
      await a.sell(p.id, 2);
      await a.syncNow();
      seen.clear();
      await b.syncNow();
      await pumpEventQueue();
      expect(seen, containsAll(['products', 'sales', 'sale_items']));
      expect((await b.productById(p.id)).stockQty, (await a.productById(p.id)).stockQty);
      expect(dumpDiff(await dump(a.db), await dump(b.db)), isNull);
    });
  });

  group('database connection', () {
    test('a read does not wait for an open write transaction; like() works on the readers', () async {
      final dir = await Directory.systemTemp.createTemp('dreampos_pool');
      addTearDown(() => dir.delete(recursive: true));
      final db = AppDatabase(openNativeConnection(File('${dir.path}/pool.sqlite')));
      addTearDown(db.close);
      await db.into(db.products).insert(ProductsCompanion.insert(id: newId(), name: 'Молоко', price: 1));
      expect((await db.customSelect('PRAGMA journal_mode').getSingle()).data.values.first, 'wal');

      final hold = Completer<void>();
      final inTx = Completer<void>();
      final tx = db.transaction(() async {
        await db.into(db.products).insert(ProductsCompanion.insert(id: newId(), name: 'Кефир', price: 1));
        inTx.complete();
        await hold.future;
      });
      await inTx.future;
      // the transaction holds the writer: the read is served by a reader,
      // sees the committed rows only, and the Unicode like is there
      final rows = await db
          .customSelect("SELECT name FROM products WHERE name LIKE '%МОЛОК%'")
          .get()
          .timeout(const Duration(seconds: 5));
      expect(rows.map((r) => r.read<String>('name')), ['Молоко']);
      expect(await findByCode(db, 'none').timeout(const Duration(seconds: 5)), isNull);
      hold.complete();
      await tx;
      expect((await db.select(db.products).get()).length, 2, reason: 'a read after the commit sees it');
    });
  });

  group('reader pool (the app connection on a file)', () {
    late Directory dir;
    late AppDatabase db;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('dreampos_pool2');
      db = AppDatabase(openNativeConnection(File('${dir.path}/app.sqlite')));
    });
    tearDown(() async {
      await db.close();
      await dir.delete(recursive: true);
    });

    test('a backup is taken and scrubbed (ATTACH … DETACH on one connection)', () async {
      await db.customStatement("INSERT INTO sync_state (key, value) VALUES ('refresh_token', 'secret'), ('store_id', 's1')");
      final svc = BackupService(db, () async => Directory(p.join(dir.path, 'Documents')),
          dbPath: () async => p.join(dir.path, 'app.sqlite'));
      final info = await svc.create();
      final copy = AppDatabase(NativeDatabase(info.file));
      addTearDown(copy.close);
      final keys = [for (final r in await copy.customSelect('SELECT key FROM sync_state').get()) r.read<String>('key')];
      expect(keys, ['store_id'], reason: 'the refresh token is not in the backup');
    });

    test('a write made only in a nested transaction reaches live queries after the commit', () async {
      final seen = <int>[];
      final sub = db
          .customSelect('SELECT COUNT(*) AS n FROM products', readsFrom: {db.products})
          .watchSingle()
          .listen((r) => seen.add(r.read<int>('n')));
      addTearDown(sub.cancel);
      await pumpEventQueue();
      await db.transaction(() async {
        await db.transaction(() async {
          await db.into(db.products).insert(ProductsCompanion.insert(id: newId(), name: 'Кефир', price: 1));
        });
        // the outer block goes on (a posting writes its lines after the stock)
        await db.customSelect('SELECT 1').get();
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      for (var i = 0; i < 50 && (seen.isEmpty || seen.last != 1); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(seen.last, 1, reason: 'seen $seen');
    });

    test('a read queued behind cancelled live queries still runs', () async {
      final pool = AppDatabase(openNativeConnection(File('${dir.path}/two.sqlite'), readPool: 2));
      addTearDown(pool.close);
      await pool.customSelect('SELECT 1').get();
      String slow(int n) => 'WITH RECURSIVE c(x) AS (SELECT 1 UNION ALL SELECT x + 1 FROM c WHERE x < $n) '
          'SELECT COUNT(*) AS n FROM c';
      for (var round = 0; round < 3; round++) {
        // two slow live queries (~0.3 s) take both readers …
        final subs = [
          for (final n in [3000000 + round, 3000100 + round])
            pool.customSelect(slow(n), readsFrom: {pool.products}).watch().listen((_) {}),
        ];
        await Future<void>.delayed(const Duration(milliseconds: 60));
        // … are cancelled (their table changed) while a scan waits for a reader
        pool.notifyUpdates({const TableUpdate('products')});
        final scan = findByCode(pool, 'none');
        expect(await scan.timeout(const Duration(seconds: 20)), isNull);
        for (final s in subs) {
          await s.cancel();
        }
      }
    });
  });

  group('live screens told by their own tables', () {
    test('the sale detail and the IMEI card re-read when a person or product they show changes', () async {
      final db = memoryDb();
      addTearDown(db.close);
      final s = await seedPerfStore(db, size: PerfSize.small);
      var details = 0;
      final sub = watchSaleDetail(db, s.saleIds.first).listen((_) => details++);
      addTearDown(sub.cancel);
      final c = ProviderContainer(overrides: [databaseProvider.overrideWithValue(db)]);
      addTearDown(c.dispose);
      var ticks = 0;
      final imei = c.listen(imeiChangesProvider, (_, _) => ticks++);
      addTearDown(imei.close);
      await pumpEventQueue();
      for (final t in ['users', 'products', 'shifts']) {
        final before = details;
        db.notifyUpdates({TableUpdate(t)});
        await pumpEventQueue();
        expect(details, greaterThan(before), reason: 'sale detail after $t');
      }
      for (final t in ['customers', 'suppliers', 'registers', 'users', 'sale_items', 'stock_movements']) {
        final before = ticks;
        db.notifyUpdates({TableUpdate(t)});
        await pumpEventQueue();
        expect(ticks, greaterThan(before), reason: 'IMEI card after $t');
      }
    });
  });

  group('stock screens', () {
    test('a list comes with its products; the provider never shows loading again', () async {
      final db = memoryDb();
      addTearDown(db.close);
      final s = await seedPerfStore(db, size: PerfSize.small);
      final rowsProvider = StreamProvider<RowsWithProducts<StockMovement>>((ref) => withProducts(
          db,
          (db.select(db.stockMovements)
                ..orderBy([(m) => OrderingTerm.desc(m.rowId)])
                ..limit(20))
              .watch(),
          (l) => l.map((m) => m.productId)));
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final states = <AsyncValue<RowsWithProducts<StockMovement>>>[];
      final sub = c.listen(rowsProvider, (_, next) => states.add(next), fireImmediately: true);
      addTearDown(sub.close);
      await c.read(rowsProvider.future);
      for (var i = 0; i < 3; i++) {
        // a movement of a product the list did not have yet
        final pid = s.productIds[100 + i];
        await db.into(db.stockMovements).insert(StockMovementsCompanion.insert(
            id: newId(), productId: pid, type: 'adjustment', qty: 1, qtyAfter: 1));
        for (var k = 0; k < 50 && c.read(rowsProvider).value!.list.first.productId != pid; k++) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
      }
      final data = [for (final v in states) if (v.hasValue) v.value!];
      expect(states.skip(1).where((v) => v.isLoading), isEmpty, reason: 'no loading after the first list');
      for (final d in data) {
        for (final m in d.list) {
          expect(d.products.containsKey(m.productId), isTrue, reason: 'every row with its product');
        }
      }
      expect(data.last.list.first.productId, s.productIds[102]);
    });

    test('products by id: the same rows as the full map, live, deleted ones too', () async {
      final db = memoryDb();
      addTearDown(db.close);
      final s = await seedPerfStore(db, size: PerfSize.small);
      final c = ProviderContainer(overrides: [databaseProvider.overrideWithValue(db)]);
      addTearDown(c.dispose);
      final ids = InvIds([s.productIds[3], s.productIds[1], s.productIds[3], null, '']);
      expect(ids, InvIds([s.productIds[1], s.productIds[3]]));
      await db.customStatement('UPDATE products SET deleted_at = 1 WHERE id = ?', [s.productIds[1]]);
      // (Riverpod pauses a provider nobody listens to: both are listened)
      final sub = c.listen(invProductsByIdProvider(ids), (_, _) {});
      addTearDown(sub.close);
      final allSub = c.listen(invProductMapProvider.future, (_, _) {});
      addTearDown(allSub.close);
      final byId = await c.read(invProductsByIdProvider(ids).future);
      final all = await allSub.read();
      expect(byId.keys.toSet(), {s.productIds[1], s.productIds[3]});
      for (final id in byId.keys) {
        expect(byId[id], all[id]);
      }
      await (db.update(db.products)..where((p) => p.id.equals(s.productIds[3])))
          .write(const ProductsCompanion(stockQty: Value(77)));
      await pumpEventQueue();
      expect(c.read(invProductsByIdProvider(ids)).value![s.productIds[3]]!.stockQty, 77);
    });
  });

  test('Money.format output is unchanged (one formatter for every call)', () {
    // the formatting before the fix: a new NumberFormat per call
    String old(int minor, CurrencyConfig cfg, bool withSymbol) {
      final abs = minor.abs();
      var s = NumberFormat('#,##0', 'en_US').format(abs ~/ cfg.factor).replaceAll(',', ' ');
      if (cfg.decimals > 0) s += ',${(abs % cfg.factor).toString().padLeft(cfg.decimals, '0')}';
      if (minor < 0) s = '−$s';
      if (!withSymbol) return s;
      return cfg.symbolBefore ? '${cfg.symbol}$s' : '$s ${cfg.symbol}';
    }

    final r = math.Random(5);
    for (final cfg in CurrencyConfig.presets) {
      for (var i = 0; i < 300; i++) {
        final v = (r.nextBool() ? -1 : 1) * r.nextInt(1 << 31) ~/ math.pow(10, r.nextInt(9)).toInt();
        for (final sym in [true, false]) {
          expect(Money.format(v, c: cfg, withSymbol: sym), old(v, cfg, sym));
        }
      }
    }
    expect(Money.format(1234500, c: CurrencyConfig.presets.first), '1 234 500 сум');
  });
}
