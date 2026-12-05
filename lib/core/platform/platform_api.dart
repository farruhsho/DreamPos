// Platform console API (D-027, docs/specs/platform-admin.md): the platform
// owner and super admins manage all stores and cloud accounts.
//
// Same REST plumbing as the sync transport ([FirebaseRestClient]: sign-in /
// sign-up, token refresh, Value coding, transactions); access is decided by
// firebase/firestore.rules (platform/config, platformAdmins, profiles and
// the platform-admin branches of stores / members / users). The console
// session lives in memory only: nothing is stored on the device, never the
// password.
//
// Every method throws [SyncException]. A refusal by the rules is
// [SyncErrorKind.notPlatformAdmin] (the account is not, or no longer, a
// platform admin); claiming adds [SyncErrorKind.platformCodeInvalid] /
// [SyncErrorKind.platformClaimed].
//
// Nothing is ever deleted: a member is removed by marking it (`removed`), a
// super admin is deactivated. Blocking is a Firestore flag enforced by the
// rules (a Firebase Auth account cannot be disabled from a client).
import 'package:uuid/uuid.dart';

import '../../modules/m22_data/data/firebase_rest.dart';
import '../../modules/m22_data/data/transport.dart';
import 'platform_models.dart';
import 'platform_snapshot.dart';

export 'platform_models.dart';
export 'platform_snapshot.dart';

/// A new id for one console operation ([PlatformApi.changeSubscription]
/// `opId`): made once when a dialog opens and kept for every retry of it.
String newPlatformOpId() => _uuid.v4();

/// The console could not reach the cloud (no connection, timeout): what
/// it shows stays, with «Нет связи с облаком».
bool platformIsOffline(Object error) => error is SyncException && error.kind == SyncErrorKind.network;

/// [PlatformApi.changeSubscription] with `createOnly`: the store already has
/// a subscription document (confirmed meanwhile).
class PlatformSubscriptionExists implements Exception {
  const PlatformSubscriptionExists();
  @override
  String toString() => 'PlatformSubscriptionExists';
}

const _uuid = Uuid();

typedef PlatformApiFactory = PlatformApi Function(SyncEndpoint endpoint);

class PlatformApi extends FirebaseRestClient {
  /// [client], [timeout], [clock] and [retryDelay] are for tests.
  PlatformApi(
    super.endpoint, {
    super.client,
    super.timeout,
    super.clock,
    super.retryDelay,
  });

  /// Default page size of [listStores] / [listProfiles].
  static const defaultPageSize = 50;

  /// Highest page size.
  static const maxPageSize = 300;

  /// Longest reason / plan / notes the rules accept.
  static const maxReasonLength = 500;
  static const maxPlanLength = 100;
  static const maxNotesLength = 2000;

  static String _id(String id) => FirebaseRestClient.checkId(id);
  static String _idOf(String name) => FirebaseRestClient.idOf(name);
  static Map<String, Object?> _fields(Object? doc) => FirebaseRestClient.fieldsOf(doc);
  static Map<String, Object?> _value(Object? v) => FirebaseRestClient.encodeValue(v);

  /// Runs a console operation: Firestore failures are mapped, and a refusal
  /// by the rules means «not a platform admin».
  static Future<T> _op<T>(String what, Future<T> Function() body) async {
    // «Подтвердить» on a store confirmed meanwhile is said as such, not as
    // an unexpected server answer.
    PlatformSubscriptionExists? exists;
    try {
      return await FirebaseRestClient.guard(what, () async {
        try {
          return await body();
        } on PlatformSubscriptionExists catch (e) {
          exists = e;
          rethrow;
        }
      });
    } on SyncException catch (e) {
      final x = exists;
      if (x != null) throw x;
      if (e.kind == SyncErrorKind.forbidden) throw SyncException(SyncErrorKind.notPlatformAdmin, detail: e.detail);
      rethrow;
    }
  }

  static String _reason(String reason) {
    final r = reason.trim();
    if (r.isEmpty || r.length > maxReasonLength) throw ArgumentError.value(reason, 'reason', '1..$maxReasonLength');
    return r;
  }

  static int _pageSize(int n) => n.clamp(1, maxPageSize);

  // ------------------------------------------------------------- access

  /// Whether the platform is claimed and the signed-in account's role.
  /// 1–2 reads.
  Future<PlatformAccess> myPlatformRole() => FirebaseRestClient.guard('platform_role', () async {
        final uid = requireSession();
        var claimed = true;
        try {
          final config = await getFields('platform/config');
          if (config == null) return const PlatformAccess(claimed: false, role: PlatformRole.none);
          if (config['ownerUid'] == uid) return const PlatformAccess(claimed: true, role: PlatformRole.owner);
        } on FsFailure catch (f) {
          // Claimed by someone else, readable only by the platform admins.
          if (!f.denied) rethrow;
          claimed = true;
        }
        final admin = await getFields('platformAdmins/$uid');
        if (admin == null) return PlatformAccess(claimed: claimed, role: PlatformRole.none);
        if (admin['active'] == true) return PlatformAccess(claimed: claimed, role: PlatformRole.superAdmin);
        final reason = admin['deactivatedReason'];
        return PlatformAccess(
            claimed: claimed,
            role: PlatformRole.none,
            deactivated: true,
            deactivatedReason: reason is String && reason.isNotEmpty ? reason : null);
      });

