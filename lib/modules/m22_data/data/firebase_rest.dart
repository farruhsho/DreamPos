// Shared Firebase REST plumbing (D-026, D-027) of the sync transport
// (`firebase_transport.dart`) and the platform console API
// (`core/platform/platform_api.dart`).
//
// Plain HTTP (package:http, no FlutterFire: the same code on Windows and
// Android) against three Google REST APIs:
//   * Identity Toolkit `accounts:signInWithPassword` (e-mail + password) and
//     `accounts:signUp` (registering an account from the app),
//   * Secure Token `token` (refresh token -> new ID token),
//   * Cloud Firestore REST v1 (documents, transactions, queries) with
//     `Authorization: Bearer <ID token>`; access is decided by the security
//     rules in firebase/firestore.rules.
//
// Rules: HTTPS only (fixed Google hosts), 20 s timeout per request, the ID
// token is refreshed shortly before it expires and once more on a 401, every
// failure becomes a [SyncException]. The password is used for the sign-in
// request only and is never kept; tokens live in memory here (the sync
// engine persists only the refresh token in sync_state; the platform console
// persists nothing). Nothing here logs, and no exception detail ever contains
// a token, the password, the API key or a response body.
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show protected;
import 'package:http/http.dart' as http;

import 'http_date.dart';
import 'transport.dart';

/// Error of a Firestore REST call (`{error: {code, status, details}}`).
/// Mapped to [SyncException] (see [FirebaseRestClient.guard]) before it
/// leaves a public method.
class FsFailure implements Exception {
  FsFailure(this.code, this.status, this.reasons);
  final int code;
  final String status;
  final Set<String> reasons;

  bool get contention => status == 'ABORTED' || status == 'ALREADY_EXISTS';

  bool get denied => code == 403 || status == 'PERMISSION_DENIED';

  /// 404 of a document (not of a missing database).
  bool get notFound => code == 404 && !reasons.contains('NO_DATABASE');

  @override
  String toString() => 'HTTP $code $status';
}

/// Signed-in Firebase REST client: auth (sign-in, sign-up, refresh), the
/// Firestore call with 401 refresh, error mapping, Value coding, write
/// builders and read-write transactions.
class FirebaseRestClient implements ClockSkewSource {
  /// [client], [timeout], [clock] and [retryDelay] are for tests; the app
  /// uses the defaults.
  FirebaseRestClient(
    this.endpoint, {
    http.Client? client,
    this.timeout = const Duration(seconds: 20),
    DateTime Function()? clock,
    Duration Function(int attempt)? retryDelay,
  })  : _client = client ?? http.Client(),
        clock = clock ?? DateTime.now,
        _retryDelay = retryDelay ?? _jitter;

  final SyncEndpoint endpoint;
  final Duration timeout;
  final http.Client _client;
  @protected
  final DateTime Function() clock;
  final Duration Function(int attempt) _retryDelay;

  /// Attempts of a transaction that hits contention (ABORTED).
  static const maxAttempts = 5;

  static const _identity = 'https://identitytoolkit.googleapis.com/v1';
  static const _secureToken = 'https://securetoken.googleapis.com/v1';
  static const _firestore = 'https://firestore.googleapis.com/v1';

  /// Firebase / Google Cloud project id: 6–30 characters, lowercase letters,
  /// digits and hyphens, starting with a letter, not ending with a hyphen.
  static final projectIdPattern = RegExp(r'^[a-z][a-z0-9-]{4,28}[a-z0-9]$');

  /// Web API key characters (Google keys look like `AIza…`, 39 characters).
  static final apiKeyPattern = RegExp(r'^[A-Za-z0-9_-]{8,200}$');

  /// Document ids this client writes or reads (uuids, letter codes, uids).
  static final docIdPattern = RegExp(r'^[A-Za-z0-9_-]{1,128}$');

  SyncSession? _session;
  Future<SyncSession>? _refreshing;
  ClockSkew? _clockSkew;

  /// Server clock − register clock, from the `Date` header of the latest
  /// Google answer (CANON §22.12 telemetry; 1 s resolution).
  @override
  ClockSkew? get clockSkew => _clockSkew;
  DateTime? _expiresAt;
  bool _emailVerified = false;

  /// uid whose profile this client wrote in this session ([ensureProfile]).
  String? _profileWritten;

  SyncSession? get session => _session;

  /// Whether the current ID token says the account's e-mail is verified
  /// (`email_verified` claim; false when signed out).
  bool get emailVerified => _session != null && _emailVerified;

  static Duration _jitter(int attempt) {
    final base = 100 * (1 << math.min(attempt, 5));
    return Duration(milliseconds: base ~/ 2 + math.Random().nextInt(base));
  }

