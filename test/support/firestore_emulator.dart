// In-memory Firestore REST + Identity Toolkit + Secure Token emulator used by
// the FirebaseTransport and PlatformApi tests. No real server is ever
// contacted.
//
// Implements what the clients use: signInWithPassword / signUp, token
// refresh (rotating refresh tokens), GET document, list collection (paged),
// beginTransaction / batchGet (with or without a transaction) / commit /
// rollback (optimistic: a commit whose read documents changed since the read
// is ABORTED), runQuery (field filters, AND composite filters, orderBy incl.
// __name__, startAt cursors, limit) and runAggregationQuery (count).
// Preconditions (exists) and update masks / REQUEST_TIME transforms are
// applied (one request time per commit), and every read and write is checked
// against a Dart mirror of firebase/firestore.rules (D-026, D-027: members,
// append-only log, platform owner claim, super admins, profiles, blocked
// stores and accounts, no deletes; R3 subscriptions, payments and their
// history). Keep the mirror in step with the rules file.
//
// Limits of the real service are enforced too: a request body over 10 MiB
// and a document over 1 MiB are refused (INVALID_ARGUMENT), and a query
// that would need a composite index (none is declared in
// firebase/firestore.indexes.json) or uses a field exempt from indexing
// there is refused with FAILED_PRECONDITION, as Firestore does.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:dreampos/modules/m22_data/data/firebase_rest.dart';
import 'package:dreampos/modules/m22_data/data/sync_service.dart' show maxSyncVersion;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const emuProject = 'dreampos-unit-test';
const emuApiKey = 'AIzaUnitTestKey_0123456789';
const emuRoot = 'projects/$emuProject/databases/(default)/documents';