  /// «Регистрация владельца платформы»: claims the platform for the signed-in
  /// account with the one-time [code] (checked by the rules against its
  /// SHA-256; the code is sent once and never kept here). Works once:
  /// afterwards [SyncErrorKind.platformClaimed]. A wrong code:
  /// [SyncErrorKind.platformCodeInvalid].
  Future<PlatformAccess> claimPlatform(String code) => FirebaseRestClient.guard('claim_platform', () async {
        final uid = requireSession();
        final c = code.trim();
        if (c.length < 8 || c.length > 200) throw SyncException(SyncErrorKind.platformCodeInvalid);
        try {
          await commit([
            FirebaseRestClient.createWrite(
                doc('platform/config'), {'ownerUid': uid, 'ownerEmail': session!.email, 'code': c},
                timeFields: ['claimedAt']),
          ]);
        } on FsFailure catch (f) {
          if (f.code == 409) throw SyncException(SyncErrorKind.platformClaimed);
          if (!f.denied) rethrow;
          // Refused: claimed already (the document exists; it is readable
          // only by its owner) or a wrong code (still missing).
          try {
            final config = await getFields('platform/config');
            if (config == null) throw SyncException(SyncErrorKind.platformCodeInvalid);
            if (config['ownerUid'] == uid) return const PlatformAccess(claimed: true, role: PlatformRole.owner);
          } on FsFailure catch (g) {
            if (!g.denied) rethrow;
          }
          throw SyncException(SyncErrorKind.platformClaimed);
        }
        return const PlatformAccess(claimed: true, role: PlatformRole.owner);
      });

  // ------------------------------------------------------------- admins

  /// Super admins, ordered by e-mail.
  Future<List<PlatformAdmin>> listAdmins() => _op('list_admins', () async {
        requireSession();
        final docs = await listAll('platformAdmins');
        return [for (final d in docs) PlatformAdmin.fromFields(_idOf(d['name'] as String), _fields(d))]
          ..sort((a, b) => a.email.compareTo(b.email));
      });

  /// Platform owner only: makes the account with [email] a super admin (or
  /// reactivates it). The account must have signed in once
  /// ([SyncErrorKind.profileNotFound] otherwise) with a verified e-mail
  /// ([SyncErrorKind.profileUnverified]: anyone could have signed up with an
  /// address first) and must not be blocked ([SyncErrorKind.profileBlocked]);
  /// not the owner itself ([SyncErrorKind.platformSelf]). The rules check
  /// the same.
  Future<PlatformAdmin> appointAdmin(String email, {String name = ''}) => _op('appoint_admin', () async {
        final me = requireSession();
        final profile = await _profileByEmail(email);
        if (profile == null) throw SyncException(SyncErrorKind.profileNotFound);
        if (profile.uid == me) throw SyncException(SyncErrorKind.platformSelf);
        _checkAppointable(profile);
        final n = name.trim().length > 200 ? name.trim().substring(0, 200) : name.trim();
        final path = 'platformAdmins/${profile.uid}';
        final existing = await getFields(path);
        if (existing == null) {
          await commit([
            FirebaseRestClient.createWrite(
                doc(path),
                {'role': 'super_admin', 'email': profile.email, 'name': n, 'createdBy': me, 'active': true},
                timeFields: ['createdAt']),
          ]);
        } else {
          await commit([
            FirebaseRestClient.patchWrite(
                doc(path),
                {'active': true, if (n.isNotEmpty) 'name': n, 'updatedBy': me},
                timeFields: ['updatedAt']),
          ]);
        }
        return PlatformAdmin.fromFields(profile.uid, (await getFields(path)) ?? const {});
      });

  static void _checkAppointable(PlatformProfile p) {
    if (p.blocked) throw SyncException(SyncErrorKind.profileBlocked);
    if (!p.emailVerified) throw SyncException(SyncErrorKind.profileUnverified);
  }

  /// Platform owner only: deactivates a super admin with a [reason]
  /// (required, 1–500 characters; kept in the record and shown to the
  /// admin), or reactivates it (like [appointAdmin]: the account must be
  /// verified and not blocked).
  Future<void> setAdminActive(String uid, bool active, {String reason = ''}) => _op('set_admin_active', () async {
        final me = requireSession();
        final u = _id(uid);
        final r = active ? null : _reason(reason);
        if (active) {
          final p = await getFields('profiles/$u');
          if (p == null) throw SyncException(SyncErrorKind.profileNotFound);
          _checkAppointable(PlatformProfile.fromFields(u, p));
        }
        await commit([
          FirebaseRestClient.patchWrite(
              doc('platformAdmins/$u'), {'active': active, 'updatedBy': me, 'deactivatedReason': ?r},
              timeFields: ['updatedAt']),
        ]);
      });

