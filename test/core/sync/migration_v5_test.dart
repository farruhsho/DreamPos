// Schema v4 → v5 … v7 on file databases (D-025), on the frozen fixtures of
// E5 G1a: the v4 files are test/fixtures/v4/*.sql (the data this test used
// to build from the current schema, stripped to v4 the same way), the v5/v6
// files are a v7 fixture (test/fixtures/v7/) stripped to that version. The
// upgrade runs the frozen SQL chain (lib/core/db/migration/legacy_v7/); the
// facts of a v4 upgrade were recorded with the v7 drift-class chain in
// test/fixtures/v4/<name>.truth.json (test/core/db/migration_v8/v4_facts.dart).
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:dreampos/core/db/aggregates.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/db/sync_tables.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sql;

import '../db/migration_v8/fixture_loader.dart';
import '../db/migration_v8/v4_facts.dart';
import '../db/migration_v8/v7_truth.dart' show canonicalJson;
import '../../support/catalog_builders.dart';

const _numbered = [
  'sales',
  'returns',
  'shifts',
  'goods_receipts',
  'gift_card_sales',
  'purchase_orders',
  'inventory_counts',
  'warranty_claims',
];

/// Raw statements on a closed file (no drift, no triggers of the app).
void _raw(File f, List<String> statements) {
  final db = sql.sqlite3.open(f.path);
  try {
    for (final s in statements) {
      db.execute(s);
    }
  } finally {
    db.dispose();
  }
}

List<String> _triggers(File f) {
  final db = sql.sqlite3.open(f.path);
  try {
    return [for (final r in db.select("SELECT name FROM sqlite_master WHERE type = 'trigger'")) r['name'] as String];
  } finally {
    db.dispose();
  }
}

Future<Object?> _version(AppDatabase db) async => (await db.customSelect('PRAGMA user_version').getSingle()).data.values.first;

