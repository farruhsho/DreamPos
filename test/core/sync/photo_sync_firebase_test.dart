// Product photos over the real FirebaseTransport and the Firestore REST
// emulator (test/support/firestore_emulator.dart: rules mirror, 10 MiB
// request / 1 MiB document limits, single-field index model): photo
// commits stay under the byte cap, the catch-up query is allowed by the
// rules and needs no composite index, and a register updated from a
// version that skipped photos catches up once.
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/db/photo_sync.dart';
import 'package:dreampos/core/db/sync_tables.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/modules/m03_access/domain/auth_service.dart';
import 'package:dreampos/modules/m22_data/data/firebase_transport.dart';
import 'package:dreampos/modules/m22_data/data/sync_service.dart';
import 'package:dreampos/modules/m22_data/data/transport.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import '../../helpers.dart';
import '../../support/firestore_emulator.dart';
import '../../support/photo_fixture.dart';

const _endpoint = SyncEndpoint(projectId: emuProject, apiKey: emuApiKey);
const _email = 'owner@example.test';
const _password = 'secret-pw';

FirebaseTransport _transport(http.Client client, [SyncEndpoint endpoint = _endpoint]) =>
    FirebaseTransport(endpoint, client: client, retryDelay: (_) => const Duration(milliseconds: 1));

