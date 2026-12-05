// Firebase implementation of [SyncTransport] (D-026, docs/specs/firebase-sync.md).
//
// Auth, the Firestore call with token refresh, error mapping, Value coding
// and transactions live in [FirebaseRestClient] (`firebase_rest.dart`),
// shared with the platform console API (D-027).
//
// Data model (see the spec): `stores/{store}` with the counters `nextSeq` /
// `nextCode`, `stores/{store}/members/{uid}`, `users/{uid}/stores/{store}`
// (index for the store list), `stores/{store}/devices/{deviceId}`,
// `stores/{store}/codes/{code}` and the change log
// `stores/{store}/changes/{changeId}` (`seq` assigned in a transaction, so a
// commit is all-or-nothing and a re-push of the same change id is a no-op).
// Each account writes its own `profiles/{uid}` on sign-in ([touchProfile])
// and, once per session, before it pushes, pulls, registers a register or
// creates a store ([ensureProfile]): the rules refuse those to an account
// without a profile (it could not be blocked otherwise).
//
// A blocked store or account (D-027) is refused by the rules like a
// stranger (PERMISSION_DENIED); when push, pull, device registration or
// store creation is refused, the transport reads the account's profile and
// the store (both stay readable) and reports [SyncErrorKind.blocked]
// (detail `account` / `store`) instead of «not a member».
//
// Product photos (entity `product_photo`) travel in the same change
// documents: a push commit is split by payload bytes as well as by count
// ([FirebaseTransport.maxCommitBytes]; Firestore refuses a commit over
// 10 MiB), and [changesOfEntity] reads the photo changes of the whole log
// once for the catch-up of a register updated from a version that skipped
// them (an equality filter ordered by document id: no composite index).
//
// Bridge 1.9 item 2: a store moved to the new DreamPOS carries
// `stores/{id}.migratedTo` (written by the v8 migration tooling, the rules
// do not change for it). Push reads the store document anyway and refuses
// with [SyncErrorKind.migrated]; a refused call checks it like a block; an
// empty pull checks it at most once per [migratedCheckInterval].
import 'dart:convert';
import 'dart:math' as math;

import 'package:uuid/uuid.dart';

import 'firebase_rest.dart';
import 'sync_service.dart' show maxSyncVersion;
import 'transport.dart';

const _uuid = Uuid();

