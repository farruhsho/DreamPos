import 'dart:io' show File;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/db/database.dart';
import '../core/db/db_location.dart';
import '../core/db/web_db_ops.dart' show webRestoreDone;
import '../core/money.dart';
import '../core/providers.dart';
import '../core/registries/audit_codes.g.dart';
import '../domain/posting/flags.dart';
import '../modules/m22_data/application/providers.dart' show bootSyncStatusProvider;
import '../modules/m22_data/data/sync_service.dart' show SyncService, SyncStatus;
import 'bootstrap_db_io.dart' if (dart.library.js_interop) 'bootstrap_db_web.dart';
import 'posting_setup.dart';

export 'bootstrap_db_io.dart' if (dart.library.js_interop) 'bootstrap_db_web.dart'
    show checkDatabaseFile, vacuumIntoReadOnly;

/// What [bootstrap] prepared before the first frame: the open database, the
/// UI language and the stored sync status, handed to the root
/// `ProviderScope` as [overrides].
///
/// When the database file was written by a NEWER DreamPOS ([newerSchema],
/// bridge 1.9 item 1) nothing was opened: [db] is null and main() shows the
/// blocking screen «База создана более новой версией DreamPOS».
class Bootstrap {
  const Bootstrap({
    required this.db,
    required this.uiLocale,
    required this.restored,
    this.newerSchema,
    this.migrationBackup,
    this.syncStatus,
  });

  final AppDatabase? db;

  /// UI language (device preference, default `ru`).
  final String uiLocale;

  /// A pending backup restore was applied on this start.
  final bool restored;

  /// `PRAGMA user_version` of a database file newer than this build's
  /// schema; the file was not opened (and not written).
  final int? newerSchema;

  /// Copy of the database taken before drift upgrades its schema (ПР‑134).
  final File? migrationBackup;

  /// The sync status as the database stored it (the store, its cached
  /// subscription): the app shows it until the sync engine read its state,
  /// so «Магазин телефонов» and the licence are right from the first frame.
  /// Null when it could not be read.
  final SyncStatus? syncStatus;

  /// The database belongs to a newer DreamPOS: only the blocking screen.
  bool get blocked => newerSchema != null;

  List<Override> get overrides => [
        databaseProvider.overrideWithValue(db!),
        uiLocaleProvider.overrideWith(() => UiLocaleNotifier(uiLocale)),
        bootSyncStatusProvider.overrideWithValue(syncStatus),
      ];
}

/// State of the database file before drift opens it.
enum DbFileState {
  /// No file (or a file without a schema yet): drift creates it.
  missing,

  /// Same schema as this build.
  current,

  /// An older schema: drift migrates it (a copy was taken first).
  older,

  /// A newer schema: this build must not open it (bridge 1.9 item 1).
  newer,

  /// The version could not be read; drift opens it as before.
  unreadable,
}

/// Result of [checkDatabaseFile].
typedef DbFileCheck = ({DbFileState state, int? userVersion, File? backup});

/// Composition root (SA §2.4 RP‑4, §2.6): everything that must happen before
/// the first frame, in this order:
/// 1. apply a pending backup restore (before the database is opened);
/// 2. check the schema version of the file (read-only): a newer file stops
///    here (bridge 1.9), an older one is copied (ПР‑134);
/// 3. register the posting kernel, open the database (build.posting_ek
///    refuses a database below v8) and audit the applied restore;
/// 4. load the currency, so amounts never flash in the wrong format;
/// 5. read the UI language;
/// 6. read the stored sync status (the store's subscription), so nothing
///    the subscription switches on reads as off while the app starts.
///
/// The parameters replace the platform pieces in tests. [checkDb] failing
/// (no platform paths in a test) is the same as an unreadable file.
// TODO(E5): org registry — one database file per organization and a
// ProviderContainer per active organization (RP‑3).
// TODO(E14): load the licence state for guard G4.
Future<Bootstrap> bootstrap({
  Future<bool> Function()? applyRestore,
  Future<DbFileCheck> Function()? checkDb,
  AppDatabase Function()? openDb,
  Future<SharedPreferences> Function()? prefs,
}) async {
  // Must run before the DB is opened (see DbLocation docs).
  final restored = await (applyRestore ?? DbLocation.applyPendingRestore)();
  DbFileCheck? check;
  try {
    check = await (checkDb ?? defaultCheckDatabase)();
  } catch (e) {
    debugPrint('Bootstrap: database file not checked: $e');
  }
  String? uiLocale;
  try {
    uiLocale = (await (prefs ?? SharedPreferences.getInstance)()).getString(UiLocaleNotifier.prefsKey);
  } catch (_) {}
  if (check?.state == DbFileState.newer) {
    return Bootstrap(db: null, uiLocale: uiLocale ?? 'ru', restored: restored, newerSchema: check!.userVersion);
  }
  installPosting();
  final db = (openDb ?? AppDatabase.new)();
  assertPostingEkSupported(db.schemaVersion);
  try {
    // Opens the database (and runs the migration) here, so a database of a
    // newer build is refused before anything else touches it: the web
    // build cannot check the version before opening (bootstrap_db_web.dart).
    await db.customSelect('SELECT 1').get();
  } catch (e) {
    final newer = NewerDatabaseException.find(e);
    if (newer == null) rethrow;
    try {
      await db.close();
    } catch (_) {}
    return Bootstrap(db: null, uiLocale: uiLocale ?? 'ru', restored: restored, newerSchema: newer.fileSchema);
  }
  if (restored) {
    await db.audit(AuditCodes.backupRestoreApplied);
    // R1: no store barcodes until this file synced again (device codes).
    await db.setSetting(AppDatabase.restoredUnsyncedSettingKey, '1');
    await webRestoreDone();
  }
  final backup = check?.backup;
  if (backup != null) {
    await db.audit(AuditCodes.backupAuto, entity: 'backup', details: backup.uri.pathSegments.last);
  }
  final settings = await db.select(db.settings).get();
  Money.currency = CurrencyConfig.fromSettings({for (final s in settings) s.key: s.value});
  SyncStatus? syncStatus;
  try {
    syncStatus = await SyncService.storedStatus(db);
  } catch (e) {
    debugPrint('Bootstrap: sync status not read: $e');
  }
  return Bootstrap(
      db: db, uiLocale: uiLocale ?? 'ru', restored: restored, migrationBackup: backup, syncStatus: syncStatus);
}