  // ------------------------------------------------------------- stores

  /// All stores of the platform, one page (ordered by id). Pass the
  /// previous page's [PlatformPage.nextPageToken] for the next one.
  Future<PlatformPage<PlatformStore>> listStores({int pageSize = defaultPageSize, String? pageToken}) =>
      _op('list_stores', () async {
        requireSession();
        final (docs, next) = await listPage('stores', pageSize: _pageSize(pageSize), pageToken: pageToken);
        return PlatformPage(
            [for (final d in docs) PlatformStore.fromFields(_idOf(d['name'] as String), _fields(d))], next);
      });

  /// A store with its members (and their profiles) and registers.
  /// [SyncErrorKind.storeNotFound] for an unknown id.
  Future<PlatformStoreDetail> storeDetail(String storeId) => _op('store_detail', () async {
        requireSession();
        final id = _id(storeId);
        final storeFields = await getFields('stores/$id');
        if (storeFields == null) throw SyncException(SyncErrorKind.storeNotFound);
        final lists = await Future.wait([listAll('stores/$id/members'), listAll('stores/$id/devices')]);
        final memberDocs = lists[0], deviceDocs = lists[1];
        final uids = [for (final d in memberDocs) _idOf(d['name'] as String)];
        final profiles = await _profiles(uids);
        final members = [
          for (final d in memberDocs)
            PlatformMember.fromFields(_idOf(d['name'] as String), _fields(d),
                profile: profiles[_idOf(d['name'] as String)]),
        ]..sort((a, b) {
            if (a.removed != b.removed) return a.removed ? 1 : -1;
            return (a.email ?? a.uid).compareTo(b.email ?? b.uid);
          });
        final devices = [for (final d in deviceDocs) PlatformDevice.fromFields(_idOf(d['name'] as String), _fields(d))]
          ..sort((a, b) => a.code.length != b.code.length ? a.code.length - b.code.length : a.code.compareTo(b.code));
        return PlatformStoreDetail(store: PlatformStore.fromFields(id, storeFields), members: members, devices: devices);
      });

  /// Blocks / unblocks a store with a [reason] (required, 1–500
  /// characters): its registers can no longer push, pull or register.
  Future<void> setStoreBlocked(String storeId, {required bool blocked, required String reason}) =>
      _op('set_store_blocked', () async {
        final me = requireSession();
        await commit([
          FirebaseRestClient.patchWrite(
              doc('stores/${_id(storeId)}'), {'blocked': blocked, 'blockedReason': _reason(reason), 'blockedBy': me},
              timeFields: ['blockedAt']),
        ]);
      });

  /// Free-text plan of a store (up to 100 characters; '' clears it).
  Future<void> setStorePlan(String storeId, String plan) => _op('set_store_plan', () async {
        requireSession();
        final p = plan.trim();
        if (p.length > maxPlanLength) throw ArgumentError.value(plan, 'plan', 'max $maxPlanLength');
        await commit([FirebaseRestClient.patchWrite(doc('stores/${_id(storeId)}'), {'plan': p})]);
      });

  /// Admin notes of a store (up to 2000 characters; '' clears them).
  Future<void> setStoreNotes(String storeId, String notes) => _op('set_store_notes', () async {
        requireSession();
        final n = notes.trim();
        if (n.length > maxNotesLength) throw ArgumentError.value(notes, 'notes', 'max $maxNotesLength');
        await commit([FirebaseRestClient.patchWrite(doc('stores/${_id(storeId)}'), {'notes': n})]);
      });

  /// Adds the account [uid] to [storeId] (cloud role `admin` or `owner`),
  /// adds a removed member back, or gives an active member the requested
  /// [role]; also writes the account's store index so the store shows in its
  /// list. Idempotent: an active member that already has [role] is left as
  /// it is ([MemberAddResult.unchanged]).
  Future<MemberAddResult> addMember(String storeId, String uid, {String role = 'admin'}) =>
      _op('add_member', () async {
        final me = requireSession();
        if (role != 'admin' && role != 'owner') throw ArgumentError.value(role, 'role');
        final sid = _id(storeId);
        final u = _id(uid);
        final storeDoc = doc('stores/$sid');
        final memberDoc = doc('stores/$sid/members/$u');
        final indexDoc = doc('users/$u/stores/$sid');
        return transaction('add_member', (tx) async {
          final docs = await batchGet([storeDoc, memberDoc, indexDoc], tx);
          final store = docs[storeDoc];
          if (store == null) throw SyncException(SyncErrorKind.storeNotFound);
          final member = docs[memberDoc];
          final m = member == null ? null : _fields(member);
          final result = m == null || m['removed'] == true
              ? MemberAddResult.added
              : (m['role'] == role ? MemberAddResult.unchanged : MemberAddResult.roleChanged);
          final writes = <Map<String, Object?>>[
            if (m == null)
              FirebaseRestClient.createWrite(memberDoc, {'role': role, 'addedBy': me}, timeFields: ['addedAt'])
            else if (result != MemberAddResult.unchanged)
              // Added back, or another role: the rules' «removed == false»
              // branch (who and when are recorded again).
              FirebaseRestClient.patchWrite(memberDoc, {'removed': false, 'role': role, 'addedBy': me},
                  timeFields: ['addedAt']),
            if (docs[indexDoc] == null)
              FirebaseRestClient.createWrite(indexDoc, {
                'name': _fields(store)['name'],
                'environment': _fields(store)['environment'],
              }),
          ];
          return (result, writes);
        });
      });

