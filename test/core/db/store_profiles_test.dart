// Store profiles (platform-plus R5b): the registry, its safety fallbacks and
// the paths of each profile. The default profile must keep EXACTLY the paths
// of a single-store install (the pilot shop's database is never moved).
import 'dart:io';
import 'dart:math';

import 'package:dreampos/core/db/db_location.dart';
import 'package:dreampos/core/db/store_profiles.dart';
import 'package:dreampos/features/settings/settings_providers.dart';
import 'package:dreampos/modules/m01_tenancy/domain/settings_logic.dart';
import 'package:dreampos/modules/m22_data/application/backup_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/sqlite3.dart' as sql;

import '../../helpers.dart';

void _sqlite(String path, String marker) {
  File(path).parent.createSync(recursive: true);
  final c = sql.sqlite3.open(path);
  try {
    c.execute('CREATE TABLE m(v TEXT)');
    c.execute('INSERT INTO m VALUES (?)', [marker]);
  } finally {
    c.dispose();
  }
}

String _marker(String path) {
  final c = sql.sqlite3.open(path, mode: sql.OpenMode.readOnly);
  try {
    return c.select('SELECT v FROM m').first['v'] as String;
  } finally {
    c.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('dreampos_profiles');
    DbLocation.activeProfileId = kDefaultProfileId;
    StoreProfilesBoot.current = null;
  });

  tearDown(() {
    DbLocation.activeProfileId = kDefaultProfileId;
    StoreProfilesBoot.current = null;
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  group('ProfileRegistry.parse', () {
    test('a valid registry round-trips', () {
      final reg = ProfileRegistry(active: 'abcd1234', previous: kDefaultProfileId, profiles: [
        const StoreProfile(id: kDefaultProfileId, label: 'Магазин А'),
        StoreProfile(id: 'abcd1234', label: 'Магазин Б', storeId: 's1', createdAt: DateTime.utc(2026, 12, 2), hidden: true),
      ]);
      final back = ProfileRegistry.parse(reg.encode())!;
      expect(back.active, 'abcd1234');
      expect(back.previous, kDefaultProfileId);
      expect(back.profiles.map((e) => e.id), [kDefaultProfileId, 'abcd1234']);
      expect(back.profiles[1].label, 'Магазин Б');
      expect(back.profiles[1].storeId, 's1');
      expect(back.profiles[1].hidden, isTrue);
      expect(back.profiles[1].createdAt, DateTime.utc(2026, 12, 2));
      expect(back.current.id, 'abcd1234');
      // a hidden profile is still listed while it is the open one
      expect(back.visible.map((e) => e.id), [kDefaultProfileId, 'abcd1234']);
    });

    test('broken input ⇒ null (the caller opens the default profile)', () {
      for (final raw in ['', 'not json', '[]', '{"v":2,"active":"default","profiles":[]}', '{"v":1,"active":"default"}']) {
        expect(ProfileRegistry.parse(raw), isNull, reason: raw);
      }
    });

    test('bad and duplicate entries are dropped, default always first, unknown active ⇒ default', () {
      final reg = ProfileRegistry.parse('{"v":1,"active":"zzzzzzzz","previous":"nope","profiles":['
          '{"id":"abcd1234","label":"B"},{"id":"abcd1234","label":"dup"},{"id":"../evil"},{"id":"ABCDEFGH"},'
          '{"id":"default","label":"A"},42]}')!;
      expect(reg.profiles.map((e) => e.id), [kDefaultProfileId, 'abcd1234']);
      expect(reg.profiles[1].label, 'B');
      expect(reg.active, kDefaultProfileId);
      expect(reg.previous, isNull);
    });

    test('a registry without the default entry still lists it', () {
      final reg = ProfileRegistry.parse('{"v":1,"active":"abcd1234","profiles":[{"id":"abcd1234"}]}')!;
      expect(reg.profiles.map((e) => e.id), [kDefaultProfileId, 'abcd1234']);
      expect(reg.active, 'abcd1234');
    });

    test('hidden profiles are not offered; position counts the visible ones', () {
      final reg = ProfileRegistry(active: 'bbbbbbbb', profiles: const [
        StoreProfile(id: kDefaultProfileId),
        StoreProfile(id: 'aaaaaaaa', hidden: true),
        StoreProfile(id: 'bbbbbbbb'),
      ]);
      expect(reg.visible.map((e) => e.id), [kDefaultProfileId, 'bbbbbbbb']);
      expect(reg.hasChoice, isTrue);
      expect(reg.positionOf('bbbbbbbb'), 2);
      expect(ProfileRegistry.single().hasChoice, isFalse);
    });
  });

  group('StoreProfilesFs', () {
    test('no registry file ⇒ the default profile only, nothing written', () async {
      final fs = StoreProfilesFs(tmp);
      final load = await fs.load();
      expect(load.notice, ProfileNotice.none);
      expect(load.registry.active, kDefaultProfileId);
      expect(load.registry.profiles, hasLength(1));
      expect(fs.registryFile.existsSync(), isFalse);
      expect(fs.dirOf(kDefaultProfileId).path, tmp.path);
    });

    test('an unreadable registry ⇒ default opened, profile folders recovered, file not touched', () async {
      final fs = StoreProfilesFs(tmp);
      Directory(p.join(tmp.path, 'profiles', 'abcd1234')).createSync(recursive: true);
      Directory(p.join(tmp.path, 'profiles', 'not-an-id')).createSync(recursive: true);
      fs.registryFile.writeAsStringSync('{"v":1,"active":"abcd1234","profi');
      final load = await fs.load();
      expect(load.notice, ProfileNotice.registryUnreadable);
      expect(load.registry.active, kDefaultProfileId);
      expect(load.registry.profiles.map((e) => e.id), [kDefaultProfileId, 'abcd1234']);
      expect(fs.registryFile.readAsStringSync(), '{"v":1,"active":"abcd1234","profi');

      // the next save keeps the damaged file aside
      await fs.save(load.registry, now: DateTime(2026, 12, 2, 10));
      final bad = tmp.listSync().whereType<File>().where((f) => p.basename(f.path).startsWith('profiles.json.bad-'));
      expect(bad, hasLength(1));
      expect(ProfileRegistry.parse(fs.registryFile.readAsStringSync()), isNotNull);
    });

    test('active profile whose folder is missing ⇒ default + notice', () async {
      final fs = StoreProfilesFs(tmp);
      await fs.save(ProfileRegistry(
          active: 'abcd1234',
          profiles: const [StoreProfile(id: kDefaultProfileId), StoreProfile(id: 'abcd1234')]));
      final load = await fs.load();
      expect(load.notice, ProfileNotice.profileMissing);
      expect(load.missingId, 'abcd1234');
      expect(load.registry.active, kDefaultProfileId);
      expect(load.registry.profiles, hasLength(2), reason: 'the entry stays listed');
    });

    test('add: new folder (no database), new profile active, previous remembered, atomic write', () async {
      final fs = StoreProfilesFs(tmp, random: Random(1));
      _sqlite(p.join(tmp.path, DbLocation.fileName), 'pilot');
      final next = await fs.add(ProfileRegistry.single(), now: DateTime(2026, 12, 2));
      final id = next.active;
      expect(isValidProfileId(id), isTrue);
      expect(next.previous, kDefaultProfileId);
      expect(Directory(p.join(tmp.path, 'profiles', id)).existsSync(), isTrue);
      expect(File(p.join(tmp.path, 'profiles', id, DbLocation.fileName)).existsSync(), isFalse);
      expect(File('${fs.registryFile.path}.tmp').existsSync(), isFalse);
      final load = await fs.load();
      expect(load.notice, ProfileNotice.none);
      expect(load.registry.active, id);
      // the pilot database is exactly where it was
      expect(_marker(p.join(tmp.path, DbLocation.fileName)), 'pilot');
    });
  });

  group('DbLocation per profile', () {
    setUp(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => call.method == 'getApplicationDocumentsDirectory'
            ? p.join(tmp.path, 'Documents')
            : p.join(tmp.path, 'Support'),
      );
    });
    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), null);
    });

    test('default profile: byte-identical single-store paths', () async {
      final support = p.join(tmp.path, 'Support');
      expect(await DbLocation.dbPath(), p.join(support, 'dreampos.sqlite'));
      expect((await DbLocation.photosDir()).path, p.join(support, 'product_photos'));
      expect(DbLocation.parkedFileFor(await DbLocation.dbPath()).path, p.join(support, 'parked_carts.json'));
      expect((await DbLocation.pendingRestoreFile()).path, p.join(support, 'dreampos.sqlite.restore'));
      expect((await DbLocation.backupsDir()).path, p.join(tmp.path, 'Documents', 'DreamPOS', 'backups'));
      expect(DbLocation.driftName, 'dreampos');
      expect(DbLocation.prefKey(deviceRegisterPrefKey), 'register_id');
    });

    test('activateProfile without a registry keeps the default profile', () async {
      final boot = await DbLocation.activateProfile();
      expect(DbLocation.activeProfileId, kDefaultProfileId);
      expect(boot, isNotNull);
      expect(StoreProfilesBoot.current, same(boot));
      expect(await DbLocation.dbPath(), p.join(tmp.path, 'Support', 'dreampos.sqlite'));
    });

    test('another profile: its own folder, backups, drift isolate and prefs', () async {
      final support = Directory(p.join(tmp.path, 'Support'));
      final fs = StoreProfilesFs(support);
      final reg = await fs.add(ProfileRegistry.single());
      final id = reg.active;
      await DbLocation.activateProfile();
      expect(DbLocation.activeProfileId, id);
      final dir = p.join(support.path, 'profiles', id);
      expect(await DbLocation.dbPath(), p.join(dir, 'dreampos.sqlite'));
      expect((await DbLocation.photosDir()).path, p.join(dir, 'product_photos'));
      expect(DbLocation.parkedFileFor(await DbLocation.dbPath()).path, p.join(dir, 'parked_carts.json'));
      expect((await DbLocation.backupsDir()).path, p.join(tmp.path, 'Documents', 'DreamPOS', 'backups', 'profiles', id));
      expect(DbLocation.driftName, 'dreampos-$id');
      expect(DbLocation.prefKey(deviceRegisterPrefKey), 'p.$id.register_id');

      final db = memoryDb();
      addTearDown(db.close);
      final svc = BackupService(db, () async => Directory(p.join(tmp.path, 'Documents')));
      expect((await svc.backupsDir()).path, p.join(tmp.path, 'Documents', 'DreamPOS', 'backups', 'profiles', id));
      expect((await svc.pendingRestoreFile()).path, p.join(dir, 'dreampos.sqlite.restore'));
    });

    test('a restore applies to the open profile only', () async {
      final support = p.join(tmp.path, 'Support');
      final fs = StoreProfilesFs(Directory(support));
      final id = (await fs.add(ProfileRegistry.single())).active;
      final pilot = p.join(support, 'dreampos.sqlite');
      final other = p.join(support, 'profiles', id, 'dreampos.sqlite');
      _sqlite(pilot, 'pilot');
      _sqlite('$pilot.restore', 'pilot-backup'); // staged for the default store
      _sqlite(other, 'other');
      _sqlite('$other.restore', 'other-backup');

      await DbLocation.activateProfile();
      expect(await DbLocation.applyPendingRestore(now: DateTime(2026, 12, 2)), isTrue);
      expect(_marker(other), 'other-backup');
      expect(_marker(pilot), 'pilot', reason: 'the default store is not touched from another profile');
      expect(File('$pilot.restore').existsSync(), isTrue, reason: 'applied when the default store is opened');
    });

    test('the register of this device is remembered per profile', () async {
      SharedPreferences.setMockInitialValues({'register_id': 'reg-pilot'});
      DbLocation.activeProfileId = 'abcd1234';
      final c = ProviderContainer();
      addTearDown(c.dispose);
      expect(await c.read(deviceRegisterProvider.future), isNull);
      await c.read(deviceRegisterProvider.notifier).set('reg-other');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('p.abcd1234.register_id'), 'reg-other');
      expect(prefs.getString('register_id'), 'reg-pilot');
    });
  });
}
