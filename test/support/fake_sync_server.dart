// In-memory sync server with the semantics of the Firestore backend (spec §7,
// docs/specs/firebase-sync.md): increasing `seq`, idempotent `change_id`, device codes A, B, … Z, AA…, store
// environment, `has_data`, membership checks. Payloads go through a JSON
// round-trip, like the real wire.
//
//   final server = FakeSyncServer()..addUser('owner@test.local', 'secret');
//   final transport = server.client();      // one per device/session
//
// Failure injection: [FakeSyncServer.failNextPush] (before / after the server
// accepted the batch), [FakeSyncServer.failNextPull], [FakeSyncServer.offline].
import 'dart:convert';

import 'package:dreampos/modules/m22_data/data/transport.dart';
import 'package:uuid/uuid.dart';

const _uuid = Uuid();

enum FakeFailure {
  /// Network error before the server stored anything.
  beforeAccept,

  /// The server stored the batch, then the response was lost.
  afterAccept,
}

class FakeStore {
  FakeStore(this.id, this.name, this.environment, this.createdBy);
  final String id;

  /// Changed by [StoreRenamer.renameStore] (R5a).
  String name;

  /// Name of this store in each member's store list (user id -> name).
  final indexNames = <String, String>{};
  int renames = 0;
  final StoreEnvironment environment;
  final String createdBy;
  final members = <String, String>{}; // userId -> role
  final devices = <String, ({String code, String name})>{}; // deviceId -> code
}

class _State {
  final users = <String, ({String id, String password})>{}; // email ->
  final refreshTokens = <String, String>{}; // token -> userId
  final stores = <String, FakeStore>{};
  final changes = <SyncChange>[]; // seq order, with store id kept aside
  final changeStore = <int, String>{}; // seq -> store id
  final changeIds = <String>{};
  var seq = 0;

  /// Public sign-up is off (Firebase answers ADMIN_ONLY_OPERATION).
  bool signUpDisabled = false;
  int signUpCalls = 0;
  Future<void>? signUpGate;

  /// Blocked by a platform admin (D-027): store ids / user ids.
  final blockedStores = <String>{};
  final blockedUsers = <String>{};

  /// User ids whose profile was written ([SyncTransport.touchProfile]).
  final profileTouches = <String>[];
  bool failTouchProfile = false;

  /// Rules older than R5a: [StoreRenamer.renameStore] is refused (403).
  bool refuseRename = false;

  /// R3: subscription documents (store id -> fields); absent = none.
  final subscriptions = <String, Map<String, Object?>>{};

  /// Rules older than R3: [SubscriptionReader.readSubscription] is refused.
  bool refuseSubscription = false;
  int subscriptionReads = 0;

  /// Server clock − register clock reported to the engine
  /// ([ClockSkewSource]); null (default): the server tells no time.
  Duration? clockOffset;

  FakeFailure? failNextPush;
  bool failNextPull = false;
  bool offline = false;
  int pushCalls = 0;
  int pullCalls = 0;

  /// Calls of [EntityLogReader.changesOfEntity] (photo catch-up pages).
  int entityQueries = 0;

  /// Payloads of every push call, in order (bytes of the JSON wire).
  final pushBytes = <int>[];

  /// `max` of every pull call, in order.
  final pullMaxes = <int>[];

  /// A slow link: a pull or entity-log answer of more JSON bytes than this,
  /// or a push request of more, fails with a network timeout (the 20 s
  /// request timeout of a link that cannot carry it). Null: no limit.
  int? maxAnswerBytes;
  int? maxRequestBytes;

  /// [EntityLogReader.changesOfEntity] call number (1-based, counted by
  /// [entityQueries]) that fails once with a network error.
  int? failEntityQueryAt;
}

/// One client view (session) of a shared in-memory server. [client] makes
/// another view of the same server for another device.
class FakeSyncServer implements SyncTransport, StoreRenamer, SubscriptionReader, ClockSkewSource, EntityLogReader {
  FakeSyncServer() : _s = _State();
  FakeSyncServer._(this._s);

  final _State _s;
  SyncSession? _session;

  /// A new transport (own session) talking to the same server.
  FakeSyncServer client() => FakeSyncServer._(_s);