  /// Trimmed project id; throws [SyncErrorKind.invalidProject]. The UI calls
  /// it to validate the field before signing in.
  static String validateProjectId(String projectId) {
    final p = projectId.trim();
    if (!projectIdPattern.hasMatch(p)) throw SyncException(SyncErrorKind.invalidProject);
    return p;
  }

  /// Trimmed Web API key; throws [SyncErrorKind.notConfigured] when empty and
  /// [SyncErrorKind.invalidApiKey] for characters a key never has.
  static String validateApiKey(String apiKey) {
    final k = apiKey.trim();
    if (k.isEmpty) throw SyncException(SyncErrorKind.notConfigured);
    if (!apiKeyPattern.hasMatch(k)) throw SyncException(SyncErrorKind.invalidApiKey);
    return k;
  }

  String get _key => validateApiKey(endpoint.apiKey);

  /// `projects/{p}/databases/(default)/documents`.
  @protected
  String get root => 'projects/${validateProjectId(endpoint.projectId)}/databases/(default)/documents';

  /// Full resource name of the document at [path] (relative to the root).
  @protected
  String doc(String path) => '$root/$path';

  static String idOf(String name) => name.substring(name.lastIndexOf('/') + 1);

  /// [id] when it is a valid document id; [SyncErrorKind.protocol] otherwise.
  static String checkId(String id) {
    if (!docIdPattern.hasMatch(id)) throw SyncException(SyncErrorKind.protocol, detail: 'id');
    return id;
  }

  // ------------------------------------------------------------------- http

  Future<http.Response> _send(String method, Uri url, {Map<String, String>? headers, Object? body}) async {
    try {
      final h = {'Accept': 'application/json', ...?headers};
      final Future<http.Response> f;
      if (method == 'GET') {
        f = _client.get(url, headers: h);
      } else if (body is String) {
        f = _client.post(url, headers: {'Content-Type': 'application/x-www-form-urlencoded', ...h}, body: body);
      } else {
        f = _client.post(url, headers: {'Content-Type': 'application/json', ...h}, body: jsonEncode(body ?? const {}));
      }
      final r = await f.timeout(timeout);
      _noteServerDate(r.headers['date']);
      return r;
    } on TimeoutException {
      throw SyncException(SyncErrorKind.network, detail: 'timeout');
    } on SyncException {
      rethrow;
    } on Exception catch (e) {
      // ClientException, SocketException, HandshakeException, …: no connection.
      throw SyncException(SyncErrorKind.network, detail: e.runtimeType.toString());
    }
  }

  /// Records the skew from an HTTP `Date` header (RFC 1123); a missing or
  /// malformed header changes nothing.
  void _noteServerDate(String? date) {
    if (date == null || date.isEmpty) return;
    try {
      final server = parseHttpDate(date);
      final local = clock();
      _clockSkew = ClockSkew(server.difference(local), server: server.toUtc(), local: local.toUtc());
    } catch (_) {}
  }

  static Object? _json(http.Response r) {
    final text = utf8.decode(r.bodyBytes, allowMalformed: true);
    if (text.trim().isEmpty) return null;
    try {
      return jsonDecode(text);
    } on FormatException {
      throw SyncException(SyncErrorKind.protocol, detail: 'invalid JSON');
    }
  }

  /// `{error: {code, message, status, details: [{reason}]}}` of a Google API,
  /// or empty values.
  static ({String message, String status, Set<String> reasons}) _googleError(http.Response r) {
    try {
      final j = jsonDecode(utf8.decode(r.bodyBytes, allowMalformed: true));
      final e = j is Map ? j['error'] : null;
      if (e is Map) {
        final reasons = <String>{};
        for (final d in (e['details'] is List ? e['details'] as List : const [])) {
          if (d is Map && d['reason'] is String) reasons.add(d['reason'] as String);
        }
        for (final d in (e['errors'] is List ? e['errors'] as List : const [])) {
          if (d is Map && d['reason'] is String) reasons.add(d['reason'] as String);
        }
        return (
          message: e['message'] is String ? e['message'] as String : '',
          status: e['status'] is String ? e['status'] as String : '',
          reasons: reasons,
        );
      }
      if (j is Map && j['error'] is String) {
        // Secure Token sometimes answers {error: "invalid_grant", …}.
        return (message: (j['error'] as String).toUpperCase(), status: '', reasons: const {});
      }
    } catch (_) {}
    return (message: '', status: '', reasons: const {});
  }

  static bool _apiKeyProblem(String message, Set<String> reasons) =>
      reasons.any((r) => r.startsWith('API_KEY') || r == 'keyInvalid') ||
      message.startsWith('API key not valid') ||
      message.startsWith('INVALID_API_KEY') ||
      message.startsWith('PROJECT_NUMBER_MISMATCH');

