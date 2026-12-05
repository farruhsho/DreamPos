// IMEI tables on every path a database reaches this build (schema version
// stays 7): a fresh file (createAll + the sync triggers), a v7 file of
// 1.1.8 (created on open with ONLY their own triggers), a pre-v7 file
// (created before the upgrade steps install the triggers), the web build's
// first open of restored bytes, a development file with the old unit
// column (`imei_events.unit_id`, renamed in place); v8 column names
// (`serial_unit_id`); outbox triggers only, no UNIQUE index, FKs only to id
// columns; the downgrade / restore re-enqueue.
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/db/imei_state.dart';
import 'package:dreampos/core/db/sql_functions.dart';
import 'package:dreampos/core/db/sync_tables.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';

const _imeiTriggers = [
  'trg_sync_imei_units_ins',
  'trg_sync_imei_units_upd',
  'trg_sync_imei_units_upds',
  'trg_sync_imei_units_del',
  'trg_sync_imei_events_ins',
  'trg_sync_imei_events_upd',
  'trg_sync_imei_events_del',
];

Future<Map<String, String?>> _master(AppDatabase db, String type) async => {
      for (final r in await db
          .customSelect("SELECT name, sql FROM sqlite_master WHERE type = ? AND name NOT LIKE 'sqlite_%'",
              variables: [Variable.withString(type)])
          .get())
        r.read<String>('name'): r.readNullable<String>('sql'),
    };

/// Strips the IMEI tables (and with them their triggers and indexes) from a
/// database of this build: what 1.1.8 wrote. [userVersion] older than 7
/// gives a pre-v7 file (its tables are this build's: the upgrade steps are
/// idempotent).
Future<void> _strip(AppDatabase db, {int userVersion = 7}) async {
  for (final t in _imeiTriggers) {
    await db.customStatement('DROP TRIGGER IF EXISTS $t');
  }
  await db.customStatement('DROP TABLE imei_events');
  await db.customStatement('DROP TABLE imei_units');
  await db.customStatement('PRAGMA user_version = $userVersion');
}

/// Every schema entry: name → SQL.
Future<Map<String, String?>> _all(AppDatabase db) async => {
      for (final r in await db.customSelect("SELECT name, sql FROM sqlite_master WHERE name NOT LIKE 'sqlite_%'").get())
        r.read<String>('name'): r.readNullable<String>('sql'),
    };

Future<Set<String>> _columns(AppDatabase db, String table) async =>
    {for (final r in await db.customSelect('PRAGMA table_info($table)').get()) r.read<String>('name')};

