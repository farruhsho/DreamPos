// SA ПР‑131: the version comes only from pubspec.yaml (tool/gen_version.dart).
import 'dart:io';

import 'package:dreampos/core/app_version.g.dart';
import 'package:dreampos/modules/m01_tenancy/domain/settings_logic.dart' show appVersion;
import 'package:flutter_test/flutter_test.dart';

import '../../tool/gen_version.dart' as gen;
import '../helpers.dart';

void main() {
  test('generated constants equal pubspec.yaml', () {
    final v = gen.parsePubspecVersion(File('pubspec.yaml').readAsStringSync());
    expect(kAppVersion, v.version);
    expect(kAppBuild, v.build);
    expect(appVersion, kAppVersion);
    expect(kSyncProto, gen.syncProto);
  });

  test('generated file is up to date (gen_version --check)', () {
    final expected = gen.generateVersion(
      pubspec: File('pubspec.yaml').readAsStringSync(),
      database: File('lib/core/db/database.dart').readAsStringSync(),
    );
    expect(File('lib/core/app_version.g.dart').readAsStringSync().replaceAll('\r\n', '\n'), expected);
  });

  test('schema constant equals AppDatabase.schemaVersion', () async {
    final db = memoryDb();
    addTearDown(db.close);
    expect(kSchemaVersion, db.schemaVersion);
  });

  test('pubspec parser rejects a version without build', () {
    expect(() => gen.parsePubspecVersion('version: 1.2.3\n'), throwsFormatException);
    expect(gen.parsePubspecVersion('name: x\nversion: 1.12.0+142\n'), (version: '1.12.0', build: 142));
  });
}