  // ------------------------------------------------------------------- auth

  /// Maps an Identity Toolkit / Secure Token error. Only the stable upper
  /// case code goes into the detail, never free text.
  static SyncException _authError(http.Response r) {
    final s = r.statusCode;
    if (s >= 500) return SyncException(SyncErrorKind.server, detail: 'HTTP $s');
    final e = _googleError(r);
    // "TOO_MANY_ATTEMPTS_TRY_LATER : Access to this account …" -> code only.
    final code = RegExp(r'^[A-Z_]+').stringMatch(e.message) ?? '';
    if (_apiKeyProblem(e.message, e.reasons)) return SyncException(SyncErrorKind.invalidApiKey);
    switch (code) {
      case 'EMAIL_NOT_FOUND':
      case 'INVALID_PASSWORD':
      case 'INVALID_LOGIN_CREDENTIALS':
      case 'INVALID_EMAIL':
      case 'MISSING_PASSWORD':
      case 'MISSING_EMAIL':
      case 'INVALID_REFRESH_TOKEN':
      case 'TOKEN_EXPIRED':
      case 'USER_NOT_FOUND':
      case 'INVALID_GRANT':
      case 'INVALID_GRANT_TYPE':
      case 'MISSING_REFRESH_TOKEN':
      case 'INVALID_ID_TOKEN':
      case 'CREDENTIAL_TOO_OLD_LOGIN_AGAIN':
        return SyncException(SyncErrorKind.auth, detail: code);
      case 'USER_DISABLED':
        return SyncException(SyncErrorKind.accountDisabled);
      case 'TOO_MANY_ATTEMPTS_TRY_LATER':
        return SyncException(SyncErrorKind.tooManyAttempts);
      case 'OPERATION_NOT_ALLOWED':
      case 'PASSWORD_LOGIN_DISABLED':
      case 'CONFIGURATION_NOT_FOUND':
        return SyncException(SyncErrorKind.signInDisabled, detail: code);
    }
    if (s == 401 || (s == 400 && code.isEmpty)) return SyncException(SyncErrorKind.auth, detail: '$s');
    final what = code.length >= 3 && code.length <= 60 ? ' $code' : '';
    return SyncException(SyncErrorKind.server, detail: 'HTTP $s$what (auth)');
  }

  /// Maps an `accounts:signUp` error; codes that sign-up shares with
  /// sign-in (API key, 5xx, USER_DISABLED, …) go through [_authError].
  static SyncException _signUpError(http.Response r) {
    final s = r.statusCode;
    final e = _googleError(r);
    if (s >= 500 || _apiKeyProblem(e.message, e.reasons)) return _authError(r);
    // "WEAK_PASSWORD : Password should be at least 6 characters" -> code only.
    final code = RegExp(r'^[A-Z_]+').stringMatch(e.message) ?? '';
    switch (code) {
      case 'EMAIL_EXISTS':
        return SyncException(SyncErrorKind.emailExists);
      case 'WEAK_PASSWORD':
      case 'MISSING_PASSWORD':
        return SyncException(SyncErrorKind.weakPassword);
      case 'PASSWORD_DOES_NOT_MEET_REQUIREMENTS':
        // The project's own password policy (Authentication › Settings ›
        // Password policy) — not just the length. Its requirement list is
        // free English text and is not passed on.
        return SyncException(SyncErrorKind.passwordPolicy, detail: code);
      case 'INVALID_EMAIL':
      case 'MISSING_EMAIL':
        return SyncException(SyncErrorKind.invalidEmail);
      case 'ADMIN_ONLY_OPERATION':
        // «Enable create (sign-up)» is off. OPERATION_NOT_ALLOWED /
        // PASSWORD_LOGIN_DISABLED / CONFIGURATION_NOT_FOUND mean the
        // Email/Password provider itself is off: [_authError] maps them to
        // signInDisabled, which names the real cause.
        return SyncException(SyncErrorKind.signUpDisabled, detail: code);
      case 'TOO_MANY_ATTEMPTS_TRY_LATER':
        return SyncException(SyncErrorKind.signUpTooManyAttempts);
    }
    return _authError(r);
  }

