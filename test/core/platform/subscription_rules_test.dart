// Platform-plus R3 subscriptions against the in-memory Firestore emulator
// that mirrors firebase/firestore.rules: only platform admins write a
// store's subscription, its payments journal and its history; every change
// names the history entry of the same commit and moves rev up by one;
// members read their own store's; strangers read nothing; nothing can be
// changed afterwards (payments, history) or deleted; registers released
// before R3 keep syncing unchanged. No real server.
import 'dart:convert';

import 'package:dreampos/core/platform/platform_api.dart';
import 'package:dreampos/modules/m22_data/data/firebase_transport.dart';
import 'package:dreampos/modules/m22_data/data/transport.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/firestore_emulator.dart';

const _endpoint = SyncEndpoint(projectId: emuProject, apiKey: emuApiKey);
const _fsBase = 'https://firestore.googleapis.com/v1/$emuRoot';
const _code = 'unit-test-owner-code-subs-01';
const _owner = 'owner@example.test';
const _admin = 'admin@example.test';
const _member = 'member@example.test';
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

Future<int> _rawGet(FirestoreEmulator emu, SyncSession session, String path) async {
  final r = await emu.client.get(Uri.parse('$_fsBase/$path'), headers: {'Authorization': 'Bearer ${session.accessToken}'});
  return r.statusCode;
}

Map<String, Object?> _set(String path, Map<String, Object?> fields, {List<String> time = const []}) => {
      'update': {
        'name': '$emuRoot/$path',
        'fields': {for (final e in fields.entries) e.key: FirebaseTransport.encodeValue(e.value)},
      },
      if (time.isNotEmpty)
        'updateTransforms': [
          for (final f in time) {'fieldPath': f, 'setToServerValue': 'REQUEST_TIME'},
        ],
    };

Map<String, Object?> _patch(String path, Map<String, Object?> fields) => {
      ..._set(path, fields),
      'updateMask': {'fieldPaths': fields.keys.toList()},
    };

Map<String, Object?> _delete(String path) => {'delete': '$emuRoot/$path'};

class _World {
  _World() {
    for (final e in [_owner, _admin, _member, _stranger]) {
      emu.addUser(e, _pw);
    }
    emu.ownerCodeHash = sha256Hex(_code);
  }

  final emu = FirestoreEmulator();
  late PlatformApi owner, admin;
  late FirebaseTransport member, stranger;
  late StoreInfo store;

  String uid(String email) => emu.uidOf(email);
  String get sub => 'stores/${store.id}/subscription/current';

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
    admin = _api(emu);
    await admin.signIn(email: _admin, password: _pw);
    await admin.touchProfile();
    await owner.appointAdmin(_admin, name: 'Админ');
    member = await _register(_member);
    stranger = await _register(_stranger);
    store = await member.createStore(name: 'Магазин', environment: StoreEnvironment.test);
    await member.registerDevice(storeId: store.id, deviceId: 'dev-a', name: 'Касса A');
  }

  /// A complete valid subscription document written by [by] (raw).
  Map<String, Object?> doc(String by, {int rev = 1, String logId = 'log-1', String tariff = 'business'}) => {
        'tariff': tariff,
        'trialUntil': null,
        'paidUntil': DateTime.utc(2027, 1, 1),
        'graceDays': 7,
        'sellWhenExpired': true,
        'features': <String, Object?>{},
        'limits': <String, Object?>{},
        'rev': rev,
        'logId': logId,
        'updatedBy': by,
      };

  Map<String, Object?> log(String by, {String action = 'tariff'}) =>
      {'action': action, 'summary': 'Тариф: Бизнес', 'createdBy': by};
}