  /// Removes the account [uid] from [storeId] with a [reason]: the member
  /// document is marked `removed` (never deleted); its registers lose
  /// access.
  Future<void> removeMember(String storeId, String uid, {required String reason}) =>
      _op('remove_member', () async {
        final me = requireSession();
        await commit([
          FirebaseRestClient.patchWrite(doc('stores/${_id(storeId)}/members/${_id(uid)}'),
              {'removed': true, 'removedBy': me, 'removedReason': _reason(reason)},
              timeFields: ['removedAt']),
        ]);
      });

  /// Creates a store for a client: the account [clientUid] is its owner
  /// member and finds it in its store list («Подключить к существующему» on
  /// its register). [storeId] (optional) makes a retry idempotent.
  Future<PlatformStore> createStoreForClient({
    required String clientUid,
    required String name,
    required StoreEnvironment environment,
    String plan = '',
    String notes = '',
    String? storeId,
  }) =>
      _op('create_store_for_client', () async {
        final me = requireSession();
        final client = _id(clientUid);
        final id = storeId == null ? _uuid.v4() : _id(storeId);
        final n = name.trim();
        if (n.isEmpty || n.length > 200) throw ArgumentError.value(name, 'name', '1..200');
        final p = plan.trim(), no = notes.trim();
        if (p.length > maxPlanLength) throw ArgumentError.value(plan, 'plan');
        if (no.length > maxNotesLength) throw ArgumentError.value(notes, 'notes');
        try {
          await commit([
            FirebaseRestClient.createWrite(
                doc('stores/$id'),
                {
                  'name': n,
                  'environment': environment.wire,
                  'createdBy': client,
                  'createdByAdmin': me,
                  'nextSeq': 0,
                  'nextCode': 0,
                  'hasData': false,
                  if (p.isNotEmpty) 'plan': p,
                  if (no.isNotEmpty) 'notes': no,
                },
                timeFields: ['createdAt']),
            FirebaseRestClient.createWrite(doc('stores/$id/members/$client'), {'role': 'owner', 'addedBy': me},
                timeFields: ['addedAt']),
            FirebaseRestClient.createWrite(doc('users/$client/stores/$id'), {'name': n, 'environment': environment.wire}),
          ]);
        } on FsFailure catch (f) {
          // A retry whose first answer was lost: the same store is the result.
          if (f.code == 409 && storeId != null) {
            final existing = await getFields('stores/$id');
            if (existing != null && existing['createdBy'] == client && existing['name'] == n) {
              return PlatformStore.fromFields(id, existing);
            }
          }
          rethrow;
        }
        return PlatformStore.fromFields(id, (await getFields('stores/$id')) ?? const {});
      });

  // ----------------------------------------------------------- accounts

  /// Cloud accounts ordered by e-mail, one page; with [emailPrefix] only
  /// those whose e-mail starts with it (case-insensitive: e-mails are kept
  /// in lower case).
  Future<PlatformPage<PlatformProfile>> listProfiles(
          {String emailPrefix = '', int pageSize = defaultPageSize, String? pageToken}) =>
      _op('list_profiles', () async {
        requireSession();
        final prefix = emailPrefix.trim().toLowerCase();
        final size = _pageSize(pageSize);
        Map<String, Object?> filter(String op, String v) => {
              'fieldFilter': {
                'field': {'fieldPath': 'email'},
                'op': op,
                'value': _value(v),
              },
            };
        final cursor = _decodeCursor(pageToken);
        final docs = await runQuery('', {
          'from': [
            {'collectionId': 'profiles'},
          ],
          if (prefix.isNotEmpty)
            'where': {
              'compositeFilter': {
                'op': 'AND',
                'filters': [filter('GREATER_THAN_OR_EQUAL', prefix), filter('LESS_THAN', '$prefix')],
              },
            },
          'orderBy': [
            {
              'field': {'fieldPath': 'email'},
              'direction': 'ASCENDING',
            },
            {
              'field': {'fieldPath': '__name__'},
              'direction': 'ASCENDING',
            },
          ],
          if (cursor != null)
            'startAt': {
              'values': [
                _value(cursor.$1),
                {'referenceValue': cursor.$2},
              ],
              'before': false,
            },
          // One more than a page: only when it comes back is there a next
          // page (an exactly full last page has no «load more»).
          'limit': size + 1,
        });
        final page = docs.length > size ? docs.sublist(0, size) : docs;
        final items = [for (final d in page) PlatformProfile.fromFields(_idOf(d['name'] as String), _fields(d))];
        final next = docs.length > size ? _encodeCursor(items.last.email, page.last['name'] as String) : null;
        return PlatformPage(items, next);
      });

