// SA ПР‑124 / CANON §22.12 (OQ-E0-09): the cloud refresh token is stored
// protected (Windows DPAPI via dart:ffi). The engine logic runs everywhere
// with a fake store; the real DPAPI round trip only on Windows.
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/platform/secret_store.dart';
import 'package:dreampos/modules/m03_access/domain/auth_service.dart';
import 'package:dreampos/modules/m22_data/application/backup_service.dart';
import 'package:dreampos/modules/m22_data/data/sync_service.dart';
import 'package:dreampos/modules/m22_data/data/transport.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';
import '../../support/fake_sync_server.dart';
import '../sync/sync_harness.dart' show testEmail, testEndpoint, testPassword;

/// «DPAPI» of one machine: [machine] is the key only it knows.
class _FakeStore extends SecretStore {
  _FakeStore(this.machine);
  final String machine;

  @override
  bool get protects => true;

  @override
  String protect(String plain) => '${SecretStore.prefix}${base64.encode(utf8.encode('$machine|$plain'))}';

  @override
  String? unprotect(String value) {
    if (!SecretStore.isProtected(value)) return value;
    try {
      final s = utf8.decode(base64.decode(value.substring(SecretStore.prefix.length)));
      return s.startsWith('$machine|') ? s.substring(machine.length + 1) : null;
    } on FormatException {
      return null;
    }
  }
}

void main() {
  test('PlainSecretStore keeps plain text and refuses a protected value', () {
    const s = PlainSecretStore();
    expect(s.protects, isFalse);
    expect(s.protect('tok'), 'tok');
    expect(s.unprotect('tok'), 'tok');
    expect(s.unprotect('dpapi:AAAA'), isNull);
  });

  test('real DPAPI round trip (Windows only)', () {
    final s = SecretStore.platform();
    expect(s, isA<WindowsDpapiSecretStore>());
    final v = s.protect('AMf-refresh/token+ü');
    expect(v, startsWith('dpapi:'));
    expect(v, isNot(contains('AMf-refresh')));
    expect(s.protect('AMf-refresh/token+ü'), isNot(v), reason: 'DPAPI salts every blob');
    expect(s.unprotect(v), 'AMf-refresh/token+ü');
    expect(s.unprotect('plain-old'), 'plain-old', reason: 'values of older versions stay readable');
    expect(s.unprotect('dpapi:${base64.encode([1, 2, 3, 4])}'), isNull, reason: 'damaged blob');
    expect(s.unprotect('dpapi:%%%'), isNull);
    final empty = s.protect('');
    expect(s.unprotect(empty), '');
  }, skip: Platform.isWindows ? false : 'DPAPI exists only on Windows');

  group('SyncService stores the refresh token protected', () {
    late FakeSyncServer server;
    setUp(() {
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      server = FakeSyncServer()..addUser(testEmail, testPassword);
    });

    Future<String?> stored(SyncService s) async => (await (s.db.select(s.db.syncState)
              ..where((r) => r.key.equals(SyncKeys.refreshToken)))
            .getSingleOrNull())
        ?.value;

    test('sign-in writes it protected; a restart restores the session from it', () async {
      final db = memoryDb();
      addTearDown(db.close);
      await AuthService(db).createUser(name: 'Владелец', role: Role.owner, pin: '2580');
      final store = _FakeStore('pc-1');
      final s = SyncService(db, transportFactory: (_) => server.client(), secrets: store);
      addTearDown(s.dispose);
      final session = await s.signIn(endpoint: testEndpoint, email: testEmail, password: testPassword);
      final raw = (await stored(s))!;
      expect(raw, startsWith('dpapi:'));
      expect(raw, isNot(contains(session.refreshToken)));
      await s.createStoreAndUpload(name: 'Магазин', environment: StoreEnvironment.test);

      // app restart: a new engine on the same database
      final s2 = SyncService(db, transportFactory: (_) => server.client(), secrets: store);
      addTearDown(s2.dispose);
      await s2.syncNow();
      expect(await stored(s2), startsWith('dpapi:'));
      expect((await s2.refreshStatus()).signedIn, isTrue);

      // the backup still drops it (D-025)
      expect(BackupService.backupExcludedSyncKeys, contains(SyncKeys.refreshToken));
    });

    test('a plain token of an older version is re-written protected on first use', () async {
      final db = memoryDb();
      addTearDown(db.close);
      await AuthService(db).createUser(name: 'Владелец', role: Role.owner, pin: '2580');
      final old = SyncService(db, transportFactory: (_) => server.client()); // plain, as before ПР‑124
      addTearDown(old.dispose);
      final session = await old.signIn(endpoint: testEndpoint, email: testEmail, password: testPassword);
      await old.createStoreAndUpload(name: 'Магазин', environment: StoreEnvironment.test);
      final plain = (await stored(old))!;
      expect(plain, isNot(startsWith('dpapi:')));

      final store = _FakeStore('pc-1');
      final s = SyncService(db, transportFactory: (_) => server.client(), secrets: store);
      addTearDown(s.dispose);
      await s.syncNow();
      final raw = (await stored(s))!;
      expect(raw, startsWith('dpapi:'));
      expect(raw, isNot(contains(session.refreshToken)));
      expect(store.unprotect(raw), isNotEmpty);
    });

    test('a token protected on another machine = signed out', () async {
      final db = memoryDb();
      addTearDown(db.close);
      await AuthService(db).createUser(name: 'Владелец', role: Role.owner, pin: '2580');
      final s = SyncService(db, transportFactory: (_) => server.client(), secrets: _FakeStore('pc-1'));
      addTearDown(s.dispose);
      await s.signIn(endpoint: testEndpoint, email: testEmail, password: testPassword);
      await s.createStoreAndUpload(name: 'Магазин', environment: StoreEnvironment.test);

      // the database file copied to another PC
      final other = SyncService(db, transportFactory: (_) => server.client(), secrets: _FakeStore('pc-2'));
      addTearDown(other.dispose);
      await expectLater(
          other.syncNow(), throwsA(isA<SyncException>().having((e) => e.kind, 'kind', SyncErrorKind.notSignedIn)));
      expect(await stored(other), isNull, reason: 'the unreadable value is dropped');
      final st = await other.refreshStatus();
      expect(st.signedIn, isFalse);
      expect(st.lastError?.kind, SyncErrorKind.notSignedIn);
    });
  });
}