  /// The server's clock as the engine measures it (see [clockOffset]).
  set clockOffset(Duration? v) => _s.clockOffset = v;

  @override
  ClockSkew? get clockSkew {
    final o = _s.clockOffset;
    if (o == null) return null;
    final local = DateTime.now();
    return ClockSkew(o, server: local.add(o), local: local);
  }

  // ------------------------------------------------------------ test helpers

  void addUser(String email, String password) =>
      _s.users[email.toLowerCase()] = (id: _uuid.v4(), password: password);

  String userIdOf(String email) => _s.users[email.toLowerCase()]!.id;

  /// Adds [email] as a member of [storeId].
  void addMember(String storeId, String email, {String role = 'cashier'}) =>
      _s.stores[storeId]!.members[userIdOf(email)] = role;

  /// Creates a store directly (as if made from another client).
  FakeStore seedStore(String name, StoreEnvironment env, {required String ownerEmail}) {
    final id = _uuid.v4();
    final st = FakeStore(id, name, env, userIdOf(ownerEmail));
    st.members[userIdOf(ownerEmail)] = 'owner';
    _s.stores[id] = st;
    return st;
  }

  FakeStore store(String id) => _s.stores[id]!;
  Iterable<FakeStore> get stores => _s.stores.values;

  /// All changes of [storeId] in seq order.
  List<SyncChange> changesOf(String storeId) =>
      [for (final c in _s.changes) if (_s.changeStore[c.seq] == storeId) c];

  /// Refuses [signUp] with [SyncErrorKind.signUpDisabled] (a project whose
  /// «Enable create (sign-up)» is off: ADMIN_ONLY_OPERATION; a disabled
  /// Email/Password provider would be signInDisabled instead).
  set signUpDisabled(bool v) => _s.signUpDisabled = v;
  int get signUpCalls => _s.signUpCalls;

  /// [signUp] waits for this future before answering (loading state,
  /// double-tap tests). Null: answers at once.
  set signUpGate(Future<void>? f) => _s.signUpGate = f;

  /// Password of [email] as the server holds it (null: no such account).
  String? passwordOf(String email) => _s.users[email.toLowerCase()]?.password;

  set refuseRename(bool v) => _s.refuseRename = v;

  /// R3: sets (or with null removes) the subscription document of [storeId].
  void setSubscription(String storeId, Map<String, Object?>? fields) {
    if (fields == null) {
      _s.subscriptions.remove(storeId);
    } else {
      _s.subscriptions[storeId] = fields;
    }
  }

  set refuseSubscription(bool v) => _s.refuseSubscription = v;
  int get subscriptionReads => _s.subscriptionReads;

  set failNextPush(FakeFailure? f) => _s.failNextPush = f;
  set failNextPull(bool v) => _s.failNextPull = v;
  set offline(bool v) => _s.offline = v;
  bool get offline => _s.offline;
  int get pushCalls => _s.pushCalls;
  int get pullCalls => _s.pullCalls;
  int get entityQueries => _s.entityQueries;

  /// JSON bytes of each push call's changes, in order.
  List<int> get pushBytes => _s.pushBytes;

  /// The page size asked by each pull call, in order.
  List<int> get pullMaxes => _s.pullMaxes;

  set maxAnswerBytes(int? v) => _s.maxAnswerBytes = v;
  set maxRequestBytes(int? v) => _s.maxRequestBytes = v;
  set failEntityQueryAt(int? v) => _s.failEntityQueryAt = v;
  int get maxSeq => _s.seq;

  /// Stores [change] for [storeId] as it is, bypassing the push checks (a
  /// row written before those checks existed, or by a hand-made client
  /// talking to the database directly). Returns its seq.
  int injectRaw(String storeId, SyncChange change) {
    final seq = ++_s.seq;
    _s.changes.add(SyncChange(
      changeId: change.changeId,
      entity: change.entity,
      entityId: change.entityId,
      op: change.op,
      version: change.version,
      deviceId: change.deviceId,
      payload: change.payload,
      seq: seq,
    ));
    _s.changeIds.add(change.changeId);
    _s.changeStore[seq] = storeId;
    return seq;
  }

