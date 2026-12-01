// Data of the platform console (D-027, docs/specs/platform-admin.md): what
// [PlatformApi] reads from Firestore. Plain immutable values; timestamps are
// parsed from the Firestore ISO strings (null when absent or malformed).
import '../../modules/m22_data/data/transport.dart';
export 'subscription.dart';

DateTime? _time(Object? v) => v is String ? DateTime.tryParse(v)?.toLocal() : null;
String? _str(Object? v) => v is String ? v : null;
int _int(Object? v) => v is int ? v : 0;

/// Cloud role of the signed-in account on the platform (separate from the
/// shop roles owner / admin / cashier).
enum PlatformRole {
  /// The one account that claimed the platform with the one-time code.
  owner,

  /// Appointed by the owner; manages stores and accounts, not admins.
  superAdmin,

  /// Neither (a store member or a stranger).
  none,
}

/// What the signed-in account may do on the platform.
class PlatformAccess {
  const PlatformAccess({required this.claimed, required this.role, this.deactivated = false, this.deactivatedReason});

  /// `platform/config` exists (someone claimed the platform). False: the
  /// console offers «Регистрация владельца платформы».
  final bool claimed;
  final PlatformRole role;

  /// A super admin record of this account exists but was deactivated.
  final bool deactivated;

  /// Why the owner deactivated it (shown on «Нет доступа»).
  final String? deactivatedReason;

  bool get isAdmin => role != PlatformRole.none;
  bool get isOwner => role == PlatformRole.owner;

  @override
  bool operator ==(Object other) =>
      other is PlatformAccess &&
      other.claimed == claimed &&
      other.role == role &&
      other.deactivated == deactivated &&
      other.deactivatedReason == deactivatedReason;
  @override
  int get hashCode => Object.hash(claimed, role, deactivated, deactivatedReason);
  @override
  String toString() => 'PlatformAccess(claimed=$claimed, ${role.name}${deactivated ? ', deactivated' : ''})';
}

/// One page of a paged listing; [nextPageToken] null on the last page.
class PlatformPage<T> {
  const PlatformPage(this.items, this.nextPageToken);
  final List<T> items;
  final String? nextPageToken;
  bool get hasMore => nextPageToken != null;
}

/// `platformAdmins/{uid}`: a super admin.
class PlatformAdmin {
  const PlatformAdmin({
    required this.uid,
    required this.email,
    required this.name,
    required this.active,
    this.createdAt,
    this.createdBy,
    this.updatedAt,
    this.deactivatedReason,
  });

  factory PlatformAdmin.fromFields(String uid, Map<String, Object?> f) => PlatformAdmin(
        uid: uid,
        email: _str(f['email']) ?? '',
        name: _str(f['name']) ?? '',
        active: f['active'] == true,
        createdAt: _time(f['createdAt']),
        createdBy: _str(f['createdBy']),
        updatedAt: _time(f['updatedAt']),
        deactivatedReason: _str(f['deactivatedReason']),
      );

  final String uid;
  final String email;
  final String name;
  final bool active;
  final DateTime? createdAt;
  final String? createdBy;

  /// Last deactivation / reactivation / rename.
  final DateTime? updatedAt;

  /// Reason of the last deactivation (kept after a reactivation).
  final String? deactivatedReason;

  @override
  String toString() => 'PlatformAdmin($email, active=$active)';
}

/// `stores/{store}` as platform admins see it.
class PlatformStore {
  const PlatformStore({
    required this.id,
    required this.name,
    required this.environment,
    this.createdBy,
    this.createdByAdmin,
    this.createdAt,
    this.changeCount = 0,
    this.deviceCount = 0,
    this.hasData = false,
    this.blocked = false,
    this.blockedReason,
    this.blockedBy,
    this.blockedAt,
    this.plan,
    this.notes,
  });

  factory PlatformStore.fromFields(String id, Map<String, Object?> f) => PlatformStore(
        id: id,
        name: _str(f['name']) ?? '',
        environment: StoreEnvironment.parse(_str(f['environment'])),
        createdBy: _str(f['createdBy']),
        createdByAdmin: _str(f['createdByAdmin']),
        createdAt: _time(f['createdAt']),
        changeCount: _int(f['nextSeq']),
        deviceCount: _int(f['nextCode']),
        hasData: f['hasData'] == true,
        blocked: f['blocked'] == true,
        blockedReason: _str(f['blockedReason']),
        blockedBy: _str(f['blockedBy']),
        blockedAt: _time(f['blockedAt']),
        plan: _str(f['plan']),
        notes: _str(f['notes']),
      );

