// Lag benchmark (opt-in): times the till, catalog, dashboard and sync paths
// on a pilot-sized store (20,000 products, 5,000 sales). Prints a table;
// asserts nothing. Run:
//
//   $env:DREAMPOS_BENCH='1'; flutter test test/perf/lag_bench_test.dart
//
// The fast guards of the normal suite are in test/perf/lag_guards_test.dart.
@Tags(['bench'])
library;

import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:dreampos/core/db/connection_io.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/money.dart';
import 'package:dreampos/core/db/sql_functions.dart';
import 'package:dreampos/core/db/sync_tables.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/core/widgets/pickers.dart';
import 'package:dreampos/features/pos/pos_providers.dart';
import 'package:dreampos/features/reports/report_providers.dart';
import 'package:dreampos/modules/m04_catalog/data/products_repo.dart';
import 'package:dreampos/modules/m04_catalog/domain/product_logic.dart';
import 'package:dreampos/modules/m17_analytics/application/dashboard_providers.dart';
import 'package:dreampos/modules/m17_analytics/data/period.dart';
import 'package:dreampos/modules/m17_analytics/data/report_queries.dart';
import 'package:dreampos/modules/m06_stock/application/inventory_logic.dart';
import 'package:dreampos/modules/m18_notify/application/notification_engine.dart';
import 'package:dreampos/modules/m08_pos/domain/sale_service.dart';
import 'package:dreampos/modules/m22_data/data/transport.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';

import '../core/sync/sync_harness.dart';
import '../support/fake_sync_server.dart';
import 'perf_data.dart';

final _enabled = Platform.environment['DREAMPOS_BENCH'] == '1';

void _out(String s) {
  // ignore: avoid_print
  print(s);
  final f = Platform.environment['DREAMPOS_BENCH_OUT'];
  if (f != null) File(f).writeAsStringSync('$s\n', mode: FileMode.append);
}

/// Median of [runs] timings of [body] in ms.
Future<double> _median(Future<void> Function() body, {int runs = 5}) async {
  final t = <int>[];
  for (var i = 0; i < runs; i++) {
    final sw = Stopwatch()..start();
    await body();
    t.add(sw.elapsedMicroseconds);
  }
  t.sort();
  return t[t.length ~/ 2] / 1000;
}

/// Time to the first value of [f] in a fresh container each run (no
/// cached provider state).
Future<double> _first(ProviderListenable<Future<Object?>> f, {int runs = 5}) => _median(() async {
      final c = ProviderContainer(overrides: [databaseProvider.overrideWithValue(_db)]);
      try {
        final sub = c.listen(f, (_, _) {});
        await sub.read();
      } finally {
        c.dispose();
        // drift keeps a closed stream's result until the next timer tick:
        // let it go, so every run queries
        await Future<void>.delayed(const Duration(milliseconds: 2));
      }
    }, runs: runs);

late AppDatabase _db;

