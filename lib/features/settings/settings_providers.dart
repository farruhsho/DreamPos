import 'dart:io';

import 'package:drift/drift.dart';
import 'package:file_selector/file_selector.dart' show getSaveLocation;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/db/database.dart';
import '../../core/db/db_location.dart';
import '../../core/diagnostics/crash_log.dart';
import '../../core/platform/platform_info.dart';
import '../../core/platform/web_runtime.dart';
import '../../core/providers.dart';
import '../../modules/m22_data/application/backup_service.dart';
import '../../modules/m01_tenancy/domain/settings_logic.dart';

/// Documents directory resolver (overridden in tests with a temp dir).
final settingsDocumentsDirProvider = Provider<Future<Directory> Function()>((ref) => getApplicationDocumentsDirectory);

/// Path of the live database file (overridden in tests).
final settingsDbPathProvider = Provider<Future<String> Function()>((ref) => DbLocation.dbPath);

final backupServiceProvider = Provider<BackupService>(
  (ref) => BackupService(
    ref.watch(databaseProvider),
    ref.watch(settingsDocumentsDirProvider),
    dbPath: ref.watch(settingsDbPathProvider),
  ),
);

final backupsListProvider = FutureProvider.autoDispose<List<BackupInfo>>(
  (ref) => ref.watch(backupServiceProvider).list(),
);

final pendingRestoreProvider = FutureProvider.autoDispose<bool>(
  (ref) => ref.watch(backupServiceProvider).hasPendingRestore(),
);

final databasePathProvider = FutureProvider.autoDispose<String>(
  (ref) async => kIsWeb ? DbLocation.dbPath() : (await ref.watch(backupServiceProvider).databaseFile()).path,
);

/// Browser build: whether the browser promised to keep this site's data
/// (null: it cannot tell). Native builds: null.
final webStoragePersistedProvider = FutureProvider.autoDispose<bool?>((_) => WebRuntime.persistStorage());

/// True once any sale exists -> currency is locked.
final hasSalesProvider = StreamProvider<bool>((ref) => watchHasAnySale(ref.watch(databaseProvider)));

final activeProductCountProvider = StreamProvider<int>((ref) {
  final db = ref.watch(databaseProvider);
  return db
      .customSelect('SELECT COUNT(*) AS c FROM products WHERE deleted_at IS NULL', readsFrom: {db.products})
      .watchSingle()
      .map((r) => r.read<int>('c'));
});

/// Registers that are not deleted, by name.
final registersProvider = StreamProvider<List<Register>>((ref) {
  final db = ref.watch(databaseProvider);
  return (db.select(db.registers)
        ..where((r) => r.deletedAt.isNull())
        ..orderBy([(r) => OrderingTerm.asc(r.name)]))
      .watch();
});

/// Register bound to this device (shared_preferences, not synced; one key
/// per store profile, `DbLocation.prefKey`).
class DeviceRegisterNotifier extends AsyncNotifier<String?> {
  @override
  Future<String?> build() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(DbLocation.prefKey(deviceRegisterPrefKey));
  }

  Future<void> set(String? id) async {
    final prefs = await SharedPreferences.getInstance();
    if (id == null) {
      await prefs.remove(DbLocation.prefKey(deviceRegisterPrefKey));
    } else {
      await prefs.setString(DbLocation.prefKey(deviceRegisterPrefKey), id);
    }
    state = AsyncData(id);
  }
}

final deviceRegisterProvider = AsyncNotifierProvider<DeviceRegisterNotifier, String?>(DeviceRegisterNotifier.new);

class Diagnostics {
  Diagnostics(this.platform, this.dbSize, this.counts);
  final String platform;
  final int dbSize;
  final Map<String, int> counts;
}

String platformLabel() {
  if (kIsWeb) return PlatformInfo.osLabel();
  try {
    // Windows reports `"Майкрософт Windows 11 Pro" 10.0 (Build 26200)`:
    // drop the quotes and don't repeat the OS name when it is already there.
    final v = Platform.operatingSystemVersion.replaceAll('"', '').trim();
    final os = Platform.operatingSystem;
    return v.toLowerCase().contains(os) ? v : '$os $v';
  } catch (_) {
    return 'unknown';
  }
}

final diagnosticsProvider = FutureProvider.autoDispose<Diagnostics>((ref) async {
  final db = ref.watch(databaseProvider);
  return Diagnostics(platformLabel(), await databaseSizeBytes(db), await entityCounts(db));
});

/// Install date (created on first open of the settings).
final installedAtProvider = FutureProvider<DateTime>((ref) => ensureInstalledAt(ref.watch(databaseProvider)));

/// Crash log entries of the last 7 days (ПР‑127, «О программе»).
final crashLogCountProvider = FutureProvider.autoDispose<int?>((ref) async {
  final log = ref.watch(crashLogProvider);
  if (log == null) return null;
  return log.countSince(DateTime.now().subtract(const Duration(days: 7)));
});

/// «Сохранить журнал»: asks where to save (file_selector); null = cancelled.
/// Overridden in tests.
final crashLogSavePathProvider = Provider<Future<String?> Function(String suggestedName)>(
  (ref) => (name) async => (await getSaveLocation(suggestedName: name))?.path,
);

/// A section another screen asked Settings to open (the «Доступна новая
/// версия» strip opens «О программе»); Settings shows it and clears it.
class SettingsRequestedSection extends Notifier<String?> {
  @override
  String? build() => null;

  void request(String? section) => state = section;
}

final settingsRequestedSectionProvider =
    NotifierProvider<SettingsRequestedSection, String?>(SettingsRequestedSection.new);