  final String id;
  final String name;
  final StoreEnvironment environment;

  /// uid of the owner account (the creator, or the client of
  /// [PlatformApi.createStoreForClient]).
  final String? createdBy;

  /// uid of the platform admin who created the store for a client.
  final String? createdByAdmin;
  final DateTime? createdAt;

  /// Changes in the log (`nextSeq`: the log is gap-free).
  final int changeCount;

  /// Registers ever registered (`nextCode`).
  final int deviceCount;
  final bool hasData;
  final bool blocked;

  /// Reason of the last block / unblock.
  final String? blockedReason;
  final String? blockedBy;
  final DateTime? blockedAt;
  final String? plan;
  final String? notes;

  @override
  String toString() => 'PlatformStore($id, $name, ${environment.wire}${blocked ? ', blocked' : ''})';
}

/// `stores/{store}/members/{uid}` (+ the account's profile when readable).
class PlatformMember {
  const PlatformMember({
    required this.uid,
    required this.role,
    this.addedAt,
    this.addedBy,
    this.removed = false,
    this.removedAt,
    this.removedBy,
    this.removedReason,
    this.email,
    this.accountBlocked = false,
  });

  factory PlatformMember.fromFields(String uid, Map<String, Object?> f, {Map<String, Object?>? profile}) =>
      PlatformMember(
        uid: uid,
        role: _str(f['role']) ?? '',
        addedAt: _time(f['addedAt']),
        addedBy: _str(f['addedBy']),
        removed: f['removed'] == true,
        removedAt: _time(f['removedAt']),
        removedBy: _str(f['removedBy']),
        removedReason: _str(f['removedReason']),
        email: _str(profile?['email']),
        accountBlocked: profile?['blocked'] == true,
      );

  final String uid;

  /// `owner` or `admin` (cloud membership role, not the shop role).
  final String role;
  final DateTime? addedAt;
  final String? addedBy;

  /// Removed by a platform admin (the document is kept, never deleted).
  final bool removed;
  final DateTime? removedAt;
  final String? removedBy;
  final String? removedReason;

  /// From `profiles/{uid}`; null when the account never wrote a profile.
  final String? email;
  final bool accountBlocked;
}

/// `stores/{store}/devices/{deviceId}`: a register.
class PlatformDevice {
  const PlatformDevice({required this.id, required this.code, required this.name, this.createdAt, this.lastSeenAt});

  factory PlatformDevice.fromFields(String id, Map<String, Object?> f) => PlatformDevice(
        id: id,
        code: _str(f['code']) ?? '',
        name: _str(f['name']) ?? '',
        createdAt: _time(f['createdAt']),
        lastSeenAt: _time(f['lastSeenAt']),
      );

  final String id;
  final String code;
  final String name;
  final DateTime? createdAt;

  /// Last push of this register (its own clock).
  final DateTime? lastSeenAt;
}

/// A store with its members and registers.
class PlatformStoreDetail {
  const PlatformStoreDetail({required this.store, required this.members, required this.devices});
  final PlatformStore store;

  /// Members ordered: active first, then by e-mail / uid.
  final List<PlatformMember> members;

  /// Registers ordered by code (A, B, … Z, AA…).
  final List<PlatformDevice> devices;

  /// Latest [PlatformDevice.lastSeenAt] (last activity of the store).
  DateTime? get lastActivityAt {
    DateTime? out;
    for (final d in devices) {
      final t = d.lastSeenAt;
      if (t != null && (out == null || t.isAfter(out))) out = t;
    }
    return out;
  }
}

/// `profiles/{uid}`: a cloud account.
class PlatformProfile {
  const PlatformProfile({
    required this.uid,
    required this.email,
    this.displayName,
    this.createdAt,
    this.lastSeenAt,
    this.blocked = false,
    this.blockedReason,
    this.blockedBy,
    this.blockedAt,
    this.emailVerified = false,
  });

