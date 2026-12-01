// E5 G5 — purchasing and inventory in v8 (DB §3.4.11, §3.5, §4.4 M6, §4.6
// I-M8, I-M9, §8.5 V19, V21; INVENTORY_LOGIC ПР-ИЛ-28; E5_SCHEMA_FREEZE
// §2.4, §2.5, §3, Р-29, Р-34, Р-36): the supplier journal of v7 is all there
// with its documents (`doc_type` / `doc_id` from `ref_type` / `ref_id` and
// the v3 / v5 notes), base amounts and dates; every supplier keeps its
// balance; the receipts and their lines get the set H, numbered lines and
// totals; the reversals of v7 stay in place (no antipode); the orders, the
// counts (with their differences and the counting journal) and the payments
// (status) get their columns; the unsent count edit of v7 survives as an
// entry; a v7 draft count is posted once on v8 (legacy key honoured); the
// numbers of receipts, orders and counts become unique; a level-5 file is
// completed by level 6; two registers derive the same rows; a failure in M6
// leaves a valid v7 file.
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:dreampos/core/db/catalog_store.dart' show tzOffsetOf, businessDateOf;
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/db/migration/legacy_v7/legacy_normalize.dart' show legacySyncOpeningNote;
import 'package:dreampos/core/db/migration/v8/m6_purchasing.dart';
import 'package:dreampos/core/ids/effect_key.dart' show effectKey, normKey, uuid5Of;
import 'package:dreampos/core/registries/conflict_kinds.g.dart';
import 'package:dreampos/core/registries/error_codes.g.dart';
import 'package:dreampos/domain/errors.dart';
import 'package:dreampos/modules/m06_stock/domain/stock_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sql;

import 'fixture_loader.dart';
import 'harness.dart';

/// Fixtures that migrate (orphan_notnull is refused by P6).
final _migrating = [for (final f in v7Fixtures) if (f != 'orphan_notnull') f];

List<Map<String, Object?>> _raw(File f, String q) {
  final c = sql.sqlite3.open(f.path, mode: sql.OpenMode.readOnly);
  try {
    return [for (final r in c.select(q)) {for (final k in r.keys) k: r[k]}];
  } finally {
    c.dispose();
  }
}

void _exec(File f, List<String> statements) {
  final c = sql.sqlite3.open(f.path);
  try {
    for (final s in statements) {
      c.execute(s);
    }
  } finally {
    c.dispose();
  }
}

void _eq(Object? a, Object? b, String reason) => expect(a, b, reason: reason);

/// `doc_type` of a v7 supplier journal row (DB §3.5.8 «Перенос legacy»).
String _ledgerDoc(Map<String, Object?> l) => switch ((l['ref_type'], l['kind'], l['note'])) {
      ('goods_receipt', _, _) when l['ref_id'] != null => 'goods_receipts',
      ('supplier_payment', _, _) when l['ref_id'] != null => 'supplier_payments',
      (_, 'opening' || 'adjustment', legacySyncOpeningNote) => 'sync_opening',
      (_, 'opening', _) => 'legacy_opening',
      _ => 'legacy_manual',
    };