Future<void> _expectImeiSchema(AppDatabase db) async {
  final tables = await _master(db, 'table');
  expect(tables.keys, containsAll(['imei_units', 'imei_events']));
  final triggers = await _master(db, 'trigger');
  expect(triggers.keys.where((n) => n.contains('imei')).toSet(), _imeiTriggers.toSet());
  for (final n in _imeiTriggers) {
    // outbox-only bodies (the v8 migration rebuilds other tables)
    final sql = triggers[n]!.replaceAll(RegExp(r"'[^']*'"), "''");
    final when = sql.substring(sql.indexOf(' WHEN '), sql.indexOf(' BEGIN '));
    final body = sql.substring(sql.indexOf(' BEGIN '));
    expect(body, contains('INSERT INTO sync_outbox'));
    final touched = RegExp(r'\b(?:FROM|INTO|UPDATE|JOIN)\s+(\w+)').allMatches('$when $body').map((m) => m[1]).toSet();
    expect(touched.difference({'sync_outbox', 'sync_flags'}), isEmpty, reason: '$n touches other tables: $sql');
  }
  final indexes = await _master(db, 'index');
  for (final ix in AppDatabase.imeiIndexes) {
    final name = RegExp(r'EXISTS (\w+) ON').firstMatch(ix)![1]!;
    expect(indexes, contains(name));
  }
  for (final t in ['imei_units', 'imei_events']) {
    for (final r in await db.customSelect('PRAGMA index_list($t)').get()) {
      if (r.read<String>('origin') == 'pk') continue;
      expect(r.read<int>('unique'), 0, reason: '${r.read<String>('name')}: no UNIQUE index on a synced IMEI table');
    }
  }
  final fks = {
    for (final t in ['imei_units', 'imei_events'])
      for (final r in await db.customSelect('PRAGMA foreign_key_list($t)').get())
        '$t.${r.read<String>('from')}': '${r.read<String>('table')}.${r.read<String>('to')}',
  };
  expect(fks, {'imei_units.product_id': 'products.id', 'imei_events.serial_unit_id': 'imei_units.id'});
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('dreampos_imei_schema_'));
  tearDown(() {
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  AppDatabase open(File f) => AppDatabase(NativeDatabase(f, setup: registerSqlFunctions));

  test('fresh database: createAll + the sync triggers; v8 column names; last in the synced list, units first', () async {
    final db = memoryDb();
    addTearDown(db.close);
    await _expectImeiSchema(db);
    final cols = {
      for (final r in await db.customSelect('PRAGMA table_info(imei_units)').get())
        r.read<String>('name'): r.read<String>('type'),
    };
    expect(cols.keys.toSet(), {
      'id', 'created_at', 'updated_at', 'deleted_at', 'product_id', 'serial_no', 'serial_no_2', 'serial_no_prev', //
      'serial_key', 'serial_key_2', 'serial_key_prev', 'serial_kind', 'unit_cost', 'first_receipt_doc_id', //
      'is_blocked', 'note', 'status', 'last_doc_type', 'last_doc_id', 'last_moved_at', 'sold_sale_id', //
      'sold_sale_item_id',
    });
    expect(cols['unit_cost'], 'INTEGER');
    final ev = {for (final r in await db.customSelect('PRAGMA table_info(imei_events)').get()) r.read<String>('name')};
    expect(ev, {
      'id', 'created_at', 'updated_at', 'deleted_at', 'serial_unit_id', 'kind', 'qty', 'doc_type', 'doc_id', //
      'doc_line_id', 'sort_order', 'movement_id', 'effect_at', 'user_id', 'device_code',
    });
    expect(syncedTables.sublist(syncedTables.length - 2), ['imei_units', 'imei_events']);
    expect(syncedTables.indexOf('warranty_claims'), syncedTables.length - 3);
    expect(await db.customSelect('PRAGMA user_version').getSingle().then((r) => r.read<int>('user_version')), 7);
  });

  test('a 1.1.8 v7 file: the tables and ONLY their triggers are created on open; data and other triggers unchanged',
      () async {
    final file = File('${dir.path}${Platform.pathSeparator}v118.sqlite');
    var db = open(file);
    final pid = newId();
    await db.into(db.products).insert(ProductsCompanion.insert(id: pid, name: 'iPhone 15', price: 100));
    await _strip(db);
    final otherTriggers = (await _master(db, 'trigger'));
    final before = await db.customSelect('SELECT * FROM products').get();
    await db.close();

    db = open(file);
    expect(await db.customSelect('SELECT * FROM products').get().then((r) => r.map((x) => x.data).toList()),
        before.map((x) => x.data).toList());
    await _expectImeiSchema(db);
    final after = await _master(db, 'trigger');
    for (final e in otherTriggers.entries) {
      expect(after[e.key], e.value, reason: '${e.key} must not be touched');
    }
    expect(await db.customSelect('PRAGMA user_version').getSingle().then((r) => r.read<int>('user_version')), 7);
    final schema1 = await db.customSelect('PRAGMA schema_version').getSingle().then((r) => r.read<int>('schema_version'));
    await db.close();

    // A second open finds everything as expected: no schema change.
    db = open(file);
    await _expectImeiSchema(db);
    final schema2 = await db.customSelect('PRAGMA schema_version').getSingle().then((r) => r.read<int>('schema_version'));
    expect(schema2, schema1);
    // and the triggers work: a unit goes to the outbox
    await db.customStatement('DELETE FROM sync_outbox');
    await db.into(db.imeiUnits).insert(
        ImeiUnitsCompanion.insert(id: 'u1', productId: pid, serialNo: '352099001761481', serialKey: '352099001761481'));
    expect((await db.select(db.syncOutbox).get()).map((o) => (o.entity, o.entityId, o.op)), [('imei_units', 'u1', 'upsert')]);
    await db.close();
  });

  test('a stale IMEI trigger (another body) is replaced by name on open', () async {
    final file = File('${dir.path}${Platform.pathSeparator}stale.sqlite');
    var db = open(file);
    await db.customStatement('DROP TRIGGER trg_sync_imei_events_ins');
    await db.customStatement('CREATE TRIGGER trg_sync_imei_events_ins AFTER INSERT ON imei_events BEGIN SELECT 1; END');
    await db.close();
    db = open(file);
    await _expectImeiSchema(db);
    await db.close();
  });

  test('a pre-v7 file: the IMEI tables exist before the upgrade steps install the triggers', () async {
    final file = File('${dir.path}${Platform.pathSeparator}v6.sqlite');
    var db = open(file);
    await _strip(db, userVersion: 6);
    await db.close();
    db = open(file);
    await _expectImeiSchema(db);
    expect((await db.customSelect("SELECT name FROM sqlite_master WHERE type = 'trigger'").get()).map((r) => r.read<String>('name')).toSet(),
        syncTriggerNames().toSet());
    await db.close();
  });

  test('the web build\'s first open of restored 1.1.8 bytes (an existing v7 database, no file path)', () async {
    // The DDL of a 1.1.8 database, replayed into a fresh in-memory database
    // before drift opens it: what WasmDatabase does with staged bytes.
    final src = open(File('${dir.path}${Platform.pathSeparator}src.sqlite'));
    await _strip(src);
    final ddl = [
      for (final r in await src
          .customSelect("SELECT sql FROM sqlite_master WHERE sql IS NOT NULL AND name NOT LIKE 'sqlite_%' "
              "ORDER BY CASE type WHEN 'table' THEN 0 WHEN 'index' THEN 1 ELSE 2 END, rowid")
          .get())
        r.read<String>('sql'),
    ];
    await src.close();
    final db = AppDatabase(NativeDatabase.memory(setup: (raw) {
      registerSqlFunctions(raw);
      if (raw.userVersion != 0) return;
      for (final s in ddl) {
        raw.execute(s);
      }
      raw.execute('INSERT INTO sync_flags (id, applying) VALUES (1, 0)');
      raw.userVersion = 7;
    }));
    addTearDown(db.close);
    await _expectImeiSchema(db);
  });

  // 2.0 alignment: the unit column took its v8 name (v8 copies the rows into
  // `serial_unit_events` by column name). No build with `unit_id` was
  // shipped; a development file written before is renamed in place.
  test('a development file with imei_events.unit_id: the column is renamed on open, rows and other tables kept',
      () async {
    final file = File('${dir.path}${Platform.pathSeparator}dev.sqlite');
    var db = open(file);
    // connected (its outbox is kept across opens)
    await db.customStatement("INSERT INTO sync_state (key, value) VALUES ('store_id', 'st')");
    final pid = newId();
    await db.into(db.products).insert(ProductsCompanion.insert(id: pid, name: 'Phone', price: 100));
    await db.into(db.imeiUnits).insert(
        ImeiUnitsCompanion.insert(id: 'u1', productId: pid, serialNo: '352099001761481', serialKey: '352099001761481'));
    await db.into(db.imeiEvents).insert(ImeiEventsCompanion.insert(
        id: 'e1', serialUnitId: 'u1', kind: 'inventory', qty: 1, docType: 'legacy_manual', docId: 'u1', docLineId: 'u1', //
        effectAt: DateTime(2026, 12, 1)));
    // what the IMEI branch wrote before the rename: the column, its FK and
    // the index ix_imei_events_unit on `unit_id`
    await db.customStatement('ALTER TABLE imei_events RENAME COLUMN serial_unit_id TO unit_id');
    expect(await _columns(db, 'imei_events'), allOf(contains('unit_id'), isNot(contains('serial_unit_id'))));
    expect((await _master(db, 'index'))['ix_imei_events_unit'], contains('unit_id'));
    final others = {
      for (final e in (await _all(db)).entries)
        if (!e.key.contains('imei')) e.key: e.value,
    };
    final outbox = await db.customSelect('SELECT * FROM sync_outbox').get().then((r) => r.map((x) => x.data).toList());
    await db.close();

    db = open(file);
    expect(await _columns(db, 'imei_events'), allOf(contains('serial_unit_id'), isNot(contains('unit_id'))));
    await _expectImeiSchema(db);
    expect((await _master(db, 'index'))['ix_imei_events_unit'], contains('serial_unit_id'));
    // the rows are kept and read by the new name
    expect((await db.select(db.imeiEvents).getSingle()).serialUnitId, 'u1');
    expect((await loadImeiFacts(db, {'u1'}))['u1']!.single.id, 'e1');
    // nothing else touched: other tables, indexes, triggers, the outbox
    final after = await _all(db);
    for (final e in others.entries) {
      expect(after[e.key], e.value, reason: '${e.key} must not be touched');
    }
    expect(await db.customSelect('SELECT * FROM sync_outbox').get().then((r) => r.map((x) => x.data).toList()), outbox);
    // done once: the next open finds nothing to rename, no schema change
    expect(await db.renameDevImeiUnitColumn(), isFalse);
    final schema1 = await db.customSelect('PRAGMA schema_version').getSingle().then((r) => r.read<int>('schema_version'));
    await db.close();
    db = open(file);
    final schema2 = await db.customSelect('PRAGMA schema_version').getSingle().then((r) => r.read<int>('schema_version'));
    expect(schema2, schema1);
    await db.close();
  });

  test('a 1.1.8 file and a fresh file have nothing to rename', () async {
    final db = memoryDb();
    addTearDown(db.close);
    expect(await db.renameDevImeiUnitColumn(), isFalse);
    await _strip(db);
    expect(await db.renameDevImeiUnitColumn(), isFalse, reason: 'no imei_events at all');
  });

  group('downgrade / restore: IMEI rows 1.1.8 marked as sent without sending them go out again', () {
    Future<AppDatabase> connected(File f) async {
      final db = open(f);
      await db.customStatement("INSERT INTO sync_state (key, value) VALUES ('store_id', 'st')");
      return db;
    }

    Future<List<(String, String)>> pending(AppDatabase db) async => [
          for (final o in await (db.select(db.syncOutbox)..where((o) => o.syncedAt.isNull())).get()) (o.entity, o.entityId),
        ];

    test('rows with no version and their entries marked synced: queued again on open, units first', () async {
      final file = File('${dir.path}${Platform.pathSeparator}down.sqlite');
      var db = await connected(file);
      final pid = newId();
      await db.into(db.products).insert(ProductsCompanion.insert(id: pid, name: 'Phone', price: 100));
      await db.into(db.imeiUnits).insert(
          ImeiUnitsCompanion.insert(id: 'u1', productId: pid, serialNo: '352099001761481', serialKey: '352099001761481'));
      await db.into(db.imeiEvents).insert(ImeiEventsCompanion.insert(
          id: 'e1', serialUnitId: 'u1', kind: 'inventory', qty: 1, docType: 'legacy_manual', docId: 'u1', docLineId: 'u1', //
          effectAt: DateTime(2026, 12, 1)));
      // 1.1.8's push: every group marked synced, nothing sent, no versions.
      await db.customStatement('UPDATE sync_outbox SET synced_at = 1');
      expect(await pending(db), isEmpty);
      await db.close();

      db = open(file);
      final p = await pending(db);
      expect(p, [('imei_units', 'u1'), ('imei_events', 'e1')]);
      await db.close();
      // queued once: the next open finds them pending
      db = open(file);
      expect(await pending(db), p);
      await db.close();
    });

    test('a row pushed by this build (version ≥ its entries) is not queued; a later edit marked by 1.1.8 is', () async {
      final file = File('${dir.path}${Platform.pathSeparator}edit.sqlite');
      var db = await connected(file);
      final pid = newId();
      await db.into(db.products).insert(ProductsCompanion.insert(id: pid, name: 'Phone', price: 100));
      await db.into(db.imeiUnits).insert(
          ImeiUnitsCompanion.insert(id: 'u1', productId: pid, serialNo: '352099001761481', serialKey: '352099001761481'));
      await db.into(db.imeiUnits).insert(
          ImeiUnitsCompanion.insert(id: 'u2', productId: pid, serialNo: '356938035643809', serialKey: '356938035643809'));
      // this build pushed both: versions ≥ the entries' time
      final maxAt = (await db.customSelect('SELECT MAX(at) AS m FROM sync_outbox').getSingle()).read<int>('m');
      for (final id in ['u1', 'u2']) {
        await db.into(db.syncRowVersions).insert(
            SyncRowVersionsCompanion.insert(entity: 'imei_units', entityId: id, version: maxAt + 5, deviceId: 'me'));
      }
      await db.customStatement('UPDATE sync_outbox SET synced_at = 1');
      // a later edit of u2's note, marked sent by 1.1.8 (at > version)
      await db.customStatement(
          "INSERT INTO sync_outbox (entity, entity_id, op, at, synced_at) VALUES ('imei_units', 'u2', 'upsert', ?, 1)",
          [maxAt + 10000]);
      await db.close();
      db = open(file);
      expect(await pending(db), [('imei_units', 'u2')]);
      await db.close();
    });

    test('a database never connected keeps nothing queued (connecting queues every row)', () async {
      final file = File('${dir.path}${Platform.pathSeparator}local.sqlite');
      var db = open(file);
      final pid = newId();
      await db.into(db.products).insert(ProductsCompanion.insert(id: pid, name: 'Phone', price: 100));
      await db.into(db.imeiUnits).insert(
          ImeiUnitsCompanion.insert(id: 'u1', productId: pid, serialNo: '352099001761481', serialKey: '352099001761481'));
      await db.close();
      db = open(file);
      expect(await pending(db), isEmpty);
      expect(await db.requeueUnsentImei(), 0);
      await db.close();
    });
  });
}