  factory PlatformProfile.fromFields(String uid, Map<String, Object?> f) => PlatformProfile(
        uid: uid,
        email: _str(f['email']) ?? '',
        displayName: _str(f['displayName']),
        createdAt: _time(f['createdAt']),
        lastSeenAt: _time(f['lastSeenAt']),
        blocked: f['blocked'] == true,
        blockedReason: _str(f['blockedReason']),
        blockedBy: _str(f['blockedBy']),
        blockedAt: _time(f['blockedAt']),
        emailVerified: f['emailVerified'] == true,
      );

  final String uid;
  final String email;

  /// Firebase Auth verified the e-mail (as of the account's last sign-in).
  /// Unverified: anyone may have signed up with that address.
  final bool emailVerified;
  final String? displayName;
  final DateTime? createdAt;

  /// Last sign-in (from a register or the console).
  final DateTime? lastSeenAt;
  final bool blocked;
  final String? blockedReason;
  final String? blockedBy;
  final DateTime? blockedAt;

  @override
  String toString() => 'PlatformProfile($email${blocked ? ', blocked' : ''})';
}

/// A store an account belongs to (`users/{uid}/stores/{store}` + its member
/// document).
class PlatformMembership {
  const PlatformMembership({
    required this.storeId,
    required this.storeName,
    required this.environment,
    this.role,
    this.removed = false,
  });
  final String storeId;
  final String storeName;
  final StoreEnvironment environment;

  /// Null when the member document is missing.
  final String? role;
  final bool removed;
}

/// What [PlatformApi.addMember] did.
enum MemberAddResult {
  /// A new member, or a removed one added back.
  added,

  /// Already an active member: its role was changed to the requested one.
  roleChanged,

  /// Already an active member with this role: nothing was written.
  unchanged,
}

/// Counts for «Обзор».
class PlatformOverview {
  const PlatformOverview({
    required this.stores,
    required this.blockedStores,
    required this.profiles,
    required this.blockedProfiles,
    required this.activeAdmins,
  });
  final int stores;
  final int blockedStores;
  final int profiles;
  final int blockedProfiles;

  /// Active super admins (the owner not included).
  final int activeAdmins;
}

/// `stores/{store}/payments/{id}` (R3): a payment recorded by hand.
class PlatformPayment {
  const PlatformPayment({
    required this.id,
    required this.amount,
    required this.currency,
    required this.method,
    this.paidAt,
    this.comment = '',
    this.months = 0,
    this.createdAt,
    this.createdBy,
  });

  factory PlatformPayment.fromFields(String id, Map<String, Object?> f) => PlatformPayment(
        id: id,
        amount: _int(f['amount']),
        currency: _str(f['currency']) ?? '',
        method: _str(f['method']) ?? '',
        paidAt: _time(f['paidAt']),
        comment: _str(f['comment']) ?? '',
        months: _int(f['months']),
        createdAt: _time(f['createdAt']),
        createdBy: _str(f['createdBy']),
      );

  final String id;

  /// In minor units of [currency] (UZS has none: whole sums).
  final int amount;
  final String currency;
  final String method;
  final DateTime? paidAt;
  final String comment;

  /// Months the subscription was extended by with this payment (0: none).
  final int months;
  final DateTime? createdAt;
  final String? createdBy;
}

/// `stores/{store}/subscriptionLog/{id}` (R3): one change of the
/// subscription.
class SubscriptionLogEntry {
  const SubscriptionLogEntry({required this.id, required this.action, required this.summary, this.createdAt, this.createdBy});

  factory SubscriptionLogEntry.fromFields(String id, Map<String, Object?> f) => SubscriptionLogEntry(
        id: id,
        action: _str(f['action']) ?? '',
        summary: _str(f['summary']) ?? '',
        createdAt: _time(f['createdAt']),
        createdBy: _str(f['createdBy']),
      );

  final String id;

  /// `create`, `tariff`, `extend`, `payment`, `feature`, `limit`, `trial`,
  /// `selling`, `note`.
  final String action;

  /// What changed, in the words of the admin's console.
  final String summary;
  final DateTime? createdAt;
  final String? createdBy;
}