  /// Claims of an ID token (a JWT), or null. The token is not verified here
  /// (Firebase verifies it on every request); it is only read.
  static Map<Object?, Object?>? _jwtClaims(String token) {
    try {
      final parts = token.split('.');
      if (parts.length != 3) return null;
      final claims = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))));
      return claims is Map ? claims : null;
    } catch (_) {
      return null;
    }
  }

  SyncSession _start(
      {required Object? idToken,
      required Object? refreshToken,
      required Object? userId,
      required Object? expiresIn,
      required String email}) {
    if (idToken is! String || refreshToken is! String || userId is! String) {
      throw SyncException(SyncErrorKind.protocol, detail: 'token');
    }
    if (idToken.isEmpty || refreshToken.isEmpty || !docIdPattern.hasMatch(userId)) {
      throw SyncException(SyncErrorKind.protocol, detail: 'token');
    }
    // The API key alone picks the project that signs the user in; the
    // project id only appears in Firestore paths. A key of another project
    // (test vs production) signs in fine and then every Firestore call is
    // refused as 401, which looks like an expired session. The token's
    // audience names the issuing project: check it before anything else.
    final claims = _jwtClaims(idToken);
    if (claims == null || claims['aud'] is! String) throw SyncException(SyncErrorKind.protocol, detail: 'token');
    if (claims['aud'] != validateProjectId(endpoint.projectId)) {
      _session = null;
      _expiresAt = null;
      throw SyncException(SyncErrorKind.projectMismatch);
    }
    final claimedEmail = claims['email'];
    _emailVerified = claims['email_verified'] == true;
    if (_session?.userId != userId) _profileWritten = null;
    final seconds = int.tryParse('$expiresIn') ?? 3600;
    // Refresh a minute early: a request never starts with a token that
    // expires on the way.
    _expiresAt = clock().add(Duration(seconds: math.max(seconds - 60, 0)));
    return _session = SyncSession(
      userId: userId,
      email: claimedEmail is String && claimedEmail.isNotEmpty ? claimedEmail : email,
      refreshToken: refreshToken,
      accessToken: idToken,
    );
  }

  /// Email + password sign-in. The password is not kept.
  Future<SyncSession> signIn({required String email, required String password}) async {
    final key = _key;
    validateProjectId(endpoint.projectId); // before the password leaves the device
    final r = await _send('POST', Uri.parse('$_identity/accounts:signInWithPassword?key=$key'),
        body: {'email': email.trim(), 'password': password, 'returnSecureToken': true});
    if (r.statusCode < 200 || r.statusCode >= 300) throw _authError(r);
    final j = _json(r);
    if (j is! Map) throw SyncException(SyncErrorKind.protocol, detail: 'token');
    return _start(
      idToken: j['idToken'],
      refreshToken: j['refreshToken'],
      userId: j['localId'],
      expiresIn: j['expiresIn'],
      email: j['email'] is String ? j['email'] as String : email.trim(),
    );
  }

  /// Registers the account (`accounts:signUp`). Like [signIn], the project
  /// id and key are checked before the password leaves the device, and the
  /// ID token's audience must be the project (a key of another project
  /// creates the account there and then fails with
  /// [SyncErrorKind.projectMismatch]; that stray account is deleted again
  /// with its fresh ID token, best effort, and nothing is stored locally).
  Future<SyncSession> signUp({required String email, required String password}) async {
    final key = _key;
    validateProjectId(endpoint.projectId);
    final r = await _send('POST', Uri.parse('$_identity/accounts:signUp?key=$key'),
        body: {'email': email.trim(), 'password': password, 'returnSecureToken': true});
    if (r.statusCode < 200 || r.statusCode >= 300) throw _signUpError(r);
    final j = _json(r);
    if (j is! Map) throw SyncException(SyncErrorKind.protocol, detail: 'token');
    final idToken = j['idToken'];
    try {
      return _start(
        idToken: idToken,
        refreshToken: j['refreshToken'],
        userId: j['localId'],
        expiresIn: j['expiresIn'],
        email: j['email'] is String ? j['email'] as String : email.trim(),
      );
    } on SyncException catch (e) {
      if (e.kind == SyncErrorKind.projectMismatch && idToken is String) {
        await _deleteStrayAccount(key, idToken);
      }
      rethrow;
    }
  }

  /// `accounts:delete` of the account an ID token belongs to. Used only for
  /// an account [signUp] just created in the wrong project (the key belongs
  /// to another project than the project id): it must not stay behind.
  /// Best effort: any failure is ignored (the original error is what counts).
  Future<void> _deleteStrayAccount(String key, String idToken) async {
    try {
      await _send('POST', Uri.parse('$_identity/accounts:delete?key=$key'), body: {'idToken': idToken});
    } catch (_) {}
  }

  /// Restores a session from a refresh token (the token rotates).
  Future<SyncSession> restoreSession(String refreshToken) async {
    final key = _key;
    validateProjectId(endpoint.projectId);
    final r = await _send('POST', Uri.parse('$_secureToken/token?key=$key'),
        body: 'grant_type=refresh_token&refresh_token=${Uri.encodeQueryComponent(refreshToken)}');
    if (r.statusCode < 200 || r.statusCode >= 300) throw _authError(r);
    final j = _json(r);
    if (j is! Map) throw SyncException(SyncErrorKind.protocol, detail: 'token');
    return _start(
      idToken: j['id_token'],
      refreshToken: j['refresh_token'],
      userId: j['user_id'],
      expiresIn: j['expires_in'],
      email: _session?.email ?? '',
    );
  }

  /// One refresh at a time: concurrent callers share it (a rotated refresh
  /// token must not be used twice).
  Future<SyncSession> _refresh() {
    final pending = _refreshing;
    if (pending != null) return pending;
    final s = _session;
    if (s == null) throw SyncException(SyncErrorKind.notSignedIn);
    final f = _refreshing = restoreSession(s.refreshToken);
    return f.whenComplete(() => _refreshing = null);
  }

  /// Drops the tokens. Firebase has no client-side revoke over REST.
  Future<void> signOut() async {
    _session = null;
    _expiresAt = null;
    _emailVerified = false;
    _profileWritten = null;
  }

  /// Takes a fresh ID token now (e.g. after the account verified its
  /// e-mail: the new token carries `email_verified: true`).
  Future<SyncSession> refreshSession() => guard('refresh', _refresh);

  /// Sends the account a letter with a link that verifies its e-mail
  /// (`accounts:sendOobCode`, VERIFY_EMAIL). Firebase sends it in the
  /// project's template language. Throws [SyncException].
  Future<void> sendEmailVerification() async {
    final key = _key;
    var s = _session;
    if (s == null || s.accessToken == null) throw SyncException(SyncErrorKind.notSignedIn);
    final exp = _expiresAt;
    if (exp != null && !clock().isBefore(exp)) s = await _refresh();
    final r = await _send('POST', Uri.parse('$_identity/accounts:sendOobCode?key=$key'),
        body: {'requestType': 'VERIFY_EMAIL', 'idToken': s.accessToken});
    if (r.statusCode < 200 || r.statusCode >= 300) throw _authError(r);
  }

  /// uid of the signed-in account; [SyncErrorKind.notSignedIn] without one.
  @protected
  String requireSession() {
    final s = _session;
    if (s == null || s.accessToken == null) throw SyncException(SyncErrorKind.notSignedIn);
    return s.userId;
  }

  /// Writes `profiles/{uid}` of the signed-in account (D-027): e-mail and
  /// whether it is verified (both from the ID token) and `lastSeenAt`
  /// (server time); `createdAt` when the profile is new. Never touches
  /// `blocked`. One request for an existing profile, two for a new one.
  /// Throws [SyncException]; callers treat it as best effort.
  Future<void> touchProfile() => guard('profile', () async {
        final uid = requireSession();
        final fields = {'email': _session!.email, 'emailVerified': _emailVerified};
        final name = doc('profiles/$uid');
        try {
          await commit([
            patchWrite(name, fields, timeFields: ['lastSeenAt']),
          ]);
        } on FsFailure catch (f) {
          // A missing document: NOT_FOUND (precondition) or, depending on
          // the order the server checks in, PERMISSION_DENIED.
          if (!f.notFound && !f.denied) rethrow;
          try {
            await commit([
              createWrite(name, fields, timeFields: ['createdAt', 'lastSeenAt']),
            ]);
          } on FsFailure catch (f2) {
            // It exists (the update itself was refused): that refusal counts.
            if (f2.code == 409) throw f;
            rethrow;
          }
        }
        if (_session?.userId == uid) _profileWritten = uid;
      });

  /// [touchProfile] once per session, before the first operation the rules
  /// allow only to an account WITH a profile (push, pull, registering a
  /// register, creating a store: an account without a profile could not be
  /// blocked). Best effort: a failure here leaves the operation itself to
  /// fail or succeed.
  @protected
  Future<void> ensureProfile() async {
    final s = _session;
    if (s == null || _profileWritten == s.userId) return;
    try {
      await touchProfile();
    } on SyncException {
      // The operation that follows reports the real problem.
    }
  }

  // -------------------------------------------------------------- firestore

  /// Firestore REST call ([path] relative to `https://firestore…/v1/`). GET
  /// when [body] is null and [post] is false. Throws [FsFailure] for a
  /// non-2xx answer (after one refresh + retry on 401).
  @protected
  Future<Object?> fs(String path, {Object? body, bool post = false}) async {
    var s = _session;
    if (s == null || s.accessToken == null) throw SyncException(SyncErrorKind.notSignedIn);
    final url = Uri.parse('$_firestore/$path');
    final method = body != null || post ? 'POST' : 'GET';
    Future<http.Response> call(String token) =>
        _send(method, url, headers: {'Authorization': 'Bearer $token'}, body: body);

    final exp = _expiresAt;
    if (exp != null && !clock().isBefore(exp)) s = await _refresh();
    var r = await call(s.accessToken!);
    if (r.statusCode == 401) {
      // Expired / revoked ID token: refresh once (or reuse a refresh another
      // call already made) and retry once.
      final current = _session;
      if (current != null && current.accessToken != null && current.accessToken != s.accessToken) {
        s = current;
      } else {
        s = await _refresh();
      }
      r = await call(s.accessToken!);
      if (r.statusCode == 401) throw SyncException(SyncErrorKind.auth, detail: '401');
    }
    if (r.statusCode < 200 || r.statusCode >= 300) {
      final e = _googleError(r);
      throw FsFailure(r.statusCode, e.status, {
        ...e.reasons,
        if (_apiKeyProblem(e.message, e.reasons)) 'API_KEY_INVALID',
        // "The database (default) does not exist for project …" — not a
        // missing document, whose 404 names its path ("Document
        // \"projects/…/databases/(default)/documents/…\" not found.")
        if (e.status == 'NOT_FOUND' && _noDatabase.hasMatch(e.message)) 'NO_DATABASE',
      });
    }
    return _json(r);
  }

  /// The message of a 404 for a project without a Firestore database.
  static final _noDatabase = RegExp(r'database\b.*\bdoes not exist', caseSensitive: false);

  /// GET of the document at [path] (relative to the root): its fields, or
  /// null when it does not exist. Other failures throw [FsFailure].
  @protected
  Future<Map<String, Object?>?> getFields(String path) async {
    try {
      return fieldsOf(await fs('$root/$path'));
    } on FsFailure catch (f) {
      if (f.notFound) return null;
      rethrow;
    }
  }

  /// HTTP status of a google.rpc status name (the `code` of an error element
  /// in a streamed answer may be the HTTP or the RPC code).
  static int _httpOf(String status) => switch (status) {
        'INVALID_ARGUMENT' || 'FAILED_PRECONDITION' || 'OUT_OF_RANGE' => 400,
        'UNAUTHENTICATED' => 401,
        'PERMISSION_DENIED' => 403,
        'NOT_FOUND' => 404,
        'ABORTED' || 'ALREADY_EXISTS' => 409,
        'RESOURCE_EXHAUSTED' => 429,
        'UNAVAILABLE' => 503,
        'DEADLINE_EXCEEDED' => 504,
        _ => 500,
      };

  /// Streamed answers (`batchGet`, `runQuery`) are JSON arrays sent with
  /// HTTP 200 before the stream ends: a failure after the first result
  /// arrives as a last `{error: {code, status, message}}` element. Throws it
  /// as a [FsFailure] like a non-2xx answer.
  static void throwStreamError(Object? element) {
    if (element is! Map || !element.containsKey('error')) return;
    final e = element['error'];
    final status = e is Map && e['status'] is String ? e['status'] as String : '';
    final code = e is Map && e['code'] is int ? e['code'] as int : 0;
    throw FsFailure(code >= 400 && code < 600 ? code : _httpOf(status), status, const {});
  }

  /// Default mapping of a Firestore failure of operation [what].
  static SyncException mapFs(FsFailure f, String what) {
    if (f.reasons.contains('API_KEY_INVALID')) return SyncException(SyncErrorKind.invalidApiKey);
    if (f.reasons.contains('SERVICE_DISABLED')) {
      return SyncException(SyncErrorKind.server, detail: 'HTTP ${f.code} SERVICE_DISABLED ($what)');
    }
    if (f.reasons.contains('NO_DATABASE')) {
      return SyncException(SyncErrorKind.server, detail: 'HTTP ${f.code} NO_DATABASE ($what)');
    }
    if (f.code >= 500) return SyncException(SyncErrorKind.server, detail: 'HTTP ${f.code}');
    if (f.code == 401 || f.status == 'UNAUTHENTICATED') return SyncException(SyncErrorKind.auth, detail: '401');
    if (f.denied) return SyncException(SyncErrorKind.forbidden, detail: '403');
    final status = RegExp(r'^[A-Z_]{3,40}$').hasMatch(f.status) ? ' ${f.status}' : '';
    return SyncException(SyncErrorKind.server, detail: 'HTTP ${f.code}$status ($what)');
  }

  /// Runs [body], mapping Firestore failures and malformed answers. An
  /// [ArgumentError] (a caller's mistake, e.g. an empty reason) passes
  /// through unchanged.
  static Future<T> guard<T>(String what, Future<T> Function() body) async {
    try {
      return await body();
    } on SyncException {
      rethrow;
    } on ArgumentError {
      rethrow;
    } on FsFailure catch (f) {
      throw mapFs(f, what);
    } catch (_) {
      throw SyncException(SyncErrorKind.protocol, detail: what);
    }
  }

  // --------------------------------------------------------- value coding

  /// Firestore `Value` of a JSON scalar, a [DateTime], or a string-keyed map
  /// / list of those (R3 subscription overrides). Integers travel as
  /// strings.
  static Map<String, Object?> encodeValue(Object? v) => switch (v) {
        null => const {'nullValue': null},
        final bool b => {'booleanValue': b},
        final int i => {'integerValue': '$i'},
        final double d => {'doubleValue': d.isFinite ? d : '$d'},
        final String s => {'stringValue': s},
        final DateTime t => {'timestampValue': t.toUtc().toIso8601String()},
        // R3 subscription: feature / limit override maps.
        final Map<String, Object?> m => {
            'mapValue': {
              'fields': {for (final e in m.entries) e.key: encodeValue(e.value)},
            },
          },
        final List<Object?> a => {
            'arrayValue': {
              'values': [for (final e in a) encodeValue(e)],
            },
          },
        _ => throw ArgumentError.value(v, 'v', 'not a Firestore scalar'),
      };

  /// Dart value of a Firestore `Value` (`integerValue` is a string on the
  /// wire, timestamps stay ISO strings).
  static Object? decodeValue(Object? value) {
    if (value is! Map) throw const FormatException('value');
    if (value.containsKey('nullValue')) return null;
    if (value.containsKey('booleanValue')) return value['booleanValue'] as bool;
    if (value.containsKey('integerValue')) {
      final v = value['integerValue'];
      return v is num ? v.toInt() : int.parse(v as String);
    }
    if (value.containsKey('doubleValue')) {
      final v = value['doubleValue'];
      return v is num ? v.toDouble() : double.parse(v as String);
    }
    if (value.containsKey('stringValue')) return value['stringValue'] as String;
    if (value.containsKey('timestampValue')) return value['timestampValue'] as String;
    if (value.containsKey('mapValue')) {
      final fields = (value['mapValue'] as Map)['fields'];
      return {
        if (fields is Map)
          for (final e in fields.entries) e.key as String: decodeValue(e.value),
      };
    }
    if (value.containsKey('arrayValue')) {
      final values = (value['arrayValue'] as Map)['values'];
      return [if (values is List) for (final v in values) decodeValue(v)];
    }
    throw const FormatException('value type');
  }

  /// Decoded fields of a Firestore document.
  static Map<String, Object?> fieldsOf(Object? doc) {
    final f = (doc as Map)['fields'];
    return {if (f is Map) for (final e in f.entries) e.key as String: decodeValue(e.value)};
  }

  static Map<String, Object?> _encodeFields(Map<String, Object?> m) =>
      {for (final e in m.entries) e.key: encodeValue(e.value)};

  static List<Map<String, Object?>> _transforms(List<String> timeFields) => [
        for (final f in timeFields) {'fieldPath': f, 'setToServerValue': 'REQUEST_TIME'},
      ];

  /// A create (`exists: false` precondition) of [name] with [fields] and the
  /// server time in [timeFields].
  static Map<String, Object?> createWrite(String name, Map<String, Object?> fields,
          {List<String> timeFields = const []}) =>
      {
        'update': {'name': name, 'fields': _encodeFields(fields)},
        if (timeFields.isNotEmpty) 'updateTransforms': _transforms(timeFields),
        'currentDocument': {'exists': false},
      };

  /// An update of only [fields] (+ server time in [timeFields]) of an
  /// existing document.
  static Map<String, Object?> patchWrite(String name, Map<String, Object?> fields,
          {List<String> timeFields = const []}) =>
      {
        'update': {'name': name, 'fields': _encodeFields(fields)},
        'updateMask': {'fieldPaths': fields.keys.toList()},
        if (timeFields.isNotEmpty) 'updateTransforms': _transforms(timeFields),
        'currentDocument': {'exists': true},
      };

  // ---------------------------------------------------------- transactions

  /// Documents [names] (full resource names), read in [tx] when given:
  /// name -> document (absent = missing). Every name must come back as
  /// `found` or `missing`: an error element or a cut-off answer never makes
  /// a document look absent.
  @protected
  Future<Map<String, Object?>> batchGet(List<String> names, [String? tx]) async {
    final j = await fs('$root:batchGet', body: {'documents': names, 'transaction': ?tx});
    final out = <String, Object?>{};
    final answered = <String>{};
    final reads = Zone.current[_readsKey] as Map<String, String?>?;
    for (final e in j as List) {
      throwStreamError(e);
      final found = (e as Map)['found'];
      final missing = e['missing'];
      if (found is Map) {
        final name = found['name'] as String;
        out[name] = found;
        answered.add(name);
        final version = found['updateTime'];
        if (reads != null) {
          if (version is! String || version.isEmpty) throw const FormatException('updateTime');
          reads[name] = version;
        }
      } else if (missing is String) {
        answered.add(missing);
        reads?[missing] = null;
      }
    }
    if (!answered.containsAll(names)) throw const FormatException('batchGet incomplete');
    return out;
  }

  @protected
  Future<void> commit(List<Map<String, Object?>> writes, {String? tx}) =>
      fs('$root:commit', body: {'writes': writes, 'transaction': ?tx});

  /// Runs [attempt] as an optimistic read-check-write, retrying on
  /// contention up to [maxAttempts] times with jittered backoff.
  ///
  /// Firestore refuses read-write transactions (`beginTransaction`
  /// readWrite) to Firebase Auth end users over REST (403, found by the live
  /// test 2026-12-01). So [attempt] reads with [batchGet] (no transaction;
  /// `tx` is always null) and every document it read is pinned in the
  /// commit: a write to a document that existed gets a `currentDocument.
  /// updateTime` precondition, one that was missing `exists: false`. If
  /// another register changed it in between, the commit fails with
  /// FAILED_PRECONDITION / ALREADY_EXISTS and the attempt runs again on
  /// fresh data. Every allocation (store counters `nextSeq` / `nextCode`)
  /// writes the store document it read, so two registers never get the
  /// same numbers. [attempt] returns the writes, or none (nothing to do).
  @protected
  Future<T> transaction<T>(String what, Future<(T, List<Map<String, Object?>>?)> Function(String? tx) attempt) async {
    for (var n = 1;; n++) {
      final reads = <String, String?>{};
      try {
        final (result, writes) =
            await runZoned(() => attempt(null), zoneValues: {_readsKey: reads});
        if (writes == null || writes.isEmpty) return result;
        await commit([for (final w in writes) _pinned(w, reads)]);
        return result;
      } on FsFailure catch (f) {
        if (!(f.contention || f.status == 'FAILED_PRECONDITION')) rethrow;
        if (n >= maxAttempts) {
          throw SyncException(SyncErrorKind.server, detail: 'HTTP ${f.code} ${f.status} ($what)');
        }
      }
      await Future<void>.delayed(_retryDelay(n));
    }
  }

  static final _readsKey = Object();

  /// [w] with the precondition of the version of its document read in this
  /// attempt (see [transaction]); writes to documents not read keep theirs.
  static Map<String, Object?> _pinned(Map<String, Object?> w, Map<String, String?> reads) {
    final update = w['update'];
    if (update is! Map) return w;
    final name = update['name'];
    if (name is! String || !reads.containsKey(name)) return w;
    final version = reads[name];
    return {
      ...w,
      'currentDocument': version == null ? {'exists': false} : {'updateTime': version},
    };
  }

  /// Pages of the collection at [path] (relative to the root) of up to
  /// [pageSize] documents: `(documents, nextPageToken)`.
  @protected
  Future<(List<Map<Object?, Object?>>, String?)> listPage(String path, {int pageSize = 300, String? pageToken}) async {
    final q = pageToken == null ? '' : '&pageToken=${Uri.encodeQueryComponent(pageToken)}';
    final j = await fs('$root/$path?pageSize=$pageSize$q');
    final m = (j ?? const <String, Object?>{}) as Map;
    final docs = [for (final d in (m['documents'] as List?) ?? const []) d as Map];
    var next = m['nextPageToken'] as String?;
    if (next != null && next.isEmpty) next = null;
    return (docs, next);
  }

  /// Every document of the collection at [path] (all pages).
  @protected
  Future<List<Map<Object?, Object?>>> listAll(String path, {int pageSize = 300}) async {
    final out = <Map<Object?, Object?>>[];
    String? page;
    do {
      final (docs, next) = await listPage(path, pageSize: pageSize, pageToken: page);
      out.addAll(docs);
      page = next;
    } while (page != null);
    return out;
  }

  /// `runQuery` under [parent] (relative to the root, '' = the root): the
  /// documents of the streamed answer, in order. A streamed error element
  /// fails the whole query (never a short page that looks complete).
  @protected
  Future<List<Map<Object?, Object?>>> runQuery(String parent, Map<String, Object?> structuredQuery) async {
    final base = parent.isEmpty ? root : '$root/$parent';
    final j = await fs('$base:runQuery', body: {'structuredQuery': structuredQuery});
    final out = <Map<Object?, Object?>>[];
    for (final e in j as List) {
      throwStreamError(e);
      // Elements without a document carry only a readTime.
      final d = (e as Map)['document'];
      if (d != null) out.add(d as Map);
    }
    return out;
  }
}
