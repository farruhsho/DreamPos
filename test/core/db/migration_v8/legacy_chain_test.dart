// The frozen SQL upgrade chain v3–v7 (lib/core/db/migration/legacy_v7/
// legacy_steps.dart, E5 G1a, E5_SCHEMA_FREEZE Р-9):
//  * a v2/v3/v4/v5/v6 file reaches exactly the v7 schema through the frozen
//    chain alone (PRAGMA comparison without column order, E5_SCHEMA_FREEZE
//    §6.2: ADD COLUMN appends) — compared with a file of schema_v7.sql;
//  * opened by this build, the same file goes through the chain and the v8
//    step in one transaction and reaches the onCreate v8 schema;
//  * the old files are made from the frozen fixtures (schema_v7.sql + data),
//    stripped the way test/core/sync/migration_v5_test.dart stripped them.
// E5 G1a also proved the chain gives the same DATA as the v7 drift-class
// chain (old_v7_chain.dart, a verbatim copy of main @ 5a58850); that copy
// could only run while the drift classes had the v7 shapes and was removed
// in E5 G1b, as planned.
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/db/sql_functions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sql;

import 'package:dreampos/core/db/migration/v8/sqlite3_sql.dart';
import 'package:dreampos/core/db/migration/legacy_v7/legacy_steps.dart';

import 'fixture_loader.dart';
import 'harness.dart' show onCreateSignature, schemaSignature, signatureDiff;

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

/// Loads the v7 [fixture] and strips it with [strip]; two copies (the raw
/// chain, the app).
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
  final b = File('${dir.path}${Platform.pathSeparator}${fixture}_app.sqlite');
  a.copySync(b.path);
  return (a, b);
}

/// Runs only the frozen v3–v7 chain on the closed file [f] (one transaction
/// per step, as v7) and returns the schema signature of the result.
Future<Map<String, Object?>> _rawChain(File f) async {
  final raw = sql.sqlite3.open(f.path);
  try {
    final db = Sqlite3LegacySql.withFunctions(raw);
    final from = raw.userVersion;
    await runLegacyV7Steps(db, from, inTransaction: (body) async {
      raw.execute('BEGIN');
      try {
        await body();
        raw.execute('COMMIT');
      } catch (_) {
        raw.execute('ROLLBACK');
        rethrow;
      }
    });
    raw.userVersion = 7;
  } finally {
    raw.dispose();
  }
  final db = AppDatabaseView.raw(f);
  try {
    return await schemaSignature(db);
  } finally {
    await db.close();
  }
}

/// A read-only drift view of a closed file (no migration): only for PRAGMA
/// signatures.
final class AppDatabaseView extends GeneratedDatabase {
  AppDatabaseView.raw(File f) : super(NativeDatabase(f, setup: registerSqlFunctions));

  @override
  int get schemaVersion => 7; // the files it views are v7: no upgrade runs

  @override
  MigrationStrategy get migration => MigrationStrategy(onCreate: (_) async {});

  @override
  Iterable<TableInfo<Table, Object?>> get allTables => const [];
}

void main() {
  tearDownAll(deleteFixtureTempDirs);
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late Map<String, Object?> v7Schema;
  late Map<String, Object?> v8Schema;
  setUpAll(() async {
    final dir = fixtureTempDir();
    final v7 = loadV7Fixture('empty', dir);
    final view = AppDatabaseView.raw(v7);
    v7Schema = await schemaSignature(view);
    await view.close();
    v8Schema = await onCreateSignature();
  });

  Future<void> expectChain(File a, File b, int from) async {
    expect(signatureDiff(await _rawChain(a), v7Schema), isEmpty, reason: 'v$from -> v7 by the frozen SQL chain = schema_v7.sql');
    final app = AppDatabase(NativeDatabase(b, setup: registerSqlFunctions),
        const V8MigrationInputs(orgId: '018f0000-0000-7000-8000-0000000000bb'));
    addTearDown(app.close);
    expect((await app.customSelect('PRAGMA user_version').getSingle()).data.values.first, 8);
    expect(signatureDiff(await schemaSignature(app), v8Schema), isEmpty, reason: 'v$from -> v8 = onCreate v8');
  }

  for (final (from, strip) in [(2, _toV2), (3, _toV3), (4, _toV4), (5, _toV5), (6, _toV6)]) {
    // Before v5 a file had no device codes, so «connected» (numbers per
    // register code) only makes a v5/v6 file.
    for (final fixture in [...const ['rich', 'demo', 'empty'], if (from >= 5) 'connected']) {
      test('a v$from file made from «$fixture»: the frozen chain reaches v7, the app reaches v8', () async {
        final (a, b) = _oldFile(fixture, strip);
        await expectChain(a, b, from);
      });
    }
  }

  for (final name in v4Fixtures) {
    test('v4 fixture «$name»: the frozen chain reaches v7, the app reaches v8', () async {
      final dir = fixtureTempDir();
      final a = loadV4Fixture(name, dir);
      final b = File('${dir.path}${Platform.pathSeparator}v4_${name}_app.sqlite');
      a.copySync(b.path);
      await expectChain(a, b, 4);
    });
  }

  test('a half-migrated v4 file (v5 parts present) upgrades the same way', () async {
    final (a, b) = _oldFile('rich', (_) => ['PRAGMA user_version = 4']);
    await expectChain(a, b, 4);
  });
}
