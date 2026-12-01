// Store profiles: several stores on one device (platform-plus R5b).
//
// Each profile is a separate data directory with its own database, photos
// and parked receipts. The DEFAULT profile is exactly today's layout and is
// never moved or renamed, so the pilot shop's file stays where it is:
//
//   <app-support>/dreampos.sqlite, product_photos/, parked_carts.json  ← "default"
//   <app-support>/profiles.json                                        ← registry
//   <app-support>/profiles/<id>/dreampos.sqlite, product_photos/, …    ← other stores
//
// No schema change: sync credentials, the protected refresh token, the
// device id/code and the subscription cache live in each database's
// `sync_state`, so they are per profile without extra work.
//
// Safety rules:
// * `profiles.json` is written only when a second profile is added.
// * A missing, unreadable or invalid registry ⇒ the default profile is
//   opened. Profile folders found on disk are still listed (recovered), the
//   damaged file is kept aside before it is ever replaced.
// * An active profile whose folder is missing ⇒ the default profile and a
//   notice. A new empty database is never created for the pilot by accident.
// * Nothing here deletes files: «Скрыть» only hides an entry from the list.
//
// Switching opens another database, which needs a fresh process (the drift
// isolate is shared by name and some values are process-wide statics), so a
// switch writes the registry and the app restarts (see the controller in
// modules/m22_data/application/store_profiles.dart).
//
// E5 (org registry) is expected to import this registry (id → organization).
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;

/// Id of the profile that keeps today's paths.
const kDefaultProfileId = 'default';

final _idRe = RegExp(r'^[a-z0-9]{8}$');

/// A valid id of a non-default profile (`[a-z0-9]{8}`).
bool isValidProfileId(String id) => _idRe.hasMatch(id);

/// One store on this device.
class StoreProfile {
  const StoreProfile({
    required this.id,
    this.label,
    this.storeId,
    this.createdAt,
    this.hidden = false,
    this.customLabel = false,
  });

  final String id;

  /// Store name shown in the list (kept in step with the store's name when
  /// the profile is open); null: not known yet.
  final String? label;

  /// Cloud store id once known (for E5 import); informational only.
  final String? storeId;
  final DateTime? createdAt;

  /// Hidden from the switch list («Скрыть»); the files are kept.
  final bool hidden;

  /// [label] was typed by the user («Переименовать в списке»): it is no
  /// longer replaced by the store's name when the profile is opened.
  final bool customLabel;

  bool get isDefault => id == kDefaultProfileId;

  StoreProfile copyWith({String? label, String? storeId, bool? hidden}) => StoreProfile(
    id: id,
    label: label ?? this.label,
    storeId: storeId ?? this.storeId,
    createdAt: createdAt,
    hidden: hidden ?? this.hidden,
    customLabel: customLabel,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    if (label != null) 'label': label,
    if (storeId != null) 'storeId': storeId,
    if (createdAt != null) 'createdAt': createdAt!.toUtc().toIso8601String(),
    if (hidden) 'hidden': true,
    if (customLabel && label != null) 'customLabel': true,
  };

  /// Null when [j] is not a valid entry.
  static StoreProfile? fromJson(Object? j) {
    if (j is! Map) return null;
    final id = j['id'];
    if (id is! String || (id != kDefaultProfileId && !isValidProfileId(id))) return null;
    final label = j['label'];
    final storeId = j['storeId'];
    final created = j['createdAt'];
    final hidden = j['hidden'];
    final validLabel = label is String && label.trim().isNotEmpty ? label.trim() : null;
    return StoreProfile(
      id: id,
      label: validLabel,
      storeId: storeId is String && storeId.isNotEmpty ? storeId : null,
      createdAt: created is String ? DateTime.tryParse(created) : null,
      hidden: hidden == true,
      customLabel: validLabel != null && j['customLabel'] == true,
    );
  }
}

/// Content of `profiles.json`.
class ProfileRegistry {
  ProfileRegistry({required this.active, required List<StoreProfile> profiles, this.previous})
    : profiles = List.unmodifiable(profiles);

