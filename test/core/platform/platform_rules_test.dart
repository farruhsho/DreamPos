// Platform owner / super admins / blocking (D-027, docs/specs/platform-admin.md)
// against the in-memory Firestore emulator that mirrors
// firebase/firestore.rules: claiming the platform once with the right code
// only, owner / super admin / member / stranger matrix, blocked stores and
// accounts cannot push / pull / register / create, super admins cannot
// appoint admins, nobody deletes anything, and the SyncService maps a block
// to SyncErrorKind.blocked. The real owner code is never known here: a test
// code's hash replaces the rules hash where a successful claim is needed.
// No real server is ever contacted and no real account is created.
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/platform/platform_api.dart';
import 'package:dreampos/modules/m22_data/data/firebase_transport.dart';
import 'package:dreampos/modules/m22_data/data/sync_service.dart';
import 'package:dreampos/modules/m22_data/data/transport.dart';
import 'package:dreampos/modules/m03_access/domain/auth_service.dart';
import 'package:dreampos/l10n/l10n.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';
import '../../support/firestore_emulator.dart';

const _endpoint = SyncEndpoint(projectId: emuProject, apiKey: emuApiKey);
const _fsBase = 'https://firestore.googleapis.com/v1/$emuRoot';

/// Test-only code (the real one is never in the repository).
const _testCode = 'unit-test-owner-code-0123456';

const _owner = 'owner@example.test';
const _admin = 'admin@example.test';
const _member = 'member@example.test';
const _stranger = 'stranger@example.test';
const _pw = 'pw-test-only';

TypeMatcher<SyncException> _kind(SyncErrorKind k, [String? detail]) {
  var m = isA<SyncException>().having((e) => e.kind, 'kind', k);
  if (detail != null) m = m.having((e) => e.detail, 'detail', detail);
  return m;
}

PlatformApi _api(FirestoreEmulator emu) =>
    PlatformApi(_endpoint, client: emu.client, retryDelay: (_) => const Duration(milliseconds: 1));

FirebaseTransport _transport(FirestoreEmulator emu) =>
    FirebaseTransport(_endpoint,
        client: emu.client, retryDelay: (_) => const Duration(milliseconds: 1), storeSetupAllowed: true);

Future<PlatformApi> _signedIn(FirestoreEmulator emu, String email) async {
  final a = _api(emu);
  await a.signIn(email: email, password: _pw);
  await a.touchProfile();
  return a;
}

Future<FirebaseTransport> _register(FirestoreEmulator emu, String email) async {
  final t = _transport(emu);
  await t.signIn(email: email, password: _pw);
  await t.touchProfile();
  return t;
}

/// Raw Firestore calls with the ID token of [session] (what a hand-made
/// client could send, bypassing the app).
Future<int> _rawCommit(FirestoreEmulator emu, SyncSession session, List<Map<String, Object?>> writes) async {
  final r = await emu.client.post(Uri.parse('$_fsBase:commit'),
      headers: {'Authorization': 'Bearer ${session.accessToken}'}, body: jsonEncode({'writes': writes}));
  return r.statusCode;
}

Future<int> _rawGet(FirestoreEmulator emu, SyncSession session, String path) async {
  final r = await emu.client
      .get(Uri.parse('$_fsBase/$path'), headers: {'Authorization': 'Bearer ${session.accessToken}'});
  return r.statusCode;
}

Map<String, Object?> _set(String path, Map<String, Object?> fields, {bool mask = true}) => {
      'update': {
        'name': '$emuRoot/$path',
        'fields': {for (final e in fields.entries) e.key: FirebaseTransport.encodeValue(e.value)},
      },
      if (mask) 'updateMask': {'fieldPaths': fields.keys.toList()},
    };

Map<String, Object?> _delete(String path) => {'delete': '$emuRoot/$path'};

SyncChange _change(String id, String device) =>
    SyncChange(changeId: id, entity: 'products', entityId: 'p-$id', op: SyncOp.upsert, version: 1, deviceId: device, payload: {'id': 'p-$id'});

/// Emulator with four accounts; the platform claimed by [_owner] (test
/// code) and [_admin] appointed super admin when [setUp] says so.
class _World {
  _World() {
    for (final e in [_owner, _admin, _member, _stranger]) {
      emu.addUser(e, _pw);
    }
    emu.ownerCodeHash = sha256Hex(_testCode);
  }

  final emu = FirestoreEmulator();
  late PlatformApi owner, admin, stranger;
  late FirebaseTransport member;
  late StoreInfo store;

  String uid(String email) => emu.uidOf(email);

  Future<void> setUp({bool claim = true, bool appoint = true, bool withStore = true}) async {
    owner = await _signedIn(emu, _owner);
    admin = await _signedIn(emu, _admin);
    stranger = await _signedIn(emu, _stranger);
    member = await _register(emu, _member);
    if (claim) await owner.claimPlatform(_testCode);
    if (claim && appoint) await owner.appointAdmin(_admin, name: 'Админ');
    if (withStore) {
      store = await member.createStore(name: 'Магазин', environment: StoreEnvironment.test);
      await member.registerDevice(storeId: store.id, deviceId: 'dev-a', name: 'Касса A');
      await member.push(storeId: store.id, deviceId: 'dev-a', changes: [_change('c1', 'dev-a')]);
    }
  }
}