void main() {
  tearDownAll(deleteFixtureTempDirs);
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('every fixture: suppliers, receipts, orders, counts, payments (I-M8, I-M9, V19, V21)', () {
    for (final name in _migrating) {
      test('«$name»', () async {
        final f = loadV7Fixture(name);
        final v7Ledger = _raw(f, 'SELECT * FROM supplier_ledger');
        final v7Suppliers = _raw(f, 'SELECT * FROM suppliers');
        final v7Receipts = {for (final r in _raw(f, 'SELECT * FROM goods_receipts')) r['id']! as String: r};
        final v7Items = _raw(f, 'SELECT * FROM goods_receipt_items');
        final v7Payments = _raw(f, 'SELECT * FROM supplier_payments');
        final v7CountItems = _raw(f, 'SELECT i.*, c.status AS count_status FROM inventory_count_items i '
            'JOIN inventory_counts c ON c.id = i.count_id');
        final v7Movements = {for (final m in _raw(f, 'SELECT id, qty FROM stock_movements')) m['id']! as String: m['qty']};
        final (_, db) = await migrated(name);
        addTearDown(db.close);
        final legacy = DriftLegacySql(db);
        final off = await tzOffsetOf(legacy);
        final currency = (await rows(db, 'SELECT base_currency_code AS c FROM organizations')).single['c'];
        final wh = (await rows(db, "SELECT id, branch_id FROM warehouses WHERE code = 'MAIN'")).single;

        // the supplier journal (I-M8): every row, its document, base amount, dates
        for (final l in v7Ledger) {
          final n = (await rows(db, 'SELECT * FROM supplier_ledger WHERE id = ?', [l['id']])).single;
          expect([n['supplier_id'], n['kind'], n['amount'], n['balance_after'], n['note'], n['user_id']],
              [l['supplier_id'], l['kind'], l['amount'], l['balance_after'], l['note'], l['user_id']]);
          final doc = _ledgerDoc(l);
          expect([n['doc_type'], n['doc_id']],
              [doc, const {'goods_receipts', 'supplier_payments'}.contains(doc) ? l['ref_id'] : null]);
          expect([n['currency_code'], n['amount_base'], n['rate_e9'], n['effect_date'], n['created_at']],
              [currency, l['amount'], 1000000000, l['created_at'], l['created_at']]);
          expect(n['business_date'], businessDateOf(l['created_at']! as int, off));
        }
        expect((await rows(db, 'SELECT COUNT(*) AS n FROM supplier_ledger')).single['n'], v7Ledger.length);
        // every supplier keeps its balance; the base balance and key (§3.5.1)
        for (final s in v7Suppliers) {
          final n = (await rows(db, 'SELECT * FROM suppliers WHERE id = ?', [s['id']])).single;
          expect([n['balance'], n['balance_base'], n['name_key'], n['currency_code'], n['is_active']],
              [s['balance'], s['balance'], normKey(s['name']! as String), currency, 1]);
        }
        // receipts: set H, no antipode for a v7 reversal (DB §1.8 п. 4)
        for (final r in v7Receipts.values) {
          final n = (await rows(db, 'SELECT * FROM goods_receipts WHERE id = ?', [r['id']])).single;
          expect([n['status'], n['total'], n['total_base'], n['vat_total'], n['input_vat_mode'], n['warehouse_id'], n['branch_id']],
              [r['status'], r['total'], r['total'], 0, 'included_in_cost', wh['id'], wh['branch_id']]);
          expect([n['doc_date'], n['posted_at'], n['currency_code'], n['reversal_of'], n['reversed_at']],
              [r['created_at'], r['created_at'], currency, null, r['reversed_at']]);
          expect(n['receipt_kind'], r['note'] == legacySyncOpeningNote && r['total'] == 0 ? 'opening' : 'purchase');
        }
        expect(await rows(db, 'SELECT id FROM goods_receipts WHERE reversal_of IS NOT NULL'), isEmpty);
        // receipt lines (I-M9): numbered by receipt, variant, totals
        for (final i in v7Items) {
          final n = (await rows(db, 'SELECT * FROM goods_receipt_items WHERE id = ?', [i['id']])).single;
          final total = ((i['qty']! as num) * (i['unit_cost']! as num)).round();
          expect([n['qty'], n['unit_cost'], n['unit_cost_doc'], n['variant_id'], n['total'], n['total_base'], n['lines_rev']],
              [i['qty'], i['unit_cost'], i['unit_cost'], i['product_id'], total, total, null]);
        }
        for (final r in await rows(db, 'SELECT receipt_id, GROUP_CONCAT(line_no) AS l, COUNT(*) AS n, MAX(line_no) AS m '
            'FROM goods_receipt_items GROUP BY receipt_id')) {
          expect(r['m'], r['n'], reason: 'lines 1..n of ${r['receipt_id']}');
        }
        // counts: the difference of the v7 movement, the book, the entry
        for (final i in v7CountItems) {
          final n = (await rows(db, 'SELECT * FROM inventory_count_items WHERE id = ?', [i['id']])).single;
          expect([n['variant_id'], (n['line_no']! as int) > 0], [i['product_id'], true]);
          final counted = i['counted_qty'] as num?;
          if (i['count_status'] == 'completed' && counted != null) {
            final diff = (v7Movements[effectId('inventory_count', i['id']! as String)] as num?) ?? 0;
            expect([n['diff_qty'], n['book_qty_at_count'], n['posted_counted_qty']],
                [diff.toDouble(), ((counted - diff) * 1000).round() / 1000, counted.toDouble()]);
          } else {
            expect(n['diff_qty'], isNull);
          }
          final e = await rows(db, 'SELECT * FROM inventory_count_entries WHERE item_id = ?', [i['id']]);
          if (counted == null) {
            expect(e, isEmpty);
          } else {
            expect([e.single['id'], e.single['qty'], e.single['book_qty_at_entry'], e.single['created_at']],
                [uuid5Of('v8:count_entry:${i['id']}'), counted.toDouble(), i['expected_qty'], i['updated_at']]);
          }
        }
        // payments: status from cancelled_at, number NULL (DB §1.7 ¹)
        for (final p in v7Payments) {
          final n = (await rows(db, 'SELECT * FROM supplier_payments WHERE id = ?', [p['id']])).single;
          expect([n['status'], n['number'], n['amount_base'], n['doc_date'], n['branch_id']],
              [p['cancelled_at'] == null ? 'posted' : 'cancelled', null, p['amount'], p['created_at'], wh['branch_id']]);
        }
        // the orders and their lines
        for (final o in await rows(db, 'SELECT * FROM purchase_orders')) {
          expect([o['warehouse_id'], o['total_base'], o['source'], o['posted_at']], [wh['id'], o['total'], 'manual', null]);
        }
        expect(await rows(db, 'SELECT id FROM purchase_order_items WHERE line_no < 1 OR variant_id IS NULL'), isEmpty);
        // the checks of the group on the migrated file
        expect(await iM8(legacy), isEmpty);
        expect(await iM9(legacy), isEmpty);
        expect(await v19(legacy), isEmpty);
        expect(await v21Orders(legacy), isEmpty);
        // the three rebuilt tables lost their v7 columns; unique numbers (M8)
        final cols = {for (final r in await rows(db, "SELECT name FROM pragma_table_info('supplier_ledger')")) r['name']};
        expect(cols.intersection({'ref_type', 'ref_id'}), isEmpty);
        final idx = {for (final r in await rows(db, "SELECT name FROM sqlite_master WHERE type = 'index'")) r['name']};
        expect(idx, containsAll(['ux_goods_receipts_number', 'ux_purchase_orders_number', 'ux_inventory_counts_number']));
        expect(idx.intersection({'ix_goods_receipts_code_number', 'ix_purchase_orders_code_number'}), isEmpty);
      });
    }
  });

  test('rich: the cancelled payment and the reversed receipt stay in place with their legacy ids', () async {
    final f = loadV7Fixture('rich');
    final cancelled = _raw(f, 'SELECT id FROM supplier_payments WHERE cancelled_at IS NOT NULL');
    final reversed = _raw(f, "SELECT id FROM goods_receipts WHERE status = 'reversed'");
    expect(cancelled, isNotEmpty);
    expect(reversed, isNotEmpty);
    final (_, db) = await migrated('rich');
    addTearDown(db.close);
    for (final p in cancelled) {
      final row = (await rows(db, 'SELECT * FROM supplier_ledger WHERE id = ?', [effectId('payment_cancel', p['id']! as String)]))
          .single;
      expect([row['doc_type'], row['doc_id'], row['kind']], ['supplier_payments', p['id'], 'payment_cancel']);
    }
    for (final r in reversed) {
      final mv = await rows(db, "SELECT * FROM stock_movements WHERE type = 'receipt_reversal' AND doc_id = ?", [r['id']]);
      expect(mv, isNotEmpty, reason: 'the in-place reversal of v7 keeps its movements on the receipt');
    }
  });

  test('rich: the v7 draft count is posted on v8 once (the legacy key is checked first, ПР-ИЛ-28)', () async {
    final f = loadV7Fixture('rich');
    final draft = _raw(f, "SELECT id, user_id FROM inventory_counts WHERE status = 'draft'").single;
    final (_, db) = await migrated('rich');
    addTearDown(db.close);
    final cid = draft['id']! as String;
    final items = await rows(db, 'SELECT id FROM inventory_count_items WHERE count_id = ? AND counted_qty IS NOT NULL', [cid]);
    expect(items, isNotEmpty);
    final owner = (await rows(db, "SELECT ur.user_id AS id FROM user_roles ur JOIN roles r ON r.id = ur.role_id "
            "WHERE r.template_code = 'owner' AND ur.deleted_at IS NULL LIMIT 1"))
        .single['id']! as String;
    final stock = StockService(db);
    await stock.completeCount(cid, userId: owner);
    for (final i in items) {
      final key = effectKey('inventory_counts', cid, 'count', i['id']! as String);
      final m = await rows(db, 'SELECT id FROM stock_movements WHERE id = ? OR id = ?', [key, effectId('inventory_count', i['id']! as String)]);
      expect(m.length, lessThanOrEqualTo(1), reason: 'one effect per line');
    }
    await expectLater(stock.completeCount(cid, userId: owner), throwsA(isA<BusinessException>()));

    // the same draft on another copy whose legacy key is already here
    final (_, db2) = await migrated('rich', dir: fixtureTempDir());
    addTearDown(db2.close);
    final wh = (await rows(db2, "SELECT id FROM warehouses WHERE code = 'MAIN'")).single['id'];
    final item = (await rows(db2, 'SELECT id, product_id FROM inventory_count_items WHERE count_id = ? AND counted_qty IS NOT NULL',
            [cid]))
        .first;
    await db2.withSyncSuppressed(() => db2.customStatement(
        'INSERT INTO stock_movements (id, doc_type, doc_id, effect_date, business_date, type, warehouse_id, variant_id, '
        "product_id, qty, qty_after) VALUES (?, 'inventory_counts', ?, 0, '2026-01-01', 'inventory', ?, ?, ?, 0, 0)",
        [effectId('inventory_count', item['id']! as String), cid, wh, item['product_id'], item['product_id']]));
    await expectLater(StockService(db2).completeCount(cid, userId: owner),
        throwsA(isA<BusinessException>().having((e) => e.code, 'code', ErrorCodes.effectDone)));
  });

  test('connected: the unsent count edit of v7 leaves as its entry and line; the count is queued again (M11)', () async {
    final f = loadV7Fixture('connected');
    final unsent = _raw(f, "SELECT entity_id FROM sync_outbox WHERE synced_at IS NULL AND entity = 'inventory_count_items'");
    expect(unsent, isNotEmpty);
    // the unsent edit of the line: its count (the fixture's line is not
    // counted yet)
    _exec(f, [
      "UPDATE inventory_count_items SET counted_qty = 47, updated_at = updated_at + 1 WHERE id IN "
          "(SELECT entity_id FROM sync_outbox WHERE synced_at IS NULL AND entity = 'inventory_count_items')",
    ]);
    final db = openWith(f, fixtureInputs(orgId: null));
    expect(await openError(db), isNull);
    addTearDown(db.close);
    for (final u in unsent) {
      final item = u['entity_id']! as String;
      final entry = uuid5Of('v8:count_entry:$item');
      for (final (entity, id) in [('inventory_count_entries', entry), ('inventory_count_items', item)]) {
        expect(await rows(db, 'SELECT 1 FROM sync_outbox WHERE entity = ? AND entity_id = ? AND synced_at IS NULL', [entity, id]),
            isNotEmpty,
            reason: '$entity $id queued');
      }
      final e = (await rows(db, 'SELECT qty FROM inventory_count_entries WHERE id = ?', [entry])).single;
      expect(e['qty'], 47.0, reason: 'the count of v7 survives as the entry');
    }
    final counts = _raw(f, "SELECT entity_id FROM sync_outbox WHERE synced_at IS NULL AND entity = 'inventory_counts'");
    for (final c in counts) {
      expect(await rows(db, "SELECT 1 FROM sync_outbox WHERE entity = 'inventory_counts' AND entity_id = ? AND synced_at IS NULL",
          [c['entity_id']]), isNotEmpty);
    }
  });

  test('duplicate receipt numbers keep the plain index and give a unique_number conflict (M8)', () async {
    final f = loadV7Fixture('rich');
    final two = _raw(f, 'SELECT id FROM goods_receipts ORDER BY id LIMIT 2');
    _exec(f, [
      "UPDATE goods_receipts SET number = (SELECT number FROM goods_receipts WHERE id = '${two[0]['id']}'), "
          "device_code = (SELECT device_code FROM goods_receipts WHERE id = '${two[0]['id']}') WHERE id = '${two[1]['id']}'",
    ]);
    final db = openWith(f, fixtureInputs());
    expect(await openError(db), isNull);
    addTearDown(db.close);
    final idx = {for (final r in await rows(db, "SELECT name FROM sqlite_master WHERE type = 'index'")) r['name']};
    expect(idx, contains('ix_goods_receipts_code_number'));
    expect(idx, isNot(contains('ux_goods_receipts_number')));
    expect(await rows(db, "SELECT 1 FROM sync_conflicts WHERE kind = ? AND entity = 'goods_receipts'", [ConflictKinds.uniqueNumber]),
        isNotEmpty);
  });

  test('a failure in M6 rolls everything back: the file stays v7', () async {
    final f = loadV7Fixture('rich');
    final pristine = rawDump(f);
    final db = openWith(f, fixtureInputs(failAt: 'M6'));
    final err = await openError(db);
    await db.close();
    expect(err, isA<MigrationFailure>());
    expectValidV7(f, pristine, _eq);
  });

  test('a supplier journal row changed by the migration rolls it back (I-M8 fatal)', () async {
    final f = loadV7Fixture('rich');
    final pristine = rawDump(f);
    final db = openWith(f, fixtureInputs(afterStep: {
      'M6': (s) => s.exec('UPDATE supplier_ledger SET amount = amount + 1 WHERE rowid = (SELECT MIN(rowid) FROM supplier_ledger)'),
    }));
    final err = await openError(db);
    await db.close();
    expect(err, isA<MigrationFailure>().having((e) => e.code, 'code', ErrorCodes.migrationCheckFailed));
    expect((err! as MigrationFailure).details['check'], 'I-M8');
    expectValidV7(f, pristine, _eq);
  });

  test('level 5 -> 6: the purchasing rows the level-5 build wrote are carried over; old truths unchanged', () async {
    final f = loadV7Fixture('rich');
    final level5 = openWith(f, const V8MigrationInputs(orgId: fixtureOrgId, untilLevel: 5));
    expect(await openError(level5), isNull);
    expect(await rows(level5, "SELECT name FROM sqlite_master WHERE name = 'write_offs'"), isEmpty);
    final sup = (await rows(level5, 'SELECT id FROM suppliers ORDER BY id LIMIT 1')).single['id'];
    final p = (await rows(level5, 'SELECT id FROM products WHERE deleted_at IS NULL ORDER BY id LIMIT 1')).single['id'];
    final cnt = (await rows(level5, "SELECT id FROM inventory_counts WHERE status = 'draft'")).single['id'];
    // the level-5 build: a receipt, its line and its supplier row of the v7
    // shape; a payment; a counted line without an entry
    for (final s in [
      "INSERT INTO goods_receipts (id, created_at, updated_at, number, supplier_id, status, total) "
          "VALUES ('l5-receipt', 1790000000, 1790000000, 990, '$sup', 'posted', 700)",
      "INSERT INTO goods_receipt_items (id, created_at, updated_at, receipt_id, product_id, qty, unit_cost) "
          "VALUES ('l5-line', 1790000000, 1790000000, 'l5-receipt', '$p', 7, 100)",
      "INSERT INTO supplier_ledger (id, created_at, updated_at, supplier_id, kind, amount, balance_after, ref_type, ref_id) "
          "VALUES ('l5-ledger', 1790000000, 1790000000, '$sup', 'receipt', 700, 700, 'goods_receipt', 'l5-receipt')",
      "UPDATE suppliers SET balance = balance + 700 WHERE id = '$sup'",
      "INSERT INTO supplier_payments (id, created_at, updated_at, supplier_id, amount, method) "
          "VALUES ('l5-pay', 1790000100, 1790000100, '$sup', 200, 'card')",
      "INSERT INTO inventory_count_items (id, created_at, updated_at, count_id, product_id, expected_qty, counted_qty) "
          "VALUES ('l5-item', 1790000200, 1790000200, '$cnt', '$p', 1, 3)",
    ]) {
      await level5.customStatement(s);
    }
    await level5.close();
    final recorded = readTruthFile('rich');
    final db = openWith(f, fixtureInputs());
    expect(await openError(db), isNull);
    addTearDown(db.close);
    expect((await rows(db, "SELECT value FROM sync_state WHERE key = 'schema_v8_level'")).single['value'], '$kV8MigrationLevel');
    final l = (await rows(db, "SELECT * FROM supplier_ledger WHERE id = 'l5-ledger'")).single;
    expect([l['doc_type'], l['doc_id'], l['amount_base']], ['goods_receipts', 'l5-receipt', 700]);
    final i = (await rows(db, "SELECT * FROM goods_receipt_items WHERE id = 'l5-line'")).single;
    expect([i['line_no'], i['total'], i['variant_id']], [1, 700, p]);
    final pay = (await rows(db, "SELECT * FROM supplier_payments WHERE id = 'l5-pay'")).single;
    expect([pay['status'], pay['amount_base']], ['posted', 200]);
    final e = (await rows(db, "SELECT * FROM inventory_count_entries WHERE item_id = 'l5-item'")).single;
    expect(e['qty'], 3.0);
    final s = (await rows(db, 'SELECT balance, balance_base FROM suppliers WHERE id = ?', [sup])).single;
    expect(s['balance_base'], s['balance']);
    expect(await v19(DriftLegacySql(db)), isEmpty);
    expect(recorded['truth'], isNotNull);
  });

  test('two registers of one shop derive the same purchasing rows (deterministic ids and times)', () async {
    final dir = fixtureTempDir();
    final a = loadV7Fixture('connected', dir);
    final b = File('${dir.path}${Platform.pathSeparator}b.sqlite');
    a.copySync(b.path);
    _exec(b, ["INSERT OR REPLACE INTO sync_state (key, value) VALUES ('device_id', 'b0000000-0000-4000-8000-00000000000b')"]);
    final dumps = <List<String>>[];
    for (final file in [a, b]) {
      final db = openWith(file, fixtureInputs(orgId: null));
      expect(await openError(db), isNull);
      dumps.add([
        for (final t in [
          'suppliers', 'supplier_ledger', 'supplier_payments', 'purchase_orders', 'purchase_order_items', //
          'goods_receipts', 'goods_receipt_items', 'inventory_counts', 'inventory_count_items', 'inventory_count_entries',
        ])
          for (final r in await rows(db, 'SELECT * FROM $t ORDER BY id')) '$t $r',
      ]);
      await db.close();
    }
    expect(dumps[1], dumps[0]);
  });

  test('the count entry id of M6 is the SQL dp_uuid5 of its line', () async {
    final (_, db) = await migrated('empty');
    addTearDown(db.close);
    final r = (await rows(db, "SELECT ${m6CountEntryIdSql("'x'")} AS id")).single;
    expect(r['id'], uuid5Of('v8:count_entry:x'));
  });
}