  static String _encodeCursor(String email, String name) => '${Uri.encodeComponent(email)}|$name';

  static (String, String)? _decodeCursor(String? token) {
    if (token == null || token.isEmpty) return null;
    final bar = token.indexOf('|');
    if (bar < 0) throw ArgumentError.value(token, 'pageToken');
    return (Uri.decodeComponent(token.substring(0, bar)), token.substring(bar + 1));
  }

  /// The account with exactly this e-mail (case-insensitive), or null when
  /// it never signed in. [SyncErrorKind.profileAmbiguous] when more than one
  /// profile carries it (an account changed its e-mail and another signed up
  /// with the old one): no account is picked at random. The caller checks
  /// [PlatformProfile.emailVerified] before handing anything to it.
  Future<PlatformProfile?> findProfileByEmail(String email) => _op('find_profile', () => _profileByEmail(email));

  Future<PlatformProfile?> _profileByEmail(String email) async {
    requireSession();
    final e = email.trim().toLowerCase();
    if (e.isEmpty) return null;
    final docs = await runQuery('', {
      'from': [
        {'collectionId': 'profiles'},
      ],
      'where': {
        'fieldFilter': {
          'field': {'fieldPath': 'email'},
          'op': 'EQUAL',
          'value': _value(e),
        },
      },
      'limit': 2,
    });
    if (docs.isEmpty) return null;
    if (docs.length > 1) throw SyncException(SyncErrorKind.profileAmbiguous);
    return PlatformProfile.fromFields(_idOf(docs.first['name'] as String), _fields(docs.first));
  }

  /// Profiles of [uids] (uid -> fields; missing / unreadable ones absent).
  Future<Map<String, Map<String, Object?>>> _profiles(List<String> uids) async {
    if (uids.isEmpty) return const {};
    try {
      final names = [for (final u in uids) doc('profiles/${_id(u)}')];
      final docs = await batchGet(names);
      return {for (final e in docs.entries) _idOf(e.key): _fields(e.value)};
    } on FsFailure {
      return const {};
    }
  }

  /// Blocks / unblocks a cloud account with a [reason] (1–500 characters):
  /// it can no longer push, pull, register registers or create stores in
  /// any store. Not oneself ([SyncErrorKind.platformSelf]); the platform
  /// owner and active super admins cannot be blocked
  /// ([SyncErrorKind.platformAdminProtected]) but can always be unblocked; a
  /// deactivated super admin is an ordinary account.
  /// [SyncErrorKind.profileNotFound] for an account without a profile (it
  /// cannot sync either: the rules require the profile).
  Future<void> setProfileBlocked(String uid, {required bool blocked, required String reason}) =>
      _op('set_profile_blocked', () async {
        final me = requireSession();
        final u = _id(uid);
        if (u == me) throw SyncException(SyncErrorKind.platformSelf);
        final r = _reason(reason);
        if (blocked) {
          final admin = await getFields('platformAdmins/$u');
          if (admin?['active'] == true) throw SyncException(SyncErrorKind.platformAdminProtected);
          final config = await getFields('platform/config');
          if (config?['ownerUid'] == u) throw SyncException(SyncErrorKind.platformAdminProtected);
        }
        try {
          await commit([
            FirebaseRestClient.patchWrite(doc('profiles/$u'), {'blocked': blocked, 'blockedReason': r, 'blockedBy': me},
                timeFields: ['blockedAt']),
          ]);
        } on FsFailure catch (f) {
          if (f.notFound) throw SyncException(SyncErrorKind.profileNotFound);
          rethrow;
        }
      });

