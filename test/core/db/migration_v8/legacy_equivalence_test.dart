// The frozen SQL ports of the v7 aggregates (E5 G1a; E5_SCHEMA_FREEZE §4 P2a,
// Р-9) equal the v7 Dart code on every v7 fixture, as loaded (the rich family
// carries intentional inconsistencies) and with every cache of the file
// perturbed. E5 G4: the stock part is left out on both sides — after the
// migration the stock cache is `stock_balances` (V18, stock_test.dart), the
// frozen stock query needs `products.stock_qty`, which the rebuild of M5
// dropped (a perturbed v7 `stock_qty` is aligned by the `stock_fix` of M5).
// E5 G5: the base balance of a supplier (`balance_base`, v8 only) is left
// out of the comparison of verifyAll; the normalisation is compared without
// the supplier and received quantity perturbations — its rows go to the
// supplier journal and the receipts, which M6 rebuilt in their v8 shape
// (the frozen v7 INSERTs cannot write them; V19 / V21 and
// purchasing_test.dart check those caches after the migration):
//  * legacyVerifyAll == SyncAggregates.verifyAll (the same mismatch list);
//  * legacyNormalize == SyncAggregates.normalize (the same result and the same
//    rows: difference rows, opening receipts, `normalize` conflicts, outbox).
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:dreampos/core/db/aggregates.dart';
import 'package:dreampos/core/db/conflict_writer.dart';
import 'package:dreampos/core/ids/conflict_id.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/db/migration/legacy_v7/legacy_normalize.dart';
import 'package:dreampos/core/db/migration/legacy_v7/legacy_verify.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sql;

import '../../../support/canonical_dump.dart';
import 'fixture_loader.dart';

/// Breaks every kind of cache of the first rows of a file (both directions
/// of `received_qty`: an opening receipt and a conflict).
const _perturb = [
  'UPDATE products SET stock_qty = stock_qty + 1.5 WHERE rowid = (SELECT MIN(rowid) FROM products)',
  'UPDATE customers SET debt_balance = debt_balance + 100, bonus_balance = bonus_balance - 7 '
      'WHERE rowid = (SELECT MIN(rowid) FROM customers)',
  'UPDATE suppliers SET balance = balance + 300 WHERE rowid = (SELECT MIN(rowid) FROM suppliers)',
  'UPDATE gift_cards SET balance = balance - 1 WHERE rowid = (SELECT MIN(rowid) FROM gift_cards)',
  "UPDATE gift_cards SET status = 'used' WHERE rowid = (SELECT MAX(rowid) FROM gift_cards)",
  'UPDATE purchase_orders SET paid = paid + 10 WHERE rowid = (SELECT MIN(rowid) FROM purchase_orders)',
  'UPDATE purchase_order_items SET received_qty = received_qty + 2 WHERE rowid = (SELECT MIN(rowid) FROM purchase_order_items)',
  'UPDATE purchase_order_items SET received_qty = received_qty - 0.5 '
      'WHERE rowid = (SELECT MAX(rowid) FROM purchase_order_items) AND received_qty > 0',
  'UPDATE sale_items SET returned_qty = returned_qty + 0.5 WHERE rowid = (SELECT MIN(rowid) FROM sale_items)',
  'UPDATE sales SET refunded_total = refunded_total + 1 WHERE rowid = (SELECT MIN(rowid) FROM sales)',
  "UPDATE sales SET status = 'returned' WHERE rowid = (SELECT MAX(rowid) FROM sales) AND status = 'completed'",
];

/// The perturbations whose normalisation writes v8-shaped purchasing rows.
bool _purchasing(String s) => s.contains('suppliers SET') || s.contains('received_qty');

File _load(String fixture, {required bool perturbed, Directory? dir, bool purchasing = true}) {
  final f = loadV7Fixture(fixture, dir);
  if (perturbed) {
    final raw = sql.sqlite3.open(f.path);
    try {
      for (final s in _perturb.where((s) => purchasing || !_purchasing(s))) {
        raw.execute(s);
      }
    } finally {
      raw.dispose();
    }
  }
  return f;
}

Future<Set<String>> _ids(AppDatabase db) => allIds(db);