void main() {
  group('claiming the platform', () {
    test('the rules hold the spec hash; the emulator mirrors it; any other code is refused', () async {
      final spec = File('docs/specs/platform-admin.md').readAsStringSync();
      final hash = rulesOwnerCodeHash();
      expect(spec, contains(hash), reason: 'rules and spec name the same hash');
      expect(hash, '0ef1107954e825aaabb1907ebf7f04d3da1b3485b7a8f99dfdee868f791b3f6f');
      final emu = FirestoreEmulator()..addUser(_owner, _pw);
      expect(emu.ownerCodeHash, hash);
      final a = await _signedIn(emu, _owner);
      expect(await a.myPlatformRole(), const PlatformAccess(claimed: false, role: PlatformRole.none));
      await expectLater(a.claimPlatform(_testCode), throwsA(_kind(SyncErrorKind.platformCodeInvalid)));
      expect(emu.exists('platform/config'), isFalse);
    });

    test('wrong code refused, right code claims once, then immutable', () async {
      final w = _World();
      await w.setUp(claim: false, withStore: false);
      w.emu.requests.clear();
      await expectLater(w.owner.claimPlatform('  short '), throwsA(_kind(SyncErrorKind.platformCodeInvalid)));
      expect(w.emu.requests, isEmpty, reason: 'a too short code is not sent');
      await expectLater(w.owner.claimPlatform('wrong-code-0000000000000'), throwsA(_kind(SyncErrorKind.platformCodeInvalid)));
      expect(w.emu.exists('platform/config'), isFalse);

      expect(await w.owner.claimPlatform(' $_testCode '), const PlatformAccess(claimed: true, role: PlatformRole.owner));
      final config = w.emu.fields('platform/config');
      expect(config['ownerUid'], w.uid(_owner));
      expect(config['ownerEmail'], _owner);
      expect(config['claimedAt'], isA<String>());
      expect(await w.owner.myPlatformRole(), const PlatformAccess(claimed: true, role: PlatformRole.owner));

      // A second claim, even with the right code, is refused.
      await expectLater(w.stranger.claimPlatform(_testCode), throwsA(_kind(SyncErrorKind.platformClaimed)));
      await expectLater(w.stranger.claimPlatform('wrong-code-0000000000000'), throwsA(_kind(SyncErrorKind.platformClaimed)));
      expect(w.emu.fields('platform/config')['ownerUid'], w.uid(_owner));
      expect(await w.stranger.myPlatformRole(), const PlatformAccess(claimed: true, role: PlatformRole.none));
      // The claimed document (it holds the used code) is not readable by others.
      expect(await _rawGet(w.emu, w.stranger.session!, 'platform/config'), 403);
      expect(await _rawGet(w.emu, w.owner.session!, 'platform/config'), 200);
      // Immutable, even for its owner.
      expect(await _rawCommit(w.emu, w.owner.session!, [_set('platform/config', {'ownerUid': w.uid(_stranger)})]), 403);
      expect(await _rawCommit(w.emu, w.stranger.session!, [_set('platform/config', {'ownerUid': w.uid(_stranger)})]), 403);
      expect(w.emu.fields('platform/config')['ownerUid'], w.uid(_owner));
    });

    test('a claim for someone else, or with a foreign e-mail, is refused', () async {
      final w = _World();
      await w.setUp(claim: false, withStore: false);
      Map<String, Object?> claim(String ownerUid, String email) => {
            ..._set('platform/config', {'ownerUid': ownerUid, 'ownerEmail': email, 'code': _testCode}, mask: false),
            'updateTransforms': [
              {'fieldPath': 'claimedAt', 'setToServerValue': 'REQUEST_TIME'},
            ],
            'currentDocument': {'exists': false},
          };
      expect(await _rawCommit(w.emu, w.stranger.session!, [claim(w.uid(_owner), _owner)]), 403);
      expect(await _rawCommit(w.emu, w.stranger.session!, [claim(w.uid(_stranger), _owner)]), 403);
      expect(w.emu.exists('platform/config'), isFalse);
      expect(await _rawCommit(w.emu, w.stranger.session!, [claim(w.uid(_stranger), _stranger)]), 200);
    });
  });

  group('super admins', () {
    test('the owner appoints, deactivates and reactivates; nobody else can', () async {
      final w = _World();
      await w.setUp(withStore: false);
      expect(await w.admin.myPlatformRole(), const PlatformAccess(claimed: true, role: PlatformRole.superAdmin));
      final admins = await w.owner.listAdmins();
      expect(admins.map((a) => '${a.email}:${a.name}:${a.active}'), ['$_admin:Админ:true']);
      expect(admins.single.createdBy, w.uid(_owner));
      expect(await w.admin.listAdmins(), hasLength(1), reason: 'super admins see the list');

      // A super admin cannot appoint, deactivate or reactivate anyone.
      await expectLater(w.admin.appointAdmin(_stranger), throwsA(_kind(SyncErrorKind.notPlatformAdmin)));
      await expectLater(w.admin.setAdminActive(w.uid(_admin), false, reason: 'r'),
          throwsA(_kind(SyncErrorKind.notPlatformAdmin)));
      expect(w.emu.exists('platformAdmins/${w.uid(_stranger)}'), isFalse);
      // A super admin cannot make itself the owner's peer by hand either.
      expect(
          await _rawCommit(w.emu, w.admin.session!, [
            _set('platformAdmins/${w.uid(_stranger)}', {
              'role': 'super_admin',
              'email': _stranger,
              'name': '',
              'createdBy': w.uid(_admin),
              'active': true,
              'createdAt': DateTime.utc(2026),
            }, mask: false),
          ]),
          403);
      // Strangers cannot either.
      await expectLater(w.stranger.appointAdmin(_member), throwsA(_kind(SyncErrorKind.notPlatformAdmin)));
      await expectLater(w.stranger.listAdmins(), throwsA(_kind(SyncErrorKind.notPlatformAdmin)));

      // Unknown e-mail / the owner itself.
      await expectLater(w.owner.appointAdmin('nobody@example.test'), throwsA(_kind(SyncErrorKind.profileNotFound)));
      await expectLater(w.owner.appointAdmin(' OWNER@example.test '), throwsA(_kind(SyncErrorKind.platformSelf)));

      // Deactivating needs a reason (kept in the record, shown to the admin).
      await expectLater(w.owner.setAdminActive(w.uid(_admin), false), throwsArgumentError);
      await w.owner.setAdminActive(w.uid(_admin), false, reason: 'Уволен');
      expect(await w.admin.myPlatformRole(),
          const PlatformAccess(claimed: true, role: PlatformRole.none, deactivated: true, deactivatedReason: 'Уволен'));
      expect(w.emu.fields('platformAdmins/${w.uid(_admin)}')['deactivatedReason'], 'Уволен');
      await expectLater(w.admin.listStores(), throwsA(_kind(SyncErrorKind.notPlatformAdmin)));
      // Appointing again reactivates the same record.
      final again = await w.owner.appointAdmin(_admin);
      expect([again.uid, again.active, again.name], [w.uid(_admin), true, 'Админ']);
      expect(await w.admin.myPlatformRole(), const PlatformAccess(claimed: true, role: PlatformRole.superAdmin));
    });
  });

  group('stores and accounts', () {
    test('owner and super admin see every store; members and strangers do not', () async {
      final w = _World();
      await w.setUp();
      for (final a in [w.owner, w.admin]) {
        final page = await a.listStores();
        expect(page.items.map((s) => s.id), [w.store.id]);
        expect(page.hasMore, isFalse);
        final s = page.items.single;
        expect([s.name, s.environment, s.changeCount, s.deviceCount, s.hasData, s.blocked, s.createdBy],
            ['Магазин', StoreEnvironment.test, 1, 1, true, false, w.uid(_member)]);
        final d = await a.storeDetail(w.store.id);
        expect(d.members.map((m) => '${m.email}:${m.role}:${m.removed}'), ['$_member:owner:false']);
        expect(d.devices.map((x) => '${x.code}:${x.name}'), ['A:Касса A']);
        expect(d.lastActivityAt, isNotNull);
      }
      await expectLater(w.stranger.listStores(), throwsA(_kind(SyncErrorKind.notPlatformAdmin)));
      await expectLater(w.stranger.storeDetail(w.store.id), throwsA(_kind(SyncErrorKind.notPlatformAdmin)));
      await expectLater(w.stranger.listProfiles(), throwsA(_kind(SyncErrorKind.notPlatformAdmin)));
      await expectLater(w.stranger.overview(), throwsA(_kind(SyncErrorKind.notPlatformAdmin)));
      await expectLater(w.owner.storeDetail('no-such-store'), throwsA(_kind(SyncErrorKind.storeNotFound)));
      // A member reads its own store but cannot list all stores.
      final memberApi = await _signedIn(w.emu, _member);
      await expectLater(memberApi.listStores(), throwsA(_kind(SyncErrorKind.notPlatformAdmin)));

      // Paging: one store per page.
      final second = await w.member.createStore(name: 'Склад', environment: StoreEnvironment.production);
      final p1 = await w.admin.listStores(pageSize: 1);
      final p2 = await w.admin.listStores(pageSize: 1, pageToken: p1.nextPageToken);
      expect({...p1.items.map((s) => s.id), ...p2.items.map((s) => s.id)}, {w.store.id, second.id});
      expect(p2.hasMore, isFalse);
    });

    test('admins see store counters, never the change log contents', () async {
      final w = _World();
      await w.setUp();
      final query = await w.emu.client.post(Uri.parse('$_fsBase/stores/${w.store.id}:runQuery'),
          headers: {'Authorization': 'Bearer ${w.owner.session!.accessToken}'},
          body: jsonEncode({
            'structuredQuery': {
              'from': [
                {'collectionId': 'changes'},
              ],
            },
          }));
      expect(query.statusCode, 403);
      expect(await _rawGet(w.emu, w.admin.session!, 'stores/${w.store.id}/changes/c1'), 403);
    });

    test('admin fields: only platform admins; admins cannot touch counters or the environment', () async {
      final w = _World();
      await w.setUp();
      await w.admin.setStorePlan(w.store.id, ' Pro ');
      await w.owner.setStoreNotes(w.store.id, 'Клиент из Ташкента');
      var s = (await w.owner.storeDetail(w.store.id)).store;
      expect([s.plan, s.notes], ['Pro', 'Клиент из Ташкента']);
      await expectLater(w.owner.setStorePlan(w.store.id, 'x' * 101), throwsArgumentError);

      final m = w.member.session!;
      expect(await _rawCommit(w.emu, m, [_set('stores/${w.store.id}', {'plan': 'Free forever'})]), 403);
      expect(await _rawCommit(w.emu, m, [_set('stores/${w.store.id}', {'blocked': false})]), 403);
      final a = w.admin.session!;
      expect(await _rawCommit(w.emu, a, [_set('stores/${w.store.id}', {'nextSeq': 99})]), 403);
      expect(await _rawCommit(w.emu, a, [_set('stores/${w.store.id}', {'environment': 'production'})]), 403);
      expect(await _rawCommit(w.emu, a, [_set('stores/${w.store.id}', {'blocked': true})]), 403,
          reason: 'blocking needs a reason, who and when');
      s = (await w.owner.storeDetail(w.store.id)).store;
      expect([s.blocked, s.changeCount, s.environment], [false, 1, StoreEnvironment.test]);
      await expectLater(w.stranger.setStorePlan(w.store.id, 'x'), throwsA(_kind(SyncErrorKind.notPlatformAdmin)));
    });

    test('a blocked store cannot push, pull or register; unblocking restores it', () async {
      final w = _World();
      await w.setUp();
      await expectLater(w.admin.setStoreBlocked(w.store.id, blocked: true, reason: '  '), throwsArgumentError);
      await w.admin.setStoreBlocked(w.store.id, blocked: true, reason: 'Неоплата');
      final s = (await w.owner.storeDetail(w.store.id)).store;
      expect([s.blocked, s.blockedReason, s.blockedBy], [true, 'Неоплата', w.uid(_admin)]);
      expect(s.blockedAt, isNotNull);

      final blockedStore = _kind(SyncErrorKind.blocked, 'store');
      await expectLater(w.member.push(storeId: w.store.id, deviceId: 'dev-a', changes: [_change('c2', 'dev-a')]),
          throwsA(blockedStore));
      await expectLater(w.member.pull(storeId: w.store.id, since: 0), throwsA(blockedStore));
      await expectLater(w.member.registerDevice(storeId: w.store.id, deviceId: 'dev-b', name: 'B'), throwsA(blockedStore));
      expect(w.emu.changeSeqs(w.store.id), [1], reason: 'nothing written');
      // The store document stays readable: the register can show why.
      expect((await w.member.storeInfo(w.store.id)).name, 'Магазин');
      expect((await w.member.listStores()).map((x) => x.id), [w.store.id]);
      // A member cannot unblock its own store.
      expect(
          await _rawCommit(w.emu, w.member.session!, [
            _set('stores/${w.store.id}', {'blocked': false, 'blockedReason': 'x', 'blockedBy': w.uid(_member)}),
          ]),
          403);

      await w.owner.setStoreBlocked(w.store.id, blocked: false, reason: 'Оплачено');
      await w.member.push(storeId: w.store.id, deviceId: 'dev-a', changes: [_change('c2', 'dev-a')]);
      expect((await w.member.pull(storeId: w.store.id, since: 0)).changes, hasLength(2));
      expect((await w.member.registerDevice(storeId: w.store.id, deviceId: 'dev-b', name: 'B')).code, 'B');
    });

    test('a blocked account cannot push, pull, register or create stores anywhere', () async {
      final w = _World();
      await w.setUp();
      await w.owner.setProfileBlocked(w.uid(_member), blocked: true, reason: 'Мошенничество');
      final p = (await w.admin.findProfileByEmail(_member))!;
      expect([p.blocked, p.blockedReason, p.blockedBy], [true, 'Мошенничество', w.uid(_owner)]);

      final blockedAccount = _kind(SyncErrorKind.blocked, 'account');
      await expectLater(w.member.push(storeId: w.store.id, deviceId: 'dev-a', changes: [_change('c2', 'dev-a')]),
          throwsA(blockedAccount));
      await expectLater(w.member.pull(storeId: w.store.id, since: 0), throwsA(blockedAccount));
      await expectLater(w.member.registerDevice(storeId: w.store.id, deviceId: 'dev-b', name: 'B'), throwsA(blockedAccount));
      await expectLater(w.member.createStore(name: 'Новый', environment: StoreEnvironment.test), throwsA(blockedAccount));
      expect(w.emu.docIds('stores'), {w.store.id});
      // It may still sign in and update its last-seen time, never its block.
      await w.member.touchProfile();
      expect(
          await _rawCommit(w.emu, w.member.session!, [
            _set('profiles/${w.uid(_member)}', {'blocked': false}),
          ]),
          403);
      expect(w.emu.fields('profiles/${w.uid(_member)}')['blocked'], isTrue);

      await w.admin.setProfileBlocked(w.uid(_member), blocked: false, reason: 'Разобрались');
      await w.member.push(storeId: w.store.id, deviceId: 'dev-a', changes: [_change('c2', 'dev-a')]);
    });

    test('platform admins and oneself cannot be blocked; strangers block nobody', () async {
      final w = _World();
      await w.setUp(withStore: false);
      await expectLater(w.owner.setProfileBlocked(w.uid(_owner), blocked: true, reason: 'x'),
          throwsA(_kind(SyncErrorKind.platformSelf)));
      await expectLater(w.owner.setProfileBlocked(w.uid(_admin), blocked: true, reason: 'x'),
          throwsA(_kind(SyncErrorKind.platformAdminProtected)));
      await expectLater(w.admin.setProfileBlocked(w.uid(_owner), blocked: true, reason: 'x'),
          throwsA(_kind(SyncErrorKind.platformAdminProtected)));
      await expectLater(w.stranger.setProfileBlocked(w.uid(_member), blocked: true, reason: 'x'),
          throwsA(_kind(SyncErrorKind.notPlatformAdmin)));
      // By hand, too.
      Map<String, Object?> block(String uid) => {
            ..._set('profiles/$uid', {'blocked': true, 'blockedReason': 'x', 'blockedBy': w.uid(_admin)}),
            'updateTransforms': [
              {'fieldPath': 'blockedAt', 'setToServerValue': 'REQUEST_TIME'},
            ],
          };
      expect(await _rawCommit(w.emu, w.admin.session!, [block(w.uid(_owner))]), 403);
      expect(await _rawCommit(w.emu, w.admin.session!, [block(w.uid(_stranger))]), 200);
      await expectLater(w.owner.setProfileBlocked('uid-without-profile', blocked: true, reason: 'x'),
          throwsA(_kind(SyncErrorKind.profileNotFound)));
    });

    test('members: added and removed by admins (never deleted); the account follows', () async {
      final w = _World();
      await w.setUp();
      final reg = await _register(w.emu, _stranger);
      expect(await reg.listStores(), isEmpty);
      await expectLater(w.stranger.addMember(w.store.id, w.uid(_stranger)), throwsA(_kind(SyncErrorKind.notPlatformAdmin)));

      await w.admin.addMember(w.store.id, w.uid(_stranger));
      await w.admin.addMember(w.store.id, w.uid(_stranger)); // idempotent
      expect((await reg.listStores()).map((s) => s.id), [w.store.id]);
      expect((await reg.registerDevice(storeId: w.store.id, deviceId: 'dev-s', name: 'S')).code, 'B');
      var d = await w.owner.storeDetail(w.store.id);
      expect(d.members.map((m) => '${m.email}:${m.role}'), ['$_member:owner', '$_stranger:admin']);
      expect(d.members.last.addedBy, w.uid(_admin));

      await expectLater(w.admin.removeMember(w.store.id, w.uid(_stranger), reason: ''), throwsArgumentError);
      await w.admin.removeMember(w.store.id, w.uid(_stranger), reason: 'Уволен');
      expect(w.emu.exists('stores/${w.store.id}/members/${w.uid(_stranger)}'), isTrue, reason: 'marked, not deleted');
      await expectLater(reg.storeInfo(w.store.id), throwsA(_kind(SyncErrorKind.forbidden)));
      await expectLater(reg.pull(storeId: w.store.id, since: 0), throwsA(_kind(SyncErrorKind.forbidden)));
      expect(await reg.listStores(), isEmpty);
      d = await w.owner.storeDetail(w.store.id);
      expect(d.members.last.removed, isTrue);
      expect(d.members.last.removedReason, 'Уволен');
      final memberships = await w.admin.profileStores(w.uid(_stranger));
      expect(memberships.map((m) => '${m.storeName}:${m.role}:${m.removed}'), ['Магазин:admin:true']);

      // A removed member cannot re-add itself.
      expect(
          await _rawCommit(w.emu, reg.session!, [
            _set('stores/${w.store.id}/members/${w.uid(_stranger)}', {'removed': false}),
          ]),
          403);
      await w.owner.addMember(w.store.id, w.uid(_stranger), role: 'owner');
      expect((await reg.pull(storeId: w.store.id, since: 0)).changes, hasLength(1));
      expect((await w.admin.profileStores(w.uid(_stranger))).single.removed, isFalse);
    });

    test('a store created for a client: the client owns it and finds it', () async {
      final w = _World();
      await w.setUp(withStore: false);
      await expectLater(
          w.stranger.createStoreForClient(clientUid: w.uid(_stranger), name: 'X', environment: StoreEnvironment.test),
          throwsA(_kind(SyncErrorKind.notPlatformAdmin)));
      final s = await w.admin.createStoreForClient(
          clientUid: w.uid(_member), name: ' Клиент ', environment: StoreEnvironment.production, plan: 'Pro', storeId: 'client-1');
      expect([s.id, s.name, s.environment, s.createdBy, s.createdByAdmin, s.plan],
          ['client-1', 'Клиент', StoreEnvironment.production, w.uid(_member), w.uid(_admin), 'Pro']);
      // Retry after a lost answer: the same store.
      final again = await w.admin.createStoreForClient(
          clientUid: w.uid(_member), name: 'Клиент', environment: StoreEnvironment.production, storeId: 'client-1');
      expect(again.id, 'client-1');
      expect(w.emu.docIds('stores'), {'client-1'});

      final listed = (await w.member.listStores()).single;
      expect([listed.id, listed.environment], ['client-1', StoreEnvironment.production]);
      expect((await w.member.registerDevice(storeId: 'client-1', deviceId: 'dev-a', name: 'A')).code, 'A');
      await w.member.push(storeId: 'client-1', deviceId: 'dev-a', changes: [_change('c1', 'dev-a')]);
      expect(w.emu.changeSeqs('client-1'), [1]);
    });

    test('profiles: listed by e-mail with paging and prefix search; overview counts', () async {
      final w = _World();
      for (final e in ['anna@shop.test', 'anton@shop.test', 'boris@shop.test']) {
        w.emu.addUser(e, _pw);
      }
      await w.setUp();
      for (final e in ['anna@shop.test', 'anton@shop.test', 'boris@shop.test']) {
        await _signedIn(w.emu, e);
      }
      final all = <String>[];
      String? token;
      do {
        final page = await w.admin.listProfiles(pageSize: 2, pageToken: token);
        expect(page.items.length, lessThanOrEqualTo(2));
        all.addAll(page.items.map((p) => p.email));
        token = page.nextPageToken;
      } while (token != null);
      expect(all, [
        _admin,
        'anna@shop.test',
        'anton@shop.test',
        'boris@shop.test',
        _member,
        _owner,
        _stranger,
      ]);
      final an = await w.admin.listProfiles(emailPrefix: ' AN ');
      expect(an.items.map((p) => p.email), ['anna@shop.test', 'anton@shop.test']);
      expect(an.hasMore, isFalse);
      expect((await w.admin.listProfiles(emailPrefix: 'zzz')).items, isEmpty);
      final p = (await w.admin.findProfileByEmail('Boris@Shop.test'))!;
      expect([p.email, p.blocked, p.lastSeenAt != null, p.createdAt != null], ['boris@shop.test', false, true, true]);
      expect(await w.admin.findProfileByEmail('nobody@shop.test'), isNull);

      await w.admin.setStoreBlocked(w.store.id, blocked: true, reason: 'r');
      await w.admin.setProfileBlocked(p.uid, blocked: true, reason: 'r');
      final o = await w.owner.overview();
      expect([o.stores, o.blockedStores, o.profiles, o.blockedProfiles, o.activeAdmins], [1, 1, 7, 1, 1]);
    });

    test('a profile carries the token e-mail; nobody writes another account\'s profile', () async {
      final w = _World();
      await w.setUp(withStore: false);
      final mine = w.emu.fields('profiles/${w.uid(_stranger)}');
      expect(mine['email'], _stranger);
      expect(mine.containsKey('blocked'), isFalse);
      final first = mine['lastSeenAt'];
      await w.stranger.touchProfile();
      expect(w.emu.fields('profiles/${w.uid(_stranger)}')['lastSeenAt'], isNot(first));
      expect(w.emu.fields('profiles/${w.uid(_stranger)}')['createdAt'], mine['createdAt']);
      // Another e-mail than the token's, or someone else's profile.
      expect(await _rawCommit(w.emu, w.stranger.session!, [_set('profiles/${w.uid(_stranger)}', {'email': 'x@y.test'})]),
          403);
      expect(await _rawCommit(w.emu, w.stranger.session!, [_set('profiles/${w.uid(_member)}', {'displayName': 'x'})]),
          403);
      expect(await _rawGet(w.emu, w.stranger.session!, 'profiles/${w.uid(_member)}'), 403);
      expect(await _rawGet(w.emu, w.admin.session!, 'profiles/${w.uid(_member)}'), 200);
    });
  });

  // Regression tests of the final review of D-027 (one per confirmed defect).
  group('review fixes', () {
    Map<String, Object?> create(String path, Map<String, Object?> fields, {List<String> times = const []}) => {
          ..._set(path, fields, mask: false),
          if (times.isNotEmpty)
            'updateTransforms': [
              for (final t in times) {'fieldPath': t, 'setToServerValue': 'REQUEST_TIME'},
            ],
          'currentDocument': {'exists': false},
        };
    Map<String, Object?> withTime(Map<String, Object?> write, String field) => {
          ...write,
          'updateTransforms': [
            {'fieldPath': field, 'setToServerValue': 'REQUEST_TIME'},
          ],
        };

    test('a deactivated super admin is an ordinary account again: it can be blocked', () async {
      final w = _World();
      await w.setUp();
      // Active: protected (API and rules).
      await expectLater(w.owner.setProfileBlocked(w.uid(_admin), blocked: true, reason: 'x'),
          throwsA(_kind(SyncErrorKind.platformAdminProtected)));
      final block = withTime(
          _set('profiles/${w.uid(_admin)}', {'blocked': true, 'blockedReason': 'x', 'blockedBy': w.uid(_owner)}),
          'blockedAt');
      expect(await _rawCommit(w.emu, w.owner.session!, [block]), 403);

      await w.owner.setAdminActive(w.uid(_admin), false, reason: 'Уволен');
      await w.owner.setProfileBlocked(w.uid(_admin), blocked: true, reason: 'Уволен, доступ закрыт');
      expect(w.emu.fields('profiles/${w.uid(_admin)}')['blocked'], isTrue);
      // The ex-admin's own registers stop too.
      final reg = await _register(w.emu, _admin);
      await expectLater(reg.createStore(name: 'Свой', environment: StoreEnvironment.test),
          throwsA(_kind(SyncErrorKind.blocked, 'account')));
      // A blocked account is not reactivated (unblock it first).
      await expectLater(w.owner.setAdminActive(w.uid(_admin), true), throwsA(_kind(SyncErrorKind.profileBlocked)));
      final reactivate = withTime(
          _set('platformAdmins/${w.uid(_admin)}', {'active': true, 'updatedBy': w.uid(_owner)}), 'updatedAt');
      expect(await _rawCommit(w.emu, w.owner.session!, [reactivate]), 403);
      await w.owner.setProfileBlocked(w.uid(_admin), blocked: false, reason: 'Вернулся');
      await w.owner.setAdminActive(w.uid(_admin), true);
      expect(await w.admin.myPlatformRole(), const PlatformAccess(claimed: true, role: PlatformRole.superAdmin));
    });

    test('an account blocked before it is appointed is refused; an active admin can always be unblocked', () async {
      final w = _World();
      await w.setUp(withStore: false);
      await w.owner.setProfileBlocked(w.uid(_stranger), blocked: true, reason: 'Спам');
      await expectLater(w.owner.appointAdmin(_stranger), throwsA(_kind(SyncErrorKind.profileBlocked)));
      final appoint = withTime(
          _set('platformAdmins/${w.uid(_stranger)}',
              {'role': 'super_admin', 'email': _stranger, 'name': '', 'createdBy': w.uid(_owner), 'active': true},
              mask: false),
          'createdAt');
      expect(await _rawCommit(w.emu, w.owner.session!, [appoint]), 403);
      expect(w.emu.exists('platformAdmins/${w.uid(_stranger)}'), isFalse);
      await w.owner.setProfileBlocked(w.uid(_stranger), blocked: false, reason: 'Разобрались');
      await w.owner.appointAdmin(_stranger);
      // Unblocking (never blocking) an active admin stays possible.
      final unblock = withTime(
          _set('profiles/${w.uid(_stranger)}', {'blocked': false, 'blockedReason': 'ok', 'blockedBy': w.uid(_owner)}),
          'blockedAt');
      expect(await _rawCommit(w.emu, w.owner.session!, [unblock]), 200);
      await w.owner.setProfileBlocked(w.uid(_stranger), blocked: false, reason: 'Ещё раз');
    });

    test('an account without a profile cannot sync or create stores (it could not be blocked)', () async {
      final w = _World();
      w.emu.addUser('rogue@example.test', _pw);
      await w.setUp();
      // A hand-made client: signs in, never writes its profile.
      final rogue = _api(w.emu);
      await rogue.signIn(email: 'rogue@example.test', password: _pw);
      final uid = rogue.session!.userId;
      await w.owner.addMember(w.store.id, uid);
      expect(w.emu.exists('profiles/$uid'), isFalse);
      expect(await _rawGet(w.emu, rogue.session!, 'stores/${w.store.id}/changes/c1'), 403);
      final store = [
        create('stores/rogue-store', {
          'name': 'R',
          'environment': 'test',
          'createdBy': uid,
          'nextSeq': 0,
          'nextCode': 0,
          'hasData': false,
        }, times: ['createdAt']),
        create('stores/rogue-store/members/$uid', {'role': 'owner'}, times: ['addedAt']),
        create('users/$uid/stores/rogue-store', {'name': 'R', 'environment': 'test'}),
      ];
      expect(await _rawCommit(w.emu, rogue.session!, store), 403);
      // With its profile it syncs, and then it can be blocked.
      await rogue.touchProfile();
      expect(await _rawGet(w.emu, rogue.session!, 'stores/${w.store.id}/changes/c1'), 200);
      await w.owner.setProfileBlocked(uid, blocked: true, reason: 'Подозрительный клиент');
      expect(await _rawGet(w.emu, rogue.session!, 'stores/${w.store.id}/changes/c1'), 403);
      expect(await _rawCommit(w.emu, rogue.session!, store), 403);
      // The app itself always writes the profile before it syncs.
      final app = _transport(w.emu);
      await app.signIn(email: _stranger, password: _pw);
      w.emu.patch('profiles/${w.uid(_stranger)}', {'lastSeenAt': 'old'});
      final s = await app.createStore(name: 'Новый', environment: StoreEnvironment.test);
      expect(w.emu.fields('profiles/${w.uid(_stranger)}')['lastSeenAt'], isNot('old'));
      expect(s.name, 'Новый');
    });

    test('e-mail squatting: an unverified account is never made a super admin; ambiguous e-mails are refused',
        () async {
      final w = _World();
      await w.setUp(withStore: false);
      // Someone signs up first with the address the owner means to appoint.
      final squatter = _api(w.emu);
      await squatter.signUp(email: 'colleague@corp.test', password: _pw);
      await squatter.touchProfile();
      final p = (await w.owner.findProfileByEmail('colleague@corp.test'))!;
      expect(p.emailVerified, isFalse);
      await expectLater(w.owner.appointAdmin('colleague@corp.test'), throwsA(_kind(SyncErrorKind.profileUnverified)));
      final appoint = withTime(
          _set('platformAdmins/${p.uid}',
              {'role': 'super_admin', 'email': 'colleague@corp.test', 'name': '', 'createdBy': w.uid(_owner), 'active': true},
              mask: false),
          'createdAt');
      expect(await _rawCommit(w.emu, w.owner.session!, [appoint]), 403);
      expect(await squatter.myPlatformRole(), const PlatformAccess(claimed: true, role: PlatformRole.none));
      // The profile cannot claim a verification the token does not carry.
      expect(
          await _rawCommit(w.emu, squatter.session!, [
            withTime(_set('profiles/${p.uid}', {'emailVerified': true}), 'lastSeenAt'),
          ]),
          403);
      expect(
          await _rawCommit(w.emu, squatter.session!, [
            withTime(_set('profiles/${p.uid}', {'emailVerified': false}), 'lastSeenAt'),
          ]),
          200,
          reason: "the same write with the token's value passes");
      // Verifying: the letter, the link, a fresh token, the profile rewritten.
      await squatter.sendEmailVerification();
      expect(w.emu.verificationsSent, ['colleague@corp.test']);
      w.emu.verifyEmail('colleague@corp.test');
      await squatter.refreshSession();
      expect(squatter.emailVerified, isTrue);
      await squatter.touchProfile();
      expect(w.emu.fields('profiles/${p.uid}')['emailVerified'], isTrue);
      await w.owner.appointAdmin('colleague@corp.test');
      // The appointed e-mail is the profile's, not one the owner types.
      expect(w.emu.fields('platformAdmins/${p.uid}')['email'], 'colleague@corp.test');

      // Two profiles with one e-mail (an old one not yet refreshed): no pick.
      w.emu.patch('profiles/${w.uid(_member)}', {'email': _stranger});
      await expectLater(w.owner.findProfileByEmail(_stranger), throwsA(_kind(SyncErrorKind.profileAmbiguous)));
      await expectLater(w.owner.appointAdmin(_stranger), throwsA(_kind(SyncErrorKind.profileAmbiguous)));
    });

    test('store block audit fields cannot be rewritten without a valid reason, the caller and the time', () async {
      final w = _World();
      await w.setUp();
      await w.owner.setStoreBlocked(w.store.id, blocked: true, reason: 'Неоплата');
      // Forge «who / when / why» without touching `blocked`.
      expect(
          await _rawCommit(w.emu, w.admin.session!, [
            _set('stores/${w.store.id}', {'blockedBy': w.uid(_owner), 'blockedReason': 'чужая', 'blockedAt': 'x'}),
          ]),
          403);
      expect(
          await _rawCommit(w.emu, w.admin.session!, [
            withTime(_set('stores/${w.store.id}', {'blockedBy': w.uid(_owner), 'blockedReason': 'чужая'}), 'blockedAt'),
          ]),
          403);
      expect(w.emu.fields('stores/${w.store.id}')['blockedBy'], w.uid(_owner));
      expect(w.emu.fields('stores/${w.store.id}')['blockedReason'], 'Неоплата');
      // With the caller and the request time, a new reason is accepted.
      expect(
          await _rawCommit(w.emu, w.admin.session!, [
            withTime(_set('stores/${w.store.id}', {'blockedBy': w.uid(_admin), 'blockedReason': 'Уточнение'}), 'blockedAt'),
          ]),
          200);
    });

    test('member removal keeps a valid role and changes only the removal fields', () async {
      final w = _World();
      await w.setUp();
      final path = 'stores/${w.store.id}/members/${w.uid(_member)}';
      Map<String, Object?> remove(Map<String, Object?> extra) => withTime(
          _set(path, {'removed': true, 'removedBy': w.uid(_admin), 'removedReason': 'x', ...extra}), 'removedAt');
      expect(await _rawCommit(w.emu, w.admin.session!, [remove({'role': 'root'})]), 403);
      expect(await _rawCommit(w.emu, w.admin.session!, [remove({'addedBy': w.uid(_stranger)})]), 403);
      expect(w.emu.fields(path)['role'], 'owner');
      expect(await _rawCommit(w.emu, w.admin.session!, [remove(const {})]), 200);
    });

    test('addMember on an active member changes its role, or reports that nothing changed', () async {
      final w = _World();
      await w.setUp();
      final uid = w.uid(_stranger);
      expect(await w.owner.addMember(w.store.id, uid, role: 'owner'), MemberAddResult.added);
      expect(await w.owner.addMember(w.store.id, uid, role: 'admin'), MemberAddResult.roleChanged);
      expect(w.emu.fields('stores/${w.store.id}/members/$uid')['role'], 'admin');
      final before = w.emu.fields('stores/${w.store.id}/members/$uid');
      expect(await w.owner.addMember(w.store.id, uid, role: 'admin'), MemberAddResult.unchanged);
      expect(w.emu.fields('stores/${w.store.id}/members/$uid'), before, reason: 'nothing is written');
      await w.owner.removeMember(w.store.id, uid, reason: 'r');
      expect(await w.owner.addMember(w.store.id, uid, role: 'admin'), MemberAddResult.added);
    });

    test('profile paging: an exactly full last page offers no next page', () async {
      final w = _World();
      await w.setUp(withStore: false);
      final page = await w.owner.listProfiles(pageSize: 4); // exactly the four accounts
      expect(page.items, hasLength(4));
      expect(page.hasMore, isFalse);
      final x = await w.owner.listProfiles(emailPrefix: 'OWNER@', pageSize: 1);
      expect([x.items.single.email, x.hasMore], [_owner, false]);
    });
  });

  group('nobody deletes', () {
    test('owner, super admin, member and stranger cannot delete any document', () async {
      final w = _World();
      await w.setUp();
      final paths = [
        'platform/config',
        'platformAdmins/${w.uid(_admin)}',
        'profiles/${w.uid(_member)}',
        'stores/${w.store.id}',
        'stores/${w.store.id}/members/${w.uid(_member)}',
        'stores/${w.store.id}/devices/dev-a',
        'stores/${w.store.id}/codes/A',
        'stores/${w.store.id}/changes/c1',
        'users/${w.uid(_member)}/stores/${w.store.id}',
      ];
      for (final s in [w.owner.session!, w.admin.session!, w.member.session!, w.stranger.session!]) {
        for (final p in paths) {
          expect(await _rawCommit(w.emu, s, [_delete(p)]), 403, reason: '${s.email} deletes $p');
        }
      }
      for (final p in paths) {
        expect(w.emu.exists(p), isTrue, reason: p);
      }
    });
  });

  group('engine', () {
    test('sign-in writes the profile; a blocked store stops sync with a clear status; unblocking resumes', () async {
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      final w = _World();
      await w.setUp(withStore: false);
      final db = memoryDb();
      final sync = SyncService(db, transportFactory: (e) => _transport(w.emu));
      addTearDown(() async {
        sync.dispose();
        await db.close();
      });
      await AuthService(db).createUser(name: 'Владелец', role: Role.owner, pin: '2580');
      w.emu.removeDoc('profiles/${w.uid(_member)}');
      await sync.signIn(endpoint: _endpoint, email: _member, password: _pw);
      expect(w.emu.fields('profiles/${w.uid(_member)}')['email'], _member);
      final info = await sync.createStoreAndUpload(name: 'Магазин', environment: StoreEnvironment.test);

      await w.admin.setStoreBlocked(info.id, blocked: true, reason: 'Неоплата');
      await expectLater(sync.syncNow(), throwsA(_kind(SyncErrorKind.blocked, 'store')));
      var status = await sync.refreshStatus();
      expect(status.phase, SyncPhase.error);
      expect(status.lastError!.messageIn(L.current), startsWith('Магазин заблокирован администратором платформы'));

      // After a restart the stored error still says «store blocked».
      final again = SyncService(db, transportFactory: (e) => _transport(w.emu));
      addTearDown(again.dispose);
      status = await again.refreshStatus();
      expect(status.lastError, _kind(SyncErrorKind.blocked, 'store'));

      await w.owner.setStoreBlocked(info.id, blocked: false, reason: 'Оплачено');
      await sync.syncNow();
      expect((await sync.refreshStatus()).lastError, isNull);
    });
  });
}