  /// Stores the account [uid] belongs to (its store index), with its
  /// membership role and whether it was removed.
  Future<List<PlatformMembership>> profileStores(String uid) => _op('profile_stores', () async {
        requireSession();
        final u = _id(uid);
        final index = await listAll('users/$u/stores');
        final ids = [for (final d in index) _idOf(d['name'] as String)];
        // Members and the store documents in one read: the store's current
        // name (R5a: a shop renamed itself) wins over the index entry, which
        // only the renaming account updates.
        final docs = ids.isEmpty
            ? const <String, Object?>{}
            : await batchGet([
                for (final id in ids) ...[doc('stores/${_id(id)}/members/$u'), doc('stores/${_id(id)}')],
              ]);
        return [
          for (final d in index)
            () {
              final id = _idOf(d['name'] as String);
              final f = _fields(d);
              final m = docs[doc('stores/$id/members/$u')];
              final mf = m == null ? null : _fields(m);
              final st = docs[doc('stores/$id')];
              final stName = st == null ? null : _fields(st)['name'];
              return PlatformMembership(
                storeId: id,
                storeName: stName is String && stName.trim().isNotEmpty
                    ? stName
                    : (f['name'] is String ? f['name'] as String : ''),
                environment: StoreEnvironment.parse(f['environment'] is String ? f['environment'] as String : null),
                role: mf?['role'] is String ? mf!['role'] as String : null,
                removed: mf?['removed'] == true,
              );
            }(),
        ]..sort((a, b) => a.storeName.compareTo(b.storeName));
      });

  // ------------------------------------------------------ subscriptions

  /// Longest payment method / comment the rules accept.
  static const maxMethodLength = 100;
  static const maxCommentLength = 500;

  /// Longest summary of a history entry.
  static const maxSummaryLength = 500;

  /// Most months one payment may extend by.
  static const maxExtendMonths = 36;

  /// The store's subscription (null: no document = «Пилот», everything on).
  Future<StoreSubscription?> subscription(String storeId) => _op('subscription', () async {
        requireSession();
        final f = await getFields('stores/${_id(storeId)}/subscription/current');
        return f == null ? null : StoreSubscription.fromFields(f);
      });

  /// Subscriptions of [storeIds] in one read (store id -> subscription, null
  /// = none).
  Future<Map<String, StoreSubscription?>> subscriptions(List<String> storeIds) => _op('subscriptions', () async {
        requireSession();
        if (storeIds.isEmpty) return const {};
        final names = {for (final id in storeIds) id: doc('stores/${_id(id)}/subscription/current')};
        final docs = await batchGet(names.values.toSet().toList());
        return {
          for (final e in names.entries)
            e.key: docs[e.value] == null ? null : StoreSubscription.fromFields(_fields(docs[e.value])),
        };
      });

  static String _summary(String summary) {
    final s = summary.trim();
    if (s.isEmpty) throw ArgumentError.value(summary, 'summary', 'empty');
    return s.length > maxSummaryLength ? s.substring(0, maxSummaryLength) : s;
  }

  /// The full document of [s] for a write (dates null when absent: a set
  /// replaces the whole document, so a cleared date disappears).
  static Map<String, Object?> _subFields(StoreSubscription s,
      {required int rev, required String logId, required String by}) {
    final note = s.note.trim(), contact = s.contact.trim();
    if (note.length > maxSubNoteLength) throw ArgumentError.value(s.note, 'note');
    if (contact.length > maxSubContactLength) throw ArgumentError.value(s.contact, 'contact');
    return {
      'tariff': s.tariff.wire,
      'trialUntil': s.trialUntil,
      'paidUntil': s.paidUntil,
      'graceDays': s.graceDays.clamp(0, maxGraceDays),
      'sellWhenExpired': s.sellWhenExpired,
      'features': <String, Object?>{for (final e in s.features.entries) e.key: e.value},
      'limits': <String, Object?>{for (final e in s.limits.entries) e.key: e.value},
      if (note.isNotEmpty) 'note': note,
      if (contact.isNotEmpty) 'contact': contact,
      'rev': rev,
      'logId': logId,
      'updatedBy': by,
    };
  }

