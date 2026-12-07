// Large pilot-sized data for the lag benchmarks and guards (test/perf/):
// thousands of products, sales, customers, IMEI units and a busy outbox,
// written with plain SQL (the sync triggers suppressed, like a pull) so a
// 20,000-product store is ready in a few seconds.
//
// Not a test: imported by test/perf/*_test.dart.
import 'dart:math' as math;

import 'package:drift/drift.dart';
import 'package:dreampos/core/db/aggregates.dart';
import 'package:dreampos/core/db/database.dart';

/// Sizes of a seeded store.
class PerfSize {
  const PerfSize({
    this.products = 20000,
    this.categories = 200,
    this.sales = 5000,
    this.days = 90,
    this.customers = 2000,
    this.imeiUnits = 3000,
    this.syncedOutbox = 30000,
    this.newProducts = 300,
  });

  final int products;
  final int categories;
  final int sales;
  final int days;
  final int customers;
  final int imeiUnits;

  /// Outbox rows already sent (kept 7 days by `cleanupOutbox`).
  final int syncedOutbox;

  /// Products created in the last 7 days («Новые»).
  final int newProducts;

  /// A small store for the fast guards of the normal suite.
  static const small = PerfSize(
      products: 2000, categories: 40, sales: 600, days: 30, customers: 200, imeiUnits: 300, syncedOutbox: 3000, newProducts: 40);
}

/// What [seedPerfStore] wrote (ids for the benchmarks to use).
class PerfStore {
  PerfStore(this.size);
  final PerfSize size;
  final productIds = <String>[];
  final barcodes = <String>[];
  final categoryIds = <String>[];
  final customerIds = <String>[];
  final saleIds = <String>[];
  late String ownerId;
  late String shiftId;
}

const _brands = ['iPhone', 'Samsung Galaxy', 'Redmi', 'Xiaomi', 'Honor', 'Tecno', 'Infinix', 'Realme', 'Poco', 'Vivo'];
const _words = [
  'Чехол', 'Стекло', 'Кабель', 'Зарядка', 'Наушники', 'Колонка', 'Держатель', 'Аккумулятор', 'Флешка', 'Карта памяти',
  'Смартфон', 'Планшет', 'Часы', 'Браслет', 'Мышь', 'Клавиатура', 'Адаптер', 'Пленка', 'Ремешок', 'Сумка',
];
const _colors = ['Black', 'White', 'Blue', 'Red', 'Gold', 'Silver', 'Green', 'Чёрный', 'Белый', 'Синий'];

/// Seconds since the epoch (drift stores DateTime columns this way).
int _sec(DateTime d) => d.millisecondsSinceEpoch ~/ 1000;

Future<void> _insertRows(AppDatabase db, String table, List<String> cols, Iterable<List<Object?>> rows,
    {int chunk = 200}) async {
  final it = rows.iterator;
  final one = '(${List.filled(cols.length, '?').join(', ')})';
  while (true) {
    final args = <Object?>[];
    var n = 0;
    while (n < chunk && it.moveNext()) {
      args.addAll(it.current);
      n++;
    }
    if (n == 0) break;
    await db.customStatement(
        'INSERT INTO $table (${cols.join(', ')}) VALUES ${List.filled(n, one).join(', ')}', args);
    if (n < chunk) break;
  }
}

String _ean(int i) {
  final base = '20${i.toString().padLeft(10, '0')}';
  var sum = 0;
  for (var k = 0; k < 12; k++) {
    sum += int.parse(base[k]) * (k.isEven ? 1 : 3);
  }
  return '$base${(10 - sum % 10) % 10}';
}

