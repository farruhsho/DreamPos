import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../core/db/database.dart';
import '../core/providers.dart';
import '../modules/m22_data/application/backup_service.dart';
import '../modules/m22_data/application/update_controller.dart';
import '../modules/m01_tenancy/domain/settings_logic.dart';
import '../core/registries/audit_codes.g.dart';

/// Daily automatic backup (setting `auto_backup_daily` = '1').
/// Checked 10 s after the shell starts and then hourly, because a till often
/// runs for days without restart. These copies are named `auto-daily-…` and
/// only the newest [BackupService.dailyBackupKeep] are kept; backups made by
/// hand are never deleted automatically.
Future<bool> runAutoBackupIfDue(AppDatabase db, {DateTime? now, BackupService? service}) async {
  if (await db.getSetting(SettingKeys.autoBackupDaily) != '1') return false;
  final t = now ?? DateTime.now();
  final last = DateTime.tryParse(await db.getSetting(SettingKeys.lastBackupAt) ?? '');
  if (last != null && t.toUtc().difference(last.toUtc()) < const Duration(hours: 24)) {
    return false;
  }
  final svc = service ?? BackupService(db, getApplicationDocumentsDirectory);
  await svc.create(now: t, daily: true);
  await db.audit(AuditCodes.backupAuto);
  return true;
}

/// First appcast check after sign-in.
const updateFirstCheck = Duration(seconds: 5);

/// Appcast check while the app stays open.
const updateCheckEvery = Duration(hours: 1);

final backgroundJobsProvider = Provider<void>((ref) {
  // Web build (docs/WEB.md): no backup folder and no installer; the cloud
  // sync protects the data and a reload loads the new version.
  if (kIsWeb) return;
  final db = ref.watch(databaseProvider);
  var busy = false;
  Future<void> tick() async {
    if (busy) return;
    busy = true;
    try {
      await runAutoBackupIfDue(db);
    } catch (e, st) {
      debugPrint('Auto backup failed: $e\n$st');
    } finally {
      busy = false;
    }
  }

  final first = Timer(const Duration(seconds: 10), tick);
  final hourly = Timer.periodic(const Duration(hours: 1), (_) => tick());
  // Appcast check (SA §11.5 asked for «at start and every 6 h»; the owner
  // asked on 2026-12-04 that a new version reach the tills the same day):
  // [updateFirstCheck] after sign-in, every [updateCheckEvery], and when the
  // app comes back to the front, at most every 15 min. A build without an
  // update URL never checks (ПР‑133).
  Future<void> updateTick({bool always = false}) async {
    try {
      final ctl = ref.read(updateControllerProvider.notifier);
      await (always ? ctl.check(silent: true) : ctl.checkIfStale());
    } catch (e) {
      debugPrint('Update check failed: $e');
    }
  }

  final firstUpdate = Timer(updateFirstCheck, () => updateTick(always: true));
  final updates = Timer.periodic(updateCheckEvery, (_) => updateTick(always: true));
  final life = AppLifecycleListener(onResume: updateTick);
  ref.onDispose(() {
    first.cancel();
    hourly.cancel();
    firstUpdate.cancel();
    updates.cancel();
    life.dispose();
  });
});