void main() {
  test('a store without a document is «Пилот»; members and admins read it, strangers do not', () async {
    final w = _World();
    await w.setUp();
    expect(await w.member.readSubscription(w.store.id), isNull);
    expect(await w.owner.subscription(w.store.id), isNull);
    await expectLater(w.stranger.readSubscription(w.store.id), throwsA(isA<SyncException>()));
  });

  test('admin changes: rev, history entry and payment in one commit; members read', () async {
    final w = _World();
    await w.setUp();
    final id = w.store.id;
    final s1 = await w.owner.changeSubscription(id,
        action: 'tariff', summary: 'Тариф: Бизнес', change: (c) => c.copyWith(tariff: Tariff.business));
    expect(s1.tariff, Tariff.business);
    final f1 = w.emu.fields(w.sub);
    expect(f1['rev'], 1);
    expect(f1['updatedBy'], w.uid(_owner));
    expect(w.emu.exists('stores/$id/subscriptionLog/${f1['logId']}'), isTrue);

    // A super admin records a payment that extends by 2 months.
    final paidUntil = DateTime.utc(2027, 3, 1);
    await w.admin.changeSubscription(id,
        action: 'payment',
        summary: 'Оплата 300 000 UZS (наличные)',
        change: (c) => c.copyWith(paidUntil: paidUntil),
        payment: PlatformPaymentDraft(amount: 300000, paidAt: DateTime.utc(2026, 12, 1), method: 'наличные', months: 2));
    final f2 = w.emu.fields(w.sub);
    expect(f2['rev'], 2);
    expect(f2['logId'], isNot(f1['logId']));

    // Features / limits travel as maps; a cleared date disappears.
    await w.owner.changeSubscription(id,
        action: 'feature',
        summary: 'Выключено: Продажа в долг',
        change: (c) => c.copyWith(features: {SubFeature.credit: false}, limits: {SubLimit.staff: 4}, clearTrial: true));

    final read = StoreSubscription.fromFields(await w.member.readSubscription(id))!;
    expect(read.tariff, Tariff.business);
    expect(read.paidUntil, paidUntil);
    expect(read.feature(SubFeature.credit), isFalse);
    expect(read.limit(SubLimit.staff), 4);
    expect(read.rev, 3);

    final payments = await w.owner.payments(id);
    expect(payments.single.amount, 300000);
    expect(payments.single.months, 2);
    expect(payments.single.createdBy, w.uid(_admin));
    final log = await w.owner.subscriptionLog(id);
    expect(log.map((e) => e.action), containsAll(['tariff', 'payment', 'feature']));
    expect(log, hasLength(3));

    final subs = await w.owner.subscriptions([id, 'missing-store']);
    expect(subs[id]!.rev, 3);
    expect(subs['missing-store'], isNull);
  });

  test('refused: members, strangers, wrong rev, missing history, bad values, deletes, edits of the journal', () async {
    final w = _World();
    await w.setUp();
    final id = w.store.id;
    final m = w.member.session!, o = w.owner.session!;
    final owner = w.uid(_owner), member = w.uid(_member);
    final logPath = 'stores/$id/subscriptionLog';

    // A member (even the store's owner account) cannot write it.
    expect(
        await _rawCommit(w.emu, m, [
          _set(w.sub, w.doc(member), time: ['updatedAt']),
          _set('$logPath/log-1', w.log(member), time: ['createdAt']),
        ]),
        403);
    // Without the history entry of the same commit.
    expect(await _rawCommit(w.emu, o, [_set(w.sub, w.doc(owner), time: ['updatedAt'])]), 403);
    // rev must start at 1.
    expect(
        await _rawCommit(w.emu, o, [
          _set(w.sub, w.doc(owner, rev: 5), time: ['updatedAt']),
          _set('$logPath/log-1', w.log(owner), time: ['createdAt']),
        ]),
        403);
    // Bad values.
    for (final bad in <Map<String, Object?>>[
      {...w.doc(owner), 'tariff': 'gold'},
      {...w.doc(owner), 'graceDays': 61},
      {...w.doc(owner), 'paidUntil': '2027-01-01'},
      {...w.doc(owner), 'features': 'all'},
      {...w.doc(owner), 'note': 'x' * 501},
      {...w.doc(owner), 'updatedBy': member},
      {...w.doc(owner), 'extra': 1},
    ]) {
      expect(
          await _rawCommit(w.emu, o, [
            _set(w.sub, bad, time: ['updatedAt']),
            _set('$logPath/log-1', w.log(owner), time: ['createdAt']),
          ]),
          403,
          reason: '$bad');
    }
    // The right way works.
    expect(
        await _rawCommit(w.emu, o, [
          _set(w.sub, w.doc(owner), time: ['updatedAt']),
          _set('$logPath/log-1', w.log(owner), time: ['createdAt']),
        ]),
        200);
    // Update: rev + 1 and a NEW history entry.
    expect(
        await _rawCommit(w.emu, o, [
          _set(w.sub, w.doc(owner, rev: 1, logId: 'log-2'), time: ['updatedAt']),
          _set('$logPath/log-2', w.log(owner), time: ['createdAt']),
        ]),
        403,
        reason: 'rev not moved');
    expect(
        await _rawCommit(w.emu, o, [_set(w.sub, w.doc(owner, rev: 2, logId: 'log-1'), time: ['updatedAt'])]),
        403,
        reason: 'old history entry');
    expect(
        await _rawCommit(w.emu, o, [
          _set(w.sub, w.doc(owner, rev: 2, logId: 'log-2', tariff: 'network'), time: ['updatedAt']),
          _set('$logPath/log-2', w.log(owner), time: ['createdAt']),
        ]),
        200);
    // A member cannot patch a single field either.
    expect(await _rawCommit(w.emu, m, [_patch(w.sub, {'tariff': 'pilot'})]), 403);
    // History and payments are append-only; nothing is deleted.
    expect(await _rawCommit(w.emu, o, [_patch('$logPath/log-1', {'summary': 'Иначе'})]), 403);
    expect(await _rawCommit(w.emu, o, [_delete(w.sub)]), 403);
    expect(await _rawCommit(w.emu, o, [_delete('$logPath/log-1')]), 403);
    await w.owner.changeSubscription(id,
        action: 'payment',
        summary: 'Оплата',
        change: (c) => c,
        payment: PlatformPaymentDraft(amount: 1, paidAt: DateTime.utc(2026, 12, 1), method: 'карта'));
    final payId = w.emu.docIds('stores/$id/payments').single;
    expect(await _rawCommit(w.emu, o, [_patch('stores/$id/payments/$payId', {'amount': 2})]), 403);
    expect(await _rawCommit(w.emu, o, [_delete('stores/$id/payments/$payId')]), 403);
    // A member cannot record a payment or a history entry.
    expect(
        await _rawCommit(w.emu, m, [
          _set('stores/$id/payments/p-x', {
            'amount': 1,
            'currency': 'UZS',
            'paidAt': DateTime.utc(2026, 12, 1),
            'method': 'x',
            'months': 0,
            'createdBy': member,
          }, time: ['createdAt']),
        ]),
        403);
    expect(await _rawCommit(w.emu, m, [_set('$logPath/log-x', w.log(member), time: ['createdAt'])]), 403);
    // Bad payment values (admin).
    expect(
        await _rawCommit(w.emu, o, [
          _set('stores/$id/payments/p-y', {
            'amount': -1,
            'currency': 'UZS',
            'paidAt': DateTime.utc(2026, 12, 1),
            'method': 'x',
            'months': 0,
            'createdBy': owner,
          }, time: ['createdAt']),
        ]),
        403);
    expect(
        await _rawCommit(w.emu, o, [
          _set('stores/$id/payments/p-z', {
            'amount': 1,
            'currency': 'UZS',
            'paidAt': DateTime.utc(2026, 12, 1),
            'method': 'x',
            'months': 37,
            'createdBy': owner,
          }, time: ['createdAt']),
        ]),
        403);

    // Reads: strangers see nothing; members see their store's.
    final s = w.stranger.session!;
    expect(await _rawGet(w.emu, s, w.sub), 403);
    expect(await _rawGet(w.emu, s, '$logPath/log-1'), 403);
    expect(await _rawGet(w.emu, s, 'stores/$id/payments/$payId'), 403);
    expect(await _rawGet(w.emu, m, w.sub), 200);
    expect(await _rawGet(w.emu, m, 'stores/$id/payments/$payId'), 200);
    expect(await _rawGet(w.emu, m, 'stores/$id/subscription/other'), 403);
  });

  test('a deactivated super admin cannot change subscriptions', () async {
    final w = _World();
    await w.setUp();
    await w.owner.setAdminActive(w.uid(_admin), false, reason: 'Ушёл');
    await expectLater(
      w.admin.changeSubscription(w.store.id, action: 'tariff', summary: 'Тариф', change: (c) => c.copyWith(tariff: Tariff.start)),
      throwsA(isA<SyncException>().having((e) => e.kind, 'kind', SyncErrorKind.notPlatformAdmin)),
    );
    expect(w.emu.exists(w.sub), isFalse);
  });

  test('registers keep syncing as before (1.0 clients never touch these paths)', () async {
    final w = _World();
    await w.setUp();
    await w.owner.changeSubscription(w.store.id,
        action: 'tariff', summary: 'Тариф: Старт', change: (c) => c.copyWith(tariff: Tariff.start));
    const changes = [
      SyncChange(
        changeId: 'c1',
        deviceId: 'dev-a',
        entity: 'settings',
        entityId: 'store_name',
        op: SyncOp.upsert,
        version: 1,
        payload: {'key': 'store_name', 'value': 'x'},
      ),
    ];
    final r = await w.member.push(storeId: w.store.id, deviceId: 'dev-a', changes: changes);
    expect(r.accepted, 1);
    final page = await w.member.pull(storeId: w.store.id, since: 0, max: 10);
    expect(page.changes, hasLength(1));
  });
}