class FirebaseTransport extends FirebaseRestClient
    implements SyncTransport, StoreRenamer, SubscriptionReader, EntityLogReader {
  /// [client], [timeout], [clock] and [retryDelay] are for tests; the app
  /// uses the defaults.
  FirebaseTransport(
    super.endpoint, {
    super.client,
    super.timeout,
    super.clock,
    super.retryDelay,
  });

  /// Writes per Firestore commit (the hard limit is 500): a push chunk is
  /// this many change documents minus the store and device updates.
  static const maxCommitWrites = 400;

  /// Payload bytes per push commit. Firestore refuses a commit request over
  /// 10 MiB; product photos (≈ 110 KB each in a change) would reach it with
  /// about 90 photos, so a chunk also ends at this many bytes (at least one
  /// change per chunk; one change is at most 1 MiB, the document limit).
  static const maxCommitBytes = 4 * 1024 * 1024;

  /// Page size of [changesOfEntity] (photo payloads make big documents).
  static const entityPageSize = 50;

  /// Attempts of a transaction that hits contention (ABORTED).
  static const maxAttempts = FirebaseRestClient.maxAttempts;

  /// Highest page size of [pull].
  static const maxPullPage = 1000;

  static RegExp get projectIdPattern => FirebaseRestClient.projectIdPattern;
  static RegExp get apiKeyPattern => FirebaseRestClient.apiKeyPattern;
  static final _docId = FirebaseRestClient.docIdPattern;

  static String validateProjectId(String projectId) => FirebaseRestClient.validateProjectId(projectId);
  static String validateApiKey(String apiKey) => FirebaseRestClient.validateApiKey(apiKey);
  static Map<String, Object?> encodeValue(Object? v) => FirebaseRestClient.encodeValue(v);
  static Object? decodeValue(Object? value) => FirebaseRestClient.decodeValue(value);

  static String _idOf(String name) => FirebaseRestClient.idOf(name);
  static String _checkId(String id) => FirebaseRestClient.checkId(id);
  static Map<String, Object?> _fields(Object? doc) => FirebaseRestClient.fieldsOf(doc);
  static void _throwStreamError(Object? e) => FirebaseRestClient.throwStreamError(e);
  static Future<T> _guard<T>(String what, Future<T> Function() body) => FirebaseRestClient.guard(what, body);
  static Map<String, Object?> _create(String name, Map<String, Object?> fields,
          {List<String> timeFields = const []}) =>
      FirebaseRestClient.createWrite(name, fields, timeFields: timeFields);
  static Map<String, Object?> _patch(String name, Map<String, Object?> fields,
          {List<String> timeFields = const []}) =>
      FirebaseRestClient.patchWrite(name, fields, timeFields: timeFields);

  /// The store document says the store was moved to the new DreamPOS.
  static bool isMigrated(Map<String, Object?>? storeFields) {
    final to = storeFields?['migratedTo'];
    return to != null && !(to is String && to.trim().isEmpty);
  }

  /// How often an empty pull re-reads the store document for `migratedTo`.
  static const migratedCheckInterval = Duration(hours: 1);
  DateTime? _migratedCheckedAt;

  static StoreInfo _storeInfo(String id, Object? doc) {
    final f = _fields(doc);
    final env = f['environment'];
    return StoreInfo(
      id: id,
      name: f['name'] as String,
      environment: StoreEnvironment.parse(env is String ? env : null),
      hasData: f['hasData'] == true,
      blocked: f['blocked'] == true,
      blockedReason: f['blockedReason'] is String ? f['blockedReason'] as String : null,
    );
  }

  // --------------------------------------------------------------- blocked

  /// Why a refused [f] was refused: [SyncErrorKind.blocked] when the
  /// account (detail `account`) or the store [storeId] (detail `store`) is
  /// blocked by a platform admin, otherwise [f] itself. Costs up to two
  /// reads, only after a refusal; any failure while checking keeps [f].
  Future<Object> _blockedOr(FsFailure f, String? storeId) async {
    if (!f.denied) return f;
    try {
      final uid = requireSession();
      final profile = await getFields('profiles/$uid');
      if (profile?['blocked'] == true) return SyncException(SyncErrorKind.blocked, detail: 'account');
      if (storeId != null) {
        final store = await getFields('stores/$storeId');
        if (isMigrated(store)) return SyncException(SyncErrorKind.migrated);
        if (store?['blocked'] == true) return SyncException(SyncErrorKind.blocked, detail: 'store');
      }
    } catch (_) {}
    return f;
  }

  /// Runs [body]; a refusal caused by blocking becomes [SyncErrorKind.blocked].
  Future<T> _unlessBlocked<T>(String? storeId, Future<T> Function() body) async {
    try {
      return await body();
    } on FsFailure catch (f) {
      throw await _blockedOr(f, storeId);
    }
  }

  // ---------------------------------------------------------------- stores

  @override
  Future<List<StoreInfo>> listStores() => _guard('list_stores', () async {
        final uid = requireSession();
        final ids = <String>[];
        String? page;
        do {
          final q = page == null ? '' : '&pageToken=${Uri.encodeQueryComponent(page)}';
          final j = await fs('$root/users/$uid/stores?pageSize=300$q');
          final m = (j ?? const <String, Object?>{}) as Map;
          for (final d in (m['documents'] as List?) ?? const []) {
            ids.add(_idOf((d as Map)['name'] as String));
          }
          page = m['nextPageToken'] as String?;
          if (page != null && page.isEmpty) page = null;
        } while (page != null);
        // The index only says where to look; name, environment and has-data
        // come from the store documents. A store this account can no longer
        // read (membership removed in the console) is left out.
        final stores = await Future.wait([
          for (final id in ids)
            if (_docId.hasMatch(id))
              fs('$root/stores/$id').then<StoreInfo?>((d) => _storeInfo(id, d)).catchError(
                    (Object _) => null,
                    test: (e) => e is FsFailure && (e.code == 403 || e.code == 404),
                  ),
        ]);
        return [for (final s in stores) ?s];
      });

  @override
  Future<StoreInfo> createStore({required String name, required StoreEnvironment environment, String? storeId}) =>
      _guard('create_store', () async {
        final uid = requireSession();
        final id = storeId == null ? _uuid.v4() : _checkId(storeId);
        final trimmed = name.trim();
        await ensureProfile();
        try {
          await commit([
            _create(
                doc('stores/$id'),
                {
                  'name': trimmed,
                  'environment': environment.wire,
                  'createdBy': uid,
                  'nextSeq': 0,
                  'nextCode': 0,
                  'hasData': false,
                },
                timeFields: ['createdAt']),
            _create(doc('stores/$id/members/$uid'), {'role': 'owner'}, timeFields: ['addedAt']),
            _create(doc('users/$uid/stores/$id'), {'name': trimmed, 'environment': environment.wire}),
          ]);
        } on FsFailure catch (f) {
          // The store document exists already (ALREADY_EXISTS, or the rules
          // refuse the member create because the store exists): an earlier
          // attempt with this id whose answer was lost. That store is the
          // result, never a second one.
          if (f.code == 403 || f.code == 409) {
            final own = await _ownStore(id, uid, trimmed, environment);
            if (own != null) return own;
            if (f.code == 409) throw SyncException(SyncErrorKind.forbidden, detail: 'store_id_taken');
          }
          // A refused create is a blocked account, or a rules problem
          // (rules not deployed), not a missing membership.
          if (f.code == 403) {
            final why = await _blockedOr(f, null);
            if (why is SyncException) throw why;
            throw SyncException(SyncErrorKind.server, detail: 'HTTP 403 PERMISSION_DENIED (create_store)');
          }
          rethrow;
        }
        return StoreInfo(id: id, name: trimmed, environment: environment);
      });

  /// The store [id] when this account created it with [name] and [env] (an
  /// earlier create whose answer was lost); null when it does not exist or
  /// cannot be read; [SyncErrorKind.forbidden] when it is someone else's.
  Future<StoreInfo?> _ownStore(String id, String uid, String name, StoreEnvironment env) async {
    final Object? doc;
    try {
      doc = await fs('$root/stores/$id');
    } on FsFailure catch (f) {
      if (f.code == 403 || (f.code == 404 && !f.reasons.contains('NO_DATABASE'))) return null;
      rethrow;
    }
    final fields = _fields(doc);
    if (fields['createdBy'] != uid || fields['name'] != name || fields['environment'] != env.wire) {
      throw SyncException(SyncErrorKind.forbidden, detail: 'store_id_taken');
    }
    return _storeInfo(id, doc);
  }

  @override
  Future<StoreInfo> storeInfo(String storeId) => _guard('store_info', () async {
        requireSession();
        if (!_docId.hasMatch(storeId)) throw SyncException(SyncErrorKind.storeNotFound);
        try {
          return _storeInfo(storeId, await fs('$root/stores/$storeId'));
        } on FsFailure catch (f) {
          if (f.code == 404 && !f.reasons.contains('NO_DATABASE')) throw SyncException(SyncErrorKind.storeNotFound);
          rethrow;
        }
      });

  /// R5a: `stores/{id}.name` and this account's index entry (when it has
  /// one) in one commit. Refused (403) by rules older than R5a; the engine
  /// then retries later.
  @override
  Future<void> renameStore(String storeId, String name) => _guard('rename_store', () async {
        final uid = requireSession();
        if (!_docId.hasMatch(storeId)) throw SyncException(SyncErrorKind.storeNotFound);
        final n = name.trim();
        if (n.isEmpty || n.length > 200) throw ArgumentError.value(name, 'name');
        await ensureProfile();
        final index = doc('users/$uid/stores/$storeId');
        await _unlessBlocked(storeId, () async {
          final docs = await batchGet([index]);
          await commit([
            _patch(doc('stores/$storeId'), {'name': n}),
            if (docs[index] != null) _patch(index, {'name': n}),
          ]);
        });
      });

  /// R3: `stores/{store}/subscription/current` (null: none = «Пилот»).
  /// Rules older than R3 refuse it ([SyncErrorKind.forbidden]).
  @override
  Future<Map<String, Object?>?> readSubscription(String storeId) => _guard('read_subscription', () async {
        requireSession();
        if (!_docId.hasMatch(storeId)) throw SyncException(SyncErrorKind.storeNotFound);
        return getFields('stores/$storeId/subscription/current');
      });

  /// R3 register limit: registers whose `lastSeenAt` (else `createdAt`) is
  /// within [within].
  @override
  Future<int> activeDeviceCount(String storeId,
          {String? exceptDeviceId, Duration within = const Duration(days: 30)}) =>
      _guard('device_count', () async {
        requireSession();
        if (!_docId.hasMatch(storeId)) throw SyncException(SyncErrorKind.storeNotFound);
        final since = clock().toUtc().subtract(within);
        var n = 0;
        for (final d in await listAll('stores/$storeId/devices')) {
          final id = FirebaseRestClient.idOf(d['name'] as String);
          if (id == exceptDeviceId) continue;
          final f = FirebaseRestClient.fieldsOf(d);
          final seen = DateTime.tryParse('${f['lastSeenAt'] ?? f['createdAt'] ?? ''}');
          if (seen == null || seen.toUtc().isAfter(since)) n++;
        }
        return n;
      });

  @override
  Future<DeviceRegistration> registerDevice(
          {required String storeId, required String deviceId, required String name}) =>
      _guard('register_device', () async {
        requireSession();
        if (!_docId.hasMatch(storeId)) throw SyncException(SyncErrorKind.storeNotFound);
        _checkId(deviceId);
        final storeDoc = doc('stores/$storeId');
        final deviceDoc = doc('stores/$storeId/devices/$deviceId');
        final shortName = name.length > 200 ? name.substring(0, 200) : name;
        await ensureProfile();
        return _unlessBlocked(storeId, () => transaction('register_device', (tx) async {
          final docs = await batchGet([storeDoc, deviceDoc], tx);
          final store = docs[storeDoc];
          if (store == null) throw SyncException(SyncErrorKind.storeNotFound);
          final existing = docs[deviceDoc];
          if (existing != null) {
            // Idempotent per device id: the same code again.
            final code = _fields(existing)['code'];
            if (code is! String || !RegExp(r'^[A-Z]+$').hasMatch(code)) throw const FormatException('code');
            return (DeviceRegistration(deviceId: deviceId, code: code), null);
          }
          final next = _fields(store)['nextCode'];
          if (next is! int || next < 0) throw const FormatException('nextCode');
          final code = deviceCodeForIndex(next);
          return (
            DeviceRegistration(deviceId: deviceId, code: code),
            [
              _create(deviceDoc, {'code': code, 'name': shortName}, timeFields: ['createdAt', 'lastSeenAt']),
              _create(doc('stores/$storeId/codes/$code'), {'deviceId': deviceId}),
              _patch(storeDoc, {'nextCode': next + 1}),
            ],
          );
        }));
      });

  // ------------------------------------------------------------ push / pull

  /// Same checks as the server rules (and the old SQL), so a bad batch is
  /// refused before anything is sent.
  static void _validate(String deviceId, SyncChange c) {
    if (c.deviceId != deviceId) throw SyncException(SyncErrorKind.server, detail: 'device_mismatch');
    final p = c.payload;
    if (!_docId.hasMatch(c.changeId) ||
        c.entity.isEmpty ||
        c.entity.length > 100 ||
        c.entityId.isEmpty ||
        c.entityId.length > 200 ||
        c.version < 0 ||
        c.version > maxSyncVersion ||
        (c.op == SyncOp.delete) != (p == null) ||
        (p?.values.any((v) => v is Map || v is List) ?? false)) {
      throw SyncException(SyncErrorKind.server, detail: 'invalid_changes');
    }
  }

  @override
  Future<PushResult> push({required String storeId, required String deviceId, required List<SyncChange> changes}) =>
      _guard('push_changes', () async {
        requireSession();
        if (!_docId.hasMatch(storeId)) throw SyncException(SyncErrorKind.storeNotFound);
        _checkId(deviceId);
        final unique = <String, SyncChange>{};
        for (final c in changes) {
          _validate(deviceId, c);
          unique.putIfAbsent(c.changeId, () => c);
        }
        final list = unique.values.toList();
        await ensureProfile();
        var accepted = 0;
        var maxSeq = 0;
        for (final part in commitChunks(list)) {
          final r = await _unlessBlocked(storeId, () => _pushChunk(storeId, deviceId, part));
          accepted += r.accepted;
          maxSeq = r.maxSeq;
        }
        return PushResult(accepted: accepted, maxSeq: maxSeq);
      });

  /// [changes] in push commits: at most [maxCommitWrites] − 2 changes (the
  /// store and device updates share the commit) and [maxCommitBytes] of
  /// payload each, in order; never an empty chunk (an empty list is one
  /// empty chunk, as before: the transaction still checks the store).
  static List<List<SyncChange>> commitChunks(List<SyncChange> changes,
      {int maxChanges = maxCommitWrites - 2, int maxBytes = maxCommitBytes}) {
    final out = <List<SyncChange>>[];
    var cur = <SyncChange>[];
    var bytes = 0;
    for (final c in changes) {
      final size = payloadBytes(c);
      if (cur.isNotEmpty && (cur.length >= maxChanges || bytes + size > maxBytes)) {
        out.add(cur);
        cur = [];
        bytes = 0;
      }
      cur.add(c);
      bytes += size;
    }
    out.add(cur);
    return out;
  }

  /// Bytes [c] takes in a commit: its payload as the JSON string the
  /// document stores (UTF-8) plus the other fields.
  static int payloadBytes(SyncChange c) {
    final p = c.payload;
    return 256 + (p == null ? 0 : utf8.encode(jsonEncode(p)).length);
  }

  Future<PushResult> _pushChunk(String storeId, String deviceId, List<SyncChange> part) {
    final storeDoc = doc('stores/$storeId');
    final deviceDoc = doc('stores/$storeId/devices/$deviceId');
    String changeDoc(SyncChange c) => doc('stores/$storeId/changes/${c.changeId}');
    return transaction('push_changes', (tx) async {
      final docs = await batchGet([storeDoc, deviceDoc, for (final c in part) changeDoc(c)], tx);
      final store = docs[storeDoc];
      if (store == null) throw SyncException(SyncErrorKind.storeNotFound);
      if (isMigrated(_fields(store))) throw SyncException(SyncErrorKind.migrated);
      if (docs[deviceDoc] == null) throw SyncException(SyncErrorKind.server, detail: 'device_not_registered');
      final next = _fields(store)['nextSeq'];
      if (next is! int || next < 0) throw const FormatException('nextSeq');
      // Idempotent: a change id already in the log (an earlier push whose
      // answer was lost) is skipped.
      final fresh = [for (final c in part) if (!docs.containsKey(changeDoc(c))) c];
      if (fresh.isEmpty) return (PushResult(accepted: 0, maxSeq: next), null);
      final last = next + fresh.length;
      return (
        PushResult(accepted: fresh.length, maxSeq: last),
        [
          for (var k = 0; k < fresh.length; k++)
            _create(
                changeDoc(fresh[k]),
                {
                  'seq': next + 1 + k,
                  'deviceId': deviceId,
                  'entity': fresh[k].entity,
                  'entityId': fresh[k].entityId,
                  'op': fresh[k].op.name,
                  'version': fresh[k].version,
                  // One string: no Firestore typing of the row's columns.
                  'payload': fresh[k].payload == null ? null : jsonEncode(fresh[k].payload),
                },
                timeFields: ['receivedAt']),
          _patch(storeDoc, {'nextSeq': last, 'hasData': true}),
          // Informational, register clock (a server-time transform would
          // need an empty update mask).
          _patch(deviceDoc, {'lastSeenAt': clock()}),
        ],
      );
    });
  }

  static SyncChange _change(Object? doc) {
    final d = doc as Map;
    final f = _fields(d);
    final payload = f['payload'];
    final op = f['op'] as String;
    if (op != 'upsert' && op != 'delete') throw const FormatException('op');
    return SyncChange(
      changeId: _idOf(d['name'] as String),
      entity: f['entity'] as String,
      entityId: f['entityId'] as String,
      op: SyncOp.parse(op),
      version: f['version'] as int,
      deviceId: f['deviceId'] as String,
      payload: payload == null ? null : Map<String, Object?>.from(jsonDecode(payload as String) as Map),
      seq: f['seq'] as int,
    );
  }

  @override
  Future<PullResult> pull({required String storeId, required int since, int max = 500}) =>
      _guard('pull_changes', () async {
        requireSession();
        if (!_docId.hasMatch(storeId)) throw SyncException(SyncErrorKind.storeNotFound);
        await ensureProfile();
        final j = await _unlessBlocked(storeId, () => fs('$root/stores/$storeId:runQuery', body: {
          'structuredQuery': {
            'from': [
              {'collectionId': 'changes'},
            ],
            'where': {
              'fieldFilter': {
                'field': {'fieldPath': 'seq'},
                'op': 'GREATER_THAN',
                'value': encodeValue(math.max(since, 0)),
              },
            },
            'orderBy': [
              {
                'field': {'fieldPath': 'seq'},
                'direction': 'ASCENDING',
              },
            ],
            'limit': max.clamp(1, maxPullPage),
          },
        }));
        final out = <SyncChange>[];
        for (final e in j as List) {
          // A failure after the first results: never a short page that
          // looks complete.
          _throwStreamError(e);
          // Elements without a document carry only a readTime.
          if ((e as Map)['document'] != null) out.add(_change(e['document']));
        }
        for (var k = 1; k < out.length; k++) {
          if (out[k].seq! <= out[k - 1].seq!) throw const FormatException('order');
        }
        if (out.isEmpty) {
          // Caught up: a frozen, moved store has no new changes, so this is
          // where an idle register learns about the move.
          final now = clock();
          final last = _migratedCheckedAt;
          if (last == null || now.difference(last).abs() >= migratedCheckInterval) {
            _migratedCheckedAt = now;
            Map<String, Object?>? store;
            try {
              store = await getFields('stores/$storeId');
            } catch (_) {}
            if (isMigrated(store)) throw SyncException(SyncErrorKind.migrated);
          }
        }
        return PullResult(out);
      });

  /// The changes of [entity] (photo catch-up): `runQuery` on parent
  /// `stores/{storeId}`, `from changes where entity == [entity] order by
  /// __name__ limit max`, the next page `startAt` after the last document
  /// name. An equality filter ordered by document id is served by the
  /// automatic single-field index on `entity` (`payload` alone is exempt,
  /// firestore.indexes.json): no composite index. The rules allow it like
  /// the pull (active members read the log).
  @override
  Future<EntityLogPage> changesOfEntity(String storeId, String entity, {String? after, int max = entityPageSize}) =>
      _guard('entity_changes', () async {
        requireSession();
        if (!_docId.hasMatch(storeId)) throw SyncException(SyncErrorKind.storeNotFound);
        final limit = max.clamp(1, maxPullPage);
        final collection = doc('stores/$storeId/changes');
        if (after != null && !(after.startsWith('$collection/') && _docId.hasMatch(_idOf(after)))) {
          throw ArgumentError.value(after, 'after');
        }
        await ensureProfile();
        final j = await _unlessBlocked(storeId, () => fs('$root/stores/$storeId:runQuery', body: {
              'structuredQuery': {
                'from': [
                  {'collectionId': 'changes'},
                ],
                'where': {
                  'fieldFilter': {
                    'field': {'fieldPath': 'entity'},
                    'op': 'EQUAL',
                    'value': encodeValue(entity),
                  },
                },
                'orderBy': [
                  {
                    'field': {'fieldPath': '__name__'},
                    'direction': 'ASCENDING',
                  },
                ],
                if (after != null)
                  'startAt': {
                    'values': [
                      {'referenceValue': after},
                    ],
                    'before': false,
                  },
                'limit': limit,
              },
            }));
        final out = <SyncChange>[];
        String? last;
        for (final e in j as List) {
          _throwStreamError(e);
          final d = (e as Map)['document'];
          if (d == null) continue;
          final c = _change(d);
          if (c.entity != entity) throw const FormatException('entity');
          out.add(c);
          last = (d as Map)['name'] as String;
        }
        return EntityLogPage(out, next: out.length < limit ? null : last);
      });
}
