// PlatformApi (D-027) against http/testing.dart MockClient: the REST
// requests of claim / role / profile search / overview / store admin
// fields, the error mapping (refused -> notPlatformAdmin, 5xx, offline,
// malformed), no secret in errors, and the console session provider. Sign-in
// goes to the in-memory emulator; Firestore answers are scripted per test.
// No real server is ever contacted.
import 'dart:async';
import 'dart:convert';

import 'package:dreampos/core/platform/platform_providers.dart';
import 'package:dreampos/modules/m22_data/data/firebase_rest.dart';
import 'package:dreampos/modules/m22_data/data/transport.dart';
import 'package:dreampos/l10n/l10n.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../../support/firestore_emulator.dart';

const _endpoint = SyncEndpoint(projectId: emuProject, apiKey: emuApiKey);
const _email = 'owner@example.test';
const _password = 'pw-never-stored';
const _fsBase = 'https://firestore.googleapis.com/v1/$emuRoot';

TypeMatcher<SyncException> _kind(SyncErrorKind k) => isA<SyncException>().having((e) => e.kind, 'kind', k);

class _Script {
  final emu = FirestoreEmulator()..addUser(_email, _password);
  final requests = <http.Request>[];

  /// Answers Firestore requests (null: the emulator answers).
  FutureOr<http.Response?> Function(http.Request r)? firestore;

  late final client = MockClient((r) async {
    if (r.url.host == 'firestore.googleapis.com') {
      requests.add(r);
      final scripted = await firestore?.call(r);
      if (scripted != null) return scripted;
    }
    return emu.handle(r);
  });

  Future<PlatformApi> signedIn() async {
    final a = PlatformApi(_endpoint, client: client, retryDelay: (_) => const Duration(milliseconds: 1));
    await a.signIn(email: _email, password: _password);
    return a;
  }

  Map<String, Object?> body(int i) => jsonDecode(requests[i].body) as Map<String, Object?>;
}

/// Firestore's 404 of a missing document: the message names its path.
const _docNotFound = 'Document "projects/demo/databases/(default)/documents/platform/config" not found.';

