// The access tables of a user (DB §3.2.2-§3.2.6; E5 G2a): role
// assignments, PIN verifiers by level and personal limits. One place reads
// and writes them for the 1.x screens (staff, sign-in, approvals), which keep
// the five roles of 1.x: a 1.x role is the template or the migration role
// «… (как в DreamPOS 1.x)» of lib/core/access/role_model.dart.
import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../core/access/role_model.dart';
import '../../../core/db/database.dart';
import '../../../core/permissions.dart';
import '../../../core/registries/permission_catalog.g.dart';
import '../../m01_tenancy/data/org_factory.dart';
import 'pin.dart';

/// What the 1.x screens know about one employee's access.
final class StaffAccess {
  const StaffAccess({
    required this.userId,
    required this.role,
    required this.maxDiscountPercent,
    required this.privileged,
    this.hasPin = false,
    this.failedAttempts = 0,
    this.lockLevel = 0,
    this.lockedUntil,
    this.approveLockedUntil,
  });

  final String userId;

  /// The 1.x role of the user's live assignments (the widest one).
  final Role role;

  /// Effective `pos.discount.manual.max_pct` (override -> roles; 100 = no limit).
  final double maxDiscountPercent;

  /// PIN level: the verifier lives in `user_pin_credentials` (DB §3.2.5).
  final bool privileged;
  final bool hasPin;
  final int failedAttempts;
  final int lockLevel;

  /// Sign-in lock of the verifier (INV-12).
  final DateTime? lockedUntil;

  /// Approver lock (`approve_locked_until`, UR §6.3).
  final DateTime? approveLockedUntil;

  bool lockedAt(DateTime t) => lockedUntil != null && lockedUntil!.isAfter(t);

  /// Locked as an approver: either lock.
  bool approverLockedAt(DateTime t) =>
      lockedAt(t) || (approveLockedUntil != null && approveLockedUntil!.isAfter(t));

  /// The later of the two locks (approver tiles).
  DateTime? approverLockedUntil(DateTime t) {
    final a = lockedAt(t) ? lockedUntil : null;
    final b = approveLockedUntil != null && approveLockedUntil!.isAfter(t) ? approveLockedUntil : null;
    if (a == null) return b;
    if (b == null) return a;
    return a.isAfter(b) ? a : b;
  }
}

/// A PIN verifier row of the table of the user's level.
final class PinCredential {
  const PinCredential({
    required this.table,
    required this.id,
    required this.userId,
    required this.branchId,
    required this.hash,
    required this.salt,
    this.failedAttempts = 0,
    this.lockLevel = 0,
    this.lockedUntil,
    this.approveFailedAttempts = 0,
    this.approveLockedUntil,
  });

  /// `user_pin_credentials` or `staff_pin_credentials`.
  final String table;
  final String id;
  final String userId;
  final String branchId;
  final String hash;
  final String salt;
  final int failedAttempts;
  final int lockLevel;
  final DateTime? lockedUntil;
  final int approveFailedAttempts;
  final DateTime? approveLockedUntil;

  bool get privileged => table == userPinTable;
  bool verifies(String pin) => PinHasher.verify(pin, salt, hash);
}

const userPinTable = 'user_pin_credentials';
const staffPinTable = 'staff_pin_credentials';

