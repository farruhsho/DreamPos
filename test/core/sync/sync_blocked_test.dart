// Engine side of D-027: the profile is written on sign-in / sign-up (best
// effort), a block by a platform admin surfaces as SyncErrorKind.blocked
// (store vs account) in the status, survives a restart, local work goes on
// and is pushed after unblocking. FakeSyncServer; no real server.
import 'package:dreampos/modules/m22_data/data/sync_service.dart';
import 'package:dreampos/modules/m22_data/data/transport.dart';
import 'package:dreampos/l10n/l10n.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_sync_server.dart';
import 'sync_harness.dart';

TypeMatcher<SyncException> _blocked(String detail) => isA<SyncException>()
    .having((e) => e.kind, 'kind', SyncErrorKind.blocked)
    .having((e) => e.detail, 'detail', detail);

void main() {
  test('stored error round trip keeps store vs account', () {
    for (final e in [
      SyncException(SyncErrorKind.blocked, detail: 'store'),
      SyncException(SyncErrorKind.blocked, detail: 'account'),
      SyncException(SyncErrorKind.network, detail: 'x'),
    ]) {
      final back = SyncException.fromStored(e.stored)!;
      expect([back.kind, back.blockedStore], [e.kind, e.blockedStore]);
    }
    expect(SyncException(SyncErrorKind.blocked, detail: 'store').stored, 'blocked.store');
    expect(SyncException(SyncErrorKind.forbidden).stored, 'forbidden');
    expect(SyncException.fromStored('blocked')!.blockedStore, isFalse, reason: 'account by default');
    expect(SyncException.fromStored('no-such-kind'), isNull);
    expect(SyncException.fromStored(null), isNull);
    expect(SyncException(SyncErrorKind.blocked).isTransient, isFalse);
  });

  test('sign-in and sign-up write the profile; a failing profile write never fails them', () async {
    final server = FakeSyncServer()..addUser(testEmail, testPassword);
    final a = SyncDevice.create(server, 'A');
    addTearDown(() async {
      a.sync.dispose();
      await a.db.close();
    });
    await a.signIn();
    expect(server.profileTouches, [server.userIdOf(testEmail)]);

    final b = SyncDevice.create(server, 'B');
    addTearDown(() async {
      b.sync.dispose();
      await b.db.close();
    });
    server.failTouchProfile = true;
    final s = await b.sync.signUp(endpoint: testEndpoint, email: 'new@example.test', password: 'new-password-1');
    expect(s.email, 'new@example.test');
    expect((await b.sync.refreshStatus()).signedIn, isTrue);
    expect(server.profileTouches, hasLength(1));
  });

  test('blocked store: status says so (also after a restart), work continues, unblock pushes it', () async {
    final server = FakeSyncServer()..addUser(testEmail, testPassword);
    final a = SyncDevice.create(server, 'A');
    addTearDown(() async {
      a.sync.dispose();
      await a.db.close();
    });
    await a.createOwner();
    await a.signIn();
    final info = await a.sync.createStoreAndUpload(name: 'Магазин', environment: StoreEnvironment.test);
    final before = server.changesOf(info.id).length;

    server.blockStore(info.id);
    await a.product('Чай');
    await expectLater(a.syncNow(), throwsA(_blocked('store')));
    var st = await a.sync.refreshStatus();
    expect(st.phase, SyncPhase.error);
    expect(st.lastError!.messageIn(L.current), startsWith('Магазин заблокирован администратором платформы'));
    expect(await a.sync.pendingCount(), greaterThan(0), reason: 'kept for later');

    final restarted = SyncService(a.db, transportFactory: (_) => server.client());
    addTearDown(restarted.dispose);
    st = await restarted.refreshStatus();
    expect(st.lastError, _blocked('store'));
    expect(st.lastError!.message, startsWith('Магазин заблокирован'));

    server.blockStore(info.id, blocked: false);
    await a.syncNow();
    expect((await a.sync.refreshStatus()).lastError, isNull);
    expect(await a.sync.pendingCount(), 0);
    expect(server.changesOf(info.id).length, greaterThan(before));
  });

  test('blocked account: its own message; creating a store is refused too', () async {
    final server = FakeSyncServer()..addUser(testEmail, testPassword);
    final a = SyncDevice.create(server, 'A');
    addTearDown(() async {
      a.sync.dispose();
      await a.db.close();
    });
    await a.createOwner();
    await a.signIn();
    server.blockAccount(testEmail);
    await expectLater(a.sync.createStoreAndUpload(name: 'Магазин', environment: StoreEnvironment.test),
        throwsA(_blocked('account')));
    expect(server.stores, isEmpty);
    server.blockAccount(testEmail, blocked: false);
    final info = await a.sync.createStoreAndUpload(name: 'Магазин', environment: StoreEnvironment.test);

    server.blockAccount(testEmail);
    await expectLater(a.syncNow(), throwsA(_blocked('account')));
    final st = await a.sync.refreshStatus();
    expect(st.lastError!.message, startsWith('Аккаунт заблокирован администратором платформы'));
    expect(st.lastError!.messageIn(L.current), isNot(SyncException(SyncErrorKind.blocked, detail: 'store').message));
    expect(info.id, isNotEmpty);
  });
}