http.Response fsJson(Object? body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

/// Google API error body.
http.Response googleErr(int code, String status, {String message = '', List<String> reasons = const []}) => fsJson({
      'error': {
        'code': code,
        'message': message,
        'status': status,
        'details': [
          for (final r in reasons) {'@type': 'type.googleapis.com/google.rpc.ErrorInfo', 'reason': r},
        ],
      },
    }, code);

/// Identity Toolkit error body (`message` is the error code).
http.Response identityErr(String message, [int code = 400]) => fsJson({
      'error': {
        'code': code,
        'message': message,
        'errors': [
          {'message': message, 'domain': 'global', 'reason': 'invalid'},
        ],
      },
    }, code);

String fakeJwt(Map<String, Object?> claims) {
  String part(Object o) => base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
  return '${part({'alg': 'RS256'})}.${part(claims)}.sig';
}

/// SHA-256 (lower-case hex) of the platform owner code as written in
/// firebase/firestore.rules (`ownerCodeHash()`).
String rulesOwnerCodeHash() {
  final rules = File('firebase/firestore.rules').readAsStringSync();
  final m = RegExp(r"function ownerCodeHash\(\) \{\s*return '([0-9a-f]{64})';").firstMatch(rules);
  if (m == null) throw StateError('ownerCodeHash() not found in firebase/firestore.rules');
  return m.group(1)!;
}

String sha256Hex(String s) => sha256.convert(utf8.encode(s)).toString();

class _Doc {
  _Doc(this.fields, this.version);
  final Map<String, Object?> fields; // encoded Firestore values
  final int version;
}

class _Tx {
  final reads = <String, int>{}; // path -> version read (0 = missing)
}

class _Denied implements Exception {}

class _BadRequest implements Exception {}

class _NeedsIndex implements Exception {}

Object? _dv(Object? v) => FirebaseRestClient.decodeValue(v);
Map<String, Object?> _ev(Object? v) => FirebaseRestClient.encodeValue(v);

class FirestoreEmulator {
  final _docs = <String, _Doc>{};
  final _users = <String, ({String uid, String password})>{}; // email ->
  final _refresh = <String, String>{}; // refresh token -> uid
  final _idTokens = <String, String>{}; // ID token -> uid
  final _tokenVerified = <String, bool>{}; // ID token -> email_verified claim
  final _verified = <String>{}; // e-mails whose address is verified
  final _tx = <String, _Tx>{};

  /// E-mails a verification letter was sent to (`accounts:sendOobCode`).
  final verificationsSent = <String>[];
  final requests = <http.Request>[];
  var _n = 0;
  var _version = 0;
  var _commits = 0;
  var refreshes = 0;
  bool emailSignInEnabled = true;
  bool signUpEnabled = true;
  bool rejectAllTokens = false;

  /// `ownerCodeHash()` of the rules; tests may set the hash of a test code.
  String ownerCodeHash = rulesOwnerCodeHash();

  /// Project that issues the ID tokens (`aud` claim): another one simulates
  /// a Web API key of a different project.
  String tokenProject = emuProject;

  /// Page size of collection lists.
  int pageSize = 300;

  /// The next N commits answer 409 ABORTED.
  int abortCommits = 0;

  /// The next commit is applied but its answer is lost (network error).
  bool loseNextCommitAnswer = false;

  /// Operations answering 503: 'commit', 'batchGet', 'beginTransaction',
  /// 'runQuery', 'get', 'list', 'aggregate'.
  final failOps = <String>{};
  Duration? delay;

  /// Called at the start of every commit (simulate a concurrent writer).
  Future<void> Function()? beforeCommit;

  /// Firestore's request size limit (10 MiB) and document size limit
  /// (1 MiB, approximated like Firestore: names + values + 32 per doc).
  int maxRequestBytes = 10 * 1024 * 1024;
  int maxDocumentBytes = 1024 * 1024;

  /// Body bytes of every commit request, in order.
  final commitBytes = <int>[];

  /// Structured queries received (runQuery), in order.
  final queries = <Map<Object?, Object?>>[];

  /// Field paths exempt from indexing per collection group
  /// (firebase/firestore.indexes.json `fieldOverrides` with no indexes).
  late final Map<String, Set<String>> _exempt = _readExemptions();

  static Map<String, Set<String>> _readExemptions() {
    final j = jsonDecode(File('firebase/firestore.indexes.json').readAsStringSync()) as Map;
    if ((j['indexes'] as List).isNotEmpty) throw StateError('composite indexes: teach the emulator about them');
    final out = <String, Set<String>>{};
    for (final o in (j['fieldOverrides'] as List? ?? const [])) {
      if (((o as Map)['indexes'] as List).isEmpty) {
        out.putIfAbsent(o['collectionGroup'] as String, () => {}).add(o['fieldPath'] as String);
      }
    }
    return out;
  }

  /// When set, every answer carries an HTTP `Date` header of the server
  /// clock = now + this offset (clock-skew telemetry, CANON §22.12).
  Duration? serverClockOffset;

  late final MockClient client = MockClient((r) async {
    requests.add(r);
    if (delay != null) await Future<void>.delayed(delay!);
    final res = await handle(r);
    final offset = serverClockOffset;
    if (offset == null) return res;
    return http.Response.bytes(res.bodyBytes, res.statusCode,
        headers: {...res.headers, 'date': HttpDate.format(DateTime.now().toUtc().add(offset))}, request: res.request);
  });

  /// What the v8 migration tooling writes when the store is moved (bridge
  /// 1.9 item 2); the rules mirror does not change for it.
  void markMigrated(String storeId, {String to = 'org-v8'}) => patch('stores/$storeId', {'migratedTo': to});

  /// Adds an account (as if made in the Firebase console, its e-mail
  /// [verified] by default); returns its uid. Accounts made by `signUp` are
  /// unverified until [verifyEmail].
  String addUser(String email, String password, {bool verified = true}) {
    final uid = 'uid${_users.length + 1}x';
    _users[email] = (uid: uid, password: password);
    if (verified) _verified.add(email);
    return uid;
  }

  /// The account opened the link of its verification letter: ID tokens
  /// issued from now on carry `email_verified: true`.
  void verifyEmail(String email) => _verified.add(email);

  String uidOf(String email) => _users[email]!.uid;

  void expireAccessTokens() => _idTokens.clear();
  void revokeRefreshTokens() => _refresh.clear();
  bool refreshTokenValid(String t) => _refresh.containsKey(t);

  bool exists(String path) => _docs.containsKey(path);
  Map<String, Object?> fields(String path) => _dec(_docs[path]!.fields);
  Set<String> docIds(String collection) => {
        for (final p in _docs.keys)
          if (p.startsWith('$collection/') && !p.substring(collection.length + 1).contains('/'))
            p.substring(collection.length + 1),
      };
  List<int> changeSeqs(String storeId) =>
      [for (final id in docIds('stores/$storeId/changes')) fields('stores/$storeId/changes/$id')['seq']! as int]..sort();

  /// Writes [values] into the document at [path] directly (console / seed).
  void patch(String path, Map<String, Object?> values) => _docs[path] =
      _Doc({...?_docs[path]?.fields, for (final e in values.entries) e.key: _ev(e.value)}, ++_version);
  void removeDoc(String path) => _docs.remove(path);

  /// What the owner does in the console to add another account.
  void addMember(String storeId, String uid) {
    final store = fields('stores/$storeId');
    _docs['stores/$storeId/members/$uid'] = _Doc({'role': _ev('admin')}, ++_version);
    _docs['users/$uid/stores/$storeId'] = _Doc({
      'name': _ev(store['name']),
      'environment': _ev(store['environment']),
    }, ++_version);
  }

  static Map<String, Object?> _dec(Map<String, Object?> f) => {for (final e in f.entries) e.key: _dv(e.value)};

  String _issue(String uid, String email) {
    final verified = _verified.contains(email);
    final id = fakeJwt({
      'iss': 'https://securetoken.google.com/$tokenProject',
      'aud': tokenProject,
      'user_id': uid,
      'email': email,
      'email_verified': verified,
      'n': ++_n,
    });
    _idTokens[id] = uid;
    _tokenVerified[id] = verified;
    return id;
  }

  String _emailOf(String uid) => _users.entries.firstWhere((e) => e.value.uid == uid).key;

  http.Response _session(String uid, String email) {
    final refresh = 'rt-${++_n}';
    _refresh[refresh] = uid;
    return fsJson({
      'kind': 'identitytoolkit#VerifyPasswordResponse',
      'localId': uid,
      'email': email,
      'idToken': _issue(uid, email),
      'refreshToken': refresh,
      'expiresIn': '3600',
      'registered': true,
    });
  }

  Future<http.Response> handle(http.Request r) async {
    switch (r.url.host) {
      case 'identitytoolkit.googleapis.com':
        if (r.url.queryParameters['key'] != emuApiKey) {
          return googleErr(400, 'INVALID_ARGUMENT',
              message: 'API key not valid. Please pass a valid API key.', reasons: ['API_KEY_INVALID']);
        }
        if (!emailSignInEnabled) return identityErr('OPERATION_NOT_ALLOWED');
        final body = jsonDecode(r.body) as Map;
        if (r.url.path.endsWith('accounts:sendOobCode')) {
          final uid = _idTokens[body['idToken']];
          if (body['requestType'] != 'VERIFY_EMAIL') return identityErr('INVALID_REQ_TYPE');
          if (uid == null) return identityErr('INVALID_ID_TOKEN');
          final email = _emailOf(uid);
          verificationsSent.add(email);
          return fsJson({'kind': 'identitytoolkit#GetOobConfirmationCodeResponse', 'email': email});
        }
        if (r.url.path.endsWith('accounts:signUp')) {
          if (!signUpEnabled) return identityErr('ADMIN_ONLY_OPERATION');
          final email = (body['email'] as String).toLowerCase();
          if (_users.containsKey(email)) return identityErr('EMAIL_EXISTS');
          if ((body['password'] as String).length < 6) return identityErr('WEAK_PASSWORD : Password should be at least 6 characters');
          final uid = addUser(email, body['password'] as String, verified: false);
          return _session(uid, email);
        }
        final u = _users[body['email']];
        if (u == null || u.password != body['password']) return identityErr('INVALID_LOGIN_CREDENTIALS');
        return _session(u.uid, body['email'] as String);
      case 'securetoken.googleapis.com':
        if (r.url.queryParameters['key'] != emuApiKey) {
          return googleErr(400, 'INVALID_ARGUMENT',
              message: 'API key not valid. Please pass a valid API key.', reasons: ['API_KEY_INVALID']);
        }
        refreshes++;
        final form = Uri.splitQueryString(r.body);
        final uid = _refresh.remove(form['refresh_token']); // rotating
        if (form['grant_type'] != 'refresh_token' || uid == null) return identityErr('INVALID_REFRESH_TOKEN');
        final next = 'rt-${++_n}';
        _refresh[next] = uid;
        return fsJson({
          'access_token': 'ignored',
          'expires_in': '3600',
          'token_type': 'Bearer',
          'refresh_token': next,
          'id_token': _issue(uid, _emailOf(uid)),
          'user_id': uid,
          'project_id': '123',
        });
      case 'firestore.googleapis.com':
        return _firestore(r);
    }
    return fsJson({}, 404);
  }

  Future<http.Response> _firestore(http.Request r) async {
    const prefix = '/v1/$emuRoot';
    final path = r.url.path;
    if (!path.startsWith(prefix)) return googleErr(404, 'NOT_FOUND', message: 'The database (default) does not exist');
    final auth = (r.headers['Authorization'] ?? '').replaceFirst('Bearer ', '');
    final uid = rejectAllTokens ? null : _idTokens[auth];
    if (uid == null) return googleErr(401, 'UNAUTHENTICATED', message: 'Request had invalid authentication credentials.');
    final rest = path.substring(prefix.length);
    try {
      if (r.method == 'GET') {
        final rel = rest.substring(1);
        final depth = rel.split('/').length;
        if (depth.isEven) {
          if (failOps.contains('get')) return googleErr(503, 'UNAVAILABLE');
          if (!_canRead(uid, rel)) throw _Denied();
          final d = _docs[rel];
          if (d == null) return googleErr(404, 'NOT_FOUND', message: 'Document "$rel" not found.');
          return fsJson(_wire(rel, d));
        }
        if (failOps.contains('list')) return googleErr(503, 'UNAVAILABLE');
        if (!_canList(uid, rel)) throw _Denied();
        final ids = docIds(rel).toList()..sort();
        final start = int.tryParse(r.url.queryParameters['pageToken'] ?? '') ?? 0;
        final size = math.min(pageSize, int.tryParse(r.url.queryParameters['pageSize'] ?? '') ?? pageSize);
        final page = ids.skip(start).take(size).toList();
        return fsJson({
          if (page.isNotEmpty) 'documents': [for (final id in page) _wire('$rel/$id', _docs['$rel/$id']!)],
          if (start + size < ids.length) 'nextPageToken': '${start + size}',
        });
      }
      if (r.bodyBytes.length > maxRequestBytes) {
        return googleErr(400, 'INVALID_ARGUMENT', message: 'Request payload size exceeds the limit: $maxRequestBytes bytes.');
      }
      final body = jsonDecode(r.body) as Map;
      if (rest == ':beginTransaction') {
        if (failOps.contains('beginTransaction')) return googleErr(503, 'UNAVAILABLE');
        // Like the real service (live test 2026-12-01): a Firebase Auth end
        // user may not open a read-write transaction over REST.
        final options = body['options'];
        if (!(options is Map && options.containsKey('readOnly'))) {
          return googleErr(403, 'PERMISSION_DENIED', message: 'Missing or insufficient permissions.');
        }
        final id = base64.encode(utf8.encode('tx-${++_n}'));
        _tx[id] = _Tx();
        return fsJson({'transaction': id});
      }
      if (rest == ':rollback') {
        _tx.remove(body['transaction']);
        return fsJson({});
      }
      if (rest == ':batchGet') {
        if (failOps.contains('batchGet')) return googleErr(503, 'UNAVAILABLE');
        final txId = body['transaction'];
        final tx = txId == null ? null : _tx[txId];
        if (txId != null && tx == null) return googleErr(400, 'INVALID_ARGUMENT');
        final out = <Object?>[];
        for (final name in body['documents'] as List) {
          final rel = (name as String).substring(emuRoot.length + 1);
          if (!_canRead(uid, rel)) throw _Denied();
          final d = _docs[rel];
          tx?.reads[rel] = d?.version ?? 0;
          out.add(d == null ? {'missing': name, 'readTime': 't'} : {'found': _wire(rel, d), 'readTime': 't'});
        }
        return fsJson(out);
      }
      if (rest == ':commit') {
        commitBytes.add(r.bodyBytes.length);
        return await _commit(uid, body, verified: _tokenVerified[auth] ?? false);
      }
      if (rest.endsWith(':runQuery')) {
        if (failOps.contains('runQuery')) return googleErr(503, 'UNAVAILABLE');
        final parent = rest == ':runQuery' ? '' : rest.substring(1, rest.length - ':runQuery'.length);
        final docs = _query(uid, parent, body['structuredQuery'] as Map);
        if (docs.isEmpty) {
          return fsJson([
            {'readTime': 't'},
          ]);
        }
        return fsJson([
          for (final p in docs) {'document': _wire(p, _docs[p]!), 'readTime': 't'},
        ]);
      }
      if (rest == ':runAggregationQuery') {
        if (failOps.contains('aggregate')) return googleErr(503, 'UNAVAILABLE');
        final agg = body['structuredAggregationQuery'] as Map;
        final aggs = agg['aggregations'] as List;
        final docs = _query(uid, '', agg['structuredQuery'] as Map);
        return fsJson([
          {
            'result': {
              'aggregateFields': {
                for (final a in aggs) (a as Map)['alias'] as String: {'integerValue': '${docs.length}'},
              },
            },
            'readTime': 't',
          },
        ]);
      }
      return googleErr(400, 'INVALID_ARGUMENT');
    } on _Denied {
      return googleErr(403, 'PERMISSION_DENIED', message: 'Missing or insufficient permissions.');
    } on _BadRequest {
      return googleErr(400, 'INVALID_ARGUMENT', message: 'Invalid value');
    } on _NeedsIndex {
      return googleErr(400, 'FAILED_PRECONDITION', message: 'The query requires an index.');
    }
  }

  // ---------------------------------------------------------------- queries

  static int _cmp(Object? a, Object? b) {
    if (a is num && b is num) return a.compareTo(b);
    if (a is String && b is String) return a.compareTo(b);
    if (a is bool && b is bool) return (a ? 1 : 0) - (b ? 1 : 0);
    if (a == null && b == null) return 0;
    throw _BadRequest();
  }

  /// Firestore serves a query from single-field indexes only when it orders
  /// or ranges over at most one field (besides `__name__`) and combines
  /// that with no equality filter; equality filters alone (any number) or
  /// one equality filter ordered by `__name__` need no composite index.
  /// Anything else needs a composite index (none is declared), and a field
  /// exempt from indexing cannot be filtered or ordered at all.
  void _checkIndexes(String collectionId, Map q) {
    final eq = <String>{}, range = <String>{};
    void scan(Map? f) {
      if (f == null) return;
      final composite = f['compositeFilter'] as Map?;
      if (composite != null) {
        for (final x in composite['filters'] as List) {
          scan(x as Map);
        }
        return;
      }
      final ff = f['fieldFilter'] as Map;
      final field = (ff['field'] as Map)['fieldPath'] as String;
      (ff['op'] == 'EQUAL' ? eq : range).add(field);
    }

    scan(q['where'] as Map?);
    final order = {
      for (final o in (q['orderBy'] as List? ?? const []))
        if (((o as Map)['field'] as Map)['fieldPath'] != '__name__') (o['field'] as Map)['fieldPath'] as String,
    };
    final ordered = {...range, ...order};
    final exempt = _exempt[collectionId] ?? const {};
    if ({...eq, ...ordered}.any(exempt.contains) || ordered.length > 1 || (eq.isNotEmpty && ordered.isNotEmpty)) {
      throw _NeedsIndex();
    }
  }

  /// Paths of the documents [q] selects under [parent], in order.
  List<String> _query(String uid, String parent, Map q) {
    final collectionId = (q['from'] as List).single['collectionId'] as String;
    final coll = [if (parent.isNotEmpty) parent, collectionId].join('/');
    _checkIndexes(collectionId, q);
    queries.add(q);
    if (!_canList(uid, coll)) throw _Denied();
    Object? valueOf(String path, String field) {
      if (field == '__name__') return '$emuRoot/$path';
      final f = _docs[path]!.fields;
      return f.containsKey(field) ? _dv(f[field]) : _missing;
    }

    bool matches(String path, Map? filter) {
      if (filter == null) return true;
      final composite = filter['compositeFilter'] as Map?;
      if (composite != null) {
        if (composite['op'] != 'AND') throw _BadRequest();
        return (composite['filters'] as List).every((f) => matches(path, f as Map));
      }
      final f = filter['fieldFilter'] as Map;
      final value = f['value'] as Map;
      if (value.containsKey('integerValue') && value['integerValue'] is! String) throw _BadRequest();
      final want = _dv(value);
      final have = valueOf(path, (f['field'] as Map)['fieldPath'] as String);
      if (identical(have, _missing)) return false;
      final sameType = (have is num && want is num) || (have is String && want is String) || (have is bool && want is bool);
      if (!sameType) return false;
      final c = _cmp(have, want);
      return switch (f['op']) {
        'EQUAL' => c == 0,
        'GREATER_THAN' => c > 0,
        'GREATER_THAN_OR_EQUAL' => c >= 0,
        'LESS_THAN' => c < 0,
        'LESS_THAN_OR_EQUAL' => c <= 0,
        _ => throw _BadRequest(),
      };
    }

    final order = [
      for (final o in (q['orderBy'] as List? ?? const []))
        ((o as Map)['field'] as Map)['fieldPath'] as String,
    ];
    final docs = [
      for (final id in docIds(coll))
        if (matches('$coll/$id', q['where'] as Map?) && order.every((f) => !identical(valueOf('$coll/$id', f), _missing)))
          '$coll/$id',
    ];
    int byOrder(List<Object?> a, List<Object?> b) {
      for (var i = 0; i < order.length; i++) {
        final c = _cmp(a[i], b[i]);
        if (c != 0) return c;
      }
      return 0;
    }

    List<Object?> keyOf(String p) => [for (final f in order) valueOf(p, f)];
    docs.sort((a, b) {
      final c = byOrder(keyOf(a), keyOf(b));
      return c != 0 ? c : a.compareTo(b);
    });
    var out = docs;
    final startAt = q['startAt'] as Map?;
    if (startAt != null) {
      final cursor = [
        for (final v in startAt['values'] as List)
          (v as Map).containsKey('referenceValue') ? v['referenceValue'] : _dv(v),
      ];
      final before = startAt['before'] == true;
      out = [
        for (final p in docs)
          if (before ? byOrder(keyOf(p), cursor) >= 0 : byOrder(keyOf(p), cursor) > 0) p,
      ];
    }
    final limit = q['limit'];
    return limit is int ? out.take(limit).toList() : out;
  }

  static const _missing = Object();

  /// Storage size of a document as Firestore counts it (name + fields:
  /// field names and string values + 1 byte, numbers 8, + 32).
  static int _docSize(String rel, Map<String, Object?> fields) {
    var n = rel.length + 1 + 32;
    for (final e in fields.entries) {
      final v = _dv(e.value);
      n += e.key.length + 1 + (v is String ? utf8.encode(v).length + 1 : 8);
    }
    return n;
  }

  Map<String, Object?> _wire(String rel, _Doc d) =>
      {'name': '$emuRoot/$rel', 'fields': d.fields, 'createTime': 't', 'updateTime': 't${d.version}'};

  static void _checkEncoding(Object? v) {
    if (v is! Map) throw _BadRequest();
    if (v.containsKey('integerValue') && v['integerValue'] is! String) throw _BadRequest();
  }

  Future<http.Response> _commit(String uid, Map body, {required bool verified}) async {
    final hook = beforeCommit;
    if (hook != null) await hook();
    if (failOps.contains('commit')) return googleErr(503, 'UNAVAILABLE');
    final txId = body['transaction'] as String?;
    _Tx? tx;
    if (txId != null) {
      tx = _tx.remove(txId);
      if (tx == null) return googleErr(400, 'INVALID_ARGUMENT', message: 'transaction');
    }
    if (abortCommits > 0) {
      abortCommits--;
      return googleErr(409, 'ABORTED', message: 'Transaction lock timeout.');
    }
    if (tx != null) {
      for (final e in tx.reads.entries) {
        if ((_docs[e.key]?.version ?? 0) != e.value) return googleErr(409, 'ABORTED', message: 'contention');
      }
    }
    // One request time per commit (rules: `== request.time`).
    final now = DateTime.utc(2026, 11, 26, 10).add(Duration(seconds: ++_commits)).toIso8601String();
    final after = Map<String, _Doc>.of(_docs);
    final written = <String>[];
    for (final w in body['writes'] as List) {
      if ((w as Map).containsKey('delete')) {
        // Nothing may be deleted, anywhere (rules: delete: if false).
        return googleErr(403, 'PERMISSION_DENIED', message: 'Missing or insufficient permissions.');
      }
      final u = w['update'] as Map;
      final rel = (u['name'] as String).substring(emuRoot.length + 1);
      final pre = w['currentDocument'] as Map?;
      if (pre?['exists'] == false && after.containsKey(rel)) return googleErr(409, 'ALREADY_EXISTS');
      if (pre?['exists'] == true && !after.containsKey(rel)) return googleErr(404, 'NOT_FOUND');
      final pinned = pre?['updateTime'];
      if (pinned != null) {
        final cur = after[rel];
        if (cur == null) return googleErr(404, 'NOT_FOUND');
        if ('t${cur.version}' != pinned) {
          return googleErr(400, 'FAILED_PRECONDITION', message: 'the stored version does not match the required base version');
        }
      }
      final f = Map<String, Object?>.from(u['fields'] as Map? ?? const {});
      for (final v in f.values) {
        _checkEncoding(v);
      }
      final mask = w['updateMask'] as Map?;
      final Map<String, Object?> next;
      if (mask != null) {
        next = Map.of(after[rel]?.fields ?? const {});
        for (final p in (mask['fieldPaths'] as List? ?? const [])) {
          if (f.containsKey(p)) {
            next[p as String] = f[p];
          } else {
            next.remove(p);
          }
        }
      } else {
        next = f;
      }
      for (final t in (w['updateTransforms'] as List? ?? const [])) {
        if ((t as Map)['setToServerValue'] != 'REQUEST_TIME') throw _BadRequest();
        next[t['fieldPath'] as String] = {'timestampValue': now};
      }
      if (_docSize(rel, next) > maxDocumentBytes) {
        return googleErr(400, 'INVALID_ARGUMENT', message: 'Document exceeds the maximum size.');
      }
      after[rel] = _Doc(next, ++_version);
      written.add(rel);
    }
    try {
      for (final rel in written) {
        _Rules(this, uid, after, now, tokenVerified: verified).checkWrite(rel);
      }
    } on _Denied {
      return googleErr(403, 'PERMISSION_DENIED', message: 'Missing or insufficient permissions.');
    }
    _docs
      ..clear()
      ..addAll(after);
    if (loseNextCommitAnswer) {
      loseNextCommitAnswer = false;
      throw http.ClientException('connection reset after commit');
    }
    return fsJson({
      'writeResults': [for (final _ in written) {'updateTime': 't'}],
      'commitTime': 't',
    });
  }

  // ------------------------------------------------- firestore.rules (Dart)

  Map<String, Object?>? _get(String p) => _docs[p] == null ? null : _dec(_docs[p]!.fields);

  bool _member(String storeId, String uid) {
    final m = _get('stores/$storeId/members/$uid');
    return m != null && m['removed'] != true;
  }

  bool _owner(String uid) => _get('platform/config')?['ownerUid'] == uid;
  bool _superAdmin(String uid) => _get('platformAdmins/$uid')?['active'] == true;
  bool _admin(String uid) => _owner(uid) || _superAdmin(uid);
  /// Owner or ACTIVE super admin (rules: isPlatformStaff).
  bool _staff(String uid) => _superAdmin(uid) || _owner(uid);

  /// Profile exists and is not blocked (rules: accountActive).
  bool _accountActive(String uid) {
    final p = _get('profiles/$uid');
    return p != null && p['blocked'] != true;
  }

  /// rules: appointable(uid).
  bool _appointable(String uid) {
    final p = _get('profiles/$uid');
    return p != null && p['emailVerified'] == true && p['blocked'] != true;
  }

  bool _storeBlocked(String storeId) => _get('stores/$storeId')?['blocked'] == true;
  bool _activeMember(String storeId, String uid) =>
      _member(storeId, uid) && !_storeBlocked(storeId) && _accountActive(uid);

  bool _canRead(String uid, String rel) {
    final s = rel.split('/');
    if (rel == 'platform/config') {
      final c = _get(rel);
      return c == null || c['ownerUid'] == uid || _superAdmin(uid);
    }
    if (s[0] == 'platformAdmins' && s.length == 2) return s[1] == uid || _admin(uid);
    if (s[0] == 'profiles' && s.length == 2) return s[1] == uid || _admin(uid);
    if (s[0] == 'stores' && s.length == 2) return !_docs.containsKey(rel) || _member(s[1], uid) || _admin(uid);
    if (s[0] == 'stores' && s.length == 4) {
      if (s[2] == 'changes') return _activeMember(s[1], uid);
      if (['members', 'devices', 'codes', 'payments', 'subscriptionLog'].contains(s[2])) {
        return _member(s[1], uid) || _admin(uid);
      }
      // R3: only the document `current`.
      if (s[2] == 'subscription') return s[3] == 'current' && (_member(s[1], uid) || _admin(uid));
      return false;
    }
    if (s[0] == 'users' && s.length == 4 && s[2] == 'stores') return s[1] == uid || _admin(uid);
    return false;
  }

  bool _canList(String uid, String coll) {
    final s = coll.split('/');
    if (s.length == 1) return ['stores', 'profiles', 'platformAdmins'].contains(s[0]) && _admin(uid);
    if (s[0] == 'stores' && s.length == 3) {
      if (s[2] == 'changes') return _activeMember(s[1], uid);
      if (['members', 'devices', 'codes', 'payments', 'subscriptionLog'].contains(s[2])) {
        return _member(s[1], uid) || _admin(uid);
      }
      if (s[2] == 'subscription') return _admin(uid);
      return false;
    }
    if (s[0] == 'users' && s.length == 3 && s[2] == 'stores') return s[1] == uid || _admin(uid);
    return false;
  }
}

/// The write rules of firebase/firestore.rules for one commit: `get()` sees
/// the state before the commit, `getAfter()` the state after it, `now` is
/// `request.time`.
class _Rules {
  _Rules(this.emu, this.uid, this.after, this.now, {required this.tokenVerified});
  final FirestoreEmulator emu;
  final String uid;
  final Map<String, _Doc> after;
  final String now;

  /// `request.auth.token.email_verified`.
  final bool tokenVerified;

  void need(bool ok) {
    if (!ok) throw _Denied();
  }

  Map<String, Object?>? before(String p) => emu._get(p);
  Map<String, Object?>? post(String p) => after[p] == null ? null : FirestoreEmulator._dec(after[p]!.fields);

  static final _id = RegExp(r'^[A-Za-z0-9_-]{1,128}$');
  bool validId(Object? id) => id is String && _id.hasMatch(id);
  bool validReason(Object? r) => r is String && r.isNotEmpty && r.length <= 500;
  bool optString(Map<String, Object?> m, String k, int max) =>
      !m.containsKey(k) || (m[k] is String && (m[k] as String).length <= max);
  bool keysExactly(Map<String, Object?> m, Set<String> keys) => m.keys.toSet().containsAll(keys) && m.length == keys.length;
  bool keysWithin(Map<String, Object?> m, Set<String> allowed, [Set<String> required = const {}]) =>
      allowed.containsAll(m.keys) && m.keys.toSet().containsAll(required);
  String get tokenEmail => emu._emailOf(uid);

  /// The field [key] of [rel] after the commit is a timestamp (not a string
  /// that looks like one).
  bool isTimestamp(String rel, String key) {
    final v = after[rel]?.fields[key];
    return v is Map && v.containsKey('timestampValue');
  }

  /// rules: validOptTime(d, key).
  bool optTimestamp(String rel, Map<String, Object?> m, String key) =>
      !m.containsKey(key) || m[key] == null || isTimestamp(rel, key);

  /// rules: validSubscription(d).
  bool validSubscription(String rel, Map<String, Object?> d) {
    final grace = d['graceDays'];
    final features = d['features'];
    final limits = d['limits'];
    return keysWithin(
          d,
          {'tariff', 'trialUntil', 'paidUntil', 'graceDays', 'sellWhenExpired', 'features', 'limits', 'note', 'contact',
           'rev', 'logId', 'updatedAt', 'updatedBy'},
          {'tariff', 'graceDays', 'sellWhenExpired', 'features', 'limits', 'rev', 'logId', 'updatedAt', 'updatedBy'},
        ) &&
        ['start', 'business', 'network', 'pilot'].contains(d['tariff']) &&
        optTimestamp(rel, d, 'trialUntil') &&
        optTimestamp(rel, d, 'paidUntil') &&
        grace is int &&
        grace >= 0 &&
        grace <= 60 &&
        d['sellWhenExpired'] is bool &&
        features is Map &&
        features.length <= 20 &&
        limits is Map &&
        limits.length <= 20 &&
        optString(d, 'note', 500) &&
        optString(d, 'contact', 200) &&
        d['rev'] is int &&
        validId(d['logId']) &&
        d['updatedAt'] == now &&
        d['updatedBy'] == uid;
  }

  void checkWrite(String rel) {
    final s = rel.split('/');
    final old = before(rel);
    final now = post(rel)!;
    Set<String> changed() => {
          for (final k in {...old!.keys, ...now.keys})
            if (jsonEncode(old[k]) != jsonEncode(now[k])) k,
        };
    final admin = emu._admin(uid);

    if (rel == 'platform/config') {
      need(old == null);
      need(keysExactly(now, {'ownerUid', 'ownerEmail', 'claimedAt', 'code'}));
      need(now['ownerUid'] == uid && now['ownerEmail'] == tokenEmail && now['claimedAt'] == this.now);
      final code = now['code'];
      need(code is String && code.length >= 8 && code.length <= 200);
      need(sha256Hex(code as String) == emu.ownerCodeHash.toLowerCase());
      return;
    }
    if (s[0] == 'platformAdmins' && s.length == 2) {
      need(emu._owner(uid));
      final target = s[1];
      if (old == null) {
        need(validId(target) && target != uid);
        need(emu._appointable(target));
        need(now['email'] == before('profiles/$target')?['email']);
        need(keysExactly(now, {'role', 'email', 'name', 'createdAt', 'createdBy', 'active'}));
        need(now['role'] == 'super_admin' && optString(now, 'email', 320) && optString(now, 'name', 200));
        need(now['email'] is String && now['name'] is String);
        need(now['createdAt'] == this.now && now['createdBy'] == uid && now['active'] == true);
      } else {
        final c = changed();
        need({'active', 'name', 'updatedAt', 'updatedBy', 'deactivatedReason'}.containsAll(c));
        need(now['active'] is bool && now['name'] is String && (now['name'] as String).length <= 200);
        need(!now.containsKey('deactivatedReason') || validReason(now['deactivatedReason']));
        need(!c.contains('active') ||
            (now['active'] == false && validReason(now['deactivatedReason'])) ||
            (now['active'] == true && emu._appointable(target)));
        need(now['updatedAt'] == this.now && now['updatedBy'] == uid);
      }
      return;
    }
    if (s[0] == 'profiles' && s.length == 2) {
      final self = s[1] == uid;
      bool verifiedOk() => (now['emailVerified'] ?? false) == tokenVerified;
      if (old == null) {
        need(self);
        need(keysWithin(
            now, {'email', 'emailVerified', 'displayName', 'createdAt', 'lastSeenAt'}, {'email', 'createdAt', 'lastSeenAt'}));
        need(now['email'] == tokenEmail && verifiedOk() && optString(now, 'displayName', 200));
        need(now['createdAt'] == this.now && now['lastSeenAt'] == this.now);
        return;
      }
      final c = changed();
      final asSelf = self &&
          {'email', 'emailVerified', 'displayName', 'lastSeenAt'}.containsAll(c) &&
          now['email'] == tokenEmail &&
          verifiedOk() &&
          optString(now, 'displayName', 200) &&
          now['lastSeenAt'] == this.now;
      final asAdmin = !self &&
          admin &&
          (!emu._staff(s[1]) || now['blocked'] == false) &&
          {'blocked', 'blockedReason', 'blockedBy', 'blockedAt'}.containsAll(c) &&
          now['blocked'] is bool &&
          validReason(now['blockedReason']) &&
          now['blockedBy'] == uid &&
          now['blockedAt'] == this.now;
      need(asSelf || asAdmin);
      return;
    }
    if (s[0] == 'users' && s.length == 4 && s[2] == 'stores' && old != null) {
      // R5a: own entry, name only, while a member.
      need(s[1] == uid && {'name'}.containsAll(changed()));
      need(now['name'] is String && (now['name'] as String).isNotEmpty && (now['name'] as String).length <= 200);
      need(emu._member(s[3], uid));
      return;
    }
    if (s[0] == 'users') {
      need(s.length == 4 && s[2] == 'stores' && old == null && (s[1] == uid || admin));
      need(after.containsKey('stores/${s[3]}/members/${s[1]}'));
      need(keysWithin(now, {'name', 'environment'}) && optString(now, 'name', 200));
      need(['test', 'production'].contains(now['environment']));
      need(now['environment'] == post('stores/${s[3]}')?['environment']);
      return;
    }
    need(s[0] == 'stores');
    final storeId = s[1];
    final store = 'stores/$storeId';
    const base = {'name', 'environment', 'createdBy', 'createdAt', 'nextSeq', 'nextCode', 'hasData'};
    if (s.length == 2) {
      if (old == null) {
        bool common() =>
            validId(storeId) &&
            now['name'] is String &&
            (now['name'] as String).isNotEmpty &&
            (now['name'] as String).length <= 200 &&
            ['test', 'production'].contains(now['environment']) &&
            now['createdAt'] == this.now &&
            now['nextSeq'] == 0 &&
            now['nextCode'] == 0 &&
            now['hasData'] == false;
        final byRegister = keysExactly(now, base) &&
            common() &&
            now['createdBy'] == uid &&
            emu._accountActive(uid) &&
            after.containsKey('$store/members/$uid') &&
            after.containsKey('users/$uid/stores/$storeId');
        final client = now['createdBy'];
        final byAdmin = keysWithin(now, {...base, 'createdByAdmin', 'plan', 'notes'}, {...base, 'createdByAdmin'}) &&
            common() &&
            validId(client) &&
            now['createdByAdmin'] == uid &&
            optString(now, 'plan', 100) &&
            optString(now, 'notes', 2000) &&
            admin &&
            after.containsKey('$store/members/$client') &&
            after.containsKey('users/$client/stores/$storeId');
        need(byRegister || byAdmin);
      } else {
        final c = changed();
        final byRegister = {'nextSeq', 'nextCode', 'hasData'}.containsAll(c) &&
            now['nextSeq'] is int &&
            (now['nextSeq'] as int) >= (old['nextSeq'] as int) &&
            now['nextCode'] is int &&
            (now['nextCode'] as int) >= (old['nextCode'] as int) &&
            (now['hasData'] == true || old['hasData'] == false) &&
            emu._member(storeId, uid) &&
            old['blocked'] != true &&
            emu._accountActive(uid);
        final byMemberRename = {'name'}.containsAll(c) &&
            now['name'] is String &&
            (now['name'] as String).isNotEmpty &&
            (now['name'] as String).length <= 200 &&
            emu._member(storeId, uid) &&
            old['blocked'] != true &&
            emu._accountActive(uid);
        final byAdmin = {'blocked', 'blockedReason', 'blockedBy', 'blockedAt', 'plan', 'notes'}.containsAll(c) &&
            (!c.any({'blocked', 'blockedReason', 'blockedBy', 'blockedAt'}.contains) ||
                (now['blocked'] is bool &&
                    validReason(now['blockedReason']) &&
                    now['blockedBy'] == uid &&
                    now['blockedAt'] == this.now)) &&
            optString(now, 'plan', 100) &&
            optString(now, 'notes', 2000) &&
            admin;
        need(byRegister || byMemberRename || byAdmin);
      }
      return;
    }
    final kind = s[2];
    final id = s[3];
    final active = emu._activeMember(storeId, uid);
    switch (kind) {
      case 'members':
        if (old == null) {
          final byCreator = id == uid &&
              before(store) == null &&
              post(store)?['createdBy'] == uid &&
              keysWithin(now, {'role', 'addedAt'}) &&
              now['role'] == 'owner' &&
              now['addedAt'] == this.now;
          final byAdmin = validId(id) &&
              keysWithin(now, {'role', 'addedAt', 'addedBy'}) &&
              ['owner', 'admin'].contains(now['role']) &&
              now['addedAt'] == this.now &&
              now['addedBy'] == uid &&
              after.containsKey(store) &&
              admin;
          need(byCreator || byAdmin);
        } else {
          need(admin);
          final c = changed();
          need({'role', 'addedAt', 'addedBy', 'removed', 'removedAt', 'removedBy', 'removedReason'}.containsAll(c));
          final removed = now['removed'];
          need(removed is bool);
          need(['owner', 'admin'].contains(now['role']));
          need((removed == true &&
                  {'removed', 'removedAt', 'removedBy', 'removedReason'}.containsAll(c) &&
                  now['removedBy'] == uid &&
                  now['removedAt'] == this.now &&
                  validReason(now['removedReason'])) ||
              (removed == false &&
                  ['owner', 'admin'].contains(now['role']) &&
                  now['addedBy'] == uid &&
                  now['addedAt'] == this.now));
        }
      case 'devices':
        need(active);
        if (old == null) {
          need(validId(id) && keysWithin(now, {'code', 'name', 'createdAt', 'lastSeenAt'}));
          need(RegExp(r'^[A-Z]{1,4}$').hasMatch(now['code'] as String));
          need(now['createdAt'] == this.now && now['lastSeenAt'] == this.now);
          need(post('$store/codes/${now['code']}')?['deviceId'] == id);
        } else {
          need(changed().every((k) => k == 'lastSeenAt') && DateTime.tryParse('${now['lastSeenAt']}') != null);
        }
      case 'codes':
        need(old == null && active);
        need(post('$store/devices/${now['deviceId']}')?['code'] == id);
        need(post(store)!['nextCode'] == (before(store)!['nextCode'] as int) + 1);
      case 'subscription':
        // R3: platform admins only; every change names its history entry of
        // the same commit and moves rev up by one.
        need(id == 'current' && admin && emu._docs.containsKey(store));
        need(validSubscription(rel, now));
        need(now['rev'] == (old == null ? 1 : (old['rev'] as int) + 1));
        final logId = now['logId'] as String;
        need(!emu._docs.containsKey('$store/subscriptionLog/$logId') && after.containsKey('$store/subscriptionLog/$logId'));
      case 'payments':
        need(old == null && admin && validId(id) && emu._docs.containsKey(store));
        need(keysWithin(now, {'amount', 'currency', 'paidAt', 'method', 'comment', 'months', 'createdAt', 'createdBy'},
            {'amount', 'currency', 'paidAt', 'method', 'months', 'createdAt', 'createdBy'}));
        final amount = now['amount'];
        need(amount is int && amount >= 0 && amount <= 1000000000000000);
        need(now['currency'] is String && RegExp(r'^[A-Z]{3}$').hasMatch(now['currency'] as String));
        need(isTimestamp(rel, 'paidAt'));
        final method = now['method'];
        need(method is String && method.isNotEmpty && method.length <= 100);
        need(optString(now, 'comment', 500));
        final months = now['months'];
        need(months is int && months >= 0 && months <= 36);
        need(now['createdAt'] == this.now && now['createdBy'] == uid);
      case 'subscriptionLog':
        need(old == null && admin && validId(id) && emu._docs.containsKey(store));
        need(keysExactly(now, {'action', 'summary', 'createdAt', 'createdBy'}));
        need(['create', 'tariff', 'extend', 'payment', 'feature', 'limit', 'trial', 'selling', 'note']
            .contains(now['action']));
        final summary = now['summary'];
        need(summary is String && summary.isNotEmpty && summary.length <= 500);
        need(now['createdAt'] == this.now && now['createdBy'] == uid);
      case 'changes':
        need(old == null && active);
        final seq = now['seq'];
        need(seq is int && seq > (before(store)!['nextSeq'] as int) && seq <= (post(store)!['nextSeq'] as int));
        need(emu._docs.containsKey('$store/devices/${now['deviceId']}'));
        final version = now['version'];
        need(version is int && version >= 0 && version <= maxSyncVersion);
        need((now['op'] == 'upsert' && now['payload'] is String) || (now['op'] == 'delete' && now['payload'] == null));
        need(now['receivedAt'] == this.now);
      default:
        need(false);
    }
  }
}
