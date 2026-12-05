// The platform owner's control in the sync engine (2026-12-04): the store's
// state (subscription document and block) is read before the pull, so a
// blocked store — whose pull the rules refuse — still learns about its
// block and its end; it is read every 2 minutes while the store waits for
// the platform owner (not confirmed, or blocked) and every hour once it is
// confirmed; the time of the read is the server's (the 3-day offline limit
// counts from it). FakeSyncServer only.
import 'dart:convert';

import 'package:dreampos/core/platform/subscription.dart';
import 'package:dreampos/modules/m22_data/data/sync_service.dart';
import 'package:dreampos/modules/m22_data/data/transport.dart';
import 'package:flutter_test/flutter_test.dart';

import 'sync_harness.dart';

Future<String?> _state(SyncDevice d, String key) async {
  final r = await (d.db.select(d.db.syncState)..where((s) => s.key.equals(key))).getSingleOrNull();
  return r?.value;
}

Future<void> _setState(SyncDevice d, String key, String value) =>
    d.db.customStatement('INSERT OR REPLACE INTO sync_state (key, value) VALUES (?, ?)', [key, value]);

/// Moves the cached read [age] into the past.
Future<void> _age(SyncDevice d, Duration age) async {
  final j = jsonDecode((await _state(d, SyncKeys.subscription))!) as Map<String, Object?>;
  j['fetchedAt'] = DateTime.now().toUtc().subtract(age).toIso8601String();
  await _setState(d, SyncKeys.subscription, jsonEncode(j));
}

Map<String, Object?> _paid() => {
      'tariff': 'business',
      'paidUntil': DateTime.now().toUtc().add(const Duration(days: 30)).toIso8601String(),
      'graceDays': 3,
      'sellWhenExpired': false,
      'rev': 1,
    };

void main() {
  test('a blocked store reads its block before the refused pull, and its end', () async {
    final [a] = await cluster(1);
    final storeId = a.sync.status.storeId!;
    a.server.blockStore(storeId);
    await expectLater(a.sync.syncNow(checkSubscription: true),
        throwsA(isA<SyncException>().having((e) => e.kind, 'kind', SyncErrorKind.blocked)));
    await a.sync.refreshStatus();
    final cache = a.sync.status.subscription!;
    expect(cache.blocked, isTrue);
    expect(cache.blockedReason, 'test block');
    final s = SubscriptionState.of(cache, storeId: storeId, now: DateTime.now(), enforced: true);
    expect(s.licence, LicenceIssue.blocked);
    expect(s.sellingAllowed, isFalse);

    a.server.blockStore(storeId, blocked: false);
    a.server.setSubscription(storeId, _paid());
    await a.sync.syncNow(checkSubscription: true);
    final after = a.sync.status.subscription!;
    expect(after.blocked, isFalse);
    expect(SubscriptionState.of(after, storeId: storeId, now: DateTime.now(), enforced: true).sellingAllowed, isTrue);
    await a.close();
  });

  test('read every 2 minutes while waiting for the platform owner, every hour once confirmed', () async {
    final [a] = await cluster(1);
    final storeId = a.sync.status.storeId!;
    expect(a.sync.status.subscription!.subscription, isNull, reason: 'a new store waits');
    var reads = a.server.subscriptionReads;

    await a.sync.syncNow();
    expect(a.server.subscriptionReads, reads, reason: 'read moments ago');
    await _age(a, const Duration(minutes: 3));
    await a.sync.syncNow();
    expect(a.server.subscriptionReads, reads + 1, reason: 'waiting: again after 2 minutes');

    a.server.setSubscription(storeId, _paid());
    await _age(a, const Duration(minutes: 3));
    await a.sync.syncNow();
    reads = a.server.subscriptionReads;
    expect(a.sync.status.subscription!.subscription, isNotNull, reason: 'the confirmation arrived');

    await _age(a, const Duration(minutes: 30));
    await a.sync.syncNow();
    expect(a.server.subscriptionReads, reads, reason: 'confirmed: not before an hour');
    await _age(a, const Duration(minutes: 61));
    await a.sync.syncNow();
    expect(a.server.subscriptionReads, reads + 1);
    await a.close();
  });

  test('the time of the read is the server time (the offline limit counts from it)', () async {
    final [a] = await cluster(1);
    a.server.clockOffset = const Duration(hours: 5);
    await a.sync.syncNow(checkSubscription: true);
    final at = a.sync.status.subscription!.fetchedAt;
    final expected = DateTime.now().toUtc().add(const Duration(hours: 5));
    expect(at.difference(expected).inSeconds.abs(), lessThan(60), reason: 'the server clock, not the register clock');
    await a.close();
  });

  test('a failed read keeps the cache and waits 5 minutes before the next try', () async {
    final [a] = await cluster(1);
    final before = a.sync.status.subscription!;
    a.server.refuseSubscription = true;
    await _age(a, const Duration(minutes: 3));
    await a.sync.syncNow();
    final failedAt = await _state(a, SyncKeys.subscriptionFailedAt);
    expect(failedAt, isNotNull);
    expect(a.sync.status.subscription!.storeId, before.storeId, reason: 'the cache stays');
    a.server.refuseSubscription = false;
    final reads = a.server.subscriptionReads;
    await a.sync.syncNow();
    expect(a.server.subscriptionReads, reads, reason: 'retried only after 5 minutes');
    await _setState(a, SyncKeys.subscriptionFailedAt,
        '${DateTime.now().subtract(const Duration(minutes: 6)).millisecondsSinceEpoch}');
    await a.sync.syncNow();
    expect(a.server.subscriptionReads, reads + 1);
    await a.close();
  });
}