  static const version = 1;

  /// Only the default profile (no registry file yet).
  factory ProfileRegistry.single() =>
      ProfileRegistry(active: kDefaultProfileId, profiles: const [StoreProfile(id: kDefaultProfileId)]);

  /// Id of the profile opened on start.
  final String active;

  /// Profile that was open before [active] (the onboarding of a freshly
  /// added store offers to go back to it).
  final String? previous;

  /// All profiles, the default one first.
  final List<StoreProfile> profiles;

  StoreProfile get current => byId(active) ?? profiles.first;

  StoreProfile? byId(String? id) => profiles.where((e) => e.id == id).firstOrNull;

  /// Profiles offered in the switch list (not hidden; the open one always).
  List<StoreProfile> get visible => [
    for (final e in profiles)
      if (!e.hidden || e.id == active) e,
  ];

  /// More than one store to choose from.
  bool get hasChoice => visible.length > 1;

  /// 1-based position of [id] among [visible] (0 when not listed).
  int positionOf(String id) => visible.indexWhere((e) => e.id == id) + 1;

  ProfileRegistry copyWith({String? active, String? previous, bool clearPrevious = false, List<StoreProfile>? profiles}) =>
      ProfileRegistry(
        active: active ?? this.active,
        previous: clearPrevious ? null : (previous ?? this.previous),
        profiles: profiles ?? this.profiles,
      );

  /// [profiles] with [id] replaced by [f] of it.
  ProfileRegistry update(String id, StoreProfile Function(StoreProfile) f) =>
      copyWith(profiles: [for (final e in profiles) e.id == id ? f(e) : e]);

  String encode() => const JsonEncoder.withIndent('  ').convert({
    'v': version,
    'active': active,
    if (previous != null) 'previous': previous,
    'profiles': [for (final e in profiles) e.toJson()],
  });

  /// Parses [raw]; null when it is not a valid registry. Duplicate or bad
  /// entries are dropped, the default profile is always present (first) and
  /// an unknown [active] falls back to the default profile.
  static ProfileRegistry? parse(String raw) {
    Object? j;
    try {
      j = jsonDecode(raw);
    } catch (_) {
      return null;
    }
    if (j is! Map || j['v'] != version || j['profiles'] is! List) return null;
    final seen = <String>{};
    final list = <StoreProfile>[];
    for (final e in j['profiles'] as List) {
      final sp = StoreProfile.fromJson(e);
      if (sp == null || !seen.add(sp.id)) continue;
      list.add(sp);
    }
    final def = list.where((e) => e.isDefault).firstOrNull ?? const StoreProfile(id: kDefaultProfileId);
    final ordered = [def, ...list.where((e) => !e.isDefault)];
    final active = j['active'];
    final previous = j['previous'];
    final ids = {for (final e in ordered) e.id};
    return ProfileRegistry(
      active: active is String && ids.contains(active) ? active : kDefaultProfileId,
      previous: previous is String && ids.contains(previous) ? previous : null,
      profiles: ordered,
    );
  }
}

/// Why the start did not open the profile the registry asked for.
enum ProfileNotice {
  none,

  /// `profiles.json` could not be read: the default profile was opened.
  registryUnreadable,

  /// The folder of the active profile is missing: the default profile was
  /// opened.
  profileMissing,
}

/// The registry as found on start, after the safety fallbacks.
class ProfileLoad {
  const ProfileLoad(this.registry, {this.notice = ProfileNotice.none, this.missingId});
  final ProfileRegistry registry;
  final ProfileNotice notice;

  /// Id of the profile that was asked for but could not be opened.
  final String? missingId;
}

/// File operations on the registry and the profile folders, rooted at the
/// app-support directory [supportDir] (injected in tests).
class StoreProfilesFs {
  StoreProfilesFs(this.supportDir, {Random? random}) : _random = random ?? Random.secure();

  final Directory supportDir;
  final Random _random;

