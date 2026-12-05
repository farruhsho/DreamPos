// Product photos between registers («добавил фото — у всех вышло»): the
// photo store records the outbox, the engine sends a small JPEG in the
// change log and writes it back through the store on the other registers
// (files compared byte for byte, image cache refreshed), LWW, broken
// payloads rejected alone, batches capped by bytes, and the one-time
// catch-up of a register updated from a version that skipped photos.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/db/photo_sync.dart';
import 'package:dreampos/core/db/sync_tables.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/l10n/l10n.dart';
import 'package:dreampos/modules/m04_catalog/application/product_photo_store.dart';
import 'package:dreampos/modules/m04_catalog/application/product_photo_sync.dart';
import 'package:dreampos/modules/m22_data/data/conflict_text.dart';
import 'package:dreampos/modules/m22_data/data/sync_service.dart';
import 'package:dreampos/modules/m22_data/data/transport.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../../helpers.dart';
import '../../support/fake_sync_server.dart';
import '../../support/photo_fixture.dart';
import '../../support/png_fixture.dart';
import 'sync_harness.dart';

/// A register with the real photo store (a folder per register) and the
/// real [ProductPhotoSyncPort] (encoding inline instead of in an isolate).
class PhotoRegister {
  PhotoRegister(this.name, this.server, Directory root, {AppDatabase? db, bool oldVersion = false})
      : db = db ?? memoryDb(),
        dir = Directory(p.join(root.path, name, 'product_photos')) {
    container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(this.db),
      productPhotoDirProvider.overrideWithValue(() async => dir),
    ]);
    container.read(productPhotosProvider);
    dev = _device(oldVersion: oldVersion);
  }

  final String name;
  final FakeSyncServer server;
  final AppDatabase db;
  final Directory dir;
  late final ProviderContainer container;
  late SyncDevice dev;

  SyncDevice _device({required bool oldVersion}) => SyncDevice.create(server, name,
      db: db, photos: oldVersion ? null : ProductPhotoSyncPort(container.read, normalize: (b) async => normalizePhotoForSync(b)));

  /// «Обновление программы»: the same database, now with photo sync.
  void update() {
    dev.sync.dispose();
    dev = _device(oldVersion: false);
  }

  ProductPhotosNotifier get photos => container.read(productPhotosProvider.notifier);
  ProductPhotos get state => container.read(productPhotosProvider);
  ProductPhotoStore get store => container.read(productPhotoStoreProvider);

  Future<Uint8List?> bytesOf(String id) async => (await store.fileFor(id))?.readAsBytes();

  Future<void> close() async {
    dev.sync.dispose();
    container.dispose();
    await db.close();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeSyncServer server;
  late Directory tmp;
  final open = <PhotoRegister>[];

  setUp(() async {
    server = FakeSyncServer()..addUser(testEmail, testPassword);
    tmp = await Directory.systemTemp.createTemp('dreampos_photo_sync');
  });
  tearDown(() async {
    for (final r in open) {
      await r.close();
    }
    open.clear();
    if (await tmp.exists()) await tmp.delete(recursive: true);
  });

  PhotoRegister register(String name, {bool oldVersion = false}) {
    final r = PhotoRegister(name, server, tmp, oldVersion: oldVersion);
    open.add(r);
    return r;
  }

  /// A creates the store (owner first), the others join.
  Future<String> connect(PhotoRegister a, List<PhotoRegister> others) async {
    await a.dev.createOwner();
    await a.dev.signIn();
    final info = await a.dev.sync.createStoreAndUpload(name: 'Магазин', environment: StoreEnvironment.test);
    for (final o in others) {
      await o.dev.signIn();
      await o.dev.sync.joinStore(info.id);
    }
    return info.id;
  }

  Future<void> syncAll(List<PhotoRegister> rs) async {
    for (var round = 0; round < 2; round++) {
      for (final r in rs) {
        await r.dev.syncNow();
      }
    }
  }

  List<SyncChange> photoChanges(String storeId) =>
      [for (final c in server.changesOf(storeId)) if (c.entity == productPhotoEntity) c];

  test('a photo added on A appears on B: the JPEG of A byte for byte, the old image evicted', () async {
    final a = register('A'), b = register('B');
    await connect(a, [b]);
    final pid = (await a.dev.product('Чай', qty: 0)).id;
    await syncAll([a, b]);

    await a.photos.setPhoto(pid, makeTestPng(1000, 600));
    expect(p.extension((await a.store.fileFor(pid))!.path), '.png', reason: 'stored here as prepared (PNG)');
    expect(await a.dev.sync.pendingCount(), 1);
    final revisionBefore = b.state.revision;
    await syncAll([a, b]);

    final sent = normalizePhotoForSync((await a.bytesOf(pid))!);
    expect(sent.ext, 'jpg');
    expect(sent.bytes.length, lessThanOrEqualTo(SyncPhoto.targetBytes));
    expect((sent.width, sent.height), (400, 240));
    final onB = await b.store.fileFor(pid);
    expect(p.basename(onB!.path), '$pid.jpg');
    expect(await onB.readAsBytes(), sent.bytes);
    expect(b.state.imageOf(pid)!.file.path, onB.path, reason: 'tile shows it without a restart');
    expect(b.state.revision, greaterThan(revisionBefore));
    expect(await a.dev.sync.pendingCount(), 0);
    expect(await b.dev.sync.pendingCount(), 0, reason: 'a received photo is never sent back');
    expect(photoChanges(server.stores.single.id), hasLength(1));

    // Replace on A: B gets the new photo and drops the cached old image.
    final oldKey = b.state.photoOf(pid)!;
    final cache = PaintingBinding.instance.imageCache;
    cache.putIfAbsent(oldKey, () => OneFrameImageStreamCompleter(Completer<ImageInfo>().future));
    expect(cache.containsKey(oldKey), isTrue);
    await a.photos.setPhoto(pid, makeTestPng(300, 500, from: 0xEF4444, to: 0x7F1D1D));
    await syncAll([a, b]);
    final replaced = normalizePhotoForSync((await a.bytesOf(pid))!);
    expect(await b.bytesOf(pid), replaced.bytes);
    expect(replaced.bytes, isNot(sent.bytes));
    expect(cache.containsKey(oldKey), isFalse, reason: 'the old image is evicted');
    expect(b.state.photoOf(pid), isNot(oldKey), reason: 'a new image key: tiles reload');

    // Remove on A: gone on B too.
    await a.photos.removePhoto(pid);
    await syncAll([a, b]);
    expect(await b.store.fileFor(pid), isNull);
    expect(b.state.photoOf(pid), isNull);
    expect(photoChanges(server.stores.single.id).map((c) => c.op), [SyncOp.upsert, SyncOp.upsert, SyncOp.delete]);
    expect(await b.dev.sync.pendingCount(), 0);
  });

  test('a new product with its photo: the product is sent before the photo', () async {
    final a = register('A'), b = register('B');
    await connect(a, [b]);
    final pid = (await a.dev.product('Кофе', qty: 0)).id;
    await a.photos.setPhoto(pid, makeTestPng(50, 50));
    await a.dev.syncNow();
    final log = server.changesOf(server.stores.single.id);
    final product = log.indexWhere((c) => c.entity == 'products' && c.entityId == pid);
    final photo = log.indexWhere((c) => c.entity == productPhotoEntity && c.entityId == pid);
    expect(product, isNonNegative);
    expect(photo, greaterThan(product));
    await b.dev.syncNow();
    expect(await b.store.fileFor(pid), isNotNull);
  });

  test('concurrent edits: the later photo wins on every register (also over a removal)', () async {
    final a = register('A'), b = register('B');
    await connect(a, [b]);
    final pid = (await a.dev.product('Сахар', qty: 0)).id;
    await a.photos.setPhoto(pid, makeTestPng(40, 40));
    await syncAll([a, b]);

    // Offline: A replaces, then B replaces later.
    await a.photos.setPhoto(pid, makeTestPng(60, 30, from: 0x22C55E, to: 0x14532D));
    await Future<void>.delayed(const Duration(milliseconds: 30));
    await b.photos.setPhoto(pid, makeTestPng(30, 60, from: 0xF59E0B, to: 0x78350F));
    await syncAll([a, b]);
    final winner = normalizePhotoForSync(makeTestPng(30, 60, from: 0xF59E0B, to: 0x78350F)).bytes;
    expect(await a.bytesOf(pid), winner);
    expect(normalizePhotoForSync((await b.bytesOf(pid))!).bytes, winner);

    // Offline: B removes, then A sets a photo later: the photo stays.
    await b.photos.removePhoto(pid);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    await a.photos.setPhoto(pid, makeTestPng(20, 20, from: 0x8B5CF6, to: 0x4C1D95));
    await syncAll([a, b]);
    expect(await b.bytesOf(pid), normalizePhotoForSync((await a.bytesOf(pid))!).bytes);

    // And the other way round: a later removal wins over an earlier photo.
    await a.photos.setPhoto(pid, makeTestPng(25, 25));
    await Future<void>.delayed(const Duration(milliseconds: 30));
    await b.photos.removePhoto(pid);
    await syncAll([a, b]);
    expect(await a.store.fileFor(pid), isNull);
    expect(await b.store.fileFor(pid), isNull);
    for (final r in [a, b]) {
      expect(await r.dev.sync.pendingCount(), 0);
    }
  });

  test('a broken photo payload is rejected alone: the page, the cursor and the other photos go on', () async {
    final a = register('A'), b = register('B');
    final storeId = await connect(a, [b]);
    final ids = [for (final n in ['P1', 'P2', 'P3', 'P4', 'P5', 'OK']) (await a.dev.product(n, qty: 0)).id];
    await syncAll([a, b]);
    final good = normalizePhotoForSync(makeTestPng(80, 80));
    var v = DateTime.now().millisecondsSinceEpoch + 1000;
    void inject(String id, Map<String, Object?>? payload) => server.injectRaw(
        storeId,
        SyncChange(
            changeId: newId(),
            entity: productPhotoEntity,
            entityId: id,
            op: payload == null ? SyncOp.delete : SyncOp.upsert,
            version: v++,
            deviceId: 'hand-made',
            payload: payload));
    inject(ids[0], {'data': 'not base64 !!', 'ext': 'jpg', 'w': 10, 'h': 10});
    inject(ids[1], {'data': base64Encode(utf8.encode('just some text, no image')), 'ext': 'jpg', 'w': 10, 'h': 10});
    inject(ids[2], {'data': base64Encode(Uint8List(SyncPhoto.maxBytes + 1)), 'ext': 'jpg', 'w': 10, 'h': 10});
    inject(ids[3], {'data': base64Encode(makePngHeaderOnly(20000, 30000)), 'ext': 'png', 'w': 10, 'h': 10});
    inject(ids[4], {'data': base64Encode(good.bytes), 'ext': 'png', 'w': 10, 'h': 10}); // ext lies
    inject('../../escape', {'data': base64Encode(good.bytes), 'ext': 'jpg', 'w': 400, 'h': 400});
    inject(ids[5], good.toPayload());

    final report = await b.dev.syncNow();
    expect(report.rejected, 6);
    expect(await b.bytesOf(ids[5]), good.bytes, reason: 'the valid photo after the broken ones');
    for (final id in ids.take(5)) {
      expect(await b.store.fileFor(id), isNull);
    }
    expect(await b.dev.sync.pullCursor(), server.maxSeq, reason: 'never blocks the pull');
    final conflicts = await b.db.select(b.db.syncConflicts).get();
    final photoConflicts = [for (final c in conflicts) if (c.entity == productPhotoEntity) c];
    expect(photoConflicts, hasLength(6));
    expect(photoConflicts.every((c) => c.kind == SyncConflictKind.rejected), isTrue);
    final first = photoConflicts.firstWhere((c) => c.entityId == ids[0]);
    expect(SyncConflictPayload.decode(first.details)!.message, SyncConflictMessage.photoRejected);
    final l = L.current;
    expect(ConflictText.body(l, first), contains('«P1»'));
    expect(ConflictText.labelOf(l, first.kind, first.details), l.syncConflictKindPhoto);
    // The next sync is clean.
    expect((await b.dev.syncNow()).rejected, 0);
  });

  test('300 photos at once: push batches capped by bytes, each push under the cap, all arrive', () async {
    final portA = MemoryPhotoPort(), portB = MemoryPhotoPort();
    final a = SyncDevice.create(server, 'A', photos: portA);
    // B's pages: rows and photos alternate (product, its photo), so a page
    // of 100 carries ≈ 50 photos ≈ 7 MB; pages over 2 MB shrink.
    final b = SyncDevice.create(server, 'B', photos: portB, pullBatchSize: 100, pullPageBytes: 2 * 1024 * 1024);
    addTearDown(() async {
      await a.close();
      await b.close();
    });
    await a.createOwner();
    await a.signIn();
    final info = await a.sync.createStoreAndUpload(name: 'Магазин', environment: StoreEnvironment.test);
    await b.signIn();
    await b.sync.joinStore(info.id);

    const n = 300;
    final ids = <String>[];
    for (var i = 0; i < n; i++) {
      final id = newId();
      ids.add(id);
      await a.db.into(a.db.products).insert(ProductsCompanion.insert(id: id, name: 'Товар $i', price: 1000));
      portA.photos[id] = syncJpeg(100 * 1024, seed: i);
      await a.db.recordPhotoChange(id, removed: false);
    }
    final pushesBefore = server.pushBytes.length;
    await a.syncNow();
    final pushes = server.pushBytes.sublist(pushesBefore);
    expect(pushes.length, greaterThanOrEqualTo(8), reason: '≈ 40 MB of base64 in batches of ≤ 4 MB');
    for (final bytes in pushes) {
      expect(bytes, lessThan(4 * 1024 * 1024 + 200 * 1024), reason: 'cap + at most one photo over it');
    }
    expect(photoChanges(info.id), hasLength(n));
    expect(await a.sync.pendingCount(), 0);

    final pullsBefore = server.pullMaxes.length;
    await b.syncNow();
    expect(portB.photos.keys.toSet(), ids.toSet());
    expect(portB.photos[ids[123]]!.bytes, portA.photos[ids[123]]!.bytes);
    final maxes = server.pullMaxes.sublist(pullsBefore);
    expect(maxes.first, 100);
    expect(maxes.skip(1).any((m) => m < 100), isTrue,
        reason: 'a page over pullPageBytes makes the next page smaller: $maxes');
  });

  test('one photo that can never be sent does not block the queue; one locked for now waits', () async {
    final portA = MemoryPhotoPort(), portB = MemoryPhotoPort();
    final a = SyncDevice.create(server, 'A', photos: portA);
    final b = SyncDevice.create(server, 'B', photos: portB);
    addTearDown(() async {
      await a.close();
      await b.close();
    });
    await a.createOwner();
    await a.signIn();
    final info = await a.sync.createStoreAndUpload(name: 'Магазин', environment: StoreEnvironment.test);
    await b.signIn();
    await b.sync.joinStore(info.id);
    final broken = (await a.product('Битое фото', qty: 0)).id;
    final locked = (await a.product('Занятый файл', qty: 0)).id;
    final fine = (await a.product('Хорошее фото', qty: 0)).id;
    for (final id in [broken, locked, fine]) {
      portA.photos[id] = syncJpeg(20 * 1024, seed: id.hashCode);
      await a.db.recordPhotoChange(id, removed: false);
    }
    portA.unusable.add(broken);
    portA.failing.add(locked);

    await a.syncNow();
    expect({for (final c in photoChanges(info.id)) c.entityId}, {fine});
    expect(await a.sync.pendingCount(), 1, reason: 'the locked photo waits for the next sync');
    final conflict = (await a.db.select(a.db.syncConflicts).get()).single;
    expect(conflict.entityId, broken);
    expect(SyncConflictPayload.decode(conflict.details)!.message, SyncConflictMessage.photoNotSent);
    expect(ConflictText.body(L.current, conflict), contains('«Битое фото»'));
    expect(await a.db.select(a.db.notifications).get(), isNotEmpty);

    portA.failing.clear();
    await a.syncNow();
    expect({for (final c in photoChanges(info.id)) c.entityId}, {fine, locked});
    expect(await a.sync.pendingCount(), 0);
    await b.syncNow();
    expect(portB.photos.keys.toSet(), {fine, locked});
  });

  test('photos follow the product: none of a deleted product is uploaded, an archived one keeps its photo', () async {
    final a = register('A'), b = register('B');
    final storeId = await connect(a, [b]);
    final gone = (await a.dev.product('Удалённый', qty: 0)).id;
    final archived = (await a.dev.product('В архиве', qty: 0)).id;
    await a.photos.setPhoto(gone, makeTestPng(30, 30));
    await a.photos.setPhoto(archived, makeTestPng(30, 30));
    final now = DateTime.now();
    await (a.db.update(a.db.products)..where((t) => t.id.equals(gone)))
        .write(ProductsCompanion(deletedAt: Value(now), isActive: const Value(false), updatedAt: Value(now)));
    await (a.db.update(a.db.products)..where((t) => t.id.equals(archived)))
        .write(ProductsCompanion(isActive: const Value(false), updatedAt: Value(now)));
    await syncAll([a, b]);
    expect({for (final c in photoChanges(storeId)) c.entityId}, {archived});
    expect(await b.store.fileFor(archived), isNotNull);
    expect(await b.store.fileFor(gone), isNull);
    expect(await a.dev.sync.pendingCount(), 0, reason: 'the orphan entry is dropped, not retried');
    // A photo set on a product that is already deleted is not even queued.
    await a.photos.setPhoto(gone, makeTestPng(32, 32));
    expect(await a.dev.sync.pendingCount(), 0);
  });

  test('a register that joins later gets every photo with its first (full) pull, no catch-up query', () async {
    final a = register('A'), b = register('B');
    await connect(a, [b]);
    final pid = (await a.dev.product('Мука', qty: 0)).id;
    await a.photos.setPhoto(pid, makeTestPng(120, 90));
    await syncAll([a, b]);
    final c = register('C');
    await c.dev.signIn();
    await c.dev.sync.joinStore(server.stores.single.id);
    expect(await c.bytesOf(pid), normalizePhotoForSync((await a.bytesOf(pid))!).bytes);
    expect(c.state.photoOf(pid), isNotNull);
    expect(server.entityQueries, 0);
    await c.dev.syncNow();
    expect(server.entityQueries, 0);
  });

  test('a register updated from a version without photo sync catches up once, then queues its own photos', () async {
    final a = register('A'), b = register('B', oldVersion: true);
    final storeId = await connect(a, [b]);
    final names = ['Чай', 'Кофе', 'Сахар', 'Соль', 'Мёд'];
    final ids = [for (final n in names) (await a.dev.product(n, qty: 0)).id];
    final bOwn = (await a.dev.product('Только на B', qty: 0)).id;
    await syncAll([a, b]);
    // B (old version) had photos of its own, never sent: one for a product
    // the store has a photo of, one the store has none of.
    await b.store.save(ids[0], makeTestPng(70, 70, from: 0x000000, to: 0x333333));
    await b.store.save(bOwn, makeTestPng(90, 50, from: 0x0EA5E9, to: 0x0C4A6E));

    for (final id in ids) {
      await a.photos.setPhoto(id, makeTestPng(100, 100, from: id.hashCode & 0xFFFFFF));
    }
    await a.photos.setPhoto(ids[1], makeTestPng(150, 80, from: 0x10B981)); // replaced
    await a.photos.removePhoto(ids[2]); // removed
    await syncAll([a, b]);
    expect(await b.dev.sync.pullCursor(), server.maxSeq, reason: 'the old version moved past the photos');
    expect(await b.store.fileFor(ids[3]), isNull, reason: 'and skipped them');

    b.update();
    expect(server.entityQueries, 0);
    await b.dev.syncNow();
    final queries = server.entityQueries;
    expect(queries, greaterThan(0));
    for (final i in [0, 1, 3, 4]) {
      expect(await b.bytesOf(ids[i]), normalizePhotoForSync((await a.bytesOf(ids[i]))!).bytes, reason: names[i]);
    }
    expect(await b.store.fileFor(ids[2]), isNull, reason: 'the newest change of a removed photo is the removal');
    expect(b.state.photoOf(ids[3]), isNotNull);
    // B's own photo the store did not have went up; A has it now.
    await a.dev.syncNow();
    expect(await a.bytesOf(bOwn), normalizePhotoForSync((await b.bytesOf(bOwn))!).bytes);
    expect({for (final c in photoChanges(storeId)) if (c.entityId == ids[0]) c.deviceId}, {await a.dev.sync.deviceId()},
        reason: 'the store\'s photo won over the never-sent one');

    // Once: later syncs and restarts do not query again.
    await b.dev.syncNow();
    b.update();
    await b.dev.syncNow();
    expect(server.entityQueries, queries);
    expect(await b.db.customSelect("SELECT value FROM sync_state WHERE key = 'photo_catch_up'").getSingle(),
        isA<QueryRow>().having((r) => r.read<String>('value'), 'value', '1'));
  });

  test('the catch-up pages through the log (more than one page) and applies the newest per product', () async {
    final portA = MemoryPhotoPort(), portB = MemoryPhotoPort();
    final a = SyncDevice.create(server, 'A', photos: portA);
    final dbB = memoryDb();
    var b = SyncDevice.create(server, 'B', db: dbB);
    addTearDown(() async {
      await a.close();
      await b.close();
    });
    await a.createOwner();
    await a.signIn();
    final info = await a.sync.createStoreAndUpload(name: 'Магазин', environment: StoreEnvironment.test);
    await b.signIn();
    await b.sync.joinStore(info.id);
    final ids = <String>[];
    for (var i = 0; i < 70; i++) {
      final id = newId();
      ids.add(id);
      await a.db.into(a.db.products).insert(ProductsCompanion.insert(id: id, name: 'Товар $i', price: 100));
      portA.photos[id] = syncJpeg(2000, seed: i);
      await a.db.recordPhotoChange(id, removed: false);
    }
    await a.syncNow();
    for (var i = 0; i < 70; i += 7) {
      portA.photos[ids[i]] = syncJpeg(2100, seed: 1000 + i);
      await a.db.recordPhotoChange(ids[i], removed: false);
    }
    await a.syncNow();
    await b.syncNow(); // old version: skips 80 photo changes
    expect(portB.photos, isEmpty);

    b.sync.dispose();
    b = SyncDevice(b.name, dbB, server, photos: portB);
    await b.syncNow();
    expect(server.entityQueries, 80 ~/ SyncService.photoCatchUpPage + 1,
        reason: '80 changes in pages of ${SyncService.photoCatchUpPage} (the last full page is followed by an empty one)');
    expect(portB.photos.keys.toSet(), ids.toSet());
    for (final id in ids) {
      expect(portB.photos[id]!.bytes, portA.photos[id]!.bytes);
    }
  });
}
