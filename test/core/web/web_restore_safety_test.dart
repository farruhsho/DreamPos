// Pure-Dart parts of the browser restore and storage warnings (docs/WEB.md,
// risks 1 and 12): timestamped before-restore copies, the restore marker,
// the storage risk shown above every screen.
import 'dart:convert';
import 'dart:typed_data';

import 'package:dreampos/app/web_storage_banner.dart';
import 'package:dreampos/core/db/web_db.dart';
import 'package:dreampos/core/db/web_db_ops.dart';
import 'package:dreampos/modules/m22_data/application/backup_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('before-restore copies', () {
    test('every restore gets its own key, never the old single key', () {
      final a = WebDb.beforeRestoreKey(DateTime.utc(2026, 12, 1, 10));
      final b = WebDb.beforeRestoreKey(DateTime.utc(2026, 12, 1, 10, 0, 1));
      expect(a, isNot(b));
      expect(a, isNot(WebDb.beforeRestorePrefix));
      expect(a, startsWith('${WebDb.beforeRestorePrefix}-'));
      expect(WebDb.beforeRestoreKey(DateTime.utc(2026, 12, 1, 10), 1), '$a-1');
    });

    test('the time is read back from the key', () {
      final t = DateTime.utc(2026, 12, 1, 9, 30, 15);
      expect(WebDb.beforeRestoreTime(WebDb.beforeRestoreKey(t)), t);
      expect(WebDb.beforeRestoreTime(WebDb.beforeRestoreKey(t, 2)), t);
      expect(WebDb.beforeRestoreTime('before-restore'), isNull);
      expect(WebDb.beforeRestoreTime('before-restore-x'), isNull);
    });

    test('copies and backups drop the same secret sync keys', () {
      expect(BackupService.backupExcludedSyncKeys, WebDb.secretSyncKeys);
      expect(WebDb.secretSyncKeys, containsAll(['refresh_token', 'push_inflight']));
    });
  });

  group('restore marker', () {
    test('round trip', () {
      final m = WebDb.decodeRestoreMarker(WebDb.encodeRestoreMarker(['before-restore-1', 'before-restore-1-1'], 2));
      expect(m!.copies, ['before-restore-1', 'before-restore-1-1']);
      expect(m.attempts, 2);
    });

    test('absent or unreadable marker means a first start', () {
      expect(WebDb.decodeRestoreMarker(null), isNull);
      expect(WebDb.decodeRestoreMarker(Uint8List.fromList([1, 2, 3])), isNull);
      expect(WebDb.decodeRestoreMarker(Uint8List.fromList(utf8.encode('{"copies":1}'))), isNull);
      expect(WebDb.restoreStep(null), 'copy');
    });

    test('a start that finds the marker never copies again; it rolls back after the limit', () {
      // The first start copied (attempts 1). Each failed start re-applies
      // without a new copy, so the copy of the real data is never replaced.
      expect(WebDb.restoreStep((copies: const ['k'], attempts: 1)), 'retry');
      expect(WebDb.restoreStep((copies: const ['k'], attempts: WebDb.restoreMaxAttempts - 1)), 'retry');
      expect(WebDb.restoreStep((copies: const ['k'], attempts: WebDb.restoreMaxAttempts)), 'rollback');
      expect(WebDb.restoreStep((copies: const <String>[], attempts: 99)), 'rollback');
    });

    test('native builds: the file check is the header check, nothing is listed', () async {
      expect(await verifyWebRestoreBytes(Uint8List(10)), 'notSqlite');
      expect(await beforeRestoreCopies(), isEmpty);
      expect(webRestoreResult(), isNull);
    });
  });

  group('storage risk', () {
    test('in-memory storage is the worst, then unsafe, then not persisted', () {
      expect(webStorageRisk(storage: 'inMemory', persisted: true), WebStorageRisk.lost);
      expect(webStorageRisk(storage: 'unsafeIndexedDb', persisted: true), WebStorageRisk.unsafe);
      expect(webStorageRisk(storage: 'opfsLocks', persisted: false), WebStorageRisk.notPersisted);
      expect(webStorageRisk(storage: 'opfsLocks', persisted: true), WebStorageRisk.none);
      expect(webStorageRisk(storage: 'sharedIndexedDb', persisted: null), WebStorageRisk.none);
    });

    test('a dismissed warning comes back after the snooze', () {
      final now = DateTime(2026, 12, 8, 12);
      expect(webStorageWarningSnoozed(null, now), isFalse);
      expect(webStorageWarningSnoozed('garbage', now), isFalse);
      expect(webStorageWarningSnoozed(DateTime(2026, 12, 8, 9).toIso8601String(), now), isTrue);
      expect(webStorageWarningSnoozed(DateTime(2026, 12, 1, 11).toIso8601String(), now), isFalse);
      expect(webStorageWarningSnoozed(DateTime(2026, 12, 9).toIso8601String(), now), isFalse);
    });

    testWidgets('native builds show the child only', (tester) async {
      WebDb.storage = 'inMemory';
      addTearDown(() => WebDb.storage = null);
      await tester.pumpWidget(const ProviderScope(
        child: Directionality(textDirection: TextDirection.ltr, child: WebStorageBanner(child: Text('app'))),
      ));
      expect(find.text('app'), findsOneWidget);
      expect(find.byKey(const ValueKey('web-storage-lost')), findsNothing);
    });
  });
}
