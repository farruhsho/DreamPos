// R5a store rename against the in-memory Firestore emulator that mirrors
// firebase/firestore.rules: a member renames the store (name only) and its
// own store index entry; strangers, other fields, blocked stores / accounts,
// removed members and foreign index entries are refused; nothing about the
// counters / admin fields / environment changes for older clients; the
// platform console shows the new name. No real server.
import 'dart:convert';

import 'package:dreampos/core/platform/platform_api.dart';
import 'package:dreampos/modules/m22_data/data/firebase_transport.dart';
import 'package:dreampos/modules/m22_data/data/transport.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/firestore_emulator.dart';

const _endpoint = SyncEndpoint(projectId: emuProject, apiKey: emuApiKey);
const _fsBase = 'https://firestore.googleapis.com/v1/$emuRoot';
const _code = 'unit-test-owner-code-rename-01';
const _owner = 'owner@example.test';
const _member = 'member@example.test';
const _member2 = 'member2@example.test';
const _stranger = 'stranger@example.test';
const _pw = 'pw-test-only';

FirebaseTransport _transport(FirestoreEmulator emu) =>
    FirebaseTransport(_endpoint, client: emu.client, retryDelay: (_) => const Duration(milliseconds: 1));

PlatformApi _api(FirestoreEmulator emu) =>
    PlatformApi(_endpoint, client: emu.client, retryDelay: (_) => const Duration(milliseconds: 1));

Future<int> _rawCommit(FirestoreEmulator emu, SyncSession session, List<Map<String, Object?>> writes) async {
  final r = await emu.client.post(Uri.parse('$_fsBase:commit'),
      headers: {'Authorization': 'Bearer ${session.accessToken}'}, body: jsonEncode({'writes': writes}));
  return r.statusCode;
}

Map<String, Object?> _patch(String path, Map<String, Object?> fields) => {
      'update': {
        'name': '$emuRoot/$path',
        'fields': {for (final e in fields.entries) e.key: FirebaseTransport.encodeValue(e.value)},
      },
      'updateMask': {'fieldPaths': fields.keys.toList()},
    };

class _World {
  _World() {
    for (final e in [_owner, _member, _member2, _stranger]) {
      emu.addUser(e, _pw);
    }
    emu.ownerCodeHash = sha256Hex(_code);
  }

  final emu = FirestoreEmulator();
  late PlatformApi owner;
  late FirebaseTransport member, member2, stranger;
  late StoreInfo store;

  String uid(String email) => emu.uidOf(email);
  Map<String, Object?> storeDoc() => emu.fields('stores/${store.id}');

  Future<FirebaseTransport> _register(String email) async {
    final t = _transport(emu);
    await t.signIn(email: email, password: _pw);
    await t.touchProfile();
    return t;
  }

  Future<void> setUp() async {
    owner = _api(emu);
    await owner.signIn(email: _owner, password: _pw);
    await owner.touchProfile();
    await owner.claimPlatform(_code);
    member = await _register(_member);
    member2 = await _register(_member2);
    stranger = await _register(_stranger);
    store = await member.createStore(name: 'Магазин', environment: StoreEnvironment.test);
    await member.registerDevice(storeId: store.id, deviceId: 'dev-a', name: 'Касса A');
    await owner.addMember(store.id, uid(_member2));
  }
}

