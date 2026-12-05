// Product photo sync on slow and failing links (review of feature/combined,
// 2026-12-06): pull pages and push batches shrink after a request that
// failed on the network (and keep that size across restarts), rows never
// wait behind photos, the photo catch-up runs after the push and continues
// where it stopped, the photo log is read once even when this register's
// photos cannot be listed, a photo that cannot be written here is skipped
// alone, a photo saved here while a remote one is applied wins, a photo the
// catch-up queues loses to a person's photo not sent yet, a photo that can
// never be read stops counting as pending, and the pull applies photos in
// short transactions.
import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/db/photo_sync.dart';
import 'package:dreampos/core/db/sync_tables.dart';
import 'package:dreampos/l10n/l10n.dart';
import 'package:dreampos/modules/m04_catalog/application/product_photo_store.dart';
import 'package:dreampos/modules/m04_catalog/application/product_photo_sync.dart';
import 'package:dreampos/modules/m22_data/data/conflict_text.dart';
import 'package:dreampos/modules/m22_data/data/sync_service.dart';
import 'package:dreampos/modules/m22_data/data/transport.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';
import '../../support/fake_sync_server.dart';
import '../../support/photo_fixture.dart';
import '../../support/png_fixture.dart';
import 'photo_sync_test.dart' show PhotoRegister;
import 'sync_harness.dart';

/// A port whose photos cannot be listed until [listable].
class _UnlistedPort extends MemoryPhotoPort {
  bool listable = false;
  @override
  Future<Set<String>> ids() async {
    if (!listable) throw StateError('photo folder cannot be listed');
    return super.ids();
  }
}

/// A browser photo store whose [scan] must not be used to list the ids.
class _KeysOnlyBlobs extends MemoryPhotoBlobs {
  @override
  Future<Map<String, Uint8List>> scan() => throw StateError('scan loads every photo');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeSyncServer server;
  final open = <SyncDevice>[];

  setUp(() => server = FakeSyncServer()..addUser(testEmail, testPassword));
  tearDown(() async {
    for (final d in open) {
      await d.close();
    }
    open.clear();
  });

  SyncDevice device(String name, {SyncPhotoPort? photos, AppDatabase? db, int pullBatchSize = 500}) {
    final d = SyncDevice.create(server, name, photos: photos, db: db, pullBatchSize: pullBatchSize);
    open.add(d);
    return d;
  }

  /// A creates the store, B joins.
  Future<String> pair(SyncDevice a, SyncDevice b) async {
    await a.createOwner();
    await a.signIn();
    final info = await a.sync.createStoreAndUpload(name: 'Магазин', environment: StoreEnvironment.test);
    await b.signIn();
    await b.sync.joinStore(info.id);
    return info.id;
  }

  Future<List<String>> addPhotos(SyncDevice d, MemoryPhotoPort port, int n, {int size = 60 * 1024}) async {
    final ids = <String>[];
    for (var i = 0; i < n; i++) {
      final id = newId();
      ids.add(id);
      await d.db.into(d.db.products).insert(ProductsCompanion.insert(id: id, name: 'Товар $i', price: 1000));
      port.photos[id] = syncJpeg(size, seed: i);
      await d.db.recordPhotoChange(id, removed: false);
    }
    return ids;
  }

  /// Syncs [d] until a sync succeeds (at most [attempts]); the failures.
  Future<List<SyncException>> syncUntilOk(SyncDevice d, {int attempts = 8}) async {
    final failed = <SyncException>[];
    for (var i = 0; i < attempts; i++) {
      try {
        await d.sync.syncNow();
        return failed;
      } on SyncException catch (e) {
        failed.add(e);
      }
    }
    fail('no sync succeeded in $attempts attempts: $failed');
  }

  Future<String?> state(AppDatabase db, String key) async =>
      (await db.customSelect('SELECT value FROM sync_state WHERE key = ?', variables: [Variable.withString(key)])
              .getSingleOrNull())
          ?.read<String>('value');

  bool onServer(String storeId, String entity, String id) =>
      server.changesOf(storeId).any((c) => c.entity == entity && c.entityId == id);