/// Fills [db] with a store of [size] (deterministic, seed [seed]). The
/// caches agree with their ledgers (`SyncAggregates.verifyAll` is empty).
Future<PerfStore> seedPerfStore(AppDatabase db, {PerfSize size = const PerfSize(), int seed = 7}) async {
  final r = math.Random(seed);
  final out = PerfStore(size);
  final now = DateTime.now();
  final unitIds = <String>[];
  final unitRows = <List<Object?>>[], eventRows = <List<Object?>>[];
  await db.withSyncSuppressed(() async {
    // owner, register, categories
    out.ownerId = newId();
    await db.customStatement(
        'INSERT INTO users (id, name, role, pin_hash, pin_salt, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?)',
        [out.ownerId, 'Владелец', 'owner', 'x', 'y', _sec(now), _sec(now)]);
    final roots = <String>[];
    await _insertRows(db, 'categories', ['id', 'name', 'parent_id', 'sort_order', 'created_at', 'updated_at'], [
      for (var i = 0; i < size.categories; i++)
        () {
          final id = newId();
          out.categoryIds.add(id);
          final parent = i < size.categories ~/ 3 || roots.isEmpty ? null : roots[r.nextInt(roots.length)];
          if (parent == null) roots.add(id);
          return [id, 'Категория $i', parent, i, _sec(now), _sec(now)];
        }(),
    ]);

    // products: about 2 % without barcode, 3 % without category, 2 % without
    // cost («Не заполнено»); [newProducts] created in the last 7 days.
    final costs = <int>[];
    final prices = <int>[];
    final names = <String>[];
    await _insertRows(db, 'products', [
      'id', 'name', 'sku', 'barcode', 'category_id', 'price', 'cost_price', 'stock_qty', 'min_stock', 'is_favorite',
      'created_at', 'updated_at'
    ], [
      for (var i = 0; i < size.products; i++)
        () {
          final id = newId();
          final barcode = r.nextInt(50) == 0 ? null : _ean(i);
          out.productIds.add(id);
          out.barcodes.add(barcode ?? '');
          final name =
              '${_words[r.nextInt(_words.length)]} ${_brands[r.nextInt(_brands.length)]} ${10 + r.nextInt(6)} '
              '${[64, 128, 256, 512][r.nextInt(4)]}GB ${_colors[r.nextInt(_colors.length)]} #$i';
          names.add(name);
          final price = (1 + r.nextInt(5000)) * 1000;
          prices.add(price);
          final cost = r.nextInt(50) == 0 ? 0 : (price * (0.5 + r.nextDouble() * 0.3)).round();
          costs.add(cost);
          final created = i >= size.products - size.newProducts
              ? now.subtract(Duration(hours: r.nextInt(24 * 6)))
              : now.subtract(Duration(days: 8 + r.nextInt(360)));
          return [
            id, name, 'SKU-$i', barcode,
            r.nextInt(33) == 0 ? null : out.categoryIds[r.nextInt(out.categoryIds.length)],
            price, cost, 0.0, r.nextInt(4) == 0 ? 2.0 : 0.0, r.nextInt(100) == 0 ? 1 : 0,
            _sec(created), _sec(created),
          ];
        }(),
    ]);

    // opening receipt movement per product
    final stock = List<double>.filled(size.products, 0);
    await _insertRows(db, 'stock_movements', [
      'id', 'product_id', 'type', 'qty', 'qty_after', 'unit_cost', 'ref_type', 'created_at', 'updated_at'
    ], [
      for (var i = 0; i < size.products; i++)
        () {
          final q = (r.nextInt(40) + 1).toDouble();
          stock[i] = q;
          final at = _sec(now.subtract(Duration(days: size.days + 1)));
          return [newId(), out.productIds[i], 'receipt', q, q, costs[i], 'receipt', at, at];
        }(),
    ]);

    // customers with a debt ledger
    await _insertRows(db, 'customers', ['id', 'name', 'phone', 'card_number', 'created_at', 'updated_at'], [
      for (var i = 0; i < size.customers; i++)
        () {
          final id = newId();
          out.customerIds.add(id);
          return [id, 'Покупатель $i', '+99890${i.toString().padLeft(7, '0')}', 'C$i', _sec(now), _sec(now)];
        }(),
    ]);

    // one shift per day, sales spread over the days (1–4 lines, cash or card)
    final shiftIds = <String>[];
    await _insertRows(db, 'shifts', ['id', 'number', 'opened_by', 'opened_at', 'status', 'created_at', 'updated_at'], [
      for (var d = size.days; d >= 0; d--)
        () {
          final id = newId();
          shiftIds.add(id);
          final at = _sec(now.subtract(Duration(days: d)));
          return [id, size.days - d + 1, out.ownerId, at, d == 0 ? 'open' : 'closed', at, at];
        }(),
    ]);
    out.shiftId = shiftIds.last;
    final saleRows = <List<Object?>>[], itemRows = <List<Object?>>[], payRows = <List<Object?>>[];
    final movRows = <List<Object?>>[];
    for (var s = 0; s < size.sales; s++) {
      final id = newId();
      out.saleIds.add(id);
      final day = size.days - (s * size.days ~/ size.sales);
      final at = _sec(now.subtract(Duration(days: day, minutes: r.nextInt(600))));
      var total = 0, costTotal = 0;
      final lines = 1 + r.nextInt(4);
      for (var l = 0; l < lines; l++) {
        final p = r.nextInt(size.products);
        final qty = (1 + r.nextInt(2)).toDouble();
        final t = (prices[p] * qty).round();
        total += t;
        costTotal += (costs[p] * qty).round();
        final itemId = newId();
        itemRows.add([itemId, id, out.productIds[p], names[p], qty, prices[p], costs[p], t, at, at]);
        stock[p] -= qty;
        movRows.add([newId(), out.productIds[p], 'sale', -qty, stock[p], costs[p], 'sale', id, at, at]);
      }
      final customer = r.nextInt(5) == 0 ? out.customerIds[r.nextInt(out.customerIds.length)] : null;
      saleRows.add([id, s + 1, shiftIds[size.days - day], out.ownerId, customer, 'completed', total, total, costTotal,
        total, at, at]);
      payRows.add([newId(), id, r.nextBool() ? 'cash' : 'card', total, at, at]);
    }
    await _insertRows(db, 'sales', [
      'id', 'number', 'shift_id', 'cashier_id', 'customer_id', 'status', 'subtotal', 'total', 'cost_total', 'paid_total',
      'created_at', 'updated_at'
    ], saleRows);
    await _insertRows(db, 'sale_items', [
      'id', 'sale_id', 'product_id', 'product_name', 'qty', 'unit_price', 'unit_cost', 'total', 'created_at', 'updated_at'
    ], itemRows);
    await _insertRows(db, 'sale_payments', ['id', 'sale_id', 'method', 'amount', 'created_at', 'updated_at'], payRows);
    await _insertRows(db, 'stock_movements', [
      'id', 'product_id', 'type', 'qty', 'qty_after', 'unit_cost', 'ref_type', 'ref_id', 'created_at', 'updated_at'
    ], movRows);
    // stock cache = Σ movements
    await _insertRows(db, 'counters', ['name', 'value'], [
      ['sale', size.sales],
      ['shift', size.days + 1],
    ]);
    await db.customStatement('UPDATE products SET stock_qty = '
        '(SELECT ROUND(COALESCE(SUM(m.qty), 0), 3) FROM stock_movements m WHERE m.product_id = products.id)');

    // IMEI units of the first phones: received, a third sold
    for (var u = 0; u < size.imeiUnits; u++) {
      final id = newId();
      unitIds.add(id);
      final p = out.productIds[u % math.min(500, size.products)];
      final imei = '35${u.toString().padLeft(13, '0')}';
      final at = _sec(now.subtract(Duration(days: 30)));
      final sold = u % 3 == 0;
      unitRows.add([id, p, imei, imei, sold ? 'sold' : 'in_stock', at, at]);
      eventRows.add([newId(), id, 'receipt', 1, 'goods_receipts', 'r-$u', 'rl-$u', at, at, at]);
      if (sold) eventRows.add([newId(), id, 'sale', -1, 'sales', 's-$u', 'sl-$u', at + 60, at + 60, at + 60]);
    }
    await _insertRows(db, 'imei_units',
        ['id', 'product_id', 'serial_no', 'serial_key', 'status', 'created_at', 'updated_at'], unitRows);
    await _insertRows(db, 'imei_events', [
      'id', 'serial_unit_id', 'kind', 'qty', 'doc_type', 'doc_id', 'doc_line_id', 'effect_at', 'created_at', 'updated_at'
    ], eventRows);
  });
  // the unit caches from their events
  await SyncAggregates.recompute(db, {'imei_units': [for (final u in unitIds) u]});

  // a connected till's outbox: a week of sent rows, a few pending
  final sentAt = _sec(now.subtract(const Duration(days: 2)));
  await _insertRows(db, 'sync_outbox', ['entity', 'entity_id', 'op', 'at', 'synced_at'], [
    for (var i = 0; i < size.syncedOutbox; i++)
      ['sale_items', out.saleIds[i % out.saleIds.length], 'upsert', now.millisecondsSinceEpoch - 100000, sentAt],
  ]);
  return out;
}