void main() {
  test('claimPlatform: one create-only commit of platform/config; the code is in no error', () async {
    final s = _Script()..firestore = (_) => googleErr(403, 'PERMISSION_DENIED');
    final a = await s.signedIn();
    const code = 'never-printed-code-123456';
    Object? err;
    try {
      await a.claimPlatform(code);
    } catch (e) {
      err = e;
    }
    // Refused, and platform/config is not readable either -> claimed.
    expect(err, _kind(SyncErrorKind.platformClaimed));
    expect('$err ${(err as SyncException).detail}', isNot(contains(code)));
    expect('$a', isNot(contains(code)));
    final commit = s.requests.first;
    expect(commit.url.toString(), '$_fsBase:commit');
    final w = (s.body(0)['writes'] as List).single as Map;
    expect(w['update']['name'], '$emuRoot/platform/config');
    expect(w['update']['fields'], {
      'ownerUid': {'stringValue': a.session!.userId},
      'ownerEmail': {'stringValue': _email},
      'code': {'stringValue': code},
    });
    expect(w['updateTransforms'], [
      {'fieldPath': 'claimedAt', 'setToServerValue': 'REQUEST_TIME'},
    ]);
    expect(w['currentDocument'], {'exists': false});
    expect(s.requests[1].method, 'GET');
    expect(s.requests[1].url.toString(), '$_fsBase/platform/config');
  });

  test('claimPlatform: 409 -> claimed; refused + missing config -> wrong code', () async {
    final s = _Script()..firestore = (_) => googleErr(409, 'ALREADY_EXISTS');
    final a = await s.signedIn();
    await expectLater(a.claimPlatform('some-code-123456789'), throwsA(_kind(SyncErrorKind.platformClaimed)));
    s.firestore = (r) => r.method == 'GET' ? googleErr(404, 'NOT_FOUND', message: _docNotFound) : googleErr(403, 'PERMISSION_DENIED');
    await expectLater(a.claimPlatform('some-code-123456789'), throwsA(_kind(SyncErrorKind.platformCodeInvalid)));
  });

  test('an unclaimed platform: the 404 of platform/config (its path names the database) is «no owner yet»', () async {
    final s = _Script()
      ..firestore = (_) => googleErr(404, 'NOT_FOUND',
          message: 'Document "projects/dreampos-37b53/databases/(default)/documents/platform/config" not found.');
    final a = await s.signedIn();
    expect(await a.myPlatformRole(), const PlatformAccess(claimed: false, role: PlatformRole.none));
    // a project without a database is still told apart
    s.firestore = (_) => googleErr(404, 'NOT_FOUND',
        message: 'The database (default) does not exist for project dreampos-37b53 Please visit '
            'https://console.cloud.google.com/datastore/setup?project=dreampos-37b53 to add a Cloud Firestore database.');
    await expectLater(
        a.myPlatformRole(),
        throwsA(isA<SyncException>()
            .having((e) => e.detail, 'detail', 'HTTP 404 NO_DATABASE (platform_role)')));
  });

  test('myPlatformRole: config and admin record decide', () async {
    final s = _Script();
    final a = await s.signedIn();
    final uid = a.session!.userId;
    http.Response doc(String path, Map<String, Object?> fields) => fsJson({
          'name': '$emuRoot/$path',
          'fields': {for (final e in fields.entries) e.key: FirebaseRestClient.encodeValue(e.value)},
        });
    final notFound = googleErr(404, 'NOT_FOUND', message: _docNotFound);
    final cases = <(http.Response, http.Response?), PlatformAccess>{
      (notFound, null): const PlatformAccess(claimed: false, role: PlatformRole.none),
      (doc('platform/config', {'ownerUid': uid}), null): const PlatformAccess(claimed: true, role: PlatformRole.owner),
      (googleErr(403, 'PERMISSION_DENIED'), notFound): const PlatformAccess(claimed: true, role: PlatformRole.none),
      (doc('platform/config', {'ownerUid': 'other'}), doc('platformAdmins/$uid', {'active': true})):
          const PlatformAccess(claimed: true, role: PlatformRole.superAdmin),
      (googleErr(403, 'PERMISSION_DENIED'), doc('platformAdmins/$uid', {'active': false})):
          const PlatformAccess(claimed: true, role: PlatformRole.none, deactivated: true),
    };
    for (final c in cases.entries) {
      s.requests.clear();
      s.firestore = (r) => r.url.path.endsWith('/platform/config') ? c.key.$1 : c.key.$2;
      expect(await a.myPlatformRole(), c.value, reason: '${c.key}');
    }
  });

  test('listProfiles: root runQuery, prefix range, order by e-mail + name, cursor for the next page', () async {
    final s = _Script();
    final a = await s.signedIn();
    var emails = ['ann@x.test', 'anton@x.test', 'antonina@x.test'];
    s.firestore = (_) => fsJson([
          for (final e in emails)
            {
              'document': {
                'name': '$emuRoot/profiles/u-$e'.replaceAll('@', '_').replaceAll('.', '_'),
                'fields': {
                  'email': {'stringValue': e},
                },
              },
              'readTime': 't',
            },
        ]);
    final page = await a.listProfiles(emailPrefix: ' AN ', pageSize: 2);
    expect(page.items.map((p) => p.email), ['ann@x.test', 'anton@x.test']);
    expect(page.hasMore, isTrue);
    expect(s.requests.single.url.toString(), '$_fsBase:runQuery');
    final q = s.body(0)['structuredQuery'] as Map;
    expect(q['from'], [
      {'collectionId': 'profiles'},
    ]);
    expect(q['where'], {
      'compositeFilter': {
        'op': 'AND',
        'filters': [
          {
            'fieldFilter': {
              'field': {'fieldPath': 'email'},
              'op': 'GREATER_THAN_OR_EQUAL',
              'value': {'stringValue': 'an'},
            },
          },
          {
            'fieldFilter': {
              'field': {'fieldPath': 'email'},
              'op': 'LESS_THAN',
              'value': {'stringValue': 'an'},
            },
          },
        ],
      },
    });
    expect((q['orderBy'] as List).map((o) => o['field']['fieldPath']), ['email', '__name__']);
    expect(q['limit'], 3, reason: 'one more than a page tells whether a next page exists');
    expect(q.containsKey('startAt'), isFalse);

    s.requests.clear();
    await a.listProfiles(emailPrefix: 'an', pageSize: 2, pageToken: page.nextPageToken);
    final next = (s.body(0)['structuredQuery'] as Map)['startAt'] as Map;
    expect(next['before'], false);
    expect(next['values'], [
      {'stringValue': 'anton@x.test'},
      {'referenceValue': '$emuRoot/profiles/u-anton_x_test'},
    ]);

    // An exactly full last page has no «load more» (the extra document did
    // not come back).
    emails = ['ann@x.test', 'anton@x.test'];
    final last = await a.listProfiles(emailPrefix: 'an', pageSize: 2);
    expect(last.items, hasLength(2));
    expect(last.hasMore, isFalse);
    expect(last.nextPageToken, isNull);
  });

  test('overview: five count aggregations; store admin fields are masked patches', () async {
    final s = _Script();
    final a = await s.signedIn();
    s.firestore = (r) => r.url.path.endsWith(':runAggregationQuery')
        ? fsJson([
            {
              'result': {
                'aggregateFields': {
                  'n': {'integerValue': '3'},
                },
              },
              'readTime': 't',
            },
          ])
        : fsJson({'writeResults': [], 'commitTime': 't'});
    final o = await a.overview();
    expect([o.stores, o.blockedStores, o.profiles, o.blockedProfiles, o.activeAdmins], [3, 3, 3, 3, 3]);
    expect(s.requests, hasLength(5));
    final q = (s.body(1)['structuredAggregationQuery'] as Map);
    expect(q['aggregations'], [
      {'alias': 'n', 'count': {}},
    ]);
    expect(q['structuredQuery']['where']['fieldFilter']['op'], 'EQUAL');

    s.requests.clear();
    await a.setStoreBlocked('s1', blocked: true, reason: ' Неоплата ');
    final w = (s.body(0)['writes'] as List).single as Map;
    expect(w['update']['name'], '$emuRoot/stores/s1');
    expect(w['updateMask'], {
      'fieldPaths': ['blocked', 'blockedReason', 'blockedBy'],
    });
    expect(w['update']['fields']['blockedReason'], {'stringValue': 'Неоплата'});
    expect(w['updateTransforms'], [
      {'fieldPath': 'blockedAt', 'setToServerValue': 'REQUEST_TIME'},
    ]);
    expect(w['currentDocument'], {'exists': true});
  });

  test('errors: refused -> notPlatformAdmin, 5xx -> server, offline -> network, malformed -> protocol', () async {
    final s = _Script();
    final a = await s.signedIn();
    s.firestore = (_) => googleErr(403, 'PERMISSION_DENIED', message: 'Missing or insufficient permissions.');
    await expectLater(a.listStores(), throwsA(_kind(SyncErrorKind.notPlatformAdmin)));
    await expectLater(a.listAdmins(), throwsA(_kind(SyncErrorKind.notPlatformAdmin)));
    await expectLater(a.setAdminActive('u1', false, reason: 'r'), throwsA(_kind(SyncErrorKind.notPlatformAdmin)));
    s.firestore = (_) => http.Response('secret upstream body', 503);
    await expectLater(a.listStores(),
        throwsA(_kind(SyncErrorKind.server).having((e) => e.detail, 'detail', 'HTTP 503')));
    s.firestore = (_) => throw http.ClientException('Connection refused');
    await expectLater(a.storeDetail('s1'), throwsA(_kind(SyncErrorKind.network)));
    s.firestore = (_) => http.Response('not json', 200);
    await expectLater(a.listStores(), throwsA(_kind(SyncErrorKind.protocol)));
    // Ids are checked before anything is sent.
    s.requests.clear();
    await expectLater(a.storeDetail('bad/id'), throwsA(_kind(SyncErrorKind.protocol)));
    expect(s.requests, isEmpty);
    // Not signed in: nothing is sent.
    final out = PlatformApi(_endpoint, client: s.client);
    await expectLater(out.listStores(), throwsA(_kind(SyncErrorKind.notSignedIn)));
    expect(s.requests, isEmpty);
  });

  test('every console error kind has a message in all four languages', () async {
    for (final k in [
      SyncErrorKind.blocked,
      SyncErrorKind.platformCodeInvalid,
      SyncErrorKind.platformClaimed,
      SyncErrorKind.notPlatformAdmin,
      SyncErrorKind.profileNotFound,
      SyncErrorKind.platformSelf,
      SyncErrorKind.platformAdminProtected,
      SyncErrorKind.profileUnverified,
      SyncErrorKind.profileAmbiguous,
      SyncErrorKind.profileBlocked,
    ]) {
      expect(SyncException(k).message, isNotEmpty);
      for (final lang in AppLocalizations.supportedLocales) {
        expect(SyncException(k).messageIn(lookupAppLocalizations(lang)), isNotEmpty, reason: '$k $lang');
      }
    }
    expect(SyncException(SyncErrorKind.blocked, detail: 'store').message,
        'Магазин заблокирован администратором платформы. Синхронизация остановлена, работа на этой кассе продолжается без облака. Обратитесь в поддержку DreamPOS.');
    expect(SyncException(SyncErrorKind.blocked, detail: 'account').message, startsWith('Аккаунт заблокирован'));
  });

  group('platformSessionProvider', () {
    test('sign-in writes the profile and reads the access; claim; sign-out drops the session', () async {
      final s = _Script();
      s.emu.ownerCodeHash = sha256Hex('provider-test-code-0001');
      final c = ProviderContainer(overrides: [
        platformApiFactoryProvider.overrideWithValue(
            (e) => PlatformApi(e, client: s.client, retryDelay: (_) => const Duration(milliseconds: 1))),
      ]);
      addTearDown(c.dispose);
      final n = c.read(platformSessionProvider.notifier);
      expect(c.read(platformSessionProvider).signedIn, isFalse);
      final keep = c.listen(platformOverviewProvider, (_, _) {});
      addTearDown(keep.close);
      await expectLater(c.read(platformOverviewProvider.future), throwsA(_kind(SyncErrorKind.notSignedIn)));

      final access = await n.signIn(endpoint: _endpoint, email: _email, password: _password);
      expect(access, const PlatformAccess(claimed: false, role: PlatformRole.none));
      expect(c.read(platformSessionProvider).session!.email, _email);
      expect(s.emu.fields('profiles/${s.emu.uidOf(_email)}')['email'], _email);

      expect(await n.claim('provider-test-code-0001'), const PlatformAccess(claimed: true, role: PlatformRole.owner));
      expect(c.read(platformSessionProvider).access!.isOwner, isTrue);
      expect((await c.read(platformOverviewProvider.future)).profiles, 1);

      await n.signOut();
      expect(c.read(platformSessionProvider).signedIn, isFalse);
      expect(() => n.api, throwsA(_kind(SyncErrorKind.notSignedIn)));
    });

    test('without a factory (flutter test default): notConfigured, nothing sent', () async {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      await expectLater(
          c.read(platformSessionProvider.notifier).signIn(endpoint: _endpoint, email: _email, password: _password),
          throwsA(_kind(SyncErrorKind.notConfigured)));
    });
  });
}
