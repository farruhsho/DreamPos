// Bench of the v7 -> v8 migration (E5 G1b; DB §7.6 volumes: 50 000 SKU,
// 300 receipts a day per register, 3 registers, a year). Builds a synthetic
// v7 file in a NEW temporary folder from test/fixtures/v7/schema_v7.sql, runs
// the migration step on it (plain sqlite3, the same code as the app) and
// prints the time of every step. Not part of CI; never touches the real data
// folders. The temporary folder is deleted at the end.
//
//   dart run tool/e5_migration_bench.dart            # full size
//   dart run tool/e5_migration_bench.dart --medium   # 50 000 SKU, 60 days
//   dart run tool/e5_migration_bench.dart --small    # 2 000 SKU, 20 days (smoke run)
import 'dart:io';
import 'dart:math';

import 'package:dreampos/core/db/migration/v8/inputs.dart';
import 'package:dreampos/core/db/migration/v8/sqlite3_sql.dart';
import 'package:dreampos/core/db/sql_functions.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:uuid/uuid.dart';

const _uuid = Uuid();

Future<void> main(List<String> args) async {
  final small = args.contains('--small');
  final medium = args.contains('--medium');
  final skus = small ? 2000 : 50000;
  final days = small ? 20 : (medium ? 60 : 365);
  const registers = 3;
  const receiptsPerDay = 300;
  final dir = Directory.systemTemp.createTempSync('dreampos_e5_bench_');
  final path = '${dir.path}${Platform.pathSeparator}bench.sqlite';
  try {
    final sw = Stopwatch()..start();
    final db = sqlite3.open(path);
    registerSqlFunctions(db);
    _build(db, skus: skus, days: days, registers: registers, receiptsPerDay: receiptsPerDay);
    final built = sw.elapsed;
    final size = File(path).lengthSync();
    stdout.writeln('v7 file: $skus SKU, $days days x $registers registers x $receiptsPerDay receipts '
        '(${(size / 1048576).toStringAsFixed(1)} MB), built in ${built.inSeconds} s');
    sw.reset();
    final report = await runV8OnConnection(
        db, V8MigrationInputs(orgId: _uuid.v7(), now: () => DateTime.utc(2026, 12, 1), deviceName: 'bench'));
    final total = sw.elapsed;
    db.dispose();
    stdout.writeln('migration v7 -> v8 (level ${report.toLevel}): ${total.inMilliseconds} ms');
    for (final s in report.steps) {
      stdout.writeln('  ${s.step.padRight(5)} ${s.elapsed.inMilliseconds.toString().padLeft(8)} ms');
    }
    stdout.writeln('  (rest: ${total.inMilliseconds - report.steps.fold<int>(0, (a, s) => a + s.elapsed.inMilliseconds)} ms)');
    stdout.writeln('v8 file: ${(File(path).lengthSync() / 1048576).toStringAsFixed(1)} MB');
  } finally {
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  }
}