/// Ids of the products that "have a photo" (every [every]-th product).
Set<String> perfPhotoIds(PerfStore s, {int every = 4}) =>
    {for (var i = 0; i < s.productIds.length; i += every) s.productIds[i]};

/// A [QueryInterceptor] that times every statement (the benchmarks report
/// where the database time goes; the guards count statements).
class TimingInterceptor extends QueryInterceptor {
  final log = <({String sql, int micros, int rows})>[];
  bool enabled = true;

  Future<T> _time<T>(String sql, Future<T> Function() run, int Function(T) rows) async {
    if (!enabled) return run();
    final sw = Stopwatch()..start();
    final res = await run();
    log.add((sql: sql, micros: sw.elapsedMicroseconds, rows: rows(res)));
    return res;
  }

  @override
  Future<List<Map<String, Object?>>> runSelect(QueryExecutor executor, String statement, List<Object?> args) =>
      _time(statement, () => executor.runSelect(statement, args), (r) => r.length);

  @override
  Future<int> runUpdate(QueryExecutor executor, String statement, List<Object?> args) =>
      _time(statement, () => executor.runUpdate(statement, args), (n) => n);

  @override
  Future<int> runInsert(QueryExecutor executor, String statement, List<Object?> args) =>
      _time(statement, () => executor.runInsert(statement, args), (n) => n);

