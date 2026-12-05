// The platform owner's control in the sync engine (2026-12-04): the store's
// state (subscription document and block) is read before the pull, so a
// blocked store — whose pull the rules refuse — still learns about its
// block and its end; it is read every 2 minutes while the store waits for
// the platform owner (not confirmed, or blocked) and every hour once it is
// confirmed; the time of the read is the server's (the 3-day offline limit
// counts from it). FakeSyncServer only.
import 'dart:convert';

import 'package:dreampos/core/platform/subscription.dart';
import 'package:dreampos/core/registries/error_codes.g.dart';
import 'package:dreampos/modules/m03_access/domain/access_rules.dart';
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

  test('a confirmed store learns about a block within minutes: a refused sync reads its state again', () async {
    final [a] = await cluster(1);
    final storeId = a.sync.status.storeId!;
    a.server.setSubscription(storeId, _paid());
    await a.sync.syncNow(checkSubscription: true);
    expect(a.sync.status.subscription!.blocked, isFalse);
    a.server.blockStore(storeId);
    // Confirmed: the state is not due for an hour, the pull is refused.
    await expectLater(a.sync.syncNow(), throwsA(isA<SyncException>()));
    await a.sync.refreshStatus();
    expect(a.sync.status.subscription!.blocked, isFalse, reason: 'not read yet');
    // The next sync (within the backoff) reads it.
    await expectLater(a.sync.syncNow(), throwsA(isA<SyncException>()));
    await a.sync.refreshStatus();
    expect(a.sync.status.subscription!.blocked, isTrue);
    await a.close();
  });

  test('the state is read before a reidentification the block refuses', () async {
    final [a] = await cluster(1);
    final storeId = a.sync.status.storeId!;
    await _setState(a, SyncKeys.reidentifyPending, '1');
    a.server.blockStore(storeId);
    await expectLater(a.sync.syncNow(checkSubscription: true), throwsA(isA<SyncException>()));
    await a.sync.refreshStatus();
    expect(a.sync.status.subscription!.blocked, isTrue);
    await a.close();
  });

  test('a failed read stamped by a clock that later went back does not stop the reads', () async {
    final [a] = await cluster(1);
    await _age(a, const Duration(minutes: 3));
    // The failure was written while the device clock was 2 days ahead.
    await _setState(a, SyncKeys.subscriptionFailedAt,
        '${DateTime.now().add(const Duration(days: 2)).millisecondsSinceEpoch}');
    final reads = a.server.subscriptionReads;
    await a.sync.syncNow();
    expect(a.server.subscriptionReads, reads + 1);
    await a.close();
  });

  test('a register clock running ahead: an offline sale does not look like a clock set back', () async {
    final [a] = await cluster(1);
    final storeId = a.sync.status.storeId!;
    a.server.setSubscription(storeId, _paid());
    // The server is 2 h behind the register clock (the register runs ahead).
    a.server.clockOffset = const Duration(hours: -2);
    await a.sync.syncNow(checkSubscription: true);
    a.server.offline = true;
    final p = await a.product('Чай');
    expect(p.id, isNotEmpty);
    await a.sync.refreshStatus();
    final st = a.sync.status;
    final clock = DateTime.now().toUtc().add(st.clockSkew!);
    expect(st.timeMark!.isAfter(clock.add(const Duration(hours: 1))), isTrue,
        reason: 'the unsynced change carries the raw register time');
    expect(st.clockMark!.isAfter(clock.add(const Duration(minutes: 5))), isFalse, reason: 'server times only');
    final s = SubscriptionState.of(st.subscription,
        storeId: storeId,
        now: subscriptionNow(clock, st.timeMark),
        enforced: true,
        clock: clock,
        timeMark: st.clockMark);
    expect(s.licence, isNull);
    expect(s.sellingAllowed, isTrue);
    await a.close();
  });

  test('prod build: an unconfirmed store refuses a sale with the reason but may write off; blocked, it may not; confirmed, it sells',
      () async {
    final [a] = await cluster(1);
    final storeId = a.sync.status.storeId!;
    final p = await a.product('Чай', qty: 5);
    void install() {
      final st = a.sync.status;
      SubscriptionGate.install(
          a.db, SubscriptionGate(st.subscription, storeId: st.storeId, enforced: true, connected: st.storeId != null));
    }

    install();
    expect(SubscriptionGate.of(a.db)!.state.licence, LicenceIssue.pending);
    await expectLater(
      a.sell(p.id, 1),
      throwsA(isA<AccessDeniedException>()
          .having((e) => e.code, 'code', ErrorCodes.posBlockedSubscription)
          .having((e) => e.message, 'message', 'Продажи остановлены: магазин ожидает подтверждения владельцем DreamPOS.')),
    );
    // Waiting for the first confirmation: the back office is open.
    await a.stock.writeOff(productId: p.id, qty: 1, reason: 'Брак', userId: a.userId);
    a.server.blockStore(storeId);
    await expectLater(a.sync.syncNow(checkSubscription: true), throwsA(isA<SyncException>()));
    await a.sync.refreshStatus();
    install();
    await expectLater(
      a.stock.writeOff(productId: p.id, qty: 1, reason: 'Брак', userId: a.userId),
      throwsA(isA<AccessDeniedException>()
          .having((e) => e.code, 'code', ErrorCodes.subscriptionReadonly)
          .having((e) => e.message, 'message', contains('заблокирован'))),
    );
    a.server.blockStore(storeId, blocked: false);

    a.server.setSubscription(storeId, _paid());
    await a.sync.syncNow(checkSubscription: true);
    install();
    await a.sell(p.id, 1);
    SubscriptionGate.install(a.db, null);
    await a.close();
  });
}