  /// Blocks / unblocks [storeId] (D-027): push, pull and device
  /// registration answer [SyncErrorKind.blocked] (detail `store`).
  void blockStore(String storeId, {bool blocked = true}) =>
      blocked ? _s.blockedStores.add(storeId) : _s.blockedStores.remove(storeId);

  /// Blocks / unblocks the account [email] (detail `account`; also refuses
  /// creating stores).
  void blockAccount(String email, {bool blocked = true}) =>
      blocked ? _s.blockedUsers.add(userIdOf(email)) : _s.blockedUsers.remove(userIdOf(email));

  /// User ids whose profile was written, in order.
  List<String> get profileTouches => _s.profileTouches;

  /// [touchProfile] fails (old rules / no connection): sign-in must not.
  set failTouchProfile(bool v) => _s.failTouchProfile = v;

  /// Invalidates every refresh token (forces «sign in again»).
  void revokeAllSessions() => _s.refreshTokens.clear();

  // --------------------------------------------------------------- internals

  void _net() {
    if (_s.offline) throw SyncException(SyncErrorKind.network, detail: 'offline');
  }

  String _user() {
    final s = _session;
    if (s == null) throw SyncException(SyncErrorKind.notSignedIn);
    if (_s.refreshTokens[s.refreshToken] != s.userId) throw SyncException(SyncErrorKind.auth, detail: '401');
    return s.userId;
  }

  FakeStore _member(String storeId) {
    final uid = _user();
    final st = _s.stores[storeId];
    if (st == null) throw SyncException(SyncErrorKind.storeNotFound);
    if (!st.members.containsKey(uid)) throw SyncException(SyncErrorKind.forbidden, detail: '403');
    return st;
  }

  /// [_member] that may also push / pull / register (not blocked).
  FakeStore _activeMember(String storeId) {
    final st = _member(storeId);
    if (_s.blockedUsers.contains(_session!.userId)) throw SyncException(SyncErrorKind.blocked, detail: 'account');
    if (_s.blockedStores.contains(storeId)) throw SyncException(SyncErrorKind.blocked, detail: 'store');
    return st;
  }

  SyncSession _issue(String userId, String email) {
    final token = _uuid.v4();
    _s.refreshTokens[token] = userId;
    return _session = SyncSession(userId: userId, email: email, refreshToken: token, accessToken: _uuid.v4());
  }

  StoreInfo _info(FakeStore st) => StoreInfo(
        id: st.id,
        name: st.name,
        environment: st.environment,
        hasData: _s.changeStore.values.any((v) => v == st.id),
        blocked: _s.blockedStores.contains(st.id),
        blockedReason: _s.blockedStores.contains(st.id) ? 'test block' : null,
      );

  // --------------------------------------------------------- SyncTransport

  @override
  SyncSession? get session => _session;

  @override
  Future<SyncSession> signIn({required String email, required String password}) async {
    _net();
    final u = _s.users[email.toLowerCase()];
    if (u == null || u.password != password) throw SyncException(SyncErrorKind.auth, detail: '400');
    return _issue(u.id, email);
  }