void main() {
  test('a member renames the store and its own index entry; others see the new name', () async {
    final w = _World();
    await w.setUp();
    await w.member.renameStore(w.store.id, '  Лавка у дома ');
    expect(w.storeDoc()['name'], 'Лавка у дома');
    expect(w.emu.fields('users/${w.uid(_member)}/stores/${w.store.id}')['name'], 'Лавка у дома');
    expect(w.storeDoc()['environment'], 'test');
    expect((await w.member.storeInfo(w.store.id)).name, 'Лавка у дома');
    expect((await w.member2.listStores()).single.name, 'Лавка у дома', reason: 'from the store document');

    // A second member (added by the console, index entry made by the admin) renames too.
    await w.member2.renameStore(w.store.id, 'Лавка 2');
    expect(w.storeDoc()['name'], 'Лавка 2');
    expect(w.emu.fields('users/${w.uid(_member2)}/stores/${w.store.id}')['name'], 'Лавка 2');

    // The console reads the store's name, not the (stale) index of the other member.
    expect(w.emu.fields('users/${w.uid(_member)}/stores/${w.store.id}')['name'], 'Лавка у дома');
    final m = await w.owner.profileStores(w.uid(_member));
    expect(m.single.storeName, 'Лавка 2');
    expect((await w.owner.storeDetail(w.store.id)).store.name, 'Лавка 2');
  });

  test('refused: strangers, other fields, bad names, foreign index entries, environment', () async {
    final w = _World();
    await w.setUp();
    final id = w.store.id;
    await expectLater(w.stranger.renameStore(id, 'Взлом'), throwsA(isA<SyncException>()));
    final s = w.stranger.session!;
    expect(await _rawCommit(w.emu, s, [_patch('stores/$id', {'name': 'Взлом'})]), 403);

    final m = w.member.session!;
    expect(await _rawCommit(w.emu, m, [_patch('stores/$id', {'name': 'X', 'plan': 'Pro'})]), 403);
    expect(await _rawCommit(w.emu, m, [_patch('stores/$id', {'name': 'X', 'environment': 'production'})]), 403);
    expect(await _rawCommit(w.emu, m, [_patch('stores/$id', {'name': ''})]), 403);
    expect(await _rawCommit(w.emu, m, [_patch('stores/$id', {'name': 'x' * 201})]), 403);
    expect(await _rawCommit(w.emu, m, [_patch('stores/$id', {'name': 5})]), 403);
    // Index: only its own entry, only the name.
    expect(await _rawCommit(w.emu, m, [_patch('users/${w.uid(_member2)}/stores/$id', {'name': 'X'})]), 403);
    expect(await _rawCommit(w.emu, m, [_patch('users/${w.uid(_member)}/stores/$id', {'environment': 'production'})]),
        403);
    expect(await _rawCommit(w.emu, m, [_patch('users/${w.uid(_member)}/stores/$id', {'name': ''})]), 403);
    // A stranger cannot rename its own (forged) index entry of a store it is not in.
    expect(await _rawCommit(w.emu, s, [_patch('users/${w.uid(_stranger)}/stores/$id', {'name': 'X'})]), 403);
    // Nothing changed; the 1.0 register branch (counters) still works as before.
    expect(w.storeDoc()['name'], 'Магазин');
    expect(await _rawCommit(w.emu, m, [_patch('stores/$id', {'hasData': true})]), 200);
    expect(await _rawCommit(w.emu, m, [_patch('stores/$id', {'plan': 'Pro'})]), 403, reason: 'admin field');
  });

  test('blocked store, blocked account and removed member cannot rename', () async {
    final w = _World();
    await w.setUp();
    final id = w.store.id;
    await w.owner.setStoreBlocked(id, blocked: true, reason: 'Проверка');
    await expectLater(w.member.renameStore(id, 'Пока заблокирован'), throwsA(isA<SyncException>()));
    await w.owner.setStoreBlocked(id, blocked: false, reason: 'Готово');

    await w.owner.setProfileBlocked(w.uid(_member), blocked: true, reason: 'Проверка');
    await expectLater(w.member.renameStore(id, 'Аккаунт заблокирован'), throwsA(isA<SyncException>()));
    await w.owner.setProfileBlocked(w.uid(_member), blocked: false, reason: 'Готово');

    await w.owner.removeMember(id, w.uid(_member2), reason: 'Уволен');
    await expectLater(w.member2.renameStore(id, 'Бывший'), throwsA(isA<SyncException>()));
    final m2 = w.member2.session!;
    expect(await _rawCommit(w.emu, m2, [_patch('users/${w.uid(_member2)}/stores/$id', {'name': 'Бывший'})]), 403);
    expect(w.storeDoc()['name'], 'Магазин');

    await w.member.renameStore(id, 'Снова работает');
    expect(w.storeDoc()['name'], 'Снова работает');
  });
}