  test('a slow link: the pull page shrinks after a timeout (kept across a restart), then everything arrives',
      () async {
    final portA = MemoryPhotoPort(), portB = MemoryPhotoPort();
    final a = device('A', photos: portA);
    final dbB = memoryDb();
    var b = device('B', photos: portB, db: dbB);
    final storeId = await pair(a, b);
    final ids = await addPhotos(a, portA, 300);
    await a.syncNow();
    final own = (await b.product('Продажа на B', qty: 0)).id;

    // ≈ 6 MB per request on this link: a page of 500 changes (≈ 24 MB of
    // photos) never fits.
    server.maxAnswerBytes = 6 * 1024 * 1024;
    final pullsBefore = server.pullMaxes.length;
    await expectLater(b.syncNow(), throwsA(isA<SyncException>().having((e) => e.kind, 'kind', SyncErrorKind.network)));
    expect(server.pullMaxes.sublist(pullsBefore), [500]);
    expect(await state(dbB, SyncKeys.pullPage), '125', reason: 'a quarter next time');

    // A restart keeps the smaller page.
    open.remove(b);
    b.sync.dispose();
    b = device('B', photos: portB, db: dbB);
    final failed = await syncUntilOk(b);
    expect(failed.length, lessThanOrEqualTo(2), reason: '125 is still too big, 31 fits');
    expect(server.pullMaxes[pullsBefore + 1], 125, reason: 'the first page after the restart');
    expect(portB.photos.keys.toSet(), ids.toSet());
    expect(onServer(storeId, 'products', own), isTrue, reason: "B's own changes are pushed");
  });

  test('a slow uplink: rows go first in their own batch; a photo batch that times out is halved', () async {
    final portA = MemoryPhotoPort(), portB = MemoryPhotoPort();
    final a = device('A', photos: portA);
    final b = device('B', photos: portB);
    final storeId = await pair(a, b);
    final ids = await addPhotos(a, portA, 30);
    final sale = (await a.product('Продажа после фото', qty: 0)).id;

    server.maxRequestBytes = 400 * 1024;
    final pushesBefore = server.pushBytes.length;
    await expectLater(a.syncNow(), throwsA(isA<SyncException>()));
    expect(onServer(storeId, 'products', sale), isTrue, reason: 'the row queued after the photos is not held back');
    expect(await state(a.db, SyncKeys.pushBytes), '${512 * 1024}');

    await syncUntilOk(a);
    expect({for (final c in server.changesOf(storeId)) if (c.entity == productPhotoEntity) c.entityId}, ids.toSet());
    final photoPushes = server.pushBytes.sublist(pushesBefore).where((n) => n > 60 * 1024).toList();
    expect(photoPushes.first, greaterThan(400 * 1024), reason: 'the first photo batch (1 MiB cap) timed out');
    expect(photoPushes.last, lessThanOrEqualTo(400 * 1024));
    expect(await a.sync.pendingCount(), 0);
    await b.syncNow();
    expect(portB.photos.keys.toSet(), ids.toSet());
  });

  test('the photo catch-up runs after the push and continues where a failed page stopped', () async {
    final portA = MemoryPhotoPort(), portB = MemoryPhotoPort();
    final a = device('A', photos: portA);
    final dbB = memoryDb();
    var b = device('B', db: dbB); // a version without photo sync
    final storeId = await pair(a, b);
    final ids = await addPhotos(a, portA, 35, size: 2000);
    await a.syncNow();
    await b.syncNow(); // skips the 35 photo changes
    expect(portB.photos, isEmpty);

    open.remove(b);
    b.sync.dispose();
    b = device('B', photos: portB, db: dbB); // «Обновление программы»
    final own = (await b.product('Продажа на B', qty: 0)).id;
    final before = server.entityQueries;
    server.failEntityQueryAt = before + 3; // the third page of the log fails
    await expectLater(b.syncNow(), throwsA(isA<SyncException>()));
    expect(onServer(storeId, 'products', own), isTrue, reason: 'pushed before the catch-up');
    expect(portB.photos, hasLength(2 * SyncService.photoCatchUpPage), reason: 'two pages applied');
    expect(await state(dbB, SyncKeys.photoCatchUpAt), isNotNull);

    await b.syncNow();
    expect(server.entityQueries - before, 5, reason: '3 (the last failed) + the remaining 2 pages, not the log again');
    expect(portB.photos.keys.toSet(), ids.toSet());
    expect(await state(dbB, SyncKeys.photoCatchUp), '1');
    expect(await state(dbB, SyncKeys.photoCatchUpAt), isNull);
  });

