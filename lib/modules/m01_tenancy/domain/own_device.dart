// This installation's row of `devices` (DB §3.1.6; E5 G2a). Journals that
// name the device (`approval_requests.device_id`, NOT NULL) need it. A file
// migrated from a connected v7 register has it (M2: the cloud's device id and
// code); a standalone file gets it on first use: the cloud device id when
// there is one, otherwise a new id kept in `device_settings.own_device_id`,
// the register's device code or four letters derived from the id (the device
// registry of E7/G10 renames and binds it).
import 'package:drift/drift.dart';

import '../../../core/db/database.dart';
import '../../../core/db/sync_tables.dart' show deviceCodeSettingKey;
import '../data/org_factory.dart';

/// The `devices` key of this installation (device-local setting).
const ownDeviceSettingKey = 'own_device_id';

/// Id of this installation's `devices` row, created when missing.
Future<String> ensureOwnDevice(AppDatabase db, {DateTime Function()? clock}) async {
  Future<String?> one(String sql, [List<Object?> args = const []]) async {
    final r = await db.customSelect(sql, variables: [for (final a in args) Variable(a)]).get();
    if (r.isEmpty) return null;
    final v = r.first.data.values.first;
    return v == null ? null : '$v';
  }

  Future<bool> exists(String? id) async =>
      id != null && (await one('SELECT id FROM devices WHERE id = ? AND deleted_at IS NULL', [id])) != null;

  final cloudId = await one("SELECT value FROM sync_state WHERE key = 'device_id'");
  if (await exists(cloudId)) return cloudId!;
  final stored = await db.getSetting(ownDeviceSettingKey);
  if (await exists(stored)) return stored!;

  final id = cloudId ?? stored ?? newId();
  final now = (clock ?? DateTime.now)();
  final org = await OrgFactory(db).current() ?? await OrgFactory(db).ensure();
  var register = await db.getSetting('register_id');
  if (register != null && await one('SELECT id FROM registers WHERE id = ? AND deleted_at IS NULL', [register]) == null) {
    register = null;
  }
  // device code: the register's series when it is free, else letters of the id
  final codes = {for (final r in await db.customSelect('SELECT code FROM devices').get()) '${r.data['code']}'};
  var code = (await db.getSetting(deviceCodeSettingKey))?.trim().toUpperCase();
  if (code == null || !RegExp(r'^[A-Z]{1,4}$').hasMatch(code) || codes.contains(code)) {
    final hex = id.replaceAll('-', '');
    code = null;
    for (var i = 0; i + 4 <= hex.length && code == null; i++) {
      final c = String.fromCharCodes([
        for (var j = 0; j < 4; j++) 65 + int.parse(hex[i + j], radix: 16) % 26,
      ]);
      if (!codes.contains(c)) code = c;
    }
    code ??= 'ZZZZ';
  }
  // A register already bound to an active device row stays with it.
  if (register != null &&
      await one("SELECT id FROM devices WHERE register_id = ? AND status = 'active' AND deleted_at IS NULL",
              [register]) !=
          null) {
    register = null;
  }
  final s = now.millisecondsSinceEpoch ~/ 1000;
  await db.customStatement(
      'INSERT OR IGNORE INTO devices (id, created_at, updated_at, code, name, kind, platform, register_id, branch_id, '
      "status, schema_version, wipe_on_revoke) VALUES (?, ?, ?, ?, 'DreamPOS', ?, 'windows', ?, ?, 'active', 8, 0)",
      [id, s, s, code, register == null ? 'backoffice' : 'pos', register, org.branchId]);
  db.notifyUpdates({TableUpdate.onTable(db.devices)});
  await db.setSetting(ownDeviceSettingKey, id);
  return id;
}