void main() {
  tearDownAll(deleteFixtureTempDirs);
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  // Since E5 G1b the files are opened by the v8 build (migrated first); the
  // v7 Dart aggregates still run on them (their tables keep the v7 shape at
  // level 1). orphan_notnull is refused by P6 (Р-29) and cannot be opened.
  for (final fixture in v7Fixtures.where((f) => f != 'orphan_notnull')) {
    for (final perturbed in [false, true]) {
      final label = '«$fixture»${perturbed ? ' with every cache perturbed' : ''}';

      test('legacyVerifyAll == SyncAggregates.verifyAll on $label', () async {
        final db = openFixture(_load(fixture, perturbed: perturbed));
        addTearDown(db.close);
        final v7 = [
          for (final m in await SyncAggregates.verifyAll(db))
            if (m.table != 'stock_balances' && !(m.table == 'suppliers' && m.column == 'balance_base')) '$m',
        ];
        final frozen = [for (final m in await legacyVerifyAll(DriftLegacySql(db), stock: false)) '$m'];
        expect(frozen, v7);
        if (perturbed && fixture != 'empty') expect(v7, isNotEmpty);
      });

      test('legacyNormalize == SyncAggregates.normalize on $label', () async {
        final dir = fixtureTempDir();
        final a = openFixture(_load(fixture, perturbed: perturbed, dir: dir, purchasing: false));
        final bFile = File('${dir.path}${Platform.pathSeparator}copy.sqlite');
        await a.customSelect('SELECT 1').get();
        await a.close();
        File('${dir.path}${Platform.pathSeparator}$fixture.sqlite').copySync(bFile.path);
        final dbA = openFixture(File('${dir.path}${Platform.pathSeparator}$fixture.sqlite'));
        final dbB = openFixture(bFile);
        addTearDown(dbA.close);
        addTearDown(dbB.close);
        final keep = await _ids(dbA);
        expect(await _ids(dbB), keep);

        final v7 = [for (final m in await SyncAggregates.normalize(dbA)) '$m'];
        final frozen = [for (final m in await _frozenNormalize(dbB)) '$m'];
        expect(frozen, v7);
        final diff = dumpDiff(await canonicalDump(dbA, keepIds: keep), await canonicalDump(dbB, keepIds: keep),
            left: 'SyncAggregates.normalize', right: 'legacyNormalize');
        expect(diff.isEmpty, isTrue, reason: '$diff');

        // idempotent like v7: a second run adds nothing on either side
        final again = [for (final m in await _frozenNormalize(dbB)) '$m'];
        expect(again, [for (final m in await SyncAggregates.normalize(dbA)) '$m']);
        final diff2 = dumpDiff(await canonicalDump(dbA, keepIds: keep), await canonicalDump(dbB, keepIds: keep),
            left: 'SyncAggregates.normalize', right: 'legacyNormalize');
        expect(diff2.isEmpty, isTrue, reason: '$diff2');
        expect(again.every((m) => !LegacyMismatchText.ledgerBacked(m)), isTrue, reason: again.join('\n'));
      });
    }
  }
}

/// The frozen normalisation on a migrated file: it reads the device code
/// where v7 kept it (`settings`), so the key is put there for the run and
/// removed afterwards (triggers silenced: no outbox rows). Since v8 (E5 G2b)
/// `sync_conflicts` has TEXT ids: the frozen code writes its v7-shaped rows
/// into a TEMP table of that name (it shadows the main one), seeded with the
/// stored findings; its new rows are then stored as v8 rows by the same
/// writer as SyncAggregates.normalize.
Future<List<LegacyMismatch>> _frozenNormalize(AppDatabase db) => db.transaction(() async {
      await db.withSyncSuppressed(() => db.customStatement(
          "INSERT OR REPLACE INTO settings (key, value) SELECT key, value FROM device_settings WHERE key = 'device_code'"));
      await db.customStatement('CREATE TEMP TABLE sync_conflicts (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, '
          'at INTEGER NOT NULL DEFAULT 0, kind TEXT NOT NULL, entity TEXT NULL, entity_id TEXT NULL, details TEXT NULL, '
          'resolved INTEGER NOT NULL DEFAULT 0)');
      await db.customStatement('INSERT INTO temp.sync_conflicts (kind, entity, entity_id, details) '
          'SELECT kind, entity, entity_id, details FROM main.sync_conflicts ORDER BY rowid');
      final seeded = (await db.customSelect('SELECT MAX(id) AS m FROM temp.sync_conflicts').getSingle()).data['m'] as int?;
      final out = await legacyNormalize(DriftLegacySql(db), stock: false);
      final added = await db.customSelect('SELECT * FROM temp.sync_conflicts WHERE id > ? ORDER BY id',
          variables: [Variable.withInt(seeded ?? 0)]).get();
      await db.customStatement('DROP TABLE temp.sync_conflicts');
      for (final r in added) {
        await writeConflict(DriftLegacySql(db),
            kind: r.read<String>('kind'),
            entity: r.readNullable<String>('entity'),
            entityId: r.readNullable<String>('entity_id'),
            key: conflictKey(r.read<String>('kind')),
            details: r.readNullable<String>('details'),
            atSeconds: DateTime.now().millisecondsSinceEpoch ~/ 1000);
      }
      await db.withSyncSuppressed(() => db.customStatement("DELETE FROM settings WHERE key = 'device_code'"));
      return out;
    });

/// [LegacyMismatch.ledgerBacked] of a mismatch text (`table.column[id]: …`).
abstract final class LegacyMismatchText {
  static bool ledgerBacked(String m) {
    final head = m.substring(0, m.indexOf('['));
    final dot = head.indexOf('.');
    return LegacyMismatch(head.substring(0, dot), '', head.substring(dot + 1), null, null).ledgerBacked;
  }
}
