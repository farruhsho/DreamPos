// The frozen SQL upgrade chain v3–v7 (lib/core/db/migration/legacy_v7/
// legacy_steps.dart, E5 G1a, E5_SCHEMA_FREEZE Р-9) gives exactly what the v7
// drift-class chain gave (old_v7_chain.dart, main @ 5a58850):
//  * a v2/v3/v4/v5/v6 file reaches the onCreate v7 schema (PRAGMA comparison
//    without column order, E5_SCHEMA_FREEZE §6.2: ADD COLUMN appends);
//  * the same data as the old chain (canonical dump: the same rows, the
//    normalisation rows compared by content);
//  * the old files are made from the frozen fixtures (schema_v7.sql + data),
//    stripped the way test/core/sync/migration_v5_test.dart stripped them.
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/db/sql_functions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sql;

import '../../../support/canonical_dump.dart';
import 'fixture_loader.dart';
import 'old_v7_chain.dart';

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

/// v7 → v6: the v6 users triggers (every UPDATE is a person edit) and no
/// `ix_return_items_sale_item`.
List<String> _toV6(List<String> triggers) => [
      'DROP TRIGGER IF EXISTS trg_sync_users_upd',
      'DROP TRIGGER IF EXISTS trg_sync_users_upds',
      'CREATE TRIGGER trg_sync_users_upd AFTER UPDATE ON users '
          'WHEN COALESCE((SELECT applying FROM sync_flags WHERE id = 1), 0) = 0 BEGIN '
          "INSERT INTO sync_outbox (entity, entity_id, op, at) VALUES ('users', NEW.id, 'upsert', 1); END",
      'DROP INDEX IF EXISTS ix_return_items_sale_item',
      'PRAGMA user_version = 6',
    ];

/// v7 → v5: no v6 columns, no triggers.
List<String> _toV5(List<String> triggers) => [
      for (final t in triggers) 'DROP TRIGGER IF EXISTS $t',
      'DROP INDEX IF EXISTS ix_sale_payments_gift_card',
      'DROP INDEX IF EXISTS ix_sale_payments_gift_ref',
      'ALTER TABLE sale_payments DROP COLUMN gift_card_id',
      'ALTER TABLE purchase_orders DROP COLUMN lines_rev',
      'ALTER TABLE purchase_order_items DROP COLUMN lines_rev',
      'PRAGMA user_version = 5',
    ];

/// v7 → v4 (migration_v5_test.dart): no sync tables, no device codes, number
/// indexes over `number` only, an outbox row in seconds.
List<String> _toV4(List<String> triggers) => [
      for (final t in triggers) 'DROP TRIGGER IF EXISTS $t',
      'DROP TABLE sync_flags',
      'DROP TABLE sync_state',
      'DROP TABLE sync_row_versions',
      'DROP TABLE sync_conflicts',
      'DROP INDEX ux_sales_number',
      'DROP INDEX ux_gift_sales_number',
      for (final t in _numbered) 'DROP INDEX IF EXISTS ix_${t}_code_number',
      for (final t in _numbered) 'ALTER TABLE $t DROP COLUMN device_code',
      'DROP INDEX IF EXISTS ix_sale_payments_gift_card',
      'DROP INDEX IF EXISTS ix_sale_payments_gift_ref',
      'DROP INDEX IF EXISTS ix_sync_outbox_entity',
      'DROP INDEX IF EXISTS ix_return_items_sale_item',
      'DROP INDEX IF EXISTS ix_goods_receipt_items_order_item',
      'ALTER TABLE sale_payments DROP COLUMN gift_card_id',
      'ALTER TABLE purchase_orders DROP COLUMN lines_rev',
      'ALTER TABLE purchase_order_items DROP COLUMN lines_rev',
      'CREATE UNIQUE INDEX ux_sales_number ON sales(number)',
      'CREATE UNIQUE INDEX ux_gift_sales_number ON gift_card_sales(number)',
      'DELETE FROM sync_outbox',
      "INSERT INTO sync_outbox (entity, entity_id, op, at) VALUES ('products', 'old', 'upsert', 1764000000)",
      'PRAGMA user_version = 4',
    ];

/// v4 → v3: no gift card sale documents.
List<String> _toV3(List<String> triggers) => [
      ..._toV4(triggers),
      'DROP TABLE gift_card_sale_payments',
      'DROP TABLE gift_card_sales',
      'PRAGMA user_version = 3',
    ];

/// v3 → v2: no goods receipts, no supplier ledger, no payment cancellation.
List<String> _toV2(List<String> triggers) => [
      ..._toV3(triggers),
      'DROP TABLE goods_receipt_items',
      'DROP TABLE goods_receipts',
      'DROP TABLE supplier_ledger',
      'ALTER TABLE supplier_payments DROP COLUMN cancelled_at',
      'ALTER TABLE supplier_payments DROP COLUMN cancel_reason',
      'PRAGMA user_version = 2',
    ];

