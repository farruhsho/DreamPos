// The platform owner's control of stores (owner decisions of 2026-12-04),
// prod builds only: a store sells only connected to DreamPOS, confirmed by
// the platform owner (a subscription document), checked within three days
// and with its clock not set back; a block stops selling at once; an ended
// term after its grace days. Dev / test builds keep the old rules. Also the
// cache with the store's block, the data-layer gate and the console's
// confirmation.
import 'package:dreampos/core/platform/subscription.dart';
import 'package:dreampos/features/platform/platform_approve.dart';
import 'package:flutter_test/flutter_test.dart';

final _now = DateTime.utc(2026, 12, 5, 12);

CachedSubscription _cache({
  String storeId = 'st',
  StoreSubscription? sub = const StoreSubscription(tariff: Tariff.business),
  Duration age = const Duration(minutes: 10),
  bool blocked = false,
  String? reason,
}) =>
    CachedSubscription(
      storeId: storeId,
      subscription: sub,
      fetchedAt: _now.subtract(age),
      blocked: blocked,
      blockedReason: reason,
    );

SubscriptionState _of(CachedSubscription? cache,
        {String? storeId = 'st', bool connected = true, DateTime? clock, DateTime? timeMark, bool enforced = true}) =>
    SubscriptionState.of(cache,
        storeId: storeId, now: _now, enforced: enforced, connected: connected, clock: clock ?? _now, timeMark: timeMark);

