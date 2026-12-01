// Browser build (docs/WEB.md): the pure-Dart pieces of the web platform
// layer, run on the VM. The js_interop glue (IndexedDB, Web Locks, drift
// worker) is checked by hand in Chrome / Edge / Safari.
import 'dart:io' show HttpDate;
import 'dart:typed_data';

import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/db/web_db.dart';
import 'package:dreampos/core/platform/web/user_agent.dart';
import 'package:dreampos/modules/m22_data/data/http_date.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _sqliteHeader(int userVersion) {
  final b = Uint8List(100);
  b.setAll(0, 'SQLite format 3\u0000'.codeUnits);
  ByteData.sublistView(b).setUint32(60, userVersion);
  return b;
}

void main() {
  group('parseHttpDate (no dart:io in the browser)', () {
    test('IMF-fixdate equals dart:io HttpDate', () {
      for (final s in [
        'Sun, 06 Nov 1994 08:49:37 GMT',
        'Tue, 01 Dec 2026 18:59:01 GMT',
        'Thu, 29 Feb 2024 00:00:00 GMT',
      ]) {
        expect(parseHttpDate(s), HttpDate.parse(s), reason: s);
        expect(parseHttpDate(s).isUtc, isTrue);
      }
    });

    test('RFC 850 and asctime', () {
      expect(parseHttpDate('Sunday, 06-Nov-94 08:49:37 GMT'), DateTime.utc(1994, 11, 6, 8, 49, 37));
      expect(parseHttpDate('Sun Nov  6 08:49:37 1994'), DateTime.utc(1994, 11, 6, 8, 49, 37));
    });

    test('garbage is a FormatException', () {
      for (final s in ['', 'yesterday', 'Sun, 06 Xyz 1994 08:49:37 GMT', 'Sun, 06 Nov 1994 25:49:37 GMT']) {
        expect(() => parseHttpDate(s), throwsFormatException, reason: s);
      }
    });
  });

  test('UserAgentInfo: phones and tablets are mobile, desktops are not', () {
    const iphone = 'Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 '
        '(KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1';
    const android = 'Mozilla/5.0 (Linux; Android 14; SM-A546E) AppleWebKit/537.36 (KHTML, like Gecko) '
        'Chrome/131.0.0.0 Mobile Safari/537.36';
    const edge = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) '
        'Chrome/131.0.0.0 Safari/537.36 Edg/131.0.0.0';
    const ipad = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) '
        'Version/17.5 Safari/605.1.15';
    final i = UserAgentInfo.parse(iphone);
    expect((i.os, i.browser, i.isMobile, i.isIos), ('iOS', 'Safari', true, true));
    final a = UserAgentInfo.parse(android);
    expect((a.os, a.browser, a.isMobile), ('Android', 'Chrome', true));
    final e = UserAgentInfo.parse(edge);
    expect((e.os, e.browser, e.isMobile, e.label), ('Windows', 'Edge', false, 'Edge / Windows'));
    expect(UserAgentInfo.parse(ipad).os, 'macOS');
    expect(UserAgentInfo.parse(ipad, maxTouchPoints: 5).isIos, isTrue);
  });

  group('WebDb', () {
    test('restore bytes: SQLite header and schema checked', () {
      expect(WebDb.checkRestoreBytes(_sqliteHeader(7)), isNull);
      expect(WebDb.checkRestoreBytes(_sqliteHeader(0)), isNull);
      expect(WebDb.checkRestoreBytes(_sqliteHeader(8)), 'newer');
      expect(WebDb.checkRestoreBytes(Uint8List(100)), 'notSqlite');
      expect(WebDb.checkRestoreBytes(Uint8List(10)), 'notSqlite');
    });

    test('staged bytes are handed to drift once', () async {
      WebDb.stageInitialBytes(Uint8List.fromList([1, 2, 3]));
      expect(WebDb.restoreStaged, isTrue);
      expect(await WebDb.takeInitialBytes(), [1, 2, 3]);
      expect(await WebDb.takeInitialBytes(), isNull);
      expect(WebDb.restoreStaged, isFalse);
    });

    test('storage of an unsafe kind is flagged', () {
      WebDb.opened('opfsLocks', const {});
      expect(WebDb.storageUnsafe, isFalse);
      WebDb.opened('inMemory', const {'indexedDb'});
      expect(WebDb.storageUnsafe, isTrue);
      expect(WebDb.missingFeatures, {'indexedDb'});
      WebDb.storage = null;
    });
  });

  test('NewerDatabaseException is found as a type and through the worker text', () {
    expect(NewerDatabaseException.find(const NewerDatabaseException(9))?.fileSchema, 9);
    expect(NewerDatabaseException.find(Exception('DriftRemoteException: ${const NewerDatabaseException(8)}'))?.fileSchema,
        8);
    expect(NewerDatabaseException.find(StateError('other')), isNull);
  });
}
