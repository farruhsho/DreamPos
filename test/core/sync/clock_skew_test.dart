// CANON §22.12 / ROADMAP §7.1 row 12 (clock-skew telemetry) and bridge 1.9
// item 2 (`stores/{id}.migratedTo`): the real SyncService talks through
// FirebaseTransport to the in-memory Firestore emulator.
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/registries/conflict_kinds.g.dart';
import 'package:dreampos/l10n/l10n.dart';
import 'package:dreampos/modules/m03_access/domain/auth_service.dart';
import 'package:dreampos/modules/m22_data/data/conflict_text.dart';
import 'package:dreampos/modules/m22_data/data/firebase_transport.dart';
import 'package:dreampos/modules/m22_data/data/sync_service.dart';
import 'package:dreampos/modules/m22_data/data/transport.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';
import '../../support/firestore_emulator.dart';
import '../../support/catalog_builders.dart';

const _endpoint = SyncEndpoint(projectId: emuProject, apiKey: emuApiKey);
const _email = 'owner@example.test';
const _password = 'secret-pw';

void main() {
  late FirestoreEmulator emu;
  late AppDatabase db;
  late SyncService sync;
  late String storeId;

  SyncService service({DateTime Function()? clock}) => SyncService(db,
      transportFactory: (e) =>
          FirebaseTransport(e,
              client: emu.client, retryDelay: (_) => const Duration(milliseconds: 1), storeSetupAllowed: true),
      clock: clock);

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    emu = FirestoreEmulator()..addUser(_email, _password);
    db = memoryDb();
    await AuthService(db).createUser(name: 'Владелец', role: Role.owner, pin: '2580');
    sync = service();
    await sync.signIn(endpoint: _endpoint, email: _email, password: _password);
    storeId = (await sync.createStoreAndUpload(name: 'Магазин', environment: StoreEnvironment.test)).id;
  });
  tearDown(() async {
    sync.dispose();
    await db.close();
  });

  Future<List<SyncConflict>> skewRows() =>
      (db.select(db.syncConflicts)..where((c) => c.kind.equals(ConflictKinds.clockSkew))).get();

  group('clock skew (row 12)', () {
    test('server Date 5 min ahead: stored, one conflict per day, status warning', () async {
      emu.serverClockOffset = const Duration(minutes: 5);
      await sync.syncNow();
      final st = {for (final r in await db.select(db.syncState).get()) r.key: r.value};
      final ms = int.parse(st[SyncKeys.clockSkewMs]!);
      expect(ms, inInclusiveRange(const Duration(minutes: 4, seconds: 58).inMilliseconds,
          const Duration(minutes: 5, seconds: 2).inMilliseconds));
      expect(st[SyncKeys.clockSkewAt], isNotNull);

      final rows = await skewRows();
      expect(rows, hasLength(1));
      expect(rows.single.entity, 'sync_state');
      expect(rows.single.entityId, startsWith('clock_skew:'));
      final l = L.current;
      expect(ConflictText.title(l, rows.single), l.syncConflictKindClockSkew);
      expect(ConflictText.body(l, rows.single), startsWith('Часы кассы расходятся с сервером на 5 мин'));
      final notes = await db.select(db.notifications).get();
      expect(notes.where((n) => n.refType == 'sync_conflict' && n.refId == rows.single.entityId), hasLength(1));

      final status = await sync.refreshStatus();
      expect(status.clockSkewed, isTrue);
      expect(clockSkewMinutes(status.clockSkew!), '5');

      // the same day: no second row, also after the first one was resolved
      await db.customStatement("UPDATE sync_conflicts SET status = 'resolved'");
      await sync.syncNow();
      expect(await skewRows(), hasLength(1));
    });

    test('a register behind the server by 30 s: measured, no conflict', () async {
      emu.serverClockOffset = const Duration(seconds: 30);
      await sync.syncNow();
      expect(await skewRows(), isEmpty);
      final status = await sync.refreshStatus();
      expect(status.clockSkew, isNotNull);
      expect(status.clockSkewed, isFalse);
    });

    test('the next day gives a new row; a register ahead of the server counts too', () async {
      var now = DateTime(2026, 12, 1, 23, 50);
      final s = service(clock: () => now);
      addTearDown(s.dispose);
      emu.serverClockOffset = const Duration(minutes: -7);
      await s.syncNow();
      now = DateTime(2026, 12, 2, 0, 10);
      await s.syncNow();
      final rows = await skewRows();
      expect(rows.map((r) => r.entityId), ['clock_skew:2026-12-01', 'clock_skew:2026-12-02']);
      expect(ConflictText.body(L.current, rows.first), startsWith('Часы кассы расходятся с сервером на 7 мин'));
    });

    test('no Date header: nothing stored', () async {
      await sync.syncNow();
      final st = {for (final r in await db.select(db.syncState).get()) r.key: r.value};
      expect(st.containsKey(SyncKeys.clockSkewMs), isFalse);
    });
  });

  group('store moved to the new DreamPOS (bridge 1.9 item 2)', () {
    Matcher migrated() => throwsA(isA<SyncException>().having((e) => e.kind, 'kind', SyncErrorKind.migrated));

    test('push refuses with «migrated»; no automatic retry is scheduled', () async {
      await sync.syncNow(); // the empty pull checked the store a moment ago
      emu.markMigrated(storeId);
      await insertProduct(db, id: newId(), name: 'Чай', price: 1000);
      final before = emu.changeSeqs(storeId).length;
      await expectLater(sync.syncNow(), migrated());
      expect(emu.changeSeqs(storeId), hasLength(before), reason: 'nothing pushed into a moved store');
      final st = await sync.refreshStatus();
      expect(st.migrated, isTrue);
      expect(st.phase, SyncPhase.error);
      expect(sync.status.nextRetryAt, isNull);
      expect(st.lastError!.message, 'Магазин переведён на новую версию — обновите DreamPOS');
    });

    test('an idle register learns it from an empty pull (new session)', () async {
      await sync.syncNow(); // caught up: nothing to push, nothing new to pull
      emu.markMigrated(storeId);
      final s = service();
      addTearDown(s.dispose);
      await expectLater(s.syncNow(), migrated());
      expect((await s.refreshStatus()).migrated, isTrue);
    });

    test('a store without migratedTo syncs as before', () async {
      expect(FirebaseTransport.isMigrated({'name': 'x'}), isFalse);
      expect(FirebaseTransport.isMigrated({'migratedTo': ''}), isFalse);
      expect(FirebaseTransport.isMigrated({'migratedTo': 'org-1'}), isTrue);
      expect(FirebaseTransport.isMigrated(null), isFalse);
      await sync.syncNow();
      expect(sync.status.migrated, isFalse);
    });
  });
}
