// Organization registry of this device (SA ПР-103 F-1/F-2, E5_SCHEMA_FREEZE
// §2.12, Р-24): `org_registry.json` in the application-support folder,
// `{org_id, db_path, environment, last_opened_at}` per database file.
//
// Minimal form of E5 G1b: an entry is written only after a successful (not a
// rehearsal) migration of a v7 file (F-2: the file stays where it is); a v8
// file with an entry must hold the same organization (F-1). A re-migration
// of the same path (a restored pre-v8 copy, a retry after a failure) takes
// the organization id from here (OQ-E5-26). The demo organization,
// switching and removal (F-3 … F-6) come in E5 G10.
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// One organization file of this device.
final class OrgRegistryEntry {
  const OrgRegistryEntry({
    required this.orgId,
    required this.dbPath,
    required this.environment,
    required this.lastOpenedAt,
  });

  final String orgId;
  final String dbPath;

  /// test | production (D-026).
  final String environment;
  final DateTime lastOpenedAt;

  Map<String, Object?> toJson() => {
        'org_id': orgId,
        'db_path': dbPath,
        'environment': environment,
        'last_opened_at': lastOpenedAt.toUtc().toIso8601String(),
      };

  static OrgRegistryEntry? fromJson(Object? j) {
    if (j is! Map) return null;
    final org = j['org_id'];
    final path = j['db_path'];
    if (org is! String || path is! String || org.isEmpty || path.isEmpty) return null;
    return OrgRegistryEntry(
      orgId: org,
      dbPath: path,
      environment: j['environment'] is String ? j['environment'] as String : 'production',
      lastOpenedAt: DateTime.tryParse('${j['last_opened_at']}') ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
  }
}

/// `org_registry.json` (path injectable for tests).
final class OrgRegistry {
  OrgRegistry(this.file);

  /// The registry next to the database folder of this device.
  OrgRegistry.inDir(Directory dir) : file = File(p.join(dir.path, fileName));

  static const fileName = 'org_registry.json';

  final File file;

  /// Same file on Windows despite case or separators.
  static String key(String dbPath) {
    final n = p.normalize(p.absolute(dbPath));
    return Platform.isWindows ? n.toLowerCase() : n;
  }

  /// Every entry; an unreadable file reads as empty (it is rewritten on the
  /// next record, the old content kept as `.bad`).
  Future<List<OrgRegistryEntry>> entries() async {
    if (!await file.exists()) return const [];
    try {
      final j = jsonDecode(await file.readAsString());
      final list = j is Map ? j['orgs'] : null;
      if (list is! List) return const [];
      return [for (final e in list) ?OrgRegistryEntry.fromJson(e)];
    } on FormatException {
      return const [];
    }
  }

  /// The entry of the database file at [dbPath].
  Future<OrgRegistryEntry?> entryFor(String dbPath) async {
    final k = key(dbPath);
    for (final e in await entries()) {
      if (key(e.dbPath) == k) return e;
    }
    return null;
  }

  /// Adds or replaces the entry of [entry.dbPath] (written to a temporary file,
  /// then renamed: a crash never leaves half a registry).
  Future<void> record(OrgRegistryEntry entry) async {
    final k = key(entry.dbPath);
    final list = [for (final e in await entries()) if (key(e.dbPath) != k) e, entry];
    await file.parent.create(recursive: true);
    if (await file.exists()) {
      try {
        jsonDecode(await file.readAsString());
      } on FormatException {
        await file.copy('${file.path}.bad');
      }
    }
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(
        const JsonEncoder.withIndent('  ').convert({'schema': 1, 'orgs': [for (final e in list) e.toJson()]}),
        flush: true);
    await tmp.rename(file.path);
  }
}