void main() {
  group('dev and test builds: unchanged', () {
    test('no store, no cache, a store without a document: «Пилот», everything allowed', () {
      for (final s in [
        SubscriptionState.of(null, storeId: null, now: _now),
        _of(null, enforced: false),
        _of(_cache(sub: null), enforced: false),
        _of(_cache(blocked: true), enforced: false),
      ]) {
        expect(s.licence, isNull);
        expect(s.sellingAllowed, isTrue);
        expect(s.readOnly, isFalse);
      }
    });
  });

  group('prod builds', () {
    test('a store never connected to DreamPOS does not sell, but may set up its catalog', () {
      final s = SubscriptionState.notConnected;
      expect(s.licence, LicenceIssue.notConnected);
      expect(s.sellingAllowed, isFalse);
      expect(s.readOnly, isFalse, reason: 'products, prices and receipts before the confirmation');
      expect(_of(null, storeId: null).licence, LicenceIssue.notConnected);
    });

    test('disconnected («Отключить»): the cached confirmation does not keep it selling', () {
      final s = _of(_cache(), connected: false);
      expect(s.licence, LicenceIssue.notConnected);
      expect(s.sellingAllowed, isFalse);
    });

    test('connected but not checked yet (no cache, or the cache of another store)', () {
      expect(_of(null).licence, LicenceIssue.unchecked);
      expect(_of(_cache(storeId: 'other')).licence, LicenceIssue.unchecked);
      expect(_of(null).sellingAllowed, isFalse);
    });

    test('checked, no subscription document: waiting for the platform owner; the catalog may be set up', () {
      final s = _of(_cache(sub: null));
      expect(s.licence, LicenceIssue.pending);
      expect(s.sellingAllowed, isFalse);
      expect(s.readOnly, isFalse);
      expect(_of(null).readOnly, isFalse, reason: 'not checked yet: the same');
      expect(_of(_cache(blocked: true)).readOnly, isTrue, reason: 'a blocked store is read-only');
      expect(_of(_cache(age: const Duration(days: 4))).readOnly, isTrue, reason: 'three days without a check: read-only');
    });

    test('blocked: stops at once, with its reason, also disconnected or with a paid term', () {
      final paid = StoreSubscription(tariff: Tariff.business, paidUntil: _now.add(const Duration(days: 300)));
      for (final s in [
        _of(_cache(sub: paid, blocked: true, reason: 'Не оплачено')),
        _of(_cache(sub: paid, blocked: true, reason: 'Не оплачено'), connected: false),
      ]) {
        expect(s.licence, LicenceIssue.blocked);
        expect(s.status, SubStatus.blocked);
        expect(s.blockedReason, 'Не оплачено');
        expect(s.sellingAllowed, isFalse);
      }
    });

    test('three days without a check: stops; from two days a warning with the days left', () {
      final sub = StoreSubscription(tariff: Tariff.business, paidUntil: _now.add(const Duration(days: 30)));
      expect(_of(_cache(sub: sub, age: const Duration(days: 2))).offlineDaysLeft, isNull, reason: 'not yet');
      final warn = _of(_cache(sub: sub, age: const Duration(days: 2, hours: 1)));
      expect(warn.licence, isNull);
      expect(warn.sellingAllowed, isTrue);
      expect(warn.offlineDaysLeft, 1);
      final last = _of(_cache(sub: sub, age: const Duration(days: 3)));
      expect(last.licence, isNull, reason: 'exactly three days still sells');
      final off = _of(_cache(sub: sub, age: const Duration(days: 3, minutes: 1)));
      expect(off.licence, LicenceIssue.offline);
      expect(off.sellingAllowed, isFalse);
      expect(off.offlineDaysLeft, isNull, reason: 'stopped: no countdown');
      expect(off.staleDays, isNull, reason: 'prod builds use the offline limit, not the 7-day reminder');
    });

    test('the clock set back more than an hour below the time mark: stops until an online check', () {
      final mark = _now;
      expect(_of(_cache(), clock: mark.subtract(const Duration(minutes: 59)), timeMark: mark).licence, isNull);
      final back = _of(_cache(), clock: mark.subtract(const Duration(hours: 2)), timeMark: mark);
      expect(back.licence, LicenceIssue.clockBack);
      expect(back.sellingAllowed, isFalse);
    });

    test('confirmed: a trial or a paid term sells; after the grace days of an ended term it stops', () {
      final trial = StoreSubscription(tariff: Tariff.business, trialUntil: _now.add(const Duration(days: 5)), sellWhenExpired: false);
      expect(_of(_cache(sub: trial)).sellingAllowed, isTrue);
      final grace = StoreSubscription(
          tariff: Tariff.business, paidUntil: _now.subtract(const Duration(days: 2)), graceDays: 3, sellWhenExpired: false);
      final g = _of(_cache(sub: grace));
      expect(g.status, SubStatus.grace);
      expect(g.sellingAllowed, isTrue, reason: 'a banner during the grace days');
      final ended = grace.copyWith(paidUntil: _now.subtract(const Duration(days: 4)));
      final e = _of(_cache(sub: ended));
      expect(e.licence, isNull);
      expect(e.status, SubStatus.expired);
      expect(e.sellingAllowed, isFalse);
      expect(e.readOnly, isTrue);
      final allowed = ended.copyWith(sellWhenExpired: true);
      expect(_of(_cache(sub: allowed)).sellingAllowed, isTrue, reason: 'the owner may let one store sell after the end');
      expect(_of(_cache(sub: StoreSubscription.pilot)).sellingAllowed, isTrue, reason: 'the confirmed free pilot');
    });
  });

  test('the cache keeps the block and its reason; an old cache reads as not blocked', () {
    final c = _cache(blocked: true, reason: 'Долг за ноябрь');
    final d = CachedSubscription.decode(c.encode())!;
    expect(d.blocked, isTrue);
    expect(d.blockedReason, 'Долг за ноябрь');
    expect(d.storeId, 'st');
    final old = CachedSubscription.decode('{"v":1,"storeId":"st","doc":null,"fetchedAt":"${_now.toIso8601String()}"}')!;
    expect(old.blocked, isFalse);
    expect(old.subscription, isNull);
  });

  group('the data-layer gate', () {
    SubscriptionGate gate(CachedSubscription? cache, {bool connected = true}) => SubscriptionGate(cache,
        storeId: cache?.storeId, clock: () => _now, enforced: true, connected: connected);

    test('a prod build refuses selling without a confirmed, checked store; new documents only when blocked/offline', () {
      for (final g in [gate(null), gate(_cache(sub: null)), gate(_cache(), connected: false)]) {
        expect(g.refusal('pos.sell'), SubscriptionGate.codeSelling);
        expect(g.refusal('stock.receive'), isNull, reason: 'waiting for the first confirmation: setup is open');
        expect(g.refusal('catalog.price.edit'), isNull);
      }
      for (final g in [gate(_cache(blocked: true)), gate(_cache(age: const Duration(days: 4)))]) {
        expect(g.refusal('stock.receive'), SubscriptionGate.codeReadOnly);
        expect(g.refusal('pos.sell'), SubscriptionGate.codeSelling);
      }
      for (final g in [gate(null), gate(_cache(sub: null)), gate(_cache(blocked: true)), gate(_cache(), connected: false)]) {
        expect(g.refusal('pos.sell'), SubscriptionGate.codeSelling);
        expect(g.refusal('pos.sell.debt'), SubscriptionGate.codeSelling);
        expect(g.refusal('pos.return'), isNull, reason: 'returns stay');
        expect(g.refusal('shift.close'), isNull, reason: 'closing the shift stays');
        expect(g.refusal('pos.sell', openReceiptMaySell: true), isNull, reason: 'never over an open receipt');
      }
      final ok = gate(_cache(sub: StoreSubscription(tariff: Tariff.business, paidUntil: _now.add(const Duration(days: 9)))));
      expect(ok.refusal('pos.sell'), isNull);
      expect(ok.refusal('stock.receive'), isNull);
    });

    test('an open receipt may be paid, but it never lets gift cards be sold', () {
      final stopped = gate(_cache(sub: null));
      expect(stopped.refusal('pos.sell', openReceiptMaySell: true), isNull);
      expect(stopped.refusal('pos.sell.debt', openReceiptMaySell: true), isNull);
      expect(stopped.refusal('gift_cards.sell', openReceiptMaySell: true), SubscriptionGate.codeSelling);
      final ended = StoreSubscription(
          tariff: Tariff.business, paidUntil: _now.subtract(const Duration(days: 30)), graceDays: 3, sellWhenExpired: false);
      final expired = gate(_cache(sub: ended));
      expect(expired.refusal('pos.sell', openReceiptMaySell: true), isNull);
      expect(expired.refusal('gift_cards.sell', openReceiptMaySell: true), SubscriptionGate.codeSelling);
    });

    test('small set-backs repeated while the app runs still add up to «clock set back»', () {
      final watch = _WoundStopwatch();
      SubscriptionGate.newStopwatch = () => watch;
      addTearDown(() => SubscriptionGate.newStopwatch = Stopwatch.new);
      var t = _now;
      final g = SubscriptionGate(_cache(), storeId: 'st', clock: () => t, enforced: true);
      expect(g.refusal('pos.sell'), isNull);
      // Every 50 minutes the clock is set back by 50 minutes: the wall clock
      // stands still while real time goes on.
      watch.wind(const Duration(minutes: 50));
      expect(g.state.licence, isNull, reason: 'under an hour so far');
      watch.wind(const Duration(minutes: 50));
      expect(g.state.licence, LicenceIssue.clockBack, reason: 'two set-backs: 100 minutes behind');
      expect(g.refusal('pos.sell'), SubscriptionGate.codeSelling);
    });

    test('a clock running ahead is not «set back»: only server times are the reference', () {
      // The register clock is 2 h ahead (skew −2 h); unsynced changes carry
      // its raw time in the floor, the server-time mark does not.
      final real = _now;
      final g = SubscriptionGate(_cache(),
          storeId: 'st',
          clock: () => real.add(const Duration(hours: 2)),
          clockOffset: const Duration(hours: -2),
          timeFloor: real.add(const Duration(hours: 2)),
          clockMark: real.subtract(const Duration(minutes: 1)),
          enforced: true);
      expect(g.state.licence, isNull);
      expect(g.refusal('pos.sell'), isNull);
      final s = SubscriptionState.of(_cache(),
          storeId: 'st',
          now: real.add(const Duration(hours: 2)),
          enforced: true,
          clock: real,
          timeMark: real.subtract(const Duration(minutes: 1)));
      expect(s.licence, isNull);
    });

    test('a clock set back while the app runs stops selling', () {
      var t = _now;
      final g = SubscriptionGate(_cache(), storeId: 'st', clock: () => t, enforced: true);
      expect(g.refusal('pos.sell'), isNull);
      t = _now.subtract(const Duration(days: 2));
      expect(g.state.licence, LicenceIssue.clockBack);
      expect(g.refusal('pos.sell'), SubscriptionGate.codeSelling);
    });
  });

  group('the console confirms a store', () {
    final now = DateTime.utc(2026, 1, 31, 9);

    test('a trial of the days the owner chose, a paid term, or the free pilot; selling stops after the end', () {
      final trial = const PlatformApproval(term: PlatformApprovalTerm.trial, tariff: Tariff.start, amount: 30).subscription(now);
      expect(trial.tariff, Tariff.start);
      expect(trial.trialUntil, now.add(const Duration(days: 30)));
      expect(trial.paidUntil, isNull);
      expect(trial.sellWhenExpired, isFalse);
      final paid = const PlatformApproval(term: PlatformApprovalTerm.paid, tariff: Tariff.business, amount: 1).subscription(now);
      expect(paid.paidUntil, DateTime.utc(2026, 2, 28, 9), reason: 'calendar months');
      expect(paid.sellWhenExpired, isFalse);
      final pilot = const PlatformApproval(term: PlatformApprovalTerm.pilot, tariff: Tariff.business, amount: 0).subscription(now);
      expect(pilot.tariff, Tariff.pilot);
      expect(pilot.statusAt(now), SubStatus.pilot);
    });
  });
}

/// A stopwatch the test winds on.
class _WoundStopwatch implements Stopwatch {
  Duration _elapsed = Duration.zero;
  void wind(Duration d) => _elapsed += d;

  @override
  Duration get elapsed => _elapsed;
  @override
  int get elapsedMicroseconds => _elapsed.inMicroseconds;
  @override
  int get elapsedMilliseconds => _elapsed.inMilliseconds;
  @override
  int get elapsedTicks => _elapsed.inMicroseconds;
  @override
  int get frequency => 1000000;
  @override
  bool get isRunning => true;
  @override
  void reset() => _elapsed = Duration.zero;
  @override
  void start() {}
  @override
  void stop() {}
}