/// Loads the v7 [fixture] and strips it with [strip]; two copies (one per chain).
(File, File) _oldFile(String fixture, List<String> Function(List<String> triggers) strip) {
  final dir = fixtureTempDir();
  final a = loadV7Fixture(fixture, dir);
  final raw = sql.sqlite3.open(a.path);
  try {
    final triggers = [for (final r in raw.select("SELECT name FROM sqlite_master WHERE type = 'trigger'")) r['name'] as String];
    for (final s in strip(triggers)) {
      raw.execute(s);
    }
  } finally {
    raw.dispose();
  }
  final b = File('${dir.path}${Platform.pathSeparator}${fixture}_old_chain.sqlite');
  a.copySync(b.path);
  return (a, b);
}

/// Ids of every row of a raw file (the kept ids of the canonical dumps).
Set<String> _rawIds(File f) {
  final raw = sql.sqlite3.open(f.path);
  try {
    final ids = <String>{};
    for (final t in raw.select("SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'")) {
      final cols = raw.select('PRAGMA table_info("${t['name']}")').map((r) => r['name']);
      if (!cols.contains('id')) continue;
      for (final r in raw.select('SELECT id FROM "${t['name']}"')) {
        if (r['id'] is String) ids.add(r['id'] as String);
      }
    }
    return ids;
  } finally {
    raw.dispose();
  }
}

/// Tables (columns as a set: name, type, NOT NULL, default, PK; foreign
/// keys), indexes and triggers by their SQL.
Future<Map<String, Object?>> schemaSignature(GeneratedDatabase db) async {
  Future<List<Map<String, Object?>>> q(String s) async => [for (final r in await db.customSelect(s).get()) r.data];
  final out = <String, Object?>{};
  for (final t in await q("SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' ORDER BY name")) {
    final n = t['name']! as String;
    out['table $n'] = {
      'columns': ([
        for (final c in await q('PRAGMA table_info("$n")'))
          '${c['name']} ${c['type']} notnull=${c['notnull']} default=${c['dflt_value']} pk=${c['pk']}',
      ]..sort()),
      'fks': ([
        for (final f in await q('PRAGMA foreign_key_list("$n")')) '${f['from']} -> ${f['table']}.${f['to']}',
      ]..sort()),
    };
  }
  for (final i in await q("SELECT type, name, sql FROM sqlite_master WHERE type IN ('index', 'trigger') "
      'AND sql IS NOT NULL ORDER BY type, name')) {
    out['${i['type']} ${i['name']}'] = i['sql'];
  }
  return out;
}

AppDatabase _open(File f) => AppDatabase(NativeDatabase(f, setup: registerSqlFunctions));

void main() {
  tearDownAll(deleteFixtureTempDirs);
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late Map<String, Object?> v7Schema;
  setUpAll(() async {
    final fresh = AppDatabase(NativeDatabase.memory(setup: registerSqlFunctions));
    await fresh.customSelect('SELECT 1').get();
    v7Schema = await schemaSignature(fresh);
    await fresh.close();
  });

  Future<void> expectSameAsOldChain(File a, File b, int from) async {
    final keep = _rawIds(a);
    final newChain = _open(a);
    final oldChain = OldChainDatabase(NativeDatabase(b, setup: registerSqlFunctions));
    addTearDown(newChain.close);
    addTearDown(oldChain.close);
    for (final db in [newChain, oldChain]) {
      expect((await db.customSelect('PRAGMA user_version').getSingle()).data.values.first, 7);
    }
    expect(await schemaSignature(newChain), v7Schema, reason: 'v$from → v7 by the frozen SQL chain = onCreate v7');
    expect(await schemaSignature(oldChain), v7Schema, reason: 'v$from → v7 by the drift-class chain = onCreate v7');
    final diff = dumpDiff(await canonicalDump(oldChain, keepIds: keep), await canonicalDump(newChain, keepIds: keep),
        left: 'drift-class chain', right: 'frozen SQL chain');
    expect(diff.isEmpty, isTrue, reason: '$diff');
  }

  for (final (from, strip) in [(2, _toV2), (3, _toV3), (4, _toV4), (5, _toV5), (6, _toV6)]) {
    // Before v5 a file had no device codes, so «connected» (numbers per
    // register code) only makes a v5/v6 file.
    for (final fixture in [...const ['rich', 'demo', 'empty'], if (from >= 5) 'connected']) {
      test('a v$from file made from «$fixture»: the frozen SQL chain = the drift-class chain = onCreate v7', () async {
        final (a, b) = _oldFile(fixture, strip);
        await expectSameAsOldChain(a, b, from);
      });
    }
  }

  for (final name in v4Fixtures) {
    test('v4 fixture «$name»: the frozen SQL chain = the drift-class chain = onCreate v7', () async {
      final dir = fixtureTempDir();
      final a = loadV4Fixture(name, dir);
      final b = File('${dir.path}${Platform.pathSeparator}v4_${name}_old.sqlite');
      a.copySync(b.path);
      await expectSameAsOldChain(a, b, 4);
    });
  }

  test('a half-migrated v4 file (v5 parts present) upgrades the same on both chains', () async {
    final (a, b) = _oldFile('rich', (_) => ['PRAGMA user_version = 4']);
    await expectSameAsOldChain(a, b, 4);
  });
}
