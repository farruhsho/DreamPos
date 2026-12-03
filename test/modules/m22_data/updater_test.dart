// SA ПР‑130 (updater core, no installer yet) and ПР‑134 (backup before the
// update): appcast check over http, download with progress, streamed
// SHA‑256 (a mismatch deletes the file), install policy U‑1 and the named
// automatic backups with their retention.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:dreampos/app/bootstrap.dart' show vacuumIntoReadOnly;
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/db/db_location.dart';
import 'package:dreampos/core/db/sync_tables.dart' show deviceCodeSettingKey;
import 'package:dreampos/modules/m14_shifts/domain/shift_service.dart';
import 'package:dreampos/modules/m22_data/application/backup_service.dart';
import 'package:dreampos/modules/m22_data/application/updater.dart';
import 'package:dreampos/modules/m22_data/domain/update_manifest.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;

import '../../helpers.dart';
import '../../support/builders.dart';

void main() {
  late Directory tmp;
  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    tmp = await Directory.systemTemp.createTemp('dreampos_updater');
  });
  tearDown(() async {
    if (await tmp.exists()) await tmp.delete(recursive: true);
  });

  final payload = utf8.encode('installer bytes ' * 1000);
  final payloadSha = sha256.convert(payload).toString();

  UpdateRelease release({String? sha, int? size}) => UpdateRelease(
        version: SemVer.parse('1.5.0'),
        build: 150,
        channel: 'stable',
        url: Uri.parse('https://updates.example.test/DreamPOS-1.5.0.exe'),
        sha256: sha ?? payloadSha,
        size: size ?? payload.length,
      );

  /// Serves [body] in chunks of 4 KiB.
  http.Client server(List<int> body, {int status = 200, List<Uri>? seen}) => MockClient.streaming((req, _) async {
        seen?.add(req.url);
        if (req.url.path.endsWith('appcast.json')) {
          return http.StreamedResponse(Stream.value(body), status);
        }
        final chunks = [for (var i = 0; i < body.length; i += 4096) body.sublist(i, (i + 4096).clamp(0, body.length))];
        return http.StreamedResponse(Stream.fromIterable(chunks), status, contentLength: body.length);
      });

  group('verifySha256', () {
    test('match keeps the file, mismatch deletes it', () async {
      final f = File(p.join(tmp.path, 'a.exe'))..writeAsBytesSync(payload);
      expect(await Updater.verifySha256(f, payloadSha.toUpperCase()), isTrue);
      expect(f.existsSync(), isTrue);
      expect(await Updater.verifySha256(f, 'ab' * 32), isFalse);
      expect(f.existsSync(), isFalse, reason: 'a file that fails the check is deleted');
      expect(await Updater.verifySha256(File(p.join(tmp.path, 'missing.exe')), payloadSha), isFalse);
    });
  });

  group('check and download', () {
    test('appcast: available, required, https only, bad JSON, HTTP error', () async {
      final cast = utf8.encode(jsonEncode({
        'versions': [
          {
            'version': '1.5.0',
            'build': 150,
            'channel': 'stable',
            'url': 'https://updates.example.test/DreamPOS-1.5.0.exe',
            'sha256': payloadSha,
            'size': payload.length,
            'minVersion': '1.2.0',
          },
        ],
      }));
      final u = Updater(client: server(cast), current: SemVer.parse('1.0.0'), build: 1, tempDir: () async => tmp);
      final c = await u.check(Uri.parse('https://updates.example.test/appcast.json'), channel: 'stable');
      expect(c.available?.version, SemVer.parse('1.5.0'));
      expect(c.required, isTrue);
      expect(c.minVersion, SemVer.parse('1.2.0'));

      final upToDate = Updater(client: server(cast), current: SemVer.parse('1.5.0'), build: 150);
      final c2 = await upToDate.check(Uri.parse('https://updates.example.test/appcast.json'), channel: 'stable');
      expect([c2.available, c2.required], [isNull, isFalse]);

      await expectLater(u.fetchManifest(Uri.parse('http://updates.example.test/appcast.json')),
          throwsA(isA<UpdateException>().having((e) => e.kind, 'kind', UpdateErrorKind.manifest)));
      await expectLater(
          Updater(client: server(utf8.encode('<html>'))).fetchManifest(Uri.parse('https://x.test/appcast.json')),
          throwsA(isA<UpdateException>().having((e) => e.kind, 'kind', UpdateErrorKind.manifest)));
      await expectLater(
          Updater(client: server(cast, status: 503)).fetchManifest(Uri.parse('https://x.test/appcast.json')),
          throwsA(isA<UpdateException>().having((e) => e.kind, 'kind', UpdateErrorKind.http)));
      final offline = MockClient((_) async => throw const SocketException('offline'));
      await expectLater(Updater(client: offline).fetchManifest(Uri.parse('https://x.test/appcast.json')),
          throwsA(isA<UpdateException>().having((e) => e.kind, 'kind', UpdateErrorKind.network)));
    });

    test('download reports progress and keeps a verified file', () async {
      final progress = <int>[];
      final u = Updater(client: server(payload), tempDir: () async => tmp);
      final f = await u.download(release(), onProgress: (n, total) {
        expect(total, payload.length);
        progress.add(n);
      });
      expect(f.path, p.join(tmp.path, Updater.installerName(release())));
      expect(await f.readAsBytes(), payload);
      expect(progress.length, greaterThan(1));
      expect(progress.last, payload.length);
      expect(File('${f.path}.part').existsSync(), isFalse);

      // A second download of the same release reuses the verified file.
      final seen = <Uri>[];
      final again = await Updater(client: server(payload, seen: seen), tempDir: () async => tmp).download(release());
      expect(again.path, f.path);
      expect(seen, isEmpty);
    });

    test('checksum or size mismatch deletes the download', () async {
      final u = Updater(client: server(payload), tempDir: () async => tmp);
      await expectLater(u.download(release(sha: 'cd' * 32)),
          throwsA(isA<UpdateException>().having((e) => e.kind, 'kind', UpdateErrorKind.checksum)));
      await expectLater(u.download(release(size: payload.length + 10)),
          throwsA(isA<UpdateException>().having((e) => e.kind, 'kind', UpdateErrorKind.checksum)));
      await expectLater(u.download(release(size: payload.length - 10)),
          throwsA(isA<UpdateException>().having((e) => e.kind, 'kind', UpdateErrorKind.checksum)));
      expect(tmp.listSync(), isEmpty, reason: 'nothing unverified is left behind');
    });
  });

  group('install policy (SA U-1)', () {
    test('matrix: shift x outbox x consent', () {
      for (final shift in [false, true]) {
        for (final pending in [0, 3]) {
          for (final consent in [false, true]) {
            final policy = InstallPolicy(openShiftHere: shift, outboxPending: pending, userConsent: consent);
            final clean = !shift && pending == 0;
            expect(canInstallNow(policy), clean || consent, reason: 'shift=$shift pending=$pending consent=$consent');
            expect(policy.blockers, {
              if (shift) InstallBlocker.shiftOpen,
              if (pending > 0) InstallBlocker.outboxPending,
            });
          }
        }
      }
    });

    test('readInstallPolicy: open shift of this register, outbox only when connected', () async {
      final f = await Fixture.create(); // has an open shift
      addTearDown(f.db.close);
      var policy = await readInstallPolicy(f.db);
      expect(policy.openShiftHere, isTrue);
      expect(policy.outboxPending, 0, reason: 'not connected: the outbox does not count');

      await ShiftService(f.db).close(shiftId: f.shift.id, userId: f.owner.id, countedCash: 10000);
      policy = await readInstallPolicy(f.db);
      expect(policy.openShiftHere, isFalse);

      // A shift of another register (other device code) is not ours.
      await f.db.setSetting(deviceCodeSettingKey, 'A');
      await ensureRegister(f.db, 'reg-b');
      final other = await ShiftService(f.db).open(userId: f.owner.id, openingCash: 0, registerId: 'reg-b');
      await f.db.customStatement("UPDATE shifts SET device_code = 'B' WHERE id = ?", [other.id]);
      expect((await readInstallPolicy(f.db)).openShiftHere, isFalse);
      await f.db.customStatement("UPDATE shifts SET device_code = 'A' WHERE id = ?", [other.id]);
      expect((await readInstallPolicy(f.db)).openShiftHere, isTrue);

      await f.db.customStatement("INSERT OR REPLACE INTO sync_state(key, value) VALUES ('connected', '1')");
      await f.db.customStatement("INSERT INTO sync_outbox(entity, entity_id, op, at) VALUES ('products', 'x', 'upsert', 0)");
      expect((await readInstallPolicy(f.db)).outboxPending, greaterThan(0));
    });

    test('prepareInstall: refused without consent, backup with consent', () async {
      final f = await Fixture.create();
      addTearDown(f.db.close);
      final dbPath = p.join(tmp.path, 'appdata', DbLocation.fileName);
      final backups = BackupService(f.db, () async => tmp, dbPath: () async => dbPath);
      final u = Updater(client: server(payload), tempDir: () async => tmp);
      final policy = await readInstallPolicy(f.db);
      final refused = await u.prepareInstall(release(), policy: policy, backups: backups);
      expect(refused.blockers, {InstallBlocker.shiftOpen});
      expect(refused.backup, isNull);
      expect(Directory(p.join(tmp.path, 'DreamPOS', 'backups')).existsSync(), isFalse);

      final ok = await u.prepareInstall(release(),
          policy: await readInstallPolicy(f.db, userConsent: true),
          backups: backups,
          now: DateTime(2026, 12, 1, 18, 30, 5));
      expect(ok.blockers, isEmpty);
      expect(ok.backup!.name, 'auto-before-update-1.5.0-20261201-183005.sqlite');
      expect(ok.backup!.file.existsSync(), isTrue);
      final audit = await f.db.select(f.db.auditLog).get();
      expect(audit.where((a) => a.action == 'backup.auto').single.details, ok.backup!.name);
    });
  });

  group('launchInstaller (ПР-130)', () {
    test('verified file starts silently; a changed file is deleted and never started', () async {
      final started = <(String, List<String>)>[];
      final u = Updater(
          client: server(payload),
          tempDir: () async => tmp,
          windows: true,
          startInstaller: (exe, args) async => started.add((exe, args)));
      final f = await u.download(release());
      await u.launchInstaller(release(), f);
      expect(started.single.$1, f.path);
      expect(started.single.$2, containsAll(['/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART']));

      started.clear();
      f.writeAsStringSync('tampered', mode: FileMode.append);
      await expectLater(u.launchInstaller(release(), f),
          throwsA(isA<UpdateException>().having((e) => e.kind, 'kind', UpdateErrorKind.checksum)));
      expect(started, isEmpty);
      expect(f.existsSync(), isFalse);
    });

    test('the relaunch helper starts the app only after the old process is gone (integrate/1.1 fff0649)', () {
      final s = Updater.relaunchScript;
      expect(s, contains(r'[int]$OldPid = 0'));
      final wait = s.indexOf(r'Wait-Process -Id $OldPid');
      expect(wait, greaterThan(0));
      // the last Start-Process (the app) comes after the wait; the installer's
      // own Start-Process (with -Verb RunAs) comes before it
      expect(s.lastIndexOf(r'Start-Process -FilePath $target'), greaterThan(wait));
    });

    test('not Windows: refused; start failure is an io error', () async {
      final f = File(p.join(tmp.path, 'x.exe'))..writeAsBytesSync(payload);
      final other = Updater(client: server(payload), windows: false, startInstaller: (e, a) async => fail('started'));
      await expectLater(other.launchInstaller(release(), f),
          throwsA(isA<UpdateException>().having((e) => e.kind, 'kind', UpdateErrorKind.io)));
      final broken = Updater(
          client: server(payload), windows: true, startInstaller: (e, a) async => throw const ProcessException('x', [], 'denied'));
      await expectLater(broken.launchInstaller(release(), f),
          throwsA(isA<UpdateException>().having((e) => e.kind, 'kind', UpdateErrorKind.io)));
    });
  });

  group('backup before update / migration (ПР-134)', () {
    late Fixture f;
    late BackupService svc;
    late String dbPath;
    setUp(() async {
      f = await Fixture.create();
      dbPath = p.join(tmp.path, 'appdata', DbLocation.fileName);
      Directory(p.dirname(dbPath)).createSync(recursive: true);
      svc = BackupService(f.db, () async => tmp, dbPath: () async => dbPath);
    });
    tearDown(() => f.db.close());

    test('name, secrets scrubbed, parked receipts and photos copied like create', () async {
      await f.db.customStatement("INSERT INTO sync_state(key, value) VALUES ('refresh_token', 'secret-token')");
      DbLocation.parkedFileFor(dbPath).writeAsStringSync('[{"id":"p1"}]');
      final b = await svc.createBefore(reason: AutoBackupReasons.update, version: '1.5.0', now: DateTime(2026, 1, 2, 3, 4, 5));
      expect(b.name, 'auto-before-update-1.5.0-20260102-030405.sqlite');
      expect(autoBackupReasonOf(b.name), 'update');
      expect(svc.backupParkedFile(b).readAsStringSync(), '[{"id":"p1"}]');
      expect(svc.backupPhotosDir(b).existsSync(), isTrue);
      final copy = AppDatabase(NativeDatabase(b.file));
      addTearDown(copy.close);
      final keys = (await copy.select(copy.syncState).get()).map((r) => r.key);
      expect(keys, isNot(contains('refresh_token')));
      // the ordinary «last backup» marker is not moved by an automatic one
      expect(await f.db.getSetting('last_backup_at'), isNull);
      // listed among the backups (it can be restored like any other)
      expect((await svc.list()).map((x) => x.name), contains(b.name));
    });

    test('retention: the newest 3 per reason, ordinary backups untouched', () async {
      final manual = await svc.create(now: DateTime(2026, 1, 1, 9));
      final made = <BackupInfo>[];
      // versions that sort the wrong way as text: the time decides
      for (final (i, v) in [(1, '1.9.0'), (2, '1.10.0'), (3, '1.2.0'), (4, '1.11.0'), (5, '1.3.0')]) {
        made.add(await svc.createBefore(reason: 'update', version: v, now: DateTime(2026, 2, i, 10)));
      }
      final mig = await svc.createBefore(reason: 'migration', version: 'v6-to-1.0.0', now: DateTime(2026, 1, 1));
      final names = (await svc.list()).map((b) => b.name).toSet();
      expect(names, containsAll([manual.name, mig.name, made[2].name, made[3].name, made[4].name]));
      expect(names, isNot(contains(made[0].name)));
      expect(names, isNot(contains(made[1].name)));
      expect(svc.backupParkedFile(made[0]).existsSync(), isFalse);
      expect(svc.backupPhotosDir(made[0]).existsSync(), isFalse);
      // same second twice: a suffixed name, both kept
      final a = await svc.createBefore(reason: 'migration', version: 'x', now: DateTime(2026, 3, 1));
      final b = await svc.createBefore(reason: 'migration', version: 'x', now: DateTime(2026, 3, 1));
      expect(b.name, a.name.replaceFirst('.sqlite', '-2.sqlite'));
    });

    test('file snapshot before a migration has no cloud secrets (Э0 review: it is listed among the backups)',
        () async {
      // an older database on disk with the plain refresh token (before the
      // DPAPI conversion) and an unconfirmed push
      final src = File(p.join(tmp.path, 'v6.sqlite'));
      final old = AppDatabase(NativeDatabase(src));
      await old.customStatement(
          "INSERT INTO sync_state(key, value) VALUES ('refresh_token', 'plain-secret-token'), "
          "('push_inflight', '{}'), ('store_id', 'S1')");
      await old.close();
      final dir = Directory(p.join(tmp.path, 'bk2'));
      for (final vacuum in <File Function(String, String)>[
        vacuumIntoReadOnly,
        (_, _) => throw StateError('no VACUUM INTO: the file copy fallback'),
      ]) {
        final out = (await BackupService.snapshotFileBeforeMigration(
            dbFile: src, backupsDir: dir, version: 'v6-to-1.0.0', vacuumInto: vacuum))!;
        final copy = AppDatabase(NativeDatabase(out));
        final keys = (await copy.select(copy.syncState).get()).map((r) => r.key).toSet();
        await copy.close();
        expect(keys, isNot(contains('refresh_token')));
        expect(keys, isNot(contains('push_inflight')));
        expect(keys, contains('store_id'), reason: 'the rest is kept: still recognised as a copy');
        expect(out.readAsBytesSync().length, greaterThan(0));
        expect(String.fromCharCodes(out.readAsBytesSync()).contains('plain-secret-token'), isFalse,
            reason: 'secure delete: not left in the free pages');
        expect(File('${out.path}-wal').existsSync() && File('${out.path}-wal').lengthSync() > 0, isFalse);
      }
      // the live file is untouched
      final live = AppDatabase(NativeDatabase(src));
      expect((await live.select(live.syncState).get()).map((r) => r.key), contains('refresh_token'));
      await live.close();
      // Four opens of a v8 file on disk (the schema and organization rows
      // are created on the first one): about 8 s alone. In the full Windows
      // suite it ran past the default 30 s next to the posting property
      // test (2026-12-03, every full run).
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('file snapshot before a migration (no drift connection) falls back to a copy', () async {
      final src = File(p.join(tmp.path, 'old.sqlite'))..writeAsStringSync('not really sqlite');
      final dir = Directory(p.join(tmp.path, 'bk'));
      final out = await BackupService.snapshotFileBeforeMigration(
        dbFile: src,
        backupsDir: dir,
        version: 'v6-to-1.0.0',
        vacuumInto: (_, _) => throw StateError('no sqlite'),
        now: DateTime(2026, 5, 6, 7, 8, 9),
      );
      expect(p.basename(out!.path), 'auto-before-migration-v6-to-1.0.0-20260506-070809.sqlite');
      expect(out.readAsStringSync(), 'not really sqlite');
      expect(
          await BackupService.snapshotFileBeforeMigration(
              dbFile: File(p.join(tmp.path, 'none.sqlite')),
              backupsDir: dir,
              version: 'x',
              vacuumInto: (_, t) => File(t)),
          isNull);
    });
  });
}