  test('photos that cannot be listed: the log is read once, only the listing is tried again', () async {
    final portA = MemoryPhotoPort(), portB = _UnlistedPort();
    final a = device('A', photos: portA);
    final dbB = memoryDb();
    var b = device('B', db: dbB);
    final storeId = await pair(a, b);
    final ids = await addPhotos(a, portA, 25, size: 2000);
    await a.syncNow();
    await b.syncNow();
    open.remove(b);
    b.sync.dispose();
    b = device('B', photos: portB, db: dbB);
    final mine = (await b.product('Только на B', qty: 0)).id;
    portB.photos[mine] = syncJpeg(3000, seed: 77);

    final before = server.entityQueries;
    await b.syncNow();
    final read = server.entityQueries - before;
    expect(read, greaterThan(0));
    expect(portB.photos.keys.toSet(), {...ids, mine});
    for (var i = 0; i < 3; i++) {
      await b.syncNow();
    }
    expect(server.entityQueries - before, read, reason: 'every sync re-read the whole photo log before');
    expect(await state(dbB, SyncKeys.photoCatchUp), isNull);
    expect(await state(dbB, SyncKeys.photoLogRead), '1');

    portB.listable = true;
    await b.syncNow();
    expect(await state(dbB, SyncKeys.photoCatchUp), '1');
    expect(onServer(storeId, productPhotoEntity, mine), isTrue, reason: 'its own photo queued and pushed');
    expect(server.entityQueries - before, read);
  });

  test('a photo that cannot be written here is skipped alone: the page, the cursor and the push go on', () async {
    final portA = MemoryPhotoPort(), portB = MemoryPhotoPort();
    final a = device('A', photos: portA);
    final b = device('B', photos: portB);
    final storeId = await pair(a, b);
    final locked = (await a.product('Занятый файл', qty: 0)).id;
    final fine = (await a.product('Хорошее фото', qty: 0)).id;
    final renamed = (await a.product('Старое название', qty: 0)).id;
    await a.syncNow();
    await b.syncNow();
    portB.storeFails.add(locked);
    for (final id in [locked, fine]) {
      portA.photos[id] = syncJpeg(3000, seed: id.hashCode);
      await a.db.recordPhotoChange(id, removed: false);
    }
    await (a.db.update(a.db.products)..where((p) => p.id.equals(renamed)))
        .write(ProductsCompanion(name: const Value('Новое название'), updatedAt: Value(DateTime.now())));
    await a.syncNow();
    final own = (await b.product('Продажа на B', qty: 0)).id;

    final seqBefore = server.maxSeq;
    final report = await b.syncNow();
    expect(report.conflicts, 1);
    expect(portB.photos.keys, [fine]);
    final name = await (b.db.select(b.db.products)..where((p) => p.id.equals(renamed))).getSingle();
    expect(name.name, 'Новое название', reason: 'the rows of the page are applied');
    expect(await b.sync.pullCursor(), seqBefore);
    expect(onServer(storeId, 'products', own), isTrue);
    final conflict = (await b.db.select(b.db.syncConflicts).get()).single;
    expect(conflict.entityId, locked);
    expect(SyncConflictPayload.decode(conflict.details)!.message, SyncConflictMessage.photoNotSaved);
    expect(ConflictText.labelOf(L.current, conflict.kind, conflict.details), L.current.syncConflictKindPhoto);
    expect(ConflictText.body(L.current, conflict), contains('«Занятый файл»'));

    // The file is writable again: the next photo of the product arrives.
    portB.storeFails.clear();
    portA.photos[locked] = syncJpeg(3100, seed: 5);
    await a.db.recordPhotoChange(locked, removed: false);
    await a.syncNow();
    await b.syncNow();
    expect(portB.photos[locked]!.bytes, portA.photos[locked]!.bytes);
  });

