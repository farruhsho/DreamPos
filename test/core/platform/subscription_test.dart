// Platform-plus R3: the tariff catalog and the subscription status computed
// from the document's dates (pure Dart). A missing document is «Пилот»;
// blocked > active > trial > grace > expired; the device cache round-trips;
// the gate maps permission keys to the registry codes.
import 'package:dreampos/core/platform/subscription.dart';
import 'package:dreampos/core/registries/error_codes.g.dart';
import 'package:flutter_test/flutter_test.dart';

final _now = DateTime.utc(2026, 12, 1, 12);

StoreSubscription _sub({
  Tariff tariff = Tariff.business,
  DateTime? paid,
  DateTime? trial,
  int grace = 7,
  bool sell = true,
  Map<String, bool> features = const {},
  Map<String, int> limits = const {},
}) =>
    StoreSubscription(
        tariff: tariff,
        paidUntil: paid,
        trialUntil: trial,
        graceDays: grace,
        sellWhenExpired: sell,
        features: features,
        limits: limits);

void main() {
  group('catalog', () {
    test('every tariff names every limit; pilot has everything, unlimited', () {
      for (final t in Tariff.values) {
        expect(tariffCatalog[t], isNotNull, reason: '$t');
        expect(tariffCatalog[t]!.limits.keys.toSet(), SubLimit.all.toSet(), reason: '$t');
      }
      expect(tariffCatalog[Tariff.pilot]!.features, SubFeature.all.toSet());
      expect(StoreSubscription.pilot.limit(SubLimit.registers), isNull);
      expect(tariffCatalog[Tariff.start]!.features, {SubFeature.purchasing});
      expect(tariffCatalog[Tariff.network]!.features, SubFeature.all.toSet());
      expect(SubscriptionState.tariffWith(SubFeature.credit), Tariff.business);
      expect(SubscriptionState.tariffWith(SubFeature.multiStore), Tariff.network);
      expect(SubscriptionState.tariffWith(SubFeature.purchasing), Tariff.start);
    });

    test('per-store overrides win over the tariff', () {
      final s = _sub(tariff: Tariff.start, features: {SubFeature.credit: true, SubFeature.purchasing: false}, limits: {
        SubLimit.registers: 4,
      });
      expect(s.feature(SubFeature.credit), isTrue);
      expect(s.feature(SubFeature.purchasing), isFalse);
      expect(s.feature(SubFeature.warranty), isFalse);
      expect(s.limit(SubLimit.registers), 4);
      expect(s.limit(SubLimit.staff), 3);
    });
  });

  group("«Магазин телефонов» (phone_shop: the platform owner's store switch)", () {
    test("in no tariff, not even the pilot's «everything»: off until switched on", () {
      expect(SubFeature.all, isNot(contains(SubFeature.phoneShop)));
      expect(SubFeature.known, containsAll([...SubFeature.all, SubFeature.phoneShop]));
      for (final t in Tariff.values) {
        expect(tariffCatalog[t]!.features, isNot(contains(SubFeature.phoneShop)), reason: '$t');
        expect(_sub(tariff: t).feature(SubFeature.phoneShop), isFalse, reason: '$t');
      }
      expect(StoreSubscription.pilot.feature(SubFeature.phoneShop), isFalse);
      expect(SubscriptionState.none.feature(SubFeature.phoneShop), isFalse, reason: 'dev/test builds without a document');
      expect(_sub(tariff: Tariff.start, features: {SubFeature.phoneShop: true}).feature(SubFeature.phoneShop), isTrue);
    });

    test('read from the document and the device cache; unknown keys still dropped', () {
      final s = StoreSubscription.fromFields({
        'tariff': 'business',
        'features': {'phone_shop': true, 'credit': false, 'teleport': true},
      })!;
      expect(s.features, {'phone_shop': true, 'credit': false});
      expect(StoreSubscription.fromJson(s.toJson()), s);
      CachedSubscription cache(StoreSubscription s) => CachedSubscription(storeId: 's', subscription: s, fetchedAt: _now);
      for (final enforced in [false, true]) {
        final on = SubscriptionState.of(cache(s), storeId: 's', now: _now, enforced: enforced);
        expect(on.feature(SubFeature.phoneShop), isTrue, reason: 'enforced=$enforced');
        final off = SubscriptionState.of(cache(_sub()), storeId: 's', now: _now, enforced: enforced);
        expect(off.feature(SubFeature.phoneShop), isFalse, reason: 'enforced=$enforced');
      }
    });
  });

  group('status', () {
    test('missing document / pilot tariff: pilot, no days, nothing restricted', () {
      final none = SubscriptionState.of(null, storeId: 's1', now: _now);
      expect(none.status, SubStatus.pilot);
      expect(none.readOnly, isFalse);
      expect(none.sellingAllowed, isTrue);
      final cached = CachedSubscription(storeId: 's1', subscription: null, fetchedAt: _now);
      expect(SubscriptionState.of(cached, storeId: 's1', now: _now).status, SubStatus.pilot);
      expect(_sub(tariff: Tariff.pilot, paid: _now.subtract(const Duration(days: 400))).statusAt(_now), SubStatus.pilot);
      // A cache of another store does not apply.
      final other = CachedSubscription(storeId: 's2', subscription: _sub(paid: _now.subtract(const Duration(days: 90))), fetchedAt: _now);
      expect(SubscriptionState.of(other, storeId: 's1', now: _now).status, SubStatus.pilot);
    });

    test('active → grace → expired at the exact edges; blocked wins', () {
      final paid = _now.add(const Duration(days: 3));
      final s = _sub(paid: paid);
      expect(s.statusAt(_now), SubStatus.active);
      expect(s.daysLeftAt(_now), 3);
      expect(s.statusAt(paid), SubStatus.active, reason: 'the last moment is paid');
      expect(s.statusAt(paid.add(const Duration(seconds: 1))), SubStatus.grace);
      expect(s.daysLeftAt(paid.add(const Duration(seconds: 1))), 7);
      final graceEnd = paid.add(const Duration(days: 7));
      expect(s.statusAt(graceEnd), SubStatus.grace);
      expect(s.statusAt(graceEnd.add(const Duration(seconds: 1))), SubStatus.expired);
      expect(s.daysLeftAt(graceEnd.add(const Duration(days: 1))), isNull);
      expect(s.statusAt(_now, blocked: true), SubStatus.blocked);
      expect(_sub(paid: paid, grace: 0).statusAt(paid.add(const Duration(seconds: 1))), SubStatus.expired);
    });

    test('trial, trial + paid, no term', () {
      final trial = _sub(trial: _now.add(const Duration(days: 14)));
      expect(trial.statusAt(_now), SubStatus.trial);
      expect(trial.daysLeftAt(_now), 14);
      expect(trial.statusAt(_now.add(const Duration(days: 15))), SubStatus.grace);
      expect(trial.statusAt(_now.add(const Duration(days: 22))), SubStatus.expired);
      // Paid wins while paid; the later end counts for the grace period.
      final both = _sub(trial: _now.add(const Duration(days: 20)), paid: _now.add(const Duration(days: 2)));
      expect(both.statusAt(_now), SubStatus.active);
      expect(both.statusAt(_now.add(const Duration(days: 5))), SubStatus.trial);
      expect(both.endsAt, _now.add(const Duration(days: 20)));
      // A tariff without dates is active without a term.
      expect(_sub().statusAt(_now), SubStatus.active);
      expect(_sub().daysLeftAt(_now), isNull);
    });

    test('state: read-only, selling switch, warnings, staleness', () {
      CachedSubscription cache(StoreSubscription s, {DateTime? at}) =>
          CachedSubscription(storeId: 's', subscription: s, fetchedAt: at ?? _now);
      final expired = SubscriptionState.of(cache(_sub(paid: _now.subtract(const Duration(days: 30)))), storeId: 's', now: _now);
      expect(expired.status, SubStatus.expired);
      expect(expired.readOnly, isTrue);
      expect(expired.sellingAllowed, isTrue);
      final noSell = SubscriptionState.of(cache(_sub(paid: _now.subtract(const Duration(days: 30)), sell: false)),
          storeId: 's', now: _now);
      expect(noSell.sellingAllowed, isFalse);
      final grace = SubscriptionState.of(cache(_sub(paid: _now.subtract(const Duration(days: 1)), sell: false)),
          storeId: 's', now: _now);
      expect(grace.readOnly, isFalse);
      expect(grace.sellingAllowed, isTrue, reason: 'only after the grace period');
      final soon = SubscriptionState.of(cache(_sub(paid: _now.add(const Duration(days: 7)))), storeId: 's', now: _now);
      expect(soon.endingSoon, isTrue);
      final later = SubscriptionState.of(cache(_sub(paid: _now.add(const Duration(days: 8)))), storeId: 's', now: _now);
      expect(later.endingSoon, isFalse);
      final stale = SubscriptionState.of(cache(_sub(paid: _now.add(const Duration(days: 60))), at: _now.subtract(const Duration(days: 9))),
          storeId: 's', now: _now);
      expect(stale.staleDays, 9);
      expect(stale.status, SubStatus.active, reason: 'offline never restricts by itself');
      expect(later.staleDays, isNull);
    });

    test('addMonths clamps the day and keeps the time', () {
      expect(addMonths(DateTime.utc(2027, 1, 31, 10), 1), DateTime.utc(2027, 2, 28, 10));
      expect(addMonths(DateTime.utc(2028, 1, 31), 1), DateTime.utc(2028, 2, 29));
      expect(addMonths(DateTime.utc(2026, 12, 15), 1), DateTime.utc(2027, 1, 15));
      expect(addMonths(DateTime.utc(2026, 5, 1), 12), DateTime.utc(2027, 5, 1));
    });
  });

  group('document and cache', () {
    test('tolerant parsing: unknown keys / values ignored, unknown tariff reads as Старт', () {
      final s = StoreSubscription.fromFields({
        'tariff': 'gold',
        'paidUntil': '2027-01-01T00:00:00.000Z',
        'graceDays': 99,
        'features': {'credit': 'yes', 'warranty': true, 'teleport': true},
        'limits': {'staff': 5, 'registers': -1, 'other': 3},
        'rev': 4,
        'extra': 1,
      })!;
      expect(s.tariff, Tariff.start);
      expect(s.paidUntil, DateTime.utc(2027));
      expect(s.graceDays, maxGraceDays);
      expect(s.features, {'warranty': true});
      expect(s.limits, {'staff': 5});
      expect(s.rev, 4);
      expect(s.sellWhenExpired, isTrue);
      expect(StoreSubscription.fromFields('x'), isNull);
    });

    test('the cache round-trips; garbage reads as none', () {
      final s = _sub(paid: DateTime.utc(2027, 3, 1), trial: DateTime.utc(2026, 12, 20), sell: false,
          features: {SubFeature.credit: true}, limits: {SubLimit.staff: 9});
      final c = CachedSubscription(storeId: 'st', subscription: s, fetchedAt: _now);
      final back = CachedSubscription.decode(c.encode())!;
      expect(back.storeId, 'st');
      expect(back.subscription, s);
      expect(back.fetchedAt, _now);
      final none = CachedSubscription.decode(CachedSubscription(storeId: 'st', subscription: null, fetchedAt: _now).encode())!;
      expect(none.subscription, isNull);
      expect(CachedSubscription.decode('{oops'), isNull);
      expect(CachedSubscription.decode(null), isNull);
      expect(CachedSubscription.decode('{"storeId": 1}'), isNull);
    });
  });

  group('gate', () {
    SubscriptionGate gate(StoreSubscription? s) => SubscriptionGate(
        CachedSubscription(storeId: 's', subscription: s, fetchedAt: _now),
        storeId: 's',
        clock: () => _now);

    test('codes are registry error keys', () {
      expect(SubscriptionGate.codeReadOnly, ErrorCodes.subscriptionReadonly);
      expect(SubscriptionGate.codeSelling, ErrorCodes.posBlockedSubscription);
      expect(SubscriptionGate.codeFeature, ErrorCodes.moduleNotInPlan);
    });

    test('pilot / none lets everything through', () {
      for (final g in [gate(null), gate(StoreSubscription.pilot)]) {
        for (final k in [...SubscriptionGate.readOnlyKeys, ...SubscriptionGate.sellKeys]) {
          expect(g.refusal(k), isNull, reason: k);
        }
      }
    });

    test('expired: documents refused, selling by the switch, returns always', () {
      final old = _now.subtract(const Duration(days: 60));
      final g = gate(_sub(paid: old));
      expect(g.refusal('stock.writeoff'), ErrorCodes.subscriptionReadonly);
      expect(g.refusal('stock.receive'), ErrorCodes.subscriptionReadonly);
      expect(g.refusal('pos.sell'), isNull);
      expect(g.refusal('pos.return.receipt'), isNull);
      final off = gate(_sub(paid: old, sell: false));
      expect(off.refusal('pos.sell'), ErrorCodes.posBlockedSubscription);
      expect(off.refusal('pos.return.receipt'), isNull);
      expect(off.refusal('debts.payment.accept'), isNull, reason: 'collecting debts stays possible');
    });

    test('features outside the tariff', () {
      final g = gate(_sub(tariff: Tariff.start, paid: _now.add(const Duration(days: 30))));
      expect(g.refusal('pos.sell.debt'), ErrorCodes.moduleNotInPlan);
      expect(g.refusal('loyalty.bonus.adjust'), ErrorCodes.moduleNotInPlan);
      expect(g.refusal('stock.writeoff'), isNull);
      expect(SubscriptionGate.featureOf('pos.sell.debt'), SubFeature.credit);
      expect(gate(_sub(paid: _now.add(const Duration(days: 30)))).refusal('pos.sell.debt'), isNull);
    });

    test('clock offset: a register clock set back does not extend the term', () {
      final paid = _now.subtract(const Duration(days: 10));
      final g = SubscriptionGate(CachedSubscription(storeId: 's', subscription: _sub(paid: paid), fetchedAt: _now),
          storeId: 's', clock: () => _now.subtract(const Duration(days: 20)), clockOffset: const Duration(days: 20));
      expect(g.state.status, SubStatus.expired);
    });
  });

  group('fixes after review', () {
    CachedSubscription cache(StoreSubscription s) => CachedSubscription(storeId: 's', subscription: s, fetchedAt: _now);

    test('a clock set back below the time mark does not bring an expired subscription back', () {
      // Paid until 10 days ago: expired 3 days ago (7 days grace).
      final c = cache(_sub(paid: _now.subtract(const Duration(days: 10))));
      final rolledBack = _now.subtract(const Duration(days: 20));
      final noFloor = SubscriptionGate(c, storeId: 's', clock: () => rolledBack);
      expect(noFloor.state.status, SubStatus.active, reason: 'the bare clock would say active');
      final g = SubscriptionGate(c, storeId: 's', clock: () => rolledBack, timeFloor: _now);
      expect(g.state.status, SubStatus.expired);
      expect(g.refusal('stock.receive'), ErrorCodes.subscriptionReadonly);
      expect(subscriptionNow(rolledBack, _now), _now);
      expect(subscriptionNow(_now, rolledBack), _now);
      expect(subscriptionNow(_now, null), _now);
    });

    test('the gate never hands out an earlier time, also across reinstalls', () {
      final db = Object();
      final c = cache(_sub(paid: _now.subtract(const Duration(days: 10))));
      var t = _now;
      SubscriptionGate.install(db, SubscriptionGate(c, storeId: 's', clock: () => t));
      expect(SubscriptionGate.of(db)!.state.status, SubStatus.expired);
      t = _now.subtract(const Duration(days: 20)); // set back while running
      expect(SubscriptionGate.of(db)!.state.status, SubStatus.expired);
      SubscriptionGate.install(db, SubscriptionGate(c, storeId: 's', clock: () => t));
      expect(SubscriptionGate.of(db)!.state.status, SubStatus.expired, reason: 'the high-water mark carries over');
      SubscriptionGate.install(db, null);
    });

    test('a receipt opened while selling was allowed can be paid after the expiry; a new one cannot', () {
      final db = Object();
      final active = cache(_sub(paid: _now.add(const Duration(days: 1)), sell: false));
      final expired = cache(_sub(paid: _now.subtract(const Duration(days: 30)), sell: false));
      SubscriptionGate.install(db, SubscriptionGate(active, storeId: 's', clock: () => _now));
      SubscriptionGate.noteReceipt(db, open: true); // first line added
      // The sync delivers the expired state mid-receipt.
      SubscriptionGate.install(db, SubscriptionGate(expired, storeId: 's', clock: () => _now));
      expect(SubscriptionGate.check(db, 'pos.sell'), isNull, reason: 'the open receipt is paid');
      expect(SubscriptionGate.check(db, 'stock.receive'), ErrorCodes.subscriptionReadonly);
      SubscriptionGate.noteReceipt(db, open: false); // paid: the cart is empty
      SubscriptionGate.noteReceipt(db, open: true); // a new receipt
      expect(SubscriptionGate.check(db, 'pos.sell'), ErrorCodes.posBlockedSubscription);
      SubscriptionGate.noteReceipt(db, open: false);
      SubscriptionGate.install(db, null);
    });

    test('an open receipt does not lift a feature outside the tariff', () {
      final db = Object();
      SubscriptionGate.install(
          db,
          SubscriptionGate(cache(_sub(tariff: Tariff.start, paid: _now.add(const Duration(days: 9)))),
              storeId: 's', clock: () => _now));
      SubscriptionGate.noteReceipt(db, open: true);
      expect(SubscriptionGate.check(db, 'pos.sell.debt'), ErrorCodes.moduleNotInPlan);
      expect(SubscriptionGate.check(db, 'pos.sell'), isNull);
      SubscriptionGate.noteReceipt(db, open: false);
      SubscriptionGate.install(db, null);
    });

    test('a feature switched off for this store although the tariff has it', () {
      final s = SubscriptionState.of(
          cache(_sub(tariff: Tariff.network, paid: _now.add(const Duration(days: 9)), features: {SubFeature.crmLoyalty: false})),
          storeId: 's',
          now: _now);
      expect(s.feature(SubFeature.crmLoyalty), isFalse);
      expect(s.disabledForStore(SubFeature.crmLoyalty), isTrue);
      final start = SubscriptionState.of(cache(_sub(tariff: Tariff.start, paid: _now.add(const Duration(days: 9)))),
          storeId: 's', now: _now);
      expect(start.disabledForStore(SubFeature.crmLoyalty), isFalse, reason: 'not in the tariff at all');
    });
  });
}