  /// Same semantics as Firebase `accounts:signUp`: e-mail syntax, at least
  /// 6 characters, unique e-mail (case-insensitive), optional sign-up off.
  @override
  Future<SyncSession> signUp({required String email, required String password}) async {
    _net();
    _s.signUpCalls++;
    final gate = _s.signUpGate;
    if (gate != null) await gate;
    if (_s.signUpDisabled) throw SyncException(SyncErrorKind.signUpDisabled, detail: 'ADMIN_ONLY_OPERATION');
    final e = email.trim();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(e)) throw SyncException(SyncErrorKind.invalidEmail);
    if (password.length < 6) throw SyncException(SyncErrorKind.weakPassword);
    if (_s.users.containsKey(e.toLowerCase())) throw SyncException(SyncErrorKind.emailExists);
    addUser(e, password);
    return _issue(userIdOf(e), e.toLowerCase());
  }

  @override
  Future<SyncSession> restoreSession(String refreshToken) async {
    _net();
    final uid = _s.refreshTokens.remove(refreshToken); // rotating tokens
    if (uid == null) throw SyncException(SyncErrorKind.auth, detail: 'refresh');
    final email = _s.users.entries.firstWhere((e) => e.value.id == uid).key;
    return _issue(uid, email);
  }

  @override
  Future<void> signOut() async {
    final s = _session;
    if (s != null) _s.refreshTokens.remove(s.refreshToken);
    _session = null;
  }

  @override
  Future<void> touchProfile() async {
    _net();
    if (_s.failTouchProfile) throw SyncException(SyncErrorKind.forbidden, detail: '403');
    _s.profileTouches.add(_user());
  }

  @override
  Future<void> renameStore(String storeId, String name) async {
    _net();
    final uid = _user();
    final st = _s.stores[storeId];
    if (st == null) throw SyncException(SyncErrorKind.storeNotFound);
    if (_s.refuseRename) throw SyncException(SyncErrorKind.forbidden, detail: '403');
    if (!st.members.containsKey(uid)) throw SyncException(SyncErrorKind.forbidden, detail: '403');
    if (_s.blockedUsers.contains(uid)) throw SyncException(SyncErrorKind.blocked, detail: 'account');
    if (_s.blockedStores.contains(storeId)) throw SyncException(SyncErrorKind.blocked, detail: 'store');
    final n = name.trim();
    if (n.isEmpty || n.length > 200) throw ArgumentError.value(name, 'name');
    st.name = n;
    st.indexNames[uid] = n;
    st.renames++;
  }

  @override
  Future<Map<String, Object?>?> readSubscription(String storeId) async {
    _net();
    final uid = _user();
    final st = _s.stores[storeId];
    if (st == null) throw SyncException(SyncErrorKind.storeNotFound);
    if (_s.refuseSubscription || !st.members.containsKey(uid)) {
      throw SyncException(SyncErrorKind.forbidden, detail: '403');
    }
    _s.subscriptionReads++;
    final f = _s.subscriptions[storeId];
    return f == null ? null : Map.of(f);
  }

  @override
  Future<int> activeDeviceCount(String storeId,
      {String? exceptDeviceId, Duration within = const Duration(days: 30)}) async {
    _net();
    final st = _s.stores[storeId];
    if (st == null) throw SyncException(SyncErrorKind.storeNotFound);
    return st.devices.keys.where((d) => d != exceptDeviceId).length;
  }

  @override
  Future<List<StoreInfo>> listStores() async {
    _net();
    final uid = _user();
    return [for (final st in _s.stores.values) if (st.members.containsKey(uid)) _info(st)];
  }

  @override
  Future<StoreInfo> createStore({required String name, required StoreEnvironment environment, String? storeId}) async {
    _net();
    final uid = _user();
    if (_s.blockedUsers.contains(uid)) throw SyncException(SyncErrorKind.blocked, detail: 'account');
    final existing = storeId == null ? null : _s.stores[storeId];
    if (existing != null) {
      // Idempotent retry of the same create (its answer was lost).
      if (existing.createdBy == uid && existing.name == name && existing.environment == environment) {
        return _info(existing);
      }
      throw SyncException(SyncErrorKind.forbidden, detail: 'store_id_taken');
    }
    final st = FakeStore(storeId ?? _uuid.v4(), name, environment, uid);
    st.members[uid] = 'owner';
    _s.stores[st.id] = st;
    return _info(st);
  }

  @override
  Future<DeviceRegistration> registerDevice(
      {required String storeId, required String deviceId, required String name}) async {
    _net();
    final st = _activeMember(storeId);
    final existing = st.devices[deviceId];
    if (existing != null) return DeviceRegistration(deviceId: deviceId, code: existing.code);
    final used = {for (final d in st.devices.values) d.code};
    var i = 0;
    while (used.contains(deviceCodeForIndex(i))) {
      i++;
    }
    final code = deviceCodeForIndex(i);
    st.devices[deviceId] = (code: code, name: name);
    return DeviceRegistration(deviceId: deviceId, code: code);
  }

  @override
  Future<StoreInfo> storeInfo(String storeId) async {
    _net();
    return _info(_member(storeId));
  }

  @override
  Future<PushResult> push(
      {required String storeId, required String deviceId, required List<SyncChange> changes}) async {
    _net();
    _s.pushCalls++;
    final st = _activeMember(storeId);
    if (_s.failNextPush == FakeFailure.beforeAccept) {
      _s.failNextPush = null;
      throw SyncException(SyncErrorKind.network, detail: 'injected before accept');
    }
    // Strictest server contract (the former Postgres backend refused U+0000
    // in text with HTTP 400, nothing stored): the engine must cope with a
    // refused batch, so the fake keeps refusing it.
    for (final c in changes) {
      if (c.payload?.values.any((v) => v is String && v.contains('\u0000')) ?? false) {
        throw SyncException(SyncErrorKind.server, detail: 'HTTP 400');
      }
      // check (version between 0 and 7258118400000); a payload of scalars
      if (c.version < 0 ||
          c.version > 7258118400000 ||
          (c.payload?.values.any((v) => v is Map || v is List) ?? false)) {
        throw SyncException(SyncErrorKind.server, detail: 'HTTP 400');
      }
    }
    // The wire: JSON.
    final json = jsonEncode([for (final c in changes) c.toJson()]);
    _s.pushBytes.add(json.length);
    final cap = _s.maxRequestBytes;
    if (cap != null && json.length > cap) throw SyncException(SyncErrorKind.network, detail: 'timeout');
    final wire = (jsonDecode(json) as List).map((e) => SyncChange.fromJson(Map<String, Object?>.from(e as Map)));
    var accepted = 0;
    for (final c in wire) {
      if (!_s.changeIds.add(c.changeId)) continue; // on conflict (change_id) do nothing
      final seq = ++_s.seq;
      _s.changes.add(SyncChange(
        changeId: c.changeId,
        entity: c.entity,
        entityId: c.entityId,
        op: c.op,
        version: c.version,
        deviceId: c.deviceId,
        payload: c.payload,
        seq: seq,
      ));
      _s.changeStore[seq] = st.id;
      accepted++;
    }
    if (_s.failNextPush == FakeFailure.afterAccept) {
      _s.failNextPush = null;
      throw SyncException(SyncErrorKind.network, detail: 'injected after accept');
    }
    return PushResult(accepted: accepted, maxSeq: _s.seq);
  }

  @override
  Future<PullResult> pull({required String storeId, required int since, int max = 500}) async {
    _net();
    _s.pullCalls++;
    _s.pullMaxes.add(max);
    final st = _activeMember(storeId);
    if (_s.failNextPull) {
      _s.failNextPull = false;
      throw SyncException(SyncErrorKind.network, detail: 'injected pull');
    }
    final out = <SyncChange>[];
    for (final c in _s.changes) {
      if (c.seq! <= since || _s.changeStore[c.seq] != st.id) continue;
      out.add(SyncChange.fromJson(Map<String, Object?>.from(jsonDecode(jsonEncode(c.toJson())) as Map)));
      if (out.length >= max) break;
    }
    _answer(out);
    return PullResult(out);
  }

  /// Like the Firestore query: the changes of [entity] ordered by change id
  /// (document id), [after] = the last change id of the previous page.
  @override
  Future<EntityLogPage> changesOfEntity(String storeId, String entity, {String? after, int max = 50}) async {
    _net();
    _s.entityQueries++;
    final st = _activeMember(storeId);
    final all = [
      for (final c in _s.changes)
        if (_s.changeStore[c.seq] == st.id && c.entity == entity) c,
    ]..sort((a, b) => a.changeId.compareTo(b.changeId));
    final out = <SyncChange>[
      for (final c in all)
        if (after == null || c.changeId.compareTo(after) > 0)
          SyncChange.fromJson(Map<String, Object?>.from(jsonDecode(jsonEncode(c.toJson())) as Map)),
    ].take(max).toList();
    if (_s.failEntityQueryAt == _s.entityQueries) {
      _s.failEntityQueryAt = null;
      throw SyncException(SyncErrorKind.network, detail: 'injected entity query');
    }
    _answer(out);
    return EntityLogPage(out, next: out.length < max ? null : out.last.changeId);
  }

  /// [maxAnswerBytes]: an answer too big for the link times out.
  void _answer(List<SyncChange> out) {
    final cap = _s.maxAnswerBytes;
    if (cap != null && jsonEncode([for (final c in out) c.toJson()]).length > cap) {
      throw SyncException(SyncErrorKind.network, detail: 'timeout');
    }
  }
}