void main() {
  late File file;
  late AppDatabase db;
  late TimingInterceptor timing;
  late PerfStore store;
  late ProviderContainer c;

  setUpAll(() async {
    if (!_enabled) return;
    final dir = await Directory.systemTemp.createTemp('dreampos_bench');
    file = File('${dir.path}/bench.sqlite');
    timing = TimingInterceptor()..enabled = false;
    db = AppDatabase(NativeDatabase(file, setup: registerSqlFunctions).interceptWith(timing));
    final sw = Stopwatch()..start();
    store = await seedPerfStore(db);
    _out('seed: ${sw.elapsedMilliseconds} ms (${store.productIds.length} products, ${store.saleIds.length} sales)');
    _db = db;
    c = ProviderContainer(overrides: [databaseProvider.overrideWithValue(db)]);
  });

  tearDownAll(() async {
    if (!_enabled) return;
    c.dispose();
    await db.close();
  });

  final skip = _enabled ? false : 'set DREAMPOS_BENCH=1';

  test('till', () async {
    _out('\n## Till');
    _out('picker, first page: ${await _first(posProductsProvider(posFilter()).future)} ms');
    for (final q in ['iph', 'чехол', 'Samsung Galaxy 12', '2000000', 'zzz']) {
      _out('picker search "$q": ${await _first(posProductsProvider(posFilter(query: q)).future)} ms, '
          'count ${await _first(posProductCountProvider(posCountKey(posFilter(query: q))).future)} ms');
    }
    final code = store.barcodes.lastWhere((b) => b.isNotEmpty);
    _out('scan (findByCode, known): ${await _median(() => findByCode(db, code))} ms');
    _out('scan (findByCode, unknown EAN): ${await _median(() => findByCode(db, '4600000000003'))} ms');
    _out('typed name + Enter (searchProducts limit 2): ${await _median(() => searchProducts(db, 'чехол iphone', limit: 2))} ms');
    _out('favorites flag: ${await _first(posHasFavoritesProvider.future)} ms');
  }, skip: skip, timeout: const Timeout(Duration(minutes: 10)));

  test('catalog', () async {
    _out('\n## Catalog');
    final photos = perfPhotoIds(store);
    _out('list, first page: ${await _first(productListProvider(const ProductQuery()).future)} ms');
    _out('count: ${await _first(productCountProvider(const ProductQuery()).future)} ms');
    _out('search "iph": ${await _first(productListProvider(const ProductQuery(search: 'iph')).future)} ms');
    _out('«Новые» (7 days): ${await _first(productListProvider(const ProductQuery(addedDays: 7)).future)} ms');
    _out('«Не заполнено» counts, ${photos.length} photos: '
        '${await _first(productGapCountsProvider(GapCountsQuery(const ProductQuery(), photos)).future)} ms');
    _out('«Не заполнено» no photo list: '
        '${await _first(productListProvider(ProductQuery(gap: ProductGap.noPhoto, withPhoto: photos)).future)} ms');
    _out('category counts: ${await _first(categoryCountsProvider.future)} ms');
    final repo = c.read(productsRepoProvider);
    _out('«Выбрать все», all rows (1.1.10): '
        '${await _median(() => repo.listProducts(const ProductQuery().unlimited))} ms');
    _out('«Выбрать все», ids only: ${await _median(() => repo.matchingIds(const ProductQuery()))} ms');
  }, skip: skip, timeout: const Timeout(Duration(minutes: 10)));

  test('dashboard and reports', () async {
    _out('\n## Dashboard / reports');
    final today = ReportPeriod.preset(PeriodPreset.today);
    final month = ReportPeriod.preset(PeriodPreset.month);
    final quarter = ReportPeriod(DateTime.now().subtract(const Duration(days: 90)), DateTime.now());
    _out('store progress: ${await _first(storeProgressProvider.future)} ms');
    _out('stock alerts: ${await _first(stockAlertsProvider.future)} ms');
    _out('debt total: ${await _first(debtTotalProvider.future)} ms');
    _out('recent sales: ${await _first(recentSalesProvider.future)} ms');
    _out('shift totals: ${await _first(shiftTotalsProvider(store.shiftId).future)} ms');
    _out('summary today: ${await _first(summaryProvider(today).future)} ms');
    _out('summary 90 days: ${await _first(summaryProvider(quarter).future)} ms');
    _out('by day 90 days: ${await _first(byDayProvider(quarter).future)} ms');
    _out('by product month: ${await _first(byProductProvider(month).future)} ms');
    _out('by product 90 days: ${await _first(byProductProvider(quarter).future)} ms');
    _out('payments today: ${await _first(paymentsProvider(today).future)} ms');
  }, skip: skip, timeout: const Timeout(Duration(minutes: 10)));

  test('keystrokes (whole cost of one search change)', () async {
    _out('\n## One search change = every query it starts');
    final photos = perfPhotoIds(store);
    for (final q in ['чехол samsung', 'zzz', '4601', 'Ч']) {
      final till = await _median(() async {
        final c = ProviderContainer(overrides: [databaseProvider.overrideWithValue(db)]);
        final a = c.listen(posProductsProvider(posFilter(query: q)).future, (_, _) {});
        final b = c.listen(posProductCountProvider(posCountKey(posFilter(query: q))).future, (_, _) {});
        await Future.wait([a.read(), b.read()]);
        c.dispose();
        await Future<void>.delayed(const Duration(milliseconds: 2));
      });
      final cat = await _median(() async {
        final c = ProviderContainer(overrides: [databaseProvider.overrideWithValue(db)]);
        final qq = ProductQuery(search: q, withPhoto: photos);
        final a = c.listen(productListProvider(qq).future, (_, _) {});
        final b = c.listen(productCountProvider(qq).future, (_, _) {});
        final g = c.listen(productGapCountsProvider(GapCountsQuery(qq, photos)).future, (_, _) {});
        await Future.wait([a.read(), b.read(), g.read()]);
        c.dispose();
        await Future<void>.delayed(const Duration(milliseconds: 2));
      });
      _out('"$q": till (list + count) $till ms; catalog (list + count + «Не заполнено») $cat ms');
    }
  }, skip: skip, timeout: const Timeout(Duration(minutes: 10)));

  test('stock screens, reports, background checks', () async {
    _out('\n## Stock screens / heavy reports / background');
    _out('all products map (stock screens, «Склад» phone): ${await _first(invProductMapProvider.future)} ms');
    _out('all products list (Остатки): ${await _first(invProductsProvider.future)} ms');
    _out('products of 500 movements on screen (by id): '
        '${await _first(invProductsByIdProvider(InvIds(store.productIds.take(500))).future)} ms');
    _out('one product of a form / «Склад» phone (by id): '
        '${await _first(invProductsByIdProvider(InvIds([store.productIds[7]])).future)} ms');
    _out('stock value: ${await _first(stockValueProvider.future)} ms');
    _out('dead stock: ${await _first(deadStockProvider.future)} ms');
    _out('forecast (demand query): ${await _median(() => demandQuery(db).get(), runs: 3)} ms');
    _out('notification checks (every 10 min): ${await _median(() => runNotificationChecks(db), runs: 3)} ms');
    _out('Money.format x 10,000: ${await _median(() async {
      for (var i = 0; i < 10000; i++) {
        Money.format(i * 1234);
      }
    })} ms');
  }, skip: skip, timeout: const Timeout(Duration(minutes: 10)));

  test('fan-out of one sync page (streams of an open till + dashboard)', () async {
    _out('\n## Re-runs after one applied pull page');
    // what is on screen: the till picker, its count, categories, favorites,
    // and (another tab kept alive) the dashboard
    final subs = [
      c.listen(posProductsProvider(posFilter()), (_, _) {}),
      c.listen(posProductCountProvider(posCountKey(posFilter())), (_, _) {}),
      c.listen(posCategoriesProvider, (_, _) {}),
      c.listen(posHasFavoritesProvider, (_, _) {}),
      c.listen(storeProgressProvider, (_, _) {}),
      c.listen(stockAlertsProvider, (_, _) {}),
      c.listen(debtTotalProvider, (_, _) {}),
      c.listen(recentSalesProvider, (_, _) {}),
      c.listen(summaryProvider(ReportPeriod.preset(PeriodPreset.today)), (_, _) {}),
    ];
    await Future<void>.delayed(const Duration(milliseconds: 500));
    timing
      ..clear()
      ..enabled = true;
    final sw = Stopwatch()..start();
    // what _applyBatch notifies after every page, whatever it touched
    db.notifyUpdates({for (final t in cachedColumns.keys) TableUpdate(t)});
    var last = -1;
    while (last != timing.log.length) {
      last = timing.log.length;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    timing.enabled = false;
    _out('re-run queries: ${timing.selects.length}, SQL time ${(timing.totalMicros / 1000).toStringAsFixed(1)} ms, '
        'wall ${sw.elapsedMilliseconds - 50} ms');
    for (final e in timing.selects) {
      _out('  ${(e.micros / 1000).toStringAsFixed(1)} ms  ${e.rows} rows  ${e.sql.substring(0, e.sql.length.clamp(0, 110))}');
    }
    for (final s in subs) {
      s.close();
    }
  }, skip: skip, timeout: const Timeout(Duration(minutes: 10)));

  test('sync bookkeeping', () async {
    _out('\n## Sync bookkeeping');
    _out('pending count (outbox ${store.size.syncedOutbox} rows): '
        '${await _median(() => db.customSelect("SELECT COUNT(DISTINCT entity || '/' || entity_id) AS n FROM sync_outbox WHERE synced_at IS NULL").get())} ms');
  }, skip: skip, timeout: const Timeout(Duration(minutes: 10)));

  test('pull: 50 sales of another till on a 20,000-product till', () async {
    _out('\n## Pull of the sales of another till');
    final server = FakeSyncServer()..addUser(testEmail, testPassword);
    final a = SyncDevice.create(server, 'A');
    await a.createOwner();
    await a.signIn();
    final info = await a.sync.createStoreAndUpload(name: 'Магазин', environment: StoreEnvironment.test);
    final bTiming = TimingInterceptor()..enabled = false;
    final dir = await Directory.systemTemp.createTemp('dreampos_bench_b');
    final bFile = File('${dir.path}/b.sqlite');
    // like the app: the database on its own isolate (drift_flutter)
    // DREAMPOS_BENCH_CONN=single: one background isolate for everything
    // (the connection of 1.1.10 and older); default: the app's connection
    final single = Platform.environment['DREAMPOS_BENCH_CONN'] == 'single';
    _out(single ? '(one database isolate)' : '(writer + $appReadPool readers)');
    final bDb = AppDatabase(single
        ? NativeDatabase.createInBackground(bFile, setup: registerSqlFunctions).interceptWith(bTiming)
        : openNativeConnection(bFile).interceptWith(bTiming));
    final b = SyncDevice.create(server, 'B', db: bDb);
    await b.signIn();
    await b.sync.joinStore(info.id);
    await b.syncNow();
    await seedPerfStore(bDb, size: store.size, seed: 11);
    await b.openShift();
    await a.openShift();
    final goods = [for (var i = 0; i < 30; i++) await a.product('Товар A$i', qty: 1000)];
    await a.syncNow();
    await b.syncNow(); // the products, so the page below is only sales
    for (var round = 0; round < 3; round++) {
      for (var s = 0; s < 50; s++) {
        await a.sales.checkout(CheckoutRequest(
          lines: [
            for (var l = 0; l < 3; l++) CheckoutLine(productId: goods[(s + l * 7) % goods.length].id, qty: 1, unitPrice: 1000),
          ],
          payments: [PaymentInput('cash', 3000)],
          cashierId: a.userId,
          shiftId: a.shift!.id,
        ));
      }
      await a.syncNow();
      bTiming
        ..clear()
        ..enabled = true;
      final sw = Stopwatch()..start();
      // a scan at the till while the page is applied: how long it waits
      final code = (await bDb.customSelect('SELECT barcode FROM products WHERE barcode IS NOT NULL LIMIT 1').getSingle())
          .read<String>('barcode');
      final pull = b.syncNow();
      final scans = <int>[];
      var done = false;
      unawaited(pull.whenComplete(() => done = true));
      while (!done) {
        final s0 = Stopwatch()..start();
        await findByCode(bDb, code);
        scans.add(s0.elapsedMicroseconds);
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      final r = await pull;
      final ms = sw.elapsedMilliseconds;
      // a payment at this till while the next page is applied (a write:
      // it waits for the page's transaction)
      for (var s = 0; s < 50; s++) {
        await a.sell(goods[s % goods.length].id, 1);
      }
      await a.syncNow();
      final pull2 = b.syncNow();
      await Future<void>.delayed(const Duration(milliseconds: 30));
      final pay = Stopwatch()..start();
      await b.sell(goods.first.id, 1);
      final payMs = pay.elapsedMilliseconds;
      await pull2;
      _out('  a payment during the next pull: $payMs ms');
      scans.sort();
      _out('  scans during the pull: ${scans.length}, slowest ${(scans.last / 1000).toStringAsFixed(1)} ms, '
          'median ${(scans[scans.length ~/ 2] / 1000).toStringAsFixed(1)} ms');
      bTiming.enabled = false;
      final byShape = <String, ({int n, int us})>{};
      for (final e in bTiming.log) {
        final k = e.sql.replaceAll(RegExp(r'\s+'), ' ').substring(0, e.sql.length.clamp(0, 90));
        final cur = byShape[k];
        byShape[k] = (n: (cur?.n ?? 0) + 1, us: (cur?.us ?? 0) + e.micros);
      }
      _out('round $round: pulled ${r.pulled}, applied ${r.applied}; wall $ms ms; statements ${bTiming.log.length}, '
          'SQL ${(bTiming.totalMicros / 1000).toStringAsFixed(1)} ms');
      if (round == 2) {
        final top = byShape.entries.toList()..sort((x, y) => y.value.us.compareTo(x.value.us));
        for (final e in top.take(15)) {
          _out('  ${(e.value.us / 1000).toStringAsFixed(1)} ms  x${e.value.n}  ${e.key}');
        }
      }
    }
    await a.close();
    await b.close();
  }, skip: skip, timeout: const Timeout(Duration(minutes: 10)));
}