  /// Changes the subscription of [storeId]: [change] gets the current one
  /// («Пилот» when the store has none) and returns the new one; it is
  /// written together with a history entry ([action], [summary]: the
  /// admin's words) and, with [payment], a payments journal entry, in one
  /// commit. Retried on a concurrent change (the current document is read
  /// again). Returns what was written.
  ///
  /// [createOnly] («Подтвердить магазин»): refused with
  /// [PlatformSubscriptionExists] when the store already has a document (a
  /// confirmation from another tab or admin is never overwritten).
  ///
  /// [opId] names this change once per dialog (see [newPlatformOpId]): it is
  /// the id of the history entry and of the [payment]'s journal entry. If
  /// that entry already exists, an earlier attempt of the same dialog was
  /// written (its answer was lost): nothing is written again and the current
  /// subscription is returned, so a retry never records a payment or an
  /// extension twice.
  ///
  /// [summaryOf], when given, words the history entry from the document read
  /// inside the transaction and the one written («Продлено на 1 мес., до
  /// 05.02.2027» names the date really written, even when the console's
  /// list was older); else [summary] is used.
  Future<StoreSubscription> changeSubscription(
    String storeId, {
    required String action,
    String? summary,
    String Function(StoreSubscription current, StoreSubscription next)? summaryOf,
    required StoreSubscription Function(StoreSubscription current) change,
    PlatformPaymentDraft? payment,
    bool createOnly = false,
    String? opId,
  }) =>
      _op('change_subscription', () async {
        final me = requireSession();
        final sid = _id(storeId);
        if (summaryOf == null && summary == null) throw ArgumentError.notNull('summary');
        final fixed = summaryOf == null ? _summary(summary!) : null;
        final op = opId == null ? null : _id(opId);
        final subDoc = doc('stores/$sid/subscription/current');
        final storeDoc = doc('stores/$sid');
        final logDoc = op == null ? null : doc('stores/$sid/subscriptionLog/$op');
        final payDoc = op == null || payment == null ? null : doc('stores/$sid/payments/$op');
        return transaction('change_subscription', (tx) async {
          final docs = await batchGet([storeDoc, subDoc, ?logDoc, ?payDoc]);
          if (docs[storeDoc] == null) throw SyncException(SyncErrorKind.storeNotFound);
          final cur = docs[subDoc] == null ? null : StoreSubscription.fromFields(_fields(docs[subDoc]));
          // Already written by an earlier attempt of the same operation.
          if ((logDoc != null && docs[logDoc] != null) || (payDoc != null && docs[payDoc] != null)) {
            return (cur ?? StoreSubscription.pilot, null);
          }
          if (createOnly && docs[subDoc] != null) throw const PlatformSubscriptionExists();
          final next = change(cur ?? StoreSubscription.pilot);
          final text = fixed ?? _summary(summaryOf!(cur ?? StoreSubscription.pilot, next));
          final logId = op ?? _uuid.v4();
          final rev = (cur?.rev ?? 0) + 1;
          final fields = _subFields(next, rev: rev, logId: logId, by: me);
          final writes = <Map<String, Object?>>[
            // A set (no update mask): the whole document is replaced.
            {
              'update': {
                'name': subDoc,
                'fields': {for (final e in fields.entries) e.key: _value(e.value)},
              },
              'updateTransforms': [
                {'fieldPath': 'updatedAt', 'setToServerValue': 'REQUEST_TIME'},
              ],
            },
            FirebaseRestClient.createWrite(doc('stores/$sid/subscriptionLog/$logId'),
                {'action': action, 'summary': text, 'createdBy': me},
                timeFields: ['createdAt']),
            if (payment != null)
              FirebaseRestClient.createWrite(doc('stores/$sid/payments/${op ?? _uuid.v4()}'), payment.fields(me),
                  timeFields: ['createdAt']),
          ];
          return (next, writes);
        });
      });

  /// Payments of [storeId], newest first.
  Future<List<PlatformPayment>> payments(String storeId) => _op('payments', () async {
        requireSession();
        final docs = await listAll('stores/${_id(storeId)}/payments');
        return [for (final d in docs) PlatformPayment.fromFields(_idOf(d['name'] as String), _fields(d))]
          ..sort(platformPaymentsNewestFirst);
      });

  /// History of the subscription of [storeId], newest first.
  Future<List<SubscriptionLogEntry>> subscriptionLog(String storeId) => _op('subscription_log', () async {
        requireSession();
        final docs = await listAll('stores/${_id(storeId)}/subscriptionLog');
        DateTime key(SubscriptionLogEntry e) => e.createdAt ?? DateTime(0);
        return [for (final d in docs) SubscriptionLogEntry.fromFields(_idOf(d['name'] as String), _fields(d))]
          ..sort((a, b) => key(b).compareTo(key(a)));
      });

  // ----------------------------------------------------------- snapshot

  /// Documents per batchGet of [snapshot].
  static const _batch = 100;

  /// Everything the console's lists show ([PlatformSnapshot]): every store,
  /// its subscription, its owner's profile, its registers and its payments.
  /// Requests: the store pages, one batchGet per 100 subscriptions and per
  /// 100 owners, then one list of registers and one of payments per store,
  /// [parallel] stores at a time. Metadata only (never the change log).
  Future<PlatformSnapshot> snapshot({int parallel = 6}) => _op('snapshot', () async {
        requireSession();
        final docs = await listAll('stores');
        final stores = [for (final d in docs) PlatformStore.fromFields(_idOf(d['name'] as String), _fields(d))];
        final ids = [for (final s in stores) s.id];

        final subs = <String, StoreSubscription?>{};
        for (var i = 0; i < ids.length; i += _batch) {
          final names = {
            for (final id in ids.skip(i).take(_batch)) id: doc('stores/${_id(id)}/subscription/current'),
          };
          final got = await batchGet(names.values.toList());
          for (final e in names.entries) {
            subs[e.key] = got[e.value] == null ? null : StoreSubscription.fromFields(_fields(got[e.value]));
          }
        }

        final uids = {for (final s in stores) ?s.createdBy}.toList();
        final owners = <String, PlatformProfile>{};
        for (var i = 0; i < uids.length; i += _batch) {
          final got = await _profiles(uids.skip(i).take(_batch).toList());
          for (final e in got.entries) {
            owners[e.key] = PlatformProfile.fromFields(e.key, e.value);
          }
        }

        final devices = <String, List<PlatformDevice>>{};
        final payments = <String, List<PlatformPayment>>{};
        await _forEach(ids, parallel, (id) async {
          final sid = _id(id);
          final lists = await Future.wait([listAll('stores/$sid/devices'), listAll('stores/$sid/payments')]);
          devices[id] = [for (final d in lists[0]) PlatformDevice.fromFields(_idOf(d['name'] as String), _fields(d))]
            ..sort((a, b) => a.code.length != b.code.length ? a.code.length - b.code.length : a.code.compareTo(b.code));
          payments[id] = [for (final d in lists[1]) PlatformPayment.fromFields(_idOf(d['name'] as String), _fields(d))]
            ..sort(platformPaymentsNewestFirst);
        });

        String sortKey(PlatformStore s) => s.name.trim().toLowerCase();
        stores.sort((a, b) {
          final c = sortKey(a).compareTo(sortKey(b));
          return c != 0 ? c : a.id.compareTo(b.id);
        });
        return PlatformSnapshot(
          fetchedAt: DateTime.now(),
          rows: [
            for (final s in stores)
              PlatformStoreRow(
                store: s,
                subscription: subs[s.id],
                owner: s.createdBy == null ? null : owners[s.createdBy],
                devices: devices[s.id] ?? const [],
                payments: payments[s.id] ?? const [],
              ),
          ],
        );
      });