/// Seconds of a stored drift time stamp.
int _s(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;

DateTime? _ts(Object? v) => v is int ? DateTime.fromMillisecondsSinceEpoch(v * 1000) : null;

final Set<String> _privilegedKeys = {
  PermKeys.approvalsApprove,
  for (final s in PermissionCatalog.all)
    if (s.risk == PermRisk.critical) s.key,
};

final class AccessRecords {
  AccessRecords(this.db, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final AppDatabase db;
  final DateTime Function() _clock;

  Future<List<Map<String, Object?>>> _q(String sql, [List<Object?> args = const []]) async =>
      [for (final r in await db.customSelect(sql, variables: [for (final a in args) Variable(a)]).get()) r.data];

  /// The organization of the file and its main branch (created when the
  /// file has none yet: the setup wizard before its first user).
  Future<OrgDefaults> org() async => await OrgFactory(db).current() ?? await OrgFactory(db).ensure();

  /// Tables the reads below depend on (stream providers).
  Set<TableInfo> get readsFrom => {
        db.users, db.userRoles, db.roles, db.rolePermissions, db.userPermissionOverrides, //
        db.userPinCredentials, db.staffPinCredentials,
      };

  /// Access of every user of the file (deleted users too) at [at].
  Future<Map<String, StaffAccess>> all({DateTime? at}) => _load(null, at ?? _clock());

  /// Access of [userId] (null when the user does not exist).
  Future<StaffAccess?> of(String userId, {DateTime? at}) async => (await _load(userId, at ?? _clock()))[userId];

  Future<Map<String, StaffAccess>> _load(String? userId, DateTime at) async {
    final t = _s(at);
    final org = await OrgFactory(db).current();
    final branch = org?.branchId;
    final only = userId == null ? '' : ' AND u.id = ?';
    final args = userId == null ? const <Object?>[] : [userId];
    final users = await _q('SELECT u.id AS id, u.pin_min_length AS pml FROM users u WHERE 1 = 1$only', args);
    final roles = <String, List<Map<String, Object?>>>{};
    for (final r in await _q(
        'SELECT ur.user_id AS uid, r.id AS rid, r.template_code AS tc, r.based_on_template AS bt, r.is_legacy AS il '
        'FROM user_roles ur JOIN roles r ON r.id = ur.role_id JOIN users u ON u.id = ur.user_id '
        'WHERE ur.deleted_at IS NULL AND ur.revoked_at IS NULL AND r.deleted_at IS NULL '
        'AND (ur.valid_from IS NULL OR ur.valid_from <= ?) AND (ur.valid_to IS NULL OR ur.valid_to > ?) '
        '${branch == null ? '' : 'AND (ur.branch_id IS NULL OR ur.branch_id = ?)'}$only',
        [t, t, ?branch, ...args])) {
      (roles[r['uid']! as String] ??= []).add(r);
    }
    final roleIds = {for (final l in roles.values) for (final r in l) r['rid']! as String};
    // keys that make a level privileged, and the discount parameters, by role
    final privilegedRoles = <String>{};
    final discount = <String, double?>{}; // role -> max_pct (null = no limit); absent = no key
    if (roleIds.isNotEmpty) {
      final marks = List.filled(roleIds.length, '?').join(', ');
      for (final r in await _q(
          'SELECT role_id AS rid, permission_key AS k, params_json AS p FROM role_permissions '
          'WHERE deleted_at IS NULL AND role_id IN ($marks)',
          [...roleIds])) {
        final k = r['k']! as String;
        final rid = r['rid']! as String;
        if (_privilegedKeys.contains(k)) privilegedRoles.add(rid);
        if (k == PermKeys.posDiscountManual) discount[rid] = _pct(r['p']);
      }
    }
    final overrides = <String, double?>{};
    for (final r in await _q(
        "SELECT o.user_id AS uid, o.params_json AS p, o.branch_id AS b FROM user_permission_overrides o "
        "JOIN users u ON u.id = o.user_id WHERE o.permission_key = ? AND o.effect = 'limit' AND o.deleted_at IS NULL "
        '${branch == null ? 'AND o.branch_id IS NULL' : 'AND (o.branch_id IS NULL OR o.branch_id = ?)'}$only '
        'ORDER BY o.branch_id IS NULL',
        [PermKeys.posDiscountManual, ?branch, ...args])) {
      // the branch's exception first, then the «every branch» one
      overrides.putIfAbsent(r['uid']! as String, () => _pct(r['p']));
    }
    final out = <String, StaffAccess>{};
    for (final u in users) {
      final id = u['id']! as String;
      final mine = roles[id] ?? const [];
      var role = Role.cashier;
      var rank = roleRank.length;
      var ownerOrAdmin = false;
      var priv = false;
      double? limit;
      var hasKey = false;
      for (final r in mine) {
        final rr = roleOfRow(
            templateCode: r['tc'] as String?, basedOnTemplate: r['bt'] as String?, isLegacy: r['il'] == 1);
        final i = roleRank.indexOf(rr);
        if (i < rank) {
          rank = i;
          role = rr;
        }
        final tc = r['tc'] as String?;
        if (tc == RoleTemplateCodes.owner || tc == RoleTemplateCodes.admin) ownerOrAdmin = true;
        final rid = r['rid']! as String;
        if (privilegedRoles.contains(rid)) priv = true;
        if (discount.containsKey(rid)) {
          final v = discount[rid] ?? noLimitPct;
          if (!hasKey || v > limit!) limit = v;
          hasKey = true;
        }
      }
      final pml = (u['pml'] as num?)?.toInt() ?? 4;
      final privileged = isPrivilegedLevel(const [], ownerOrAdmin: ownerOrAdmin || priv, pinMinLength: pml);
      final cred = branch == null ? null : await credential(id, branch, privileged: privileged);
      out[id] = StaffAccess(
        userId: id,
        role: role,
        maxDiscountPercent: overrides[id] ?? (hasKey ? limit! : noLimitPct),
        privileged: privileged,
        hasPin: cred != null,
        failedAttempts: cred?.failedAttempts ?? 0,
        lockLevel: cred?.lockLevel ?? 0,
        lockedUntil: cred?.lockedUntil,
        approveLockedUntil: cred?.approveLockedUntil,
      );
    }
    return out;
  }

  /// The live verifier of [userId] in [branchId] from the table of the
  /// user's level; a row in the other table is ignored (DB §3.2.5).
  Future<PinCredential?> credential(String userId, String branchId, {required bool privileged}) async {
    final table = privileged ? userPinTable : staffPinTable;
    final rows = await _q(
        'SELECT * FROM $table WHERE user_id = ? AND branch_id = ? AND deleted_at IS NULL ORDER BY id LIMIT 1',
        [userId, branchId]);
    if (rows.isEmpty) return null;
    final r = rows.single;
    return PinCredential(
      table: table,
      id: r['id']! as String,
      userId: userId,
      branchId: branchId,
      hash: r['pin_hash']! as String,
      salt: r['pin_salt']! as String,
      failedAttempts: (r['failed_attempts'] as num?)?.toInt() ?? 0,
      lockLevel: (r['lock_level'] as num?)?.toInt() ?? 0,
      lockedUntil: _ts(r['locked_until']),
      approveFailedAttempts: (r['approve_failed_attempts'] as num?)?.toInt() ?? 0,
      approveLockedUntil: _ts(r['approve_locked_until']),
    );
  }

  /// Verifiers of the active users of [branchId] (each from its level's
  /// table): PIN-only sign-in, approvals and the uniqueness of a new PIN.
  Future<List<(User, PinCredential)>> activeCredentials(String branchId, {String? exceptUserId}) async {
    final access = await all();
    final users = await (db.select(db.users)
          ..where((u) => u.deletedAt.isNull() & u.isActive.equals(true))
          ..orderBy([(u) => OrderingTerm.asc(u.createdAt), (u) => OrderingTerm.asc(u.id)]))
        .get();
    final out = <(User, PinCredential)>[];
    for (final u in users) {
      if (u.id == exceptUserId) continue;
      final c = await credential(u.id, branchId, privileged: access[u.id]?.privileged ?? false);
      if (c != null) out.add((u, c));
    }
    return out;
  }

  // ------------------------------------------------------------ writes

  /// Assigns the 1.x [role] to [userId] (DB §3.2.4): the role row of the
  /// role (owner/admin every branch, others the main branch); every other
  /// live assignment of the user is revoked. Re-assigning a revoked role
  /// edits the same row. Moves the PIN verifier when the level changes.
  Future<void> assign1xRole(String userId, Role role, {String? actorId}) async {
    final o = await org();
    final now = _clock();
    final row = roleRowOf1x(role, o.orgId);
    final branch = row.allBranches ? null : o.branchId;
    final id = userRoleId(userId, row.roleId, branch);
    final before = await of(userId);
    await (db.update(db.userRoles)
          ..where((t) => t.userId.equals(userId) & t.id.isNotValue(id) & t.deletedAt.isNull() & t.revokedAt.isNull()))
        .write(UserRolesCompanion(revokedAt: Value(now), revokedBy: Value(actorId), updatedAt: Value(now)));
    final existing = await (db.select(db.userRoles)..where((t) => t.id.equals(id))).getSingleOrNull();
    if (existing == null) {
      await db.into(db.userRoles).insert(UserRolesCompanion.insert(
            id: id,
            userId: userId,
            roleId: row.roleId,
            branchId: Value(branch),
            grantedBy: Value(actorId),
            createdAt: Value(now),
            updatedAt: Value(now),
          ));
    } else if (existing.revokedAt != null || existing.deletedAt != null) {
      await (db.update(db.userRoles)..where((t) => t.id.equals(id))).write(UserRolesCompanion(
          revokedAt: const Value(null),
          revokedBy: const Value(null),
          deletedAt: const Value(null),
          validFrom: const Value(null),
          validTo: const Value(null),
          grantedBy: Value(actorId),
          updatedAt: Value(now)));
    }
    if (role == Role.owner) await OrgFactory(db).setPrimaryOwnerIfMissing(userId);
    final after = await of(userId);
    if (before != null && after != null && before.privileged != after.privileged) {
      await _moveCredential(userId, o.branchId, toPrivileged: after.privileged);
    }
  }

  /// Moves the verifier of [userId] to the table of its new level (DB
  /// §3.2.5 «Смена уровня»): same hash and salt (the 1.x PIN keeps working),
  /// the old row is soft-deleted.
  Future<void> _moveCredential(String userId, String branchId, {required bool toPrivileged}) async {
    final from = await credential(userId, branchId, privileged: !toPrivileged);
    if (from == null) return;
    await _upsertCredential(userId, branchId,
        privileged: toPrivileged, hash: from.hash, salt: from.salt, lockedUntil: from.lockedUntil);
  }

  /// Writes the PIN [pin] of [userId] (Р-8: `sha256_i20000`, epoch 1) into
  /// the table of the user's level in the main branch, resetting the
  /// counters; a row in the other table is soft-deleted.
  Future<void> writePin(String userId, String pin) async {
    final o = await org();
    final a = await of(userId);
    final salt = PinHasher.newSalt();
    await _upsertCredential(userId, o.branchId,
        privileged: a?.privileged ?? false, hash: PinHasher.hash(pin, salt), salt: salt);
  }

  /// Writes a ready verifier ([hash], [salt] of `sha256_i20000`) of
  /// [userId] into the table of the user's level (restore of a known
  /// verifier, test builders).
  Future<void> writePinVerifier(String userId, {required String hash, required String salt}) async {
    final o = await org();
    final a = await of(userId);
    await _upsertCredential(userId, o.branchId, privileged: a?.privileged ?? false, hash: hash, salt: salt);
  }

  Future<void> _upsertCredential(String userId, String branchId,
      {required bool privileged, required String hash, required String salt, DateTime? lockedUntil}) async {
    final now = _clock();
    final table = privileged ? userPinTable : staffPinTable;
    final other = privileged ? staffPinTable : userPinTable;
    final id = pinCredentialId(userId, branchId, privileged: privileged);
    await db.customStatement(
        'UPDATE $other SET deleted_at = ?, updated_at = ? WHERE user_id = ? AND branch_id = ? AND deleted_at IS NULL',
        [_s(now), _s(now), userId, branchId]);
    final exists = await _q('SELECT 1 FROM $table WHERE id = ?', [id]);
    if (exists.isEmpty) {
      await db.customStatement(
          'INSERT INTO $table (id, created_at, updated_at, user_id, branch_id, pin_hash, pin_salt, pin_algo, '
          'pin_iterations, pin_key_epoch, must_change, pin_set_at, failed_attempts, locked_until, lock_level) '
          'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 1, 0, ?, 0, ?, 0)',
          [id, _s(now), _s(now), userId, branchId, hash, salt, pinAlgoLegacy, pinIterationsLegacy, _s(now),
            lockedUntil == null ? null : _s(lockedUntil)]);
    } else {
      await db.customStatement(
          'UPDATE $table SET pin_hash = ?, pin_salt = ?, pin_algo = ?, pin_iterations = ?, pin_key_epoch = 1, '
          'must_change = 0, pin_set_at = ?, failed_attempts = 0, locked_until = ?, lock_level = 0, '
          '${privileged ? 'approve_failed_attempts = 0, approve_locked_until = NULL, ' : ''}'
          'deleted_at = NULL, updated_at = ? WHERE id = ?',
          [hash, salt, pinAlgoLegacy, pinIterationsLegacy, _s(now), lockedUntil == null ? null : _s(lockedUntil),
            _s(now), id]);
    }
    db.notifyUpdates({TableUpdate(table), TableUpdate(other)});
  }

  /// The personal discount limit of [userId] (DB §3.2.6, UR §10.3): a
  /// `limit` row for `pos.discount.manual` and `customers.discount.edit`
  /// («все филиалы») when [pct] differs from the roles' `max_pct`, none
  /// otherwise.
  Future<void> setDiscountLimit(String userId, double pct, {String? actorId}) async {
    final now = _clock();
    for (final key in const [PermKeys.posDiscountManual, PermKeys.customersDiscountEdit]) {
      final roleMax = await _roleMaxPct(userId, key);
      final id = overrideId(userId, key, null);
      final existing = await (db.select(db.userPermissionOverrides)..where((t) => t.id.equals(id))).getSingleOrNull();
      if (pct == roleMax) {
        if (existing != null && existing.deletedAt == null) {
          await (db.update(db.userPermissionOverrides)..where((t) => t.id.equals(id)))
              .write(UserPermissionOverridesCompanion(deletedAt: Value(now), updatedAt: Value(now)));
        }
        continue;
      }
      final params = jsonEncode({'max_pct': pct});
      if (existing == null) {
        await db.into(db.userPermissionOverrides).insert(UserPermissionOverridesCompanion.insert(
              id: id,
              userId: userId,
              permissionKey: key,
              paramsJson: Value(params),
              setBy: Value(actorId),
              createdAt: Value(now),
              updatedAt: Value(now),
            ));
      } else if (existing.paramsJson != params || existing.deletedAt != null || existing.effect != 'limit') {
        await (db.update(db.userPermissionOverrides)..where((t) => t.id.equals(id))).write(
            UserPermissionOverridesCompanion(
                effect: const Value('limit'),
                paramsJson: Value(params),
                setBy: Value(actorId),
                deletedAt: const Value(null),
                updatedAt: Value(now)));
      }
    }
  }

  /// `max_pct` of [key] over the live roles of [userId] (null = 100 %; no
  /// role with the key = 100 %, the rule of migration step M3).
  Future<double> _roleMaxPct(String userId, String key) async {
    final rows = await _q(
        'SELECT rp.params_json AS p FROM user_roles ur JOIN role_permissions rp ON rp.role_id = ur.role_id '
        'WHERE ur.user_id = ? AND ur.deleted_at IS NULL AND ur.revoked_at IS NULL AND rp.permission_key = ? '
        'AND rp.deleted_at IS NULL',
        [userId, key]);
    if (rows.isEmpty) return noLimitPct;
    var best = -1.0;
    for (final r in rows) {
      final v = _pct(r['p']) ?? noLimitPct;
      if (v > best) best = v;
    }
    return best;
  }
}

double? _pct(Object? json) {
  if (json == null) return null;
  final m = jsonDecode('$json');
  final v = m is Map ? m['max_pct'] : null;
  return v is num ? v.toDouble() : null;
}
