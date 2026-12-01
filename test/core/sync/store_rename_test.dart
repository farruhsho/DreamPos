// R5a «если я переименую магазин»: the name is the synced setting
// `store_name`, so every register gets it through the change log; after a
// sync the engine also renames the cloud store document (platform console,
// «Подключиться к существующему» lists), the renaming account's store index
// entry and each register's `sync_state.store_name` (Settings →
// Синхронизация «Магазин»). A cloud that refuses the rename (rules older
// than R5a) is never a sync error and is retried later. FakeSyncServer only.
import 'package:dreampos/modules/m22_data/data/sync_service.dart';
import 'package:dreampos/modules/m22_data/data/transport.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_sync_server.dart';
import 'sync_harness.dart';

Future<String?> _state(SyncDevice d, String key) async {
  final r = await (d.db.select(d.db.syncState)..where((s) => s.key.equals(key))).getSingleOrNull();
  return r?.value;
}

void main() {
  test('a rename on one register reaches the others, the cloud store and every status', () async {
    final devices = await cluster(2);
    final [a, b] = devices;
    final server = a.server;
    final store = server.stores.single;
    expect(store.name, 'Магазин');
    expect(store.renames, 0, reason: 'no store_name setting yet: nothing to rename');

    await a.db.setSetting('store_name', 'Лавка у дома');
    await a.syncNow();
    expect(store.name, 'Лавка у дома');
    expect(store.indexNames[server.userIdOf(testEmail)], 'Лавка у дома');
    expect(await _state(a, SyncKeys.storeName), 'Лавка у дома');
    expect(a.sync.status.storeName, 'Лавка у дома');

    await b.syncNow();
    expect(await b.db.getSetting('store_name'), 'Лавка у дома');
    expect(await _state(b, SyncKeys.storeName), 'Лавка у дома');
    expect(b.sync.status.storeName, 'Лавка у дома');

    // Converged: later syncs write nothing more.
    final renames = store.renames;
    await syncAll(devices);
    expect(store.renames, renames);
    expect((await b.sync.listStores()).single.name, 'Лавка у дома', reason: '«Подключиться» list');
    for (final d in devices) {
      await d.close();
    }
  });

  test('rules older than R5a refuse the rename: sync still succeeds, retried later or for a new name', () async {
    final devices = await cluster(1);
    final a = devices.single;
    final server = a.server;
    final store = server.stores.single;
    server.refuseRename = true;
    await a.db.setSetting('store_name', 'Новое имя');
    final report = await a.syncNow();
    expect(report, isNotNull);
    expect(a.sync.status.lastError, isNull, reason: 'not a sync error');
    expect(store.name, 'Магазин');
    expect(await _state(a, SyncKeys.storeName), 'Магазин', reason: 'only after the cloud accepted it');
    expect(await _state(a, SyncKeys.storeRenameFailed), endsWith('|Новое имя'));

    // The rules are deployed: the next try waits for the retry interval…
    server.refuseRename = false;
    await a.syncNow();
    expect(store.name, 'Магазин');
    // …unless the name changes again.
    await a.db.setSetting('store_name', 'Ещё новее');
    await a.syncNow();
    expect(store.name, 'Ещё новее');
    expect(await _state(a, SyncKeys.storeRenameFailed), isNull);
    expect(await _state(a, SyncKeys.storeName), 'Ещё новее');

    // An old failure mark past the interval is retried.
    server.refuseRename = true;
    await a.db.setSetting('store_name', 'Через 6 часов');
    await a.syncNow();
    server.refuseRename = false;
    final old = DateTime.now().subtract(SyncService.storeRenameRetry + const Duration(minutes: 1));
    await a.db.customStatement('UPDATE sync_state SET value = ? WHERE key = ?',
        ['${old.millisecondsSinceEpoch}|Через 6 часов', SyncKeys.storeRenameFailed]);
    await a.syncNow();
    expect(store.name, 'Через 6 часов');
    await a.close();
  });

  test('a blank or too long name is never sent', () async {
    final devices = await cluster(1);
    final a = devices.single;
    final store = a.server.stores.single;
    await a.db.setSetting('store_name', '   ');
    await a.syncNow();
    await a.db.setSetting('store_name', 'x' * 201);
    await a.syncNow();
    expect(store.renames, 0);
    expect(store.name, 'Магазин');
    await a.close();
  });

  test('a blocked store keeps its name (the rename is refused, sync reports the block)', () async {
    final devices = await cluster(1);
    final a = devices.single;
    final server = a.server;
    final store = server.stores.single;
    server.blockStore(store.id);
    await a.db.setSetting('store_name', 'Пока заблокирован');
    await expectLater(a.syncNow(), throwsA(isA<Object>()));
    expect(store.name, 'Магазин');
    server.blockStore(store.id, blocked: false);
    await a.syncNow();
    expect(store.name, 'Пока заблокирован');
    await a.close();
  });

  test('FakeSyncServer: only members rename', () async {
    final server = FakeSyncServer()
      ..addUser(testEmail, testPassword)
      ..addUser('other@example.test', 'pw-other');
    final st = server.seedStore('Чужой', StoreEnvironment.test, ownerEmail: testEmail);
    final other = server.client();
    await other.signIn(email: 'other@example.test', password: 'pw-other');
    await expectLater(other.renameStore(st.id, 'Взлом'), throwsA(isA<SyncException>()));
    expect(st.name, 'Чужой');
  });
  test('only a rename after connecting counts: the cloud name typed at creation, a join and a 1.0 register are kept',
      () async {
    final server = FakeSyncServer()..addUser(testEmail, testPassword);
    final a = SyncDevice.create(server, 'A');
    await a.createOwner();
    await a.db.setSetting('store_name', 'Название на чеке');
    await a.signIn();
    await a.sync.createStoreAndUpload(name: 'Имя в облаке', environment: StoreEnvironment.test);
    final store = server.stores.single;
    await a.syncNow();
    expect(store.name, 'Имя в облаке', reason: 'the setting at connect is the baseline, not a rename');

    final b = SyncDevice.create(server, 'B');
    await b.signIn();
    await b.sync.joinStore(store.id);
    await b.syncNow();
    expect(store.renames, 0, reason: 'the pulled setting of a join is not a rename');
    expect(await _state(b, SyncKeys.storeNameBase), 'Название на чеке');

    // A register connected by 1.0 has no baseline: the first sync takes it.
    await a.db.customStatement('DELETE FROM sync_state WHERE key = ?', [SyncKeys.storeNameBase]);
    await a.syncNow();
    expect(store.renames, 0);
    expect(await _state(a, SyncKeys.storeNameBase), 'Название на чеке');

    // A real rename now propagates.
    await a.db.setSetting('store_name', 'Новое имя');
    await a.syncNow();
    expect(store.name, 'Новое имя');
    await b.syncNow();
    expect(b.sync.status.storeName, 'Новое имя');
    await a.close();
    await b.close();
  });
}
