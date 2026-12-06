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
import 'package:dreampos/core/db/aggregates.dart';
import 'package:dreampos/core/registries/error_codes.g.dart';
import 'package:dreampos/domain/errors.dart';
import 'package:dreampos/modules/m06_stock/domain/imei/imei_lookup.dart';
import 'package:dreampos/modules/m06_stock/domain/imei/imei_number.dart';
import 'package:dreampos/modules/m06_stock/domain/imei/imei_service.dart';
import 'package:dreampos/modules/m08_pos/domain/sale_service.dart';
import 'package:dreampos/modules/m22_data/data/sync_service.dart';
import 'package:dreampos/modules/m22_data/data/transport.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';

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

  /// [d]'s IMEI events as a register whose clock is [seconds] ahead stamped
  /// them (before the push: it sends the rows as they are).
  Future<void> stampedAhead(SyncDevice d, int seconds) => d.db.withSyncSuppressed(() async {
        await d.db.customStatement('UPDATE imei_events SET effect_at = effect_at + $seconds');
        await SyncAggregates.recompute(d.db, {
          'imei_units': [for (final u in await d.db.select(d.db.imeiUnits).get()) u.id],
        });
      });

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

  // 2.0 alignment: payload keys are the SQL column names, and v8 copies the
  // events into `serial_unit_events` by column name.
  test('an IMEI event goes out with the v8 column name serial_unit_id and is applied by it', () async {
    final [a, b] = devs;
    final p = await a.product('iPhone 15', qty: 0);
    final x = imeiOf(6);
    await receivePhones(a.db, p.id, [x], userId: a.userId);
    await a.syncNow();
    final ev = server.changesOf(server.stores.single.id).where((c) => c.entity == 'imei_events').single;
    expect(ev.payload!['serial_unit_id'], imeiUnitId(p.id, x));
    expect(ev.payload!.containsKey('unit_id'), isFalse);
    await b.syncNow();
    final row = await b.db.select(b.db.imeiEvents).getSingle();
    expect((row.id, row.serialUnitId), (ev.entityId, imeiUnitId(p.id, x)));
    expect((await unit(b, p.id, x))!.status, ImeiStatus.inStock);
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

  Future<int> conflictNotices(SyncDevice d) async =>
      (await d.db.customSelect("SELECT COUNT(*) AS n FROM notifications WHERE ref_type = 'sync_conflict'").getSingle())
          .read<int>('n');

  // Review R1 / F2: the catch-up pages come in change-id order (random), not
  // in the order things happened, so a page can hold a phone's sale without
  // its receipt. No page may judge «sold twice» / «received twice».
  test('catch-up of 60 phones received and sold (several pages): no false double sale or receipt', () async {
    final [a, b] = devs;
    final p = await a.product('Redmi Note 13', qty: 0);
    final imeis = [for (var i = 0; i < 60; i++) imeiOf(2000 + i)];
    await receivePhones(a.db, p.id, imeis, userId: a.userId);
    for (final x in imeis) {
      await sellPhone(a.db, p.id, x, cashierId: a.userId, shiftId: a.shift!.id);
    }
    await syncAll(devs);
    await asIf118(b);
    final before = server.entityQueries;
    await b.syncNow();
    expect(server.entityQueries - before, greaterThan(3), reason: '60 units and 120 events: several pages');
    for (final x in imeis) {
      expect((await unit(b, p.id, x))!.status, ImeiStatus.sold, reason: x);
    }
    expect(await conflicts(b), isEmpty);
    expect(await conflictNotices(b), 0);
    expect(await SyncAggregates.verifyAll(b.db), isEmpty);
    expect(dumpDiff(await dump(a.db), await dump(b.db)), isNull);
  });

  test('a phone really sold twice is reported once, after the catch-up (whole histories)', () async {
    final [a, b] = devs;
    final p = await a.product('Phone', qty: 0);
    final x = imeiOf(40), y = imeiOf(41);
    await receivePhones(a.db, p.id, [x, y], userId: a.userId);
    await syncAll(devs);
    await sellPhone(a.db, p.id, x, cashierId: a.userId, shiftId: a.shift!.id);
    await sellPhone(b.db, p.id, x, cashierId: b.userId, shiftId: b.shift!.id);
    await sellPhone(a.db, p.id, y, cashierId: a.userId, shiftId: a.shift!.id);
    await syncAll(devs);
    await asIf118(b);
    await b.db.customStatement('DELETE FROM sync_conflicts');
    await b.db.customStatement('DELETE FROM notifications');
    await b.syncNow();
    expect(await conflicts(b), [ConflictKinds.serialDoubleSale]);
    expect(await conflictNotices(b), 1);
    final c = await b.db.select(b.db.syncConflicts).getSingle();
    expect(c.entityId, imeiUnitId(p.id, x));
  });

  test('an event parked by the first pull after the update is no false «sold twice»', () async {
    final [a, b] = devs;
    final p = await a.product('Phone', qty: 0);
    final x = imeiOf(42);
    await receivePhones(a.db, p.id, [x], userId: a.userId);
    await syncAll(devs);
    await asIf118(b); // 1.1.8 skipped the unit and its receipt
    await sellPhone(a.db, p.id, x, cashierId: a.userId, shiftId: a.shift!.id);
    await a.syncNow();
    // B's pull brings the sale event before its unit (parked); the catch-up
    // brings the unit, and the parked event is applied with that page.
    await b.syncNow();
    expect((await unit(b, p.id, x))!.status, ImeiStatus.sold);
    expect(await b.sync.parkedCount(), 0);
    expect(await conflicts(b), isEmpty);
    expect(await conflictNotices(b), 0);
  });

  // Review F4: like the photo catch-up, after the push.
  test('a failing catch-up page does not hold back the push of this register\'s sales', () async {
    final [a, b] = devs;
    final p = await a.product('Phone', qty: 0);
    final q = await a.product('Чехол', qty: 5);
    await receivePhones(a.db, p.id, [imeiOf(43)], userId: a.userId);
    await syncAll(devs);
    await asIf118(b);
    final sale = await b.sell(q.id, 1);
    server.failEntityQueryAt = server.entityQueries + 1;
    await expectLater(b.syncNow(), throwsA(isA<SyncException>()));
    expect(server.changesOf(server.stores.single.id).where((c) => c.entity == 'sales' && c.entityId == sale.sale.id),
        isNotEmpty,
        reason: 'pushed before the catch-up');
    expect(await state(b, SyncKeys.imeiCatchUp), isNull);
    await b.syncNow();
    expect(await state(b, SyncKeys.imeiCatchUp), '1');
    expect(await count(b, 'imei_units'), 1);
  });

  // Review R2: 1.1.8 leaves the catch-up key in place while it skips new
  // IMEI rows and moves its cursor; this build notices the moved cursor.
  test('a register that ran 1.1.8 again (downgrade, restored backup) catches up again', () async {
    final [a, b] = devs;
    final p = await a.product('Phone', qty: 0);
    await syncAll(devs);
    final seen = await state(b, SyncKeys.pullCursorSeen);
    expect(seen, '${await b.sync.pullCursor()}', reason: 'this build keeps the mark with the cursor');
    final x = imeiOf(44);
    await receivePhones(a.db, p.id, [x], userId: a.userId);
    await a.syncNow();
    // B on 1.1.8 pulls: skips the IMEI rows, moves its cursor, keeps the key,
    // never writes the mark.
    await b.syncNow();
    await b.db.withSyncSuppressed(() async {
      await b.db.customStatement('DELETE FROM imei_events');
      await b.db.customStatement('DELETE FROM imei_units');
      await b.db.customStatement("DELETE FROM sync_row_versions WHERE entity LIKE 'imei%'");
      await b.db.customStatement("UPDATE sync_state SET value = ? WHERE key = 'pull_cursor_seen'", [seen]);
    });
    expect(await state(b, SyncKeys.imeiCatchUp), '1');
    final before = server.entityQueries;
    await b.syncNow();
    expect(server.entityQueries - before, greaterThan(0));
    expect(await count(b, 'imei_units'), 1);
    expect((await unit(b, p.id, x))!.status, ImeiStatus.inStock);
    expect(await state(b, SyncKeys.pullCursorSeen), '${await b.sync.pullCursor()}');
    final after = server.entityQueries;
    await b.syncNow();
    await a.syncNow();
    await b.syncNow();
    expect(server.entityQueries, after, reason: 'once; this build moving its own cursor is no reason');
    expect(dumpDiff(await dump(a.db), await dump(b.db)), isNull);
  });

  // Review F1: a register that did not know the unit yet registers the phone
  // at the till («IMEI добавлен к остатку») while another one received it.
  test('a phone received on A and registered at the till on B that sold it: sold everywhere, not sold again',
      () async {
    final [a, b] = devs;
    final p = await a.product('iPhone 15', qty: 2); // two phones without IMEIs
    await syncAll(devs);
    final x1 = imeiOf(45), x2 = imeiOf(46), x3 = imeiOf(47);
    await receivePhones(a.db, p.id, [x1, x2, x3], userId: a.userId);
    // B has not pulled the receipt: x1 is an unknown IMEI there, registered
    // as one of the two phones without IMEIs and sold.
    await sellPhone(b.db, p.id, x1, cashierId: b.userId, shiftId: b.shift!.id);
    await syncAll(devs);
    for (final d in devs) {
      final u = (await unit(d, p.id, x1))!;
      expect(u.status, ImeiStatus.sold, reason: d.name);
      final card = (await ImeiLookup(d.db).card(u.id))!;
      expect(card.certain, isTrue);
      expect(card.received!.docType, 'goods_receipts', reason: 'the receipt, not the registration it replaced');
      expect((await d.productById(p.id)).stockQty, 4);
      expect(await conflicts(d), isEmpty, reason: 'the stock is right: the registration moved no stock');
    }
    await expectLater(sellPhone(a.db, p.id, x1, cashierId: a.userId, shiftId: a.shift!.id),
        throwsA(isA<BusinessException>().having((e) => e.code, 'code', ErrorCodes.serialAlreadySold)));
    expect(dumpDiff(await dump(a.db), await dump(b.db)), isNull);
  });

  test('a register updated from 1.1.8 that sells a received phone before its catch-up: sold everywhere', () async {
    final [a, b] = devs;
    final p = await a.product('Galaxy A55', qty: 0);
    final x = imeiOf(48);
    await receivePhones(a.db, p.id, [x], userId: a.userId);
    await syncAll(devs);
    await asIf118(b);
    await sellPhone(b.db, p.id, x, cashierId: b.userId, shiftId: b.shift!.id); // registered at the till on B
    await syncAll(devs);
    for (final d in devs) {
      expect((await unit(d, p.id, x))!.status, ImeiStatus.sold, reason: d.name);
      expect(await conflicts(d), isEmpty, reason: d.name);
    }
    await expectLater(sellPhone(a.db, p.id, x, cashierId: a.userId, shiftId: a.shift!.id),
        throwsA(isA<BusinessException>().having((e) => e.code, 'code', ErrorCodes.serialAlreadySold)));
  });

  // Review F3: the sale shown is the one that stands, whatever the clocks.
  test('sold on A and on B offline, B voids its sale: the card and the cache show A\'s sale', () async {
    final [a, b] = devs;
    final p = await a.product('Phone', qty: 0);
    final x = imeiOf(49);
    await receivePhones(a.db, p.id, [x], userId: a.userId);
    await syncAll(devs);
    // Both clocks are behind the receipt's: the sales are stamped after the
    // facts of the phone each register has (ImeiLedger.write), not before
    // the receipt (where a sale would read as the opening, imei_state.dart).
    final now = DateTime.now();
    final sa = await sellPhone(a.db, p.id, x,
        cashierId: a.userId, shiftId: a.shift!.id, now: now.subtract(const Duration(minutes: 2)));
    final sb = await sellPhone(b.db, p.id, x,
        cashierId: b.userId, shiftId: b.shift!.id, now: now.subtract(const Duration(minutes: 1)));
    await b.sales.voidSale(sb.sale.id, userId: b.userId, reason: 'ошибка', shiftId: b.shift!.id);
    await syncAll(devs);
    for (final d in devs) {
      final u = (await unit(d, p.id, x))!;
      expect((u.status, u.soldSaleId), (ImeiStatus.sold, sa.sale.id), reason: d.name);
      expect((await ImeiLookup(d.db).card(u.id))!.sold!.docId, sa.sale.id, reason: d.name);
      expect(await SyncAggregates.verifyAll(d.db), isEmpty);
    }
  });

  // 2.0 alignment review F1: a register whose clock is behind the one that
  // received the phone (each within the server's clock-skew limit). Its
  // sale is stamped after the receipt it has, so it never reads as the
  // opening of a phone sold before IMEIs (a sold phone shown in stock and
  // sold again, a double sale not surfaced).
  test('B, its clock 2 min behind A, sells the phone A received: sold at once, not sold again, sold everywhere',
      () async {
    final [a, b] = devs;
    final p = await a.product('iPhone 15', qty: 0);
    final x = imeiOf(51), y = imeiOf(52);
    await receivePhones(a.db, p.id, [x, y], userId: a.userId);
    await syncAll(devs);
    await sellPhone(b.db, p.id, x,
        cashierId: b.userId, shiftId: b.shift!.id, now: DateTime.now().subtract(const Duration(minutes: 2)));
    expect((await unit(b, p.id, x))!.status, ImeiStatus.sold);
    await expectLater(sellPhone(b.db, p.id, x, cashierId: b.userId, shiftId: b.shift!.id),
        throwsA(isA<BusinessException>().having((e) => e.code, 'code', ErrorCodes.serialAlreadySold)));
    await syncAll(devs);
    for (final d in devs) {
      expect((await unit(d, p.id, x))!.status, ImeiStatus.sold, reason: d.name);
      expect((await unit(d, p.id, y))!.status, ImeiStatus.inStock, reason: d.name);
      expect((await d.productById(p.id)).stockQty, 1, reason: d.name);
      expect(await conflicts(d), isEmpty, reason: d.name);
    }
    expect(dumpDiff(await dump(a.db), await dump(b.db)), isNull);
  });

  test('A and B sell one phone offline, B 2 min behind the receipt: the double sale is surfaced', () async {
    final [a, b] = devs;
    final p = await a.product('iPhone 15', qty: 0);
    final x = imeiOf(53);
    await receivePhones(a.db, p.id, [x], userId: a.userId);
    await syncAll(devs);
    await sellPhone(a.db, p.id, x, cashierId: a.userId, shiftId: a.shift!.id);
    await sellPhone(b.db, p.id, x,
        cashierId: b.userId, shiftId: b.shift!.id, now: DateTime.now().subtract(const Duration(minutes: 2)));
    await syncAll(devs);
    for (final d in devs) {
      expect((await unit(d, p.id, x))!.status, ImeiStatus.sold, reason: d.name);
      expect(await conflicts(d), contains(ConflictKinds.serialDoubleSale), reason: d.name);
    }
    expect(dumpDiff(await dump(a.db), await dump(b.db)), isNull);
  });

  test('B, its clock behind A\'s receipts, writes off one phone and reverses the receipt of another', () async {
    final [a, b] = devs;
    final p = await a.product('iPhone 15', qty: 0);
    final x = imeiOf(54), y = imeiOf(55);
    await receivePhones(a.db, p.id, [x], userId: a.userId);
    final ry = await receivePhones(a.db, p.id, [y], userId: a.userId);
    await stampedAhead(a, 120);
    await syncAll(devs);
    final ux = imeiUnitId(p.id, x), uy = imeiUnitId(p.id, y);
    await ImeiService(b.db).writeOff(ux, reason: 'брак', userId: b.userId);
    await b.receipts.reverse(ry.id, reason: 'ошибка', userId: b.userId);
    for (final (id, kind) in [(ux, ImeiEventKind.writeoff), (uy, ImeiEventKind.receiptReversal)]) {
      final evs = await (b.db.select(b.db.imeiEvents)..where((e) => e.serialUnitId.equals(id))).get();
      expect(evs.singleWhere((e) => e.kind == kind).effectAt, evs.singleWhere((e) => e.kind == 'receipt').effectAt,
          reason: '$kind: in the second of the receipt, after it by kind');
    }
    await syncAll(devs);
    for (final d in devs) {
      expect((await unit(d, p.id, x))!.status, ImeiStatus.writtenOff, reason: d.name);
      expect((await unit(d, p.id, y))!.status, ImeiStatus.receiptReversed, reason: d.name);
      expect((await d.productById(p.id)).stockQty, 0, reason: d.name);
      expect(await conflicts(d), isEmpty, reason: d.name);
    }
    expect(dumpDiff(await dump(a.db), await dump(b.db)), isNull);
  });

  // A void / return stamped before its sale: on 1.x the unit sold at the till
  // starts with its registration; the v8 form of the same journal (no
  // registration) derives the same, wherever the clocks put the return.
  test('A sells a phone from before IMEIs with its clock 2 min ahead, B returns it: in stock everywhere, sells again',
      () async {
    final [a, b] = devs;
    final p = await a.product('Galaxy S24', qty: 1); // a phone without IMEI
    await syncAll(devs);
    final x = imeiOf(56);
    final sale = await sellPhone(a.db, p.id, x,
        cashierId: a.userId, shiftId: a.shift!.id, now: DateTime.now().add(const Duration(minutes: 2)));
    await syncAll(devs);
    final item = await (b.db.select(b.db.saleItems)..where((i) => i.saleId.equals(sale.sale.id))).getSingle();
    await b.sales.returnItems(
        saleId: sale.sale.id, lines: [ReturnLineInput(item.id, 1)], refundMethod: 'card', userId: b.userId,
        shiftId: b.shift!.id);
    final ux = imeiUnitId(p.id, x);
    final evs = await (b.db.select(b.db.imeiEvents)..where((e) => e.serialUnitId.equals(ux))).get();
    final soldAt = evs.singleWhere((e) => e.kind == 'sale').effectAt;
    expect(evs.singleWhere((e) => e.kind == 'return').effectAt, soldAt, reason: 'in the second of the sale, after it');
    await syncAll(devs);
    for (final d in devs) {
      expect((await unit(d, p.id, x))!.status, ImeiStatus.inStock, reason: d.name);
      // the v8 form: no registration; also with the return at B's own clock
      final facts = [
        for (final f in (await loadImeiFacts(d.db, {ux}))[ux]!)
          if (f.docType != ImeiDocType.legacyManual) f,
      ];
      final early = [
        for (final f in facts)
          f.kind == ImeiEventKind.return_
              ? ImeiFact(
                  id: f.id,
                  serialUnitId: f.serialUnitId,
                  kind: f.kind,
                  qty: f.qty,
                  docType: f.docType,
                  docId: f.docId,
                  docLineId: f.docLineId,
                  effectAt: f.effectAt - 120,
                  returnOfSaleId: f.returnOfSaleId)
              : f,
      ];
      for (final h in [facts, early]) {
        final v8 = deriveImeiState(h);
        expect((v8.status, v8.net, v8.opened, v8.doubleIn), (ImeiStatus.inStock, 1, true, false), reason: d.name);
      }
    }
    await sellPhone(b.db, p.id, x, cashierId: b.userId, shiftId: b.shift!.id);
    await syncAll(devs);
    for (final d in devs) {
      expect((await unit(d, p.id, x))!.status, ImeiStatus.sold, reason: d.name);
      expect(await conflicts(d), isEmpty, reason: d.name);
    }
    // the IMEI rows converge (the sales row B returned keeps each register's
    // own updated_at under this skew: last writer by the clock, not IMEI)
    Future<Map<String, List<Map<String, Object?>>>> imeiRows(SyncDevice d) async =>
        {for (final e in (await dump(d.db)).entries) if (e.key.startsWith('imei_')) e.key: e.value};
    expect((await imeiRows(a)).keys, containsAll(['imei_units', 'imei_events']));
    expect(dumpDiff(await imeiRows(a), await imeiRows(b)), isNull);
  });

  // Review N2: a remote hard delete of an event recomputes its unit.
  test('a remote delete of an IMEI event recomputes the unit', () async {
    final [a, b] = devs;
    final p = await a.product('Phone', qty: 0);
    final x = imeiOf(50);
    await receivePhones(a.db, p.id, [x], userId: a.userId);
    await syncAll(devs);
    final ev = await b.db.select(b.db.imeiEvents).getSingle();
    server.injectRaw(
        server.stores.single.id,
        SyncChange(
            changeId: const Uuid().v4(),
            entity: 'imei_events',
            entityId: ev.id,
            op: SyncOp.delete,
            version: DateTime.now().millisecondsSinceEpoch + 60000,
            deviceId: 'other-device'));
    await b.syncNow();
    expect(await count(b, 'imei_events'), 0);
    expect((await unit(b, p.id, x))!.status, ImeiStatus.unknown);
    expect(await SyncAggregates.verifyAll(b.db), isEmpty);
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