  @override
  Future<int> runDelete(QueryExecutor executor, String statement, List<Object?> args) =>
      _time(statement, () => executor.runDelete(statement, args), (n) => n);

  @override
  Future<void> runCustom(QueryExecutor executor, String statement, List<Object?> args) =>
      _time(statement, () => executor.runCustom(statement, args), (_) => 0);

  void clear() => log.clear();

  int get totalMicros => log.fold(0, (a, e) => a + e.micros);

  /// Selects only.
  Iterable<({String sql, int micros, int rows})> get selects =>
      log.where((e) => e.sql.trimLeft().toUpperCase().startsWith('SELECT'));
}

/// The query plan of [sql] as one line per step («SCAN products», «SEARCH
/// products USING INDEX …»).
Future<List<String>> queryPlan(AppDatabase db, String sql, [List<Object?> args = const []]) async {
  final rows = await db
      .customSelect('EXPLAIN QUERY PLAN $sql', variables: [for (final a in args) _variable(a)])
      .get();
  return [for (final r in rows) r.read<String>('detail')];
}

Variable<Object> _variable(Object? a) => switch (a) {
      final String s => Variable.withString(s),
      final int i => Variable.withInt(i),
      final double d => Variable.withReal(d),
      final bool b => Variable.withBool(b),
      final DateTime t => Variable.withDateTime(t),
      _ => const Variable(null),
    };