  /// Runs [f] for every item, at most [parallel] at a time; the first
  /// failure is thrown once every started call has ended.
  static Future<void> _forEach<T>(List<T> items, int parallel, Future<void> Function(T item) f) async {
    var next = 0;
    Future<void> worker() async {
      while (next < items.length) {
        await f(items[next++]);
      }
    }

    final n = parallel < 1 ? 1 : (parallel > items.length ? items.length : parallel);
    await Future.wait([for (var k = 0; k < n; k++) worker()]);
  }

  // ----------------------------------------------------------- overview

  /// Counts for «Обзор» (aggregation queries: about one read per 1000
  /// documents counted).
  Future<PlatformOverview> overview() => _op('overview', () async {
        requireSession();
        // Future.wait (not a record's .wait): the first failure itself is
        // thrown, so the usual error mapping applies.
        final n = await Future.wait([
          _count('stores'),
          _count('stores', field: 'blocked', equals: true),
          _count('profiles'),
          _count('profiles', field: 'blocked', equals: true),
          _count('platformAdmins', field: 'active', equals: true),
        ]);
        return PlatformOverview(
          stores: n[0],
          blockedStores: n[1],
          profiles: n[2],
          blockedProfiles: n[3],
          activeAdmins: n[4],
        );
      });

  Future<int> _count(String collection, {String? field, Object? equals}) async {
    final j = await fs('$root:runAggregationQuery', body: {
      'structuredAggregationQuery': {
        'structuredQuery': {
          'from': [
            {'collectionId': collection},
          ],
          if (field != null)
            'where': {
              'fieldFilter': {
                'field': {'fieldPath': field},
                'op': 'EQUAL',
                'value': _value(equals),
              },
            },
        },
        'aggregations': [
          {'alias': 'n', 'count': <String, Object?>{}},
        ],
      },
    });
    for (final e in j as List) {
      FirebaseRestClient.throwStreamError(e);
      final result = (e as Map)['result'];
      if (result is Map) {
        final v = FirebaseRestClient.decodeValue((result['aggregateFields'] as Map)['n']);
        if (v is int) return v;
      }
    }
    throw const FormatException('count');
  }
}

/// A payment to record with [PlatformApi.changeSubscription] (R3; recorded
/// by hand, no payment integration).
class PlatformPaymentDraft {
  PlatformPaymentDraft({
    required this.amount,
    required this.paidAt,
    required String method,
    String comment = '',
    this.months = 0,
    this.currency = 'UZS',
  })  : method = method.trim(),
        comment = comment.trim() {
    if (amount < 0) throw ArgumentError.value(amount, 'amount');
    if (this.method.isEmpty || this.method.length > PlatformApi.maxMethodLength) {
      throw ArgumentError.value(method, 'method', '1..${PlatformApi.maxMethodLength}');
    }
    if (this.comment.length > PlatformApi.maxCommentLength) throw ArgumentError.value(comment, 'comment');
    if (months < 0 || months > PlatformApi.maxExtendMonths) throw ArgumentError.value(months, 'months');
    if (!RegExp(r'^[A-Z]{3}$').hasMatch(currency)) throw ArgumentError.value(currency, 'currency');
  }

  final int amount;
  final DateTime paidAt;
  final String method;
  final String comment;
  final int months;
  final String currency;

  /// The journal document written by [by].
  Map<String, Object?> fields(String by) => {
        'amount': amount,
        'currency': currency,
        'paidAt': paidAt,
        'method': method,
        if (comment.isNotEmpty) 'comment': comment,
        'months': months,
        'createdBy': by,
      };
}