void _build(Database db,
    {required int skus, required int days, required int registers, required int receiptsPerDay}) {
  final schema = [
    for (final l in File('test/fixtures/v7/schema_v7.sql').readAsLinesSync())
      if (l.isNotEmpty && !l.startsWith('--') && !l.startsWith('CREATE TRIGGER')) l.substring(0, l.length - 1),
  ];
  final rnd = Random(20261201);
  const t0 = 1735689600; // 2025-01-01
  db.execute('PRAGMA journal_mode = OFF');
  db.execute('PRAGMA synchronous = OFF');
  db.execute('BEGIN');
  for (final s in schema) {
    db.execute(s);
  }
  db.execute('INSERT INTO sync_flags (id, applying) VALUES (1, 0)');
  for (final kv in {
    'store_name': 'Bench shop',
    'currency_code': 'UZS',
    'currency_symbol': 'sum',
    'currency_decimals': '0',
    'default_vat_percent': '12',
    'receipt_locale': 'ru',
    'setup_done': '1',
    'theme_mode': 'light',
  }.entries) {
    db.execute('INSERT INTO settings (key, value) VALUES (?, ?)', [kv.key, kv.value]);
  }
  final owner = _uuid.v4();
  db.execute("INSERT INTO users (id, created_at, updated_at, name, role, pin_hash, pin_salt) VALUES (?, ?, ?, 'Owner', "
      "'owner', 'h', 's')", [owner, t0, t0]);
  final regs = [for (var i = 0; i < registers; i++) _uuid.v4()];
  for (final (i, r) in regs.indexed) {
    db.execute('INSERT INTO registers (id, created_at, updated_at, name) VALUES (?, ?, ?, ?)', [r, t0, t0, 'R$i']);
  }
  final products = [for (var i = 0; i < skus; i++) _uuid.v4()];
  final prices = [for (var i = 0; i < skus; i++) 1000 + rnd.nextInt(200000)];
  final insP = db.prepare('INSERT INTO products (id, created_at, updated_at, name, sku, barcode, price, cost_price, '
      'stock_qty) VALUES (?, ?, ?, ?, ?, ?, ?, ?, 0)');
  final insM = db.prepare('INSERT INTO stock_movements (id, created_at, updated_at, product_id, type, qty, qty_after, '
      'unit_cost, ref_type, ref_id, user_id) VALUES (?, ?, ?, ?, ?, ?, 0, ?, ?, ?, ?)');
  for (var i = 0; i < skus; i++) {
    insP.execute([products[i], t0, t0, 'Product $i', 'SKU$i', '47${i.toString().padLeft(11, '0')}', prices[i], prices[i] ~/ 2]);
    insM.execute([_uuid.v4(), t0, t0, products[i], 'receipt', 1000.0, prices[i] ~/ 2, 'opening', null, owner]);
  }
  insP.dispose();
  final insShift = db.prepare('INSERT INTO shifts (id, created_at, updated_at, number, device_code, register_id, '
      "opened_by, closed_by, opened_at, closed_at, opening_cash, expected_cash, counted_cash, status) VALUES "
      "(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?, ?, 'closed')");
  final insSale = db.prepare('INSERT INTO sales (id, created_at, updated_at, number, device_code, shift_id, register_id, '
      "cashier_id, status, subtotal, total, cost_total, paid_total) VALUES (?, ?, ?, ?, ?, ?, ?, ?, 'completed', ?, ?, ?, ?)");
  final insItem = db.prepare('INSERT INTO sale_items (id, created_at, updated_at, sale_id, product_id, product_name, qty, '
      'unit_price, unit_cost, total) VALUES (?, ?, ?, ?, ?, ?, 1, ?, ?, ?)');
  final insPay = db.prepare('INSERT INTO sale_payments (id, created_at, updated_at, sale_id, method, amount) '
      'VALUES (?, ?, ?, ?, ?, ?)');
  const codes = ['A', 'B', 'C'];
  final numbers = List.filled(registers, 0);
  var shiftNo = 0;
  final insAudit = db.prepare(
      'INSERT INTO audit_log (at, user_id, action, entity, entity_id, details) VALUES (?, ?, ?, ?, ?, ?)');
  for (var d = 0; d < days; d++) {
    final day = t0 + d * 86400 + 9 * 3600;
    for (var r = 0; r < registers; r++) {
      final shift = _uuid.v4();
      var cash = 0;
      for (var k = 0; k < receiptsPerDay; k++) {
        final at = day + k * 100;
        final sale = _uuid.v4();
        var total = 0;
        var cost = 0;
        final lines = 1 + rnd.nextInt(5);
        for (var l = 0; l < lines; l++) {
          final pi = rnd.nextInt(skus);
          total += prices[pi];
          cost += prices[pi] ~/ 2;
          insItem.execute([_uuid.v4(), at, at, sale, products[pi], 'Product $pi', prices[pi], prices[pi] ~/ 2, prices[pi]]);
          insM.execute([_uuid.v4(), at, at, products[pi], 'sale', -1.0, prices[pi] ~/ 2, 'sale', sale, owner]);
        }
        insSale.execute([sale, at, at, ++numbers[r], codes[r % 3], shift, regs[r], owner, total, total, cost, total]);
        final method = k % 3 == 0 ? 'card' : 'cash';
        if (method == 'cash') cash += total;
        insPay.execute([_uuid.v4(), at, at, sale, method, total]);
      }
      insShift.execute(
          [shift, day, day, ++shiftNo, codes[r % 3], regs[r], owner, owner, day, day + 36000, cash, cash]);
      // the journal of the day (E5 G2b, step 18): sign-ins, voids, edits
      for (var k = 0; k < 20; k++) {
        insAudit.execute([day + k * 1500, owner, const ['auth.login', 'sale.void', 'product.update', 'shift.open'][k % 4],
          'x', 'e$k', 'd']);
      }
    }
  }
  for (var k = 0; k < 50; k++) {
    db.execute("INSERT INTO sync_conflicts (at, kind, entity, entity_id, details, resolved) "
        "VALUES (?, 'negative_stock', 'products', ?, '{}', ?)", [t0 + k, products[k % skus], k % 2]);
  }
  for (final s in [insM, insShift, insSale, insItem, insPay, insAudit]) {
    s.dispose();
  }
  db.execute('UPDATE products SET stock_qty = (SELECT ROUND(TOTAL(qty), 3) FROM stock_movements m '
      'WHERE m.product_id = products.id)');
  db.execute("INSERT INTO counters (name, value) VALUES ('sale', ${numbers.reduce(max)})");
  db.execute('COMMIT');
  for (final s in [
    for (final l in File('test/fixtures/v7/schema_v7.sql').readAsLinesSync())
      if (l.startsWith('CREATE TRIGGER')) l.substring(0, l.length - 1),
  ]) {
    db.execute(s);
  }
  db.execute('PRAGMA journal_mode = DELETE');
  db.execute('PRAGMA synchronous = FULL');
  db.userVersion = 7;
}