  test('a photo saved here while a photo of the same product is applied: the one saved here wins everywhere',
      () async {
    final tmp = await Directory.systemTemp.createTemp('dreampos_photo_race');
    final a = PhotoRegister('A', server, tmp), b = PhotoRegister('B', server, tmp);
    addTearDown(() async {
      await a.close();
      await b.close();
      await tmp.delete(recursive: true);
    });
    await a.dev.createOwner();
    await a.dev.signIn();
    final info = await a.dev.sync.createStoreAndUpload(name: 'Магазин', environment: StoreEnvironment.test);
    await b.dev.signIn();
    await b.dev.sync.joinStore(info.id);
    final pid = (await a.dev.product('Телефон', qty: 0)).id;
    await a.dev.syncNow();
    await b.dev.syncNow();
    await a.photos.setPhoto(pid, makeTestPng(80, 80, from: 0x22C55E, to: 0x14532D));
    await a.dev.syncNow();

    final mine = await preparePhoto(makeTestPng(90, 60, from: 0xF59E0B, to: 0x78350F));
    Future<void>? save;
    b.dev.sync.debugBeforeApply = (i, c) async {
      if (c.entity != productPhotoEntity || save != null) return;
      // «Сохранить» in B's editor while B's sync applies A's photo: the
      // file is written, its outbox entry waits for the database.
      save = Zone.root.run(() => b.photos.setPrepared(pid, mine));
      for (var n = 0; n < 200 && await b.bytesOf(pid) == null; n++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    };
    await b.dev.syncNow();
    await save;
    b.dev.sync.debugBeforeApply = null;
    await b.dev.syncNow();
    await a.dev.syncNow();
    final sent = normalizePhotoForSync(mine.bytes).bytes;
    expect(normalizePhotoForSync((await b.bytesOf(pid))!).bytes, sent, reason: "B keeps the user's photo");
    expect(await a.bytesOf(pid), sent, reason: 'and sends it to the others');
    expect(await b.dev.sync.pendingCount(), 0);
  });

  test('a photo the catch-up queues loses to a photo someone set elsewhere and has not sent yet', () async {
    final portA = MemoryPhotoPort(), portB = MemoryPhotoPort(), portC = MemoryPhotoPort();
    final a = device('A', photos: portA);
    final dbB = memoryDb();
    var b = device('B', db: dbB);
    final c = device('C', photos: portC);
    await pair(a, b);
    await c.signIn();
    await c.sync.joinStore(server.stores.single.id);
    final pid = (await a.product('Чехол', qty: 0)).id;
    await a.syncNow();
    await b.syncNow();
    await c.syncNow();

    // C (offline) sets a photo now; B, still old, had a photo of its own.
    portC.photos[pid] = syncJpeg(3000, seed: 3);
    await c.db.recordPhotoChange(pid, removed: false);
    portB.photos[pid] = syncJpeg(2900, seed: 2);
    await Future<void>.delayed(const Duration(milliseconds: 20));

    open.remove(b);
    b.sync.dispose();
    b = device('B', photos: portB, db: dbB);
    await b.syncNow(); // the catch-up queues and pushes B's old photo
    await c.syncNow();
    await a.syncNow();
    await b.syncNow();
    for (final port in [portA, portB, portC]) {
      expect(port.photos[pid]!.bytes, syncJpeg(3000, seed: 3).bytes, reason: "C's photo, set by a person, wins");
    }
  });

  test('a photo that can never be read stops being pending after a few syncs, with a conflict', () async {
    final portA = MemoryPhotoPort();
    final a = device('A', photos: portA);
    final b = device('B', photos: MemoryPhotoPort());
    await pair(a, b);
    final pid = (await a.product('Нет доступа', qty: 0)).id;
    await a.syncNow();
    portA.photos[pid] = syncJpeg(3000);
    portA.failing.add(pid);
    await a.db.recordPhotoChange(pid, removed: false);
    for (var i = 1; i < SyncService.maxPhotoReadFailures; i++) {
      await a.syncNow();
      expect(await a.sync.pendingCount(), 1, reason: 'sync $i: may be a file locked for a moment');
    }
    await a.syncNow();
    expect(await a.sync.pendingCount(), 0);
    final conflict = (await a.db.select(a.db.syncConflicts).get()).single;
    expect(SyncConflictPayload.decode(conflict.details)!.message, SyncConflictMessage.photoNotSent);
  });

  test('the pull applies photos in short transactions (a sale does not wait for a whole page)', () async {
    List<SyncChange> photos(int n) => [
          for (var i = 0; i < n; i++)
            SyncChange(
                changeId: 'c$i',
                entity: i.isEven ? productPhotoEntity : 'products',
                entityId: 'p$i',
                op: SyncOp.upsert,
                version: 1,
                deviceId: 'd',
                seq: i + 1),
        ];
    final parts = SyncService.applyParts(photos(80));
    expect(parts, hasLength(3), reason: '40 photos, ${SyncService.photosPerApply} per transaction');
    expect(parts.expand((p) => p).map((c) => c.changeId), [for (var i = 0; i < 80; i++) 'c$i'], reason: 'in order');
    for (final p in parts) {
      expect(p.where((c) => c.entity == productPhotoEntity).length, lessThanOrEqualTo(SyncService.photosPerApply));
    }

    final portA = MemoryPhotoPort(), portB = MemoryPhotoPort();
    final a = device('A', photos: portA);
    final b = device('B', photos: portB);
    await pair(a, b);
    await addPhotos(a, portA, 40, size: 2000);
    await a.syncNow();
    var transactions = 0;
    b.sync.debugBeforeApply = (i, c) async {
      if (i == 0) transactions++;
    };
    await b.syncNow();
    expect(portB.photos, hasLength(40));
    expect(transactions, greaterThanOrEqualTo(3));
  });

  test('the web build lists its photos by key, without loading every photo', () async {
    final blobs = _KeysOnlyBlobs()..data.addAll({'p1': Uint8List(3), 'p2': Uint8List(4)});
    final c = ProviderContainer(overrides: [productPhotoBlobStoreProvider.overrideWithValue(blobs)]);
    addTearDown(c.dispose);
    expect(await ProductPhotoSyncPort(c.read).ids(), {'p1', 'p2'});
  });
}