void main() {
  tearDownAll(deleteFixtureTempDirs);

  test('v4 → v7: tables, columns, triggers, indexes, outbox ms, normalisation, numbers unchanged', () async {
    final db = openFixture(loadV4Fixture('basic'));
    addTearDown(db.close);
    // every recorded fact of the v7 drift-class upgrade (the normalisation
    // rows with their notes, caches unchanged, triggers, indexes, the
    // never-connected outbox pruned, no conflicts)
    expect(canonicalJson(await v4UpgradeFacts(db)), canonicalJson(v4RecordedFacts('basic')));
    expect(await _version(db), 8); // E5 G1b: the chain goes on to v8
    // new local tables
    expect((await db.select(db.syncFlags).getSingle()).applying, 0);
    // E5 G1b: only the migration level of the v8 step
    expect((await db.select(db.syncState).get()).map((s) => s.key), [V8StateKeys.level]);
    expect(await db.select(db.syncRowVersions).get(), isEmpty);
    // device_code everywhere, null on old rows; numbers unchanged
    for (final t in _numbered) {
      final cols = await db.customSelect('PRAGMA table_info($t)').get();
      expect(cols.map((c) => c.read<String>('name')), contains('device_code'), reason: t);
    }
    final sales = await (db.select(db.sales)..orderBy([(s) => OrderingTerm.asc(s.number)])).get();
    expect(sales.map((s) => (s.number, s.deviceCode)), [(1, null), (2, null)]);
    // unique indexes replaced
    for (final name in ['ux_sales_number', 'ux_gift_sales_number']) {
      final sql = await db.customSelect('SELECT sql FROM sqlite_master WHERE name = ?',
          variables: [Variable.withString(name)]).getSingle();
      expect(sql.read<String>('sql'), contains("ifnull(device_code, '')"), reason: name);
    }
    await expectLater(
        db.into(db.sales).insert(SalesCompanion.insert(id: newId(), number: 1, status: 'completed', subtotal: 0, total: 0)),
        throwsA(anything));
    await db.into(db.sales).insert(SalesCompanion.insert(
        id: newId(), number: 1, deviceCode: const Value('A'), status: 'completed', subtotal: 0, total: 0));
    // triggers
    final trg = await db.customSelect("SELECT name FROM sqlite_master WHERE type = 'trigger'").get();
    expect(trg.map((r) => r.read<String>('name')).toSet(), syncTriggerNames().toSet());
    // v6 columns exist
    for (final (t, c) in [('sale_payments', 'gift_card_id'), ('purchase_orders', 'lines_rev'), ('purchase_order_items', 'lines_rev')]) {
      final cols = await db.customSelect('PRAGMA table_info($t)').get();
      expect(cols.map((r) => r.read<String>('name')), contains(c), reason: '$t.$c');
    }
    // normalisation rows (and the derived caches now match)
    expect(await SyncAggregates.verifyAll(db), isEmpty);
    final mv = await db.select(db.stockMovements).getSingle();
    expect((mv.qty, mv.qtyAfter, mv.type, mv.unitCost, mv.reason), (8.0, 8.0, 'adjustment', 700, syncOpeningNote));
    final cl = await db.select(db.customerLedger).get();
    expect({for (final l in cl) l.kind: (l.amount, l.balanceAfter, l.note)},
        {'debt_adjust': (2500, 2500, syncOpeningNote), 'bonus_adjust': (40, 40, syncOpeningNote)});
    final sl = await db.select(db.supplierLedger).getSingle();
    expect((sl.kind, sl.amount, sl.balanceAfter), ('opening', 900, 900));
    // caches themselves are unchanged
    expect(await stockOf(db, (await db.select(db.products).getSingle()).id), 8);
    expect((await db.select(db.suppliers).getSingle()).balance, 900);
    // never connected: the outbox is not kept (a store upload enqueues
    // every row, the normalisation rows included)
    final out = (await db.select(db.syncOutbox).get()).map((o) => o.entityId);
    for (final id in ['old', mv.id, sl.id, ...cl.map((l) => l.id)]) {
      expect(out, isNot(contains(id)));
    }
    expect(await db.select(db.syncConflicts).get(), isEmpty);
  });

  test('a real v4 file with gift cards and redemptions upgrades (v6 columns are added before v5 reads them)',
      () async {
    final db = openFixture(loadV4Fixture('gift'));
    addTearDown(db.close);
    expect(canonicalJson(await v4UpgradeFacts(db)), canonicalJson(v4RecordedFacts('gift')));
    expect(await _version(db), 8); // E5 G1b: the chain goes on to v8
    // the pre-v6 redemption still counts by code
    expect(await SyncAggregates.verifyAll(db), isEmpty);
    final idx = await db.customSelect("SELECT name FROM sqlite_master WHERE type = 'index'").get();
    expect(idx.map((r) => r.read<String>('name')), containsAll([
      'ix_sale_payments_gift_card',
      'ix_sale_payments_gift_ref',
      'ix_sync_outbox_entity',
      // created before the v5 normalisation reads them (quadratic otherwise)
      'ix_return_items_sale_item',
      'ix_goods_receipt_items_order_item',
    ]));
  });

  test('v6 → v7 on a file: the users triggers split login bookkeeping (stat) from person edits', () async {
    final file = loadV7Fixture('connected');
    _raw(file, [
      'DROP TRIGGER trg_sync_users_upd',
      'DROP TRIGGER trg_sync_users_upds',
      // the v6 trigger: every UPDATE of a user is a person edit
      'CREATE TRIGGER trg_sync_users_upd AFTER UPDATE ON users '
          'WHEN COALESCE((SELECT applying FROM sync_flags WHERE id = 1), 0) = 0 BEGIN '
          "INSERT INTO sync_outbox (entity, entity_id, op, at) VALUES ('users', NEW.id, 'upsert', 1); END",
      'DROP INDEX ix_return_items_sale_item',
      'DELETE FROM sync_outbox',
      'PRAGMA user_version = 6',
    ]);
    final db = openFixture(file);
    addTearDown(db.close);
    expect(await _version(db), 8); // E5 G1b: the chain goes on to v8
    final trg = await db.customSelect("SELECT name FROM sqlite_master WHERE type = 'trigger'").get();
    expect(trg.map((r) => r.read<String>('name')).toSet(), syncTriggerNames().toSet());
    expect(syncTriggerNames(), contains('trg_sync_users_upds'));
    final idx = await db.customSelect("SELECT 1 FROM sqlite_master WHERE name = 'ix_return_items_sale_item'").get();
    expect(idx, hasLength(1), reason: 'a v6 file gets the new index on open');
    final user = (await (db.select(db.users)..limit(1)).getSingle()).id;
    await (db.update(db.users)..where((u) => u.id.equals(user))).write(UsersCompanion(lastLoginAt: Value(DateTime.now())));
    await (db.update(db.users)..where((u) => u.id.equals(user))).write(const UsersCompanion(isActive: Value(false)));
    final ops = await db.customSelect("SELECT op FROM sync_outbox WHERE entity = 'users' ORDER BY seq").get();
    expect(ops.map((r) => r.read<String>('op')), ['stat', 'upsert']);
  });

  test('v5 → v7 on a file: columns, triggers, a connected outbox is kept', () async {
    final file = loadV7Fixture('connected');
    _raw(file, [
      for (final t in _triggers(file)) 'DROP TRIGGER IF EXISTS $t',
      'DROP INDEX IF EXISTS ix_sale_payments_gift_card',
      'DROP INDEX IF EXISTS ix_sale_payments_gift_ref',
      'ALTER TABLE sale_payments DROP COLUMN gift_card_id',
      'ALTER TABLE purchase_orders DROP COLUMN lines_rev',
      'ALTER TABLE purchase_order_items DROP COLUMN lines_rev',
      'DELETE FROM sync_outbox',
      "INSERT INTO sync_outbox (entity, entity_id, op, at) VALUES ('products', 'p1', 'upsert', 1764000000000)",
      'PRAGMA user_version = 5',
    ]);
    final db = openFixture(file);
    addTearDown(db.close);
    expect(await _version(db), 8); // E5 G1b: the chain goes on to v8
    final cols = await db.customSelect('PRAGMA table_info(sale_payments)').get();
    expect(cols.map((r) => r.read<String>('name')), contains('gift_card_id'));
    final trg = await db.customSelect("SELECT name FROM sqlite_master WHERE type = 'trigger'").get();
    expect(trg.map((r) => r.read<String>('name')).toSet(), syncTriggerNames().toSet());
    // E5 G1b: the v8 step adds this device's own rows (M11) after the kept ones
    expect((await db.select(db.syncOutbox).get()).map((o) => o.entityId).first, 'p1',
        reason: 'a database that was connected keeps its unsynced outbox');
    expect((await db.select(db.syncOutbox).get()).skip(1).map((o) => o.entity).toSet(), {'devices'});
  });

  test('the outbox of a never-connected database is pruned on open', () async {
    final file = loadV7Fixture('empty');
    _raw(file, [
      for (var i = 0; i < 5; i++)
        "INSERT INTO customers (id, name, created_at, updated_at) VALUES ('c$i', 'c$i', 0, 0)",
    ]);
    final raw = sql.sqlite3.open(file.path);
    expect(raw.select('SELECT COUNT(*) AS n FROM sync_outbox').single['n'], 5, reason: 'the triggers capture');
    raw.dispose();
    final db = openFixture(file);
    addTearDown(db.close);
    expect(await db.select(db.syncOutbox).get(), isEmpty);
  });

  test('a half-migrated v4 file (some v5 parts present) still upgrades', () async {
    final file = loadV7Fixture('empty');
    // interrupted earlier v5: tables, columns and triggers exist, version 4;
    // a supplier balance without ledger rows
    _raw(file, [
      "INSERT INTO suppliers (id, name, balance, created_at, updated_at) VALUES ('s1', 'S', 10, 0, 0)",
      'PRAGMA user_version = 4',
    ]);
    final db = openFixture(file);
    addTearDown(db.close);
    expect(await _version(db), 8); // E5 G1b: the chain goes on to v8
    expect(await SyncAggregates.verifyAll(db), isEmpty);
    expect(await db.select(db.supplierLedger).get(), hasLength(1));
    final trg = await db.customSelect("SELECT COUNT(*) AS n FROM sqlite_master WHERE type = 'trigger'").getSingle();
    expect(trg.read<int>('n'), syncTriggerNames().length);
  });
}
