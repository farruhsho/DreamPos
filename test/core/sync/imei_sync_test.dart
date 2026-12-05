// IMEI rows between registers (D-025 engine): deterministic unit ids make
// two registers that record one phone offline converge on ONE row; the
// unit's status is recomputed from the events after every pull page (never
// taken from the payload); a phone received / sold twice offline is
// surfaced; a register updated from 1.1.8 (which skipped the IMEI entities
// and moved its cursor past them) catches up once, page by page, resuming
// where it stopped; rows a 1.1.8 register marked as sent go out again.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/db/imei_state.dart';
import 'package:dreampos/core/registries/conflict_kinds.g.dart';
import 'package:dreampos/modules/m06_stock/domain/imei/imei_number.dart';
import 'package:dreampos/modules/m08_pos/domain/sale_service.dart';
import 'package:dreampos/modules/m22_data/data/sync_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_sync_server.dart';
import '../../support/imei_fixture.dart';
import 'sync_harness.dart';

void main() {
  late FakeSyncServer server;
  late List<SyncDevice> devs;
  setUp(() async {
    server = FakeSyncServer()..addUser(testEmail, testPassword);
    devs = await cluster(2, server: server);
  });
  tearDown(() async {
    for (final d in devs) {
      await d.close();
    }
  });

  Future<ImeiUnit?> unit(SyncDevice d, String productId, String imei) =>
      (d.db.select(d.db.imeiUnits)..where((u) => u.id.equals(imeiUnitId(productId, imei)))).getSingleOrNull();
  Future<int> count(SyncDevice d, String table) async =>
      (await d.db.customSelect('SELECT COUNT(*) AS n FROM $table').getSingle()).read<int>('n');
  Future<List<String>> conflicts(SyncDevice d) async =>
      [for (final c in await d.db.select(d.db.syncConflicts).get()) c.kind];
  Future<String?> state(SyncDevice d, String key) async =>
      (await d.db.customSelect('SELECT value FROM sync_state WHERE key = ?', variables: [Variable.withString(key)])
              .getSingleOrNull())
          ?.read<String>('value');

  /// What a register on 1.1.8 holds after pulling past IMEI changes: none
  /// of the rows, no versions, no catch-up key (the cursor is past them).
  Future<void> asIf118(SyncDevice d) => d.db.withSyncSuppressed(() async {
        await d.db.customStatement('DELETE FROM imei_events');
        await d.db.customStatement('DELETE FROM imei_units');
        await d.db.customStatement("DELETE FROM sync_row_versions WHERE entity LIKE 'imei%'");
        await d.db.customStatement("DELETE FROM sync_state WHERE key IN ('imei_catch_up', 'imei_catch_up_at')");
      });

  test('created / joined on this build: nothing to catch up', () async {
    for (final d in devs) {
      expect(await state(d, SyncKeys.imeiCatchUp), '1', reason: d.name);
    }
    expect(server.entityQueries, 0);
  });

  test('two registers receive the same IMEI offline: one unit row (same id), in stock, surfaced', () async {
    final [a, b] = devs;
    final p = await a.product('iPhone 15', qty: 0);
    await syncAll(devs);
    final x = imeiOf(7);
    await receivePhones(a.db, p.id, [x], userId: a.userId);
    await receivePhones(b.db, p.id, [x], userId: b.userId);
    await syncAll(devs);
    for (final d in devs) {
      expect(await count(d, 'imei_units'), 1, reason: d.name);
      expect(await count(d, 'imei_events'), 2, reason: d.name);
      expect((await unit(d, p.id, x))!.status, ImeiStatus.inStock);
      expect(await conflicts(d), contains(ConflictKinds.serialDoubleReceipt), reason: d.name);
    }
    expect(dumpDiff(await dump(a.db), await dump(b.db)), isNull);
  });

  test('two registers sell the same IMEI offline: sold everywhere, the same latest sale, surfaced', () async {
    final [a, b] = devs;
    final p = await a.product('iPhone 15', qty: 0);
    final x = imeiOf(8);
    await receivePhones(a.db, p.id, [x], userId: a.userId);
    await syncAll(devs);
    expect((await unit(b, p.id, x))!.status, ImeiStatus.inStock, reason: 'derived on B from the pulled events');
    await sellPhone(a.db, p.id, x, cashierId: a.userId, shiftId: a.shift!.id);
    await sellPhone(b.db, p.id, x, cashierId: b.userId, shiftId: b.shift!.id);
    await syncAll(devs);
    final ua = (await unit(a, p.id, x))!, ub = (await unit(b, p.id, x))!;
    expect((ua.status, ub.status), (ImeiStatus.sold, ImeiStatus.sold));
    expect(ua.soldSaleId, ub.soldSaleId);
    for (final d in devs) {
      expect(await conflicts(d), contains(ConflictKinds.serialDoubleSale), reason: d.name);
    }
    expect(dumpDiff(await dump(a.db), await dump(b.db)), isNull);
  });

  test('status follows the events of another register: sold on A, returned on B, in stock on A', () async {
    final [a, b] = devs;
    final p = await a.product('Galaxy S24', qty: 0);
    final x = imeiOf(9);
    await receivePhones(a.db, p.id, [x], userId: a.userId);
    final sale = await sellPhone(a.db, p.id, x, cashierId: a.userId, shiftId: a.shift!.id);
    await syncAll(devs);
    final ub = (await unit(b, p.id, x))!;
    expect((ub.status, ub.soldSaleId), (ImeiStatus.sold, sale.sale.id));
    final item = await (b.db.select(b.db.saleItems)..where((i) => i.saleId.equals(sale.sale.id))).getSingle();
    await b.sales.returnItems(
        saleId: sale.sale.id, lines: [ReturnLineInput(item.id, 1)], refundMethod: 'card', userId: b.userId,
        shiftId: b.shift!.id);
    await syncAll(devs);
    expect((await unit(a, p.id, x))!.status, ImeiStatus.inStock);
    expect(dumpDiff(await dump(a.db), await dump(b.db)), isNull);
  });

  test('a register updated from 1.1.8 catches up once: units first, then events; statuses derived', () async {
    final [a, b] = devs;
    final p = await a.product('iPhone 15', qty: 0);
    final x = imeiOf(10), y = imeiOf(11);
    await receivePhones(a.db, p.id, [x, y], userId: a.userId);
    await sellPhone(a.db, p.id, y, cashierId: a.userId, shiftId: a.shift!.id);
    await syncAll(devs);
    await asIf118(b);
    expect(await count(b, 'imei_units'), 0);
    final before = server.entityQueries;
    final cursor = await b.sync.pullCursor();
    await b.syncNow();
    expect(server.entityQueries - before, 2, reason: 'one page of units, one of events');
    expect(await b.sync.pullCursor(), cursor, reason: 'the pull cursor does not move');
    expect((await unit(b, p.id, x))!.status, ImeiStatus.inStock);
    expect((await unit(b, p.id, y))!.status, ImeiStatus.sold);
    expect(await state(b, SyncKeys.imeiCatchUp), '1');
    expect(await state(b, SyncKeys.imeiCatchUpAt), isNull);
    await b.syncNow();
    expect(server.entityQueries - before, 2, reason: 'once');
    expect(dumpDiff(await dump(a.db), await dump(b.db)), isNull);
  });

  test('the catch-up pages through the log and continues where an interrupted run stopped', () async {
    final [a, b] = devs;
    final p = await a.product('Redmi Note 13', qty: 0);
    final imeis = [for (var i = 0; i < 60; i++) imeiOf(1000 + i)];
    await receivePhones(a.db, p.id, imeis, userId: a.userId);
    await syncAll(devs);
    await asIf118(b);
    final before = server.entityQueries;
    var applied = 0;
    b.sync.debugBeforeApply = (i, c) async {
      if (c.entity == 'imei_units' && ++applied > SyncService.imeiCatchUpPage) throw StateError('app closed');
    };
    await expectLater(b.syncNow(), throwsA(anything));
    expect(server.entityQueries - before, 2, reason: 'units page 1 applied, page 2 interrupted');
    final at = await state(b, SyncKeys.imeiCatchUpAt);
    expect(at, startsWith('0|'), reason: 'the place after units page 1');
    expect(await count(b, 'imei_units'), SyncService.imeiCatchUpPage);
    expect(await state(b, SyncKeys.imeiCatchUp), isNull);

    b.sync.debugBeforeApply = null;
    await b.syncNow();
    expect(server.entityQueries - before, 5, reason: 'units page 2 again, then both event pages');
    expect(await count(b, 'imei_units'), 60);
    expect(await count(b, 'imei_events'), 60);
    for (final x in imeis) {
      expect((await unit(b, p.id, x))!.status, ImeiStatus.inStock);
    }
    expect(await state(b, SyncKeys.imeiCatchUp), '1');
    expect(dumpDiff(await dump(a.db), await dump(b.db)), isNull);
  });

  test('a register that pulls from seq 0 (reconnect) marks the catch-up done without a query', () async {
    final [a, b] = devs;
    final p = await a.product('Phone', qty: 0);
    await receivePhones(a.db, p.id, [imeiOf(12)], userId: a.userId);
    await syncAll(devs);
    await b.db.customStatement("DELETE FROM sync_state WHERE key = 'imei_catch_up'");
    await b.db.customStatement("UPDATE sync_state SET value = '0' WHERE key = 'pull_cursor'");
    final before = server.entityQueries;
    await b.syncNow();
    expect(server.entityQueries, before);
    expect(await state(b, SyncKeys.imeiCatchUp), '1');
  });

  test('downgrade / restore: IMEI rows a 1.1.8 register marked as sent reach the others after the re-enqueue',
      () async {
    final [a, b] = devs;
    final p = await a.product('Phone', qty: 0);
    await syncAll(devs);
    await receivePhones(a.db, p.id, [imeiOf(13)], userId: a.userId);
    // 1.1.8 pushes the rest and marks the unknown IMEI entities as sent
    await a.db.customStatement("UPDATE sync_outbox SET synced_at = 1 WHERE entity LIKE 'imei%'");
    await syncAll(devs);
    expect(await count(b, 'imei_units'), 0);
    // this build opens the file again
    expect(await a.db.requeueUnsentImei(), 2);
    await syncAll(devs);
    expect(await count(b, 'imei_units'), 1);
    expect((await unit(b, p.id, imeiOf(13)))!.status, ImeiStatus.inStock);
    expect(await a.db.requeueUnsentImei(), 0, reason: 'pushed now: versions recorded');
  });
}