  static const registryName = 'profiles.json';
  static const profilesDirName = 'profiles';

  File get registryFile => File(p.join(supportDir.path, registryName));

  /// Data folder of profile [id]: the app-support dir itself for the default.
  Directory dirOf(String id) => Directory(profileDirPath(supportDir.path, id));

  /// Path rule shared with `DbLocation`.
  static String profileDirPath(String supportDir, String id) =>
      id == kDefaultProfileId ? supportDir : p.join(supportDir, profilesDirName, id);

  /// Reads the registry with the fallbacks described at the top of the file.
  Future<ProfileLoad> load() async {
    final f = registryFile;
    if (!await f.exists()) return ProfileLoad(ProfileRegistry.single());
    ProfileRegistry? reg;
    try {
      reg = ProfileRegistry.parse(await f.readAsString());
    } catch (_) {
      reg = null;
    }
    if (reg == null) {
      return ProfileLoad(await _recovered(), notice: ProfileNotice.registryUnreadable);
    }
    if (reg.active != kDefaultProfileId && !await dirOf(reg.active).exists()) {
      return ProfileLoad(
        reg.copyWith(active: kDefaultProfileId, clearPrevious: true),
        notice: ProfileNotice.profileMissing,
        missingId: reg.active,
      );
    }
    return ProfileLoad(reg);
  }

  /// Default + the profile folders found on disk (the registry was damaged).
  Future<ProfileRegistry> _recovered() async {
    final found = <StoreProfile>[];
    final root = Directory(p.join(supportDir.path, profilesDirName));
    try {
      if (await root.exists()) {
        await for (final e in root.list(followLinks: false)) {
          final id = p.basename(e.path);
          if (e is Directory && isValidProfileId(id)) found.add(StoreProfile(id: id));
        }
      }
    } catch (_) {/* default only */}
    found.sort((a, b) => a.id.compareTo(b.id));
    return ProfileRegistry(active: kDefaultProfileId, profiles: [const StoreProfile(id: kDefaultProfileId), ...found]);
  }

  /// Writes [reg] atomically (temporary file + rename). A registry file that
  /// cannot be parsed is first kept aside as `profiles.json.bad-<ts>`.
  Future<void> save(ProfileRegistry reg, {DateTime? now}) async {
    await supportDir.create(recursive: true);
    final f = registryFile;
    if (await f.exists()) {
      String? old;
      try {
        old = await f.readAsString();
      } catch (_) {}
      if (old == null || ProfileRegistry.parse(old) == null) {
        final ts = (now ?? DateTime.now()).toIso8601String().replaceAll(RegExp(r'[:.]'), '-');
        try {
          await f.copy('${f.path}.bad-$ts');
        } catch (_) {/* the new registry is still written */}
      }
    }
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(reg.encode(), flush: true);
    await tmp.rename(f.path);
  }

  /// A fresh id that has no folder yet.
  Future<String> newId() async {
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    for (;;) {
      final id = List.generate(8, (_) => chars[_random.nextInt(chars.length)]).join();
      if (!await dirOf(id).exists()) return id;
    }
  }

  /// Adds an empty profile (its folder is created, no database yet) and
  /// makes it active; [reg.active] becomes `previous`. Returns the new
  /// registry (already saved).
  Future<ProfileRegistry> add(ProfileRegistry reg, {DateTime? now}) async {
    final id = await newId();
    await dirOf(id).create(recursive: true);
    final next = reg.copyWith(
      active: id,
      previous: reg.active,
      profiles: [...reg.profiles, StoreProfile(id: id, createdAt: now ?? DateTime.now())],
    );
    await save(next, now: now);
    return next;
  }
}

/// What `main()` found before the database was opened; null in tests and on
/// the web (store profiles are not available there).
class StoreProfilesBoot {
  const StoreProfilesBoot(this.fs, this.load);
  final StoreProfilesFs fs;
  final ProfileLoad load;

  static StoreProfilesBoot? current;
}