SyncChange _photoChange(String id, SyncPhoto photo, String deviceId, int version) => SyncChange(
      changeId: newId(),
      entity: productPhotoEntity,
      entityId: id,
      op: SyncOp.upsert,
      version: version,
      deviceId: deviceId,
      payload: photo.toPayload(),
    );

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late FirestoreEmulator emu;
  final closers = <Future<void> Function()>[];

  setUp(() => emu = FirestoreEmulator()..addUser(_email, _password));
  tearDown(() async {
    for (final c in closers.reversed) {
      await c();
    }
    closers.clear();
  });

  SyncService engine(AppDatabase db, SyncPhotoPort? photos, {String name = 'Касса'}) {
    final s = SyncService(db,
        transportFactory: (e) => _transport(emu.client, e), deviceName: name, photos: photos);
    closers.add(() async => s.dispose());
    return s;
  }

  AppDatabase database() {
    final db = memoryDb();
    closers.add(db.close);
    return db;
  }

  /// A creates the store, B joins (B without photo support = a register of
  /// a version before photo sync).
  Future<(SyncService, SyncService, String)> pair(AppDatabase dbA, AppDatabase dbB, SyncPhotoPort portA,
      SyncPhotoPort? portB) async {
    await AuthService(dbA).createUser(name: 'Владелец', role: Role.owner, pin: '2580');
    final a = engine(dbA, portA, name: 'Касса A');
    await a.signIn(endpoint: _endpoint, email: _email, password: _password);
    final info = await a.createStoreAndUpload(name: 'Магазин', environment: StoreEnvironment.test);
    final b = engine(dbB, portB, name: 'Касса B');
    await b.signIn(endpoint: _endpoint, email: _email, password: _password);
    await b.joinStore(info.id);
    return (a, b, info.id);
  }

  Future<List<String>> addPhotos(AppDatabase db, MemoryPhotoPort port, int n, {int size = 100 * 1024}) async {
    final ids = <String>[];
    for (var i = 0; i < n; i++) {
      final id = newId();
      ids.add(id);
      await db.into(db.products).insert(ProductsCompanion.insert(id: id, name: 'Товар $i', price: 1000));
      port.photos[id] = syncJpeg(size, seed: i);
      await db.recordPhotoChange(id, removed: false);
    }
    return ids;
  }

  test('300 photos: every commit stays under the byte cap and Firestore\'s limits; B gets them all', () async {
    final dbA = database(), dbB = database();
    final portA = MemoryPhotoPort(), portB = MemoryPhotoPort();
    final (a, b, storeId) = await pair(dbA, dbB, portA, portB);
    final ids = await addPhotos(dbA, portA, 300);

    final commitsBefore = emu.commitBytes.length;
    await a.syncNow();
    final commits = emu.commitBytes.sublist(commitsBefore);
    expect(commits.length, greaterThanOrEqualTo(8), reason: '≈ 40 MB of photos');
    for (final bytes in commits) {
      expect(bytes, lessThan(FirebaseTransport.maxCommitBytes + 300 * 1024), reason: 'one commit: $bytes bytes');
      expect(bytes, lessThan(emu.maxRequestBytes));
    }
    final photoDocs = [
      for (final id in emu.docIds('stores/$storeId/changes'))
        if (emu.fields('stores/$storeId/changes/$id')['entity'] == productPhotoEntity) id,
    ];
    expect(photoDocs, hasLength(300));

    await b.syncNow();
    expect(portB.photos.keys.toSet(), ids.toSet());
    expect(portB.photos[ids.last]!.bytes, portA.photos[ids.last]!.bytes);
    expect(await a.pendingCount(), 0);
    expect(await b.pendingCount(), 0);
  });

  test('the transport splits one big push by bytes even without the engine cap', () async {
    final t = _transport(emu.client);
    await t.signIn(email: _email, password: _password);
    final store = await t.createStore(name: 'М', environment: StoreEnvironment.test);
    const device = 'device-1';
    await t.registerDevice(storeId: store.id, deviceId: device, name: 'A');
    final changes = [
      for (var i = 0; i < 120; i++) _photoChange(newId(), syncJpeg(100 * 1024, seed: i), device, 1000 + i),
    ];
    final chunks = FirebaseTransport.commitChunks(changes);
    expect(chunks.length, greaterThanOrEqualTo(4));
    expect(chunks.expand((c) => c).toList(), changes, reason: 'in order, nothing lost');
    for (final c in chunks) {
      final bytes = c.fold<int>(0, (s, x) => s + FirebaseTransport.payloadBytes(x));
      expect(bytes, lessThanOrEqualTo(FirebaseTransport.maxCommitBytes));
    }
    final before = emu.commitBytes.length;
    final r = await t.push(storeId: store.id, deviceId: device, changes: changes);
    expect(r.accepted, 120);
    expect(emu.commitBytes.length - before, chunks.length);
    expect(emu.changeSeqs(store.id), [for (var i = 1; i <= 120; i++) i]);
    // Small rows still go 398 to a commit.
    expect(FirebaseTransport.commitChunks([for (final c in changes) SyncChange(
      changeId: c.changeId, entity: 'products', entityId: c.entityId, op: SyncOp.delete, version: 1, deviceId: device)]),
        hasLength(1));
  });

  test('the emulator refuses what Firestore refuses: a document over 1 MiB, a query needing an index', () async {
    final t = _transport(emu.client);
    await t.signIn(email: _email, password: _password);
    final store = await t.createStore(name: 'М', environment: StoreEnvironment.test);
    const device = 'device-1';
    await t.registerDevice(storeId: store.id, deviceId: device, name: 'A');
    final huge = SyncChange(
        changeId: newId(),
        entity: productPhotoEntity,
        entityId: 'p1',
        op: SyncOp.upsert,
        version: 1,
        deviceId: device,
        payload: {'data': 'A' * (1100 * 1024), 'ext': 'jpg', 'w': 1, 'h': 1});
    await expectLater(t.push(storeId: store.id, deviceId: device, changes: [huge]), throwsA(isA<SyncException>()));
    expect(emu.changeSeqs(store.id), isEmpty);

    // Ordering the photo changes by seq would need a composite index
    // (entity + seq): Firestore refuses it, so the catch-up orders by
    // document id instead.
    Future<int> query(Map<String, Object?> q) async {
      final token = jsonDecode((await emu.client.post(
              Uri.parse('https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=$emuApiKey'),
              body: jsonEncode({'email': _email, 'password': _password, 'returnSecureToken': true})))
          .body)['idToken'] as String;
      final r = await emu.client.post(
          Uri.parse('https://firestore.googleapis.com/v1/$emuRoot/stores/${store.id}:runQuery'),
          headers: {'Authorization': 'Bearer $token'},
          body: jsonEncode({'structuredQuery': q}));
      return r.statusCode;
    }

    Map<String, Object?> entityFilter() => {
          'fieldFilter': {
            'field': {'fieldPath': 'entity'},
            'op': 'EQUAL',
            'value': {'stringValue': productPhotoEntity},
          },
        };
    final from = [
      {'collectionId': 'changes'},
    ];
    expect(
        await query({
          'from': from,
          'where': entityFilter(),
          'orderBy': [
            {
              'field': {'fieldPath': 'seq'},
            },
          ],
        }),
        400);
    expect(
        await query({
          'from': from,
          'where': entityFilter(),
          'orderBy': [
            {
              'field': {'fieldPath': '__name__'},
            },
          ],
          'limit': 5,
        }),
        200);
    expect(
        await query({
          'from': from,
          'where': {
            'fieldFilter': {
              'field': {'fieldPath': 'payload'},
              'op': 'EQUAL',
              'value': {'nullValue': null},
            },
          },
        }),
        400,
        reason: 'payload is exempt from indexing');
  });

  test('catch-up query: members read it page by page, strangers are refused', () async {
    final t = _transport(emu.client);
    await t.signIn(email: _email, password: _password);
    final store = await t.createStore(name: 'М', environment: StoreEnvironment.test);
    const device = 'device-1';
    await t.registerDevice(storeId: store.id, deviceId: device, name: 'A');
    final photos = [for (var i = 0; i < 7; i++) _photoChange('p$i', syncJpeg(3000, seed: i), device, 100 + i)];
    final rows = [
      for (var i = 0; i < 5; i++)
        SyncChange(
            changeId: newId(),
            entity: 'products',
            entityId: 'p$i',
            op: SyncOp.upsert,
            version: 50 + i,
            deviceId: device,
            payload: {'name': 'Товар $i'}),
    ];
    await t.push(storeId: store.id, deviceId: device, changes: [...rows, ...photos]);

    final got = <SyncChange>[];
    String? after;
    var pages = 0;
    do {
      final page = await t.changesOfEntity(store.id, productPhotoEntity, after: after, max: 3);
      got.addAll(page.changes);
      after = page.next;
      pages++;
    } while (after != null);
    expect(pages, 3);
    expect(got.map((c) => c.changeId).toSet(), photos.map((c) => c.changeId).toSet());
    expect(got.every((c) => c.entity == productPhotoEntity), isTrue);
    final sent = photos.firstWhere((c) => c.entityId == 'p3');
    final read = got.firstWhere((c) => c.entityId == 'p3');
    expect(SyncPhoto.fromPayload(read.payload).bytes, SyncPhoto.fromPayload(sent.payload).bytes);
    expect(read.version, sent.version);
    expect(read.seq, isNotNull);

    emu.addUser('stranger@example.test', 'pw-stranger');
    final s = _transport(emu.client);
    await s.signIn(email: 'stranger@example.test', password: 'pw-stranger');
    await expectLater(s.changesOfEntity(store.id, productPhotoEntity),
        throwsA(isA<SyncException>().having((e) => e.kind, 'kind', SyncErrorKind.forbidden)));
  });

  test('a register of a version without photo sync catches up once after its update (over Firestore)', () async {
    final dbA = database(), dbB = database();
    final portA = MemoryPhotoPort(), portB = MemoryPhotoPort();
    final (a, oldB, storeId) = await pair(dbA, dbB, portA, null);
    final ids = await addPhotos(dbA, portA, 60, size: 4000);
    await a.syncNow();
    portA.photos[ids[5]] = syncJpeg(4100, seed: 999);
    await dbA.recordPhotoChange(ids[5], removed: false);
    portA.photos.remove(ids[6]);
    await dbA.recordPhotoChange(ids[6], removed: true);
    await a.syncNow();
    await oldB.syncNow();
    expect(await oldB.pullCursor(), emu.changeSeqs(storeId).last, reason: 'past the photo changes');
    oldB.dispose();

    final b = engine(dbB, portB, name: 'Касса B');
    final queriesBefore = emu.queries.length;
    await b.syncNow();
    final entityQueries = [
      for (final q in emu.queries.skip(queriesBefore))
        if (jsonEncode(q['where']).contains('"entity"')) q,
    ];
    expect(entityQueries, hasLength(62 ~/ SyncService.photoCatchUpPage + 1),
        reason: '62 changes in pages of ${SyncService.photoCatchUpPage}');
    expect(portB.photos.keys.toSet(), {...ids}..remove(ids[6]));
    expect(portB.photos[ids[5]]!.bytes, portA.photos[ids[5]]!.bytes, reason: 'the newest of a replaced photo');

    final n = emu.queries.length;
    await b.syncNow();
    expect([for (final q in emu.queries.skip(n)) if (jsonEncode(q['where']).contains('"entity"')) q], isEmpty);
  });
}
