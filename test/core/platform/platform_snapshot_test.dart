// The console's snapshot (lib/core/platform/platform_snapshot.dart): status
// buckets, health, money by month, the monthly estimate, and the CSV writer
// of «Экспорт» — pure Dart, plus PlatformApi.snapshot() and the operation id
// of changeSubscription against the rules mirror.
import 'package:dreampos/core/csv_writer.dart';
import 'package:dreampos/core/platform/platform_providers.dart';
import 'package:dreampos/modules/m22_data/data/transport.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/platform_fixture.dart';

final _now = DateTime(2026, 12, 5, 14, 30);

PlatformStore _store(String id,
        {String? name, bool blocked = false, DateTime? created, bool hasData = true, String? owner}) =>
    PlatformStore(
      id: id,
      name: name ?? 'Магазин $id',
      environment: StoreEnvironment.production,
      createdAt: created ?? _now.subtract(const Duration(days: 40)),
      createdBy: owner,
      blocked: blocked,
      hasData: hasData,
    );

PlatformPayment _pay(String id, int amount, DateTime paidAt, {int months = 1}) =>
    PlatformPayment(id: id, amount: amount, currency: 'UZS', method: 'Наличные', paidAt: paidAt, months: months);

PlatformDevice _dev(String code, {DateTime? seen, DateTime? created}) => PlatformDevice(
    id: 'dev-$code', code: code, name: 'Касса $code', createdAt: created ?? _now.subtract(const Duration(days: 60)), lastSeenAt: seen);

StoreSubscription _paid(int daysLeft, {Tariff tariff = Tariff.business, Map<String, int> limits = const {}}) =>
    StoreSubscription(tariff: tariff, paidUntil: _now.add(Duration(days: daysLeft)).toUtc(), limits: limits);

void main() {
  group('buckets', () {
    test('every status lands in its tab; a block wins', () {
      final rows = {
        'pending': PlatformStoreRow(store: _store('a'), subscription: null),
        'trial': PlatformStoreRow(
            store: _store('b'), subscription: StoreSubscription(tariff: Tariff.start, trialUntil: _now.add(const Duration(days: 5)))),
        'active': PlatformStoreRow(store: _store('c'), subscription: _paid(30)),
        'pilot': PlatformStoreRow(store: _store('d'), subscription: const StoreSubscription(tariff: Tariff.pilot)),
        'grace': PlatformStoreRow(store: _store('e'), subscription: _paid(-3)),
        'expired': PlatformStoreRow(store: _store('f'), subscription: _paid(-20)),
        'blocked': PlatformStoreRow(store: _store('g', blocked: true), subscription: _paid(30)),
        'blockedPending': PlatformStoreRow(store: _store('h', blocked: true), subscription: null),
      };
      expect(rows['pending']!.bucketAt(_now), StoreBucket.pending);
      expect(rows['trial']!.bucketAt(_now), StoreBucket.trial);
      expect(rows['active']!.bucketAt(_now), StoreBucket.active);
      expect(rows['pilot']!.bucketAt(_now), StoreBucket.pilot);
      expect(rows['grace']!.bucketAt(_now), StoreBucket.grace);
      expect(rows['expired']!.bucketAt(_now), StoreBucket.expired);
      expect(rows['blocked']!.bucketAt(_now), StoreBucket.blocked);
      expect(rows['blockedPending']!.bucketAt(_now), StoreBucket.blocked);

      final snap = PlatformSnapshot(rows: rows.values.toList(), fetchedAt: _now);
      final counts = snap.countsAt(_now);
      expect(counts.values.fold<int>(0, (a, b) => a + b), rows.length);
      expect(counts[StoreBucket.blocked], 2);
      expect(snap.needingPayment(_now).map((r) => r.id), ['e', 'f']);
      expect(rows['grace']!.daysOverdueAt(_now), 3);
      expect(rows['expired']!.daysOverdueAt(_now), 20);
      expect(rows['active']!.daysOverdueAt(_now), isNull);
      expect(rows['blocked']!.daysLeftAt(_now), isNull, reason: 'a blocked store has no running term');
    });

    test('ending soon: active or trial within 7 days, soonest first', () {
      final snap = PlatformSnapshot(fetchedAt: _now, rows: [
        PlatformStoreRow(store: _store('a'), subscription: _paid(6)),
        PlatformStoreRow(store: _store('b'), subscription: _paid(2)),
        PlatformStoreRow(store: _store('c'), subscription: _paid(8)),
        PlatformStoreRow(store: _store('d'), subscription: _paid(-1)),
      ]);
      expect(snap.endingSoon(_now).map((r) => r.id), ['b', 'a']);
    });
  });

  group('health', () {
    test('green, yellow and red with their reasons', () {
      final owner = PlatformProfile(uid: 'u', email: 'o@x.uz', emailVerified: true);
      final ok = PlatformStoreRow(
          store: _store('a'), subscription: _paid(30), owner: owner, devices: [_dev('A', seen: _now.subtract(const Duration(hours: 2)))]);
      expect(ok.healthAt(_now).level, StoreHealthLevel.ok);

      final silent = PlatformStoreRow(
          store: _store('b'), subscription: _paid(30), owner: owner, devices: [_dev('A', seen: _now.subtract(const Duration(days: 4)))]);
      expect(silent.healthAt(_now).level, StoreHealthLevel.warn);
      expect(silent.healthAt(_now).reasons, [StoreHealthReason.noUpload]);

      final over = PlatformStoreRow(
          store: _store('c'),
          subscription: _paid(30, tariff: Tariff.start),
          owner: owner,
          devices: [_dev('A', seen: _now), _dev('B', seen: _now)]);
      expect(over.healthAt(_now).reasons, contains(StoreHealthReason.tillsOverLimit));
      // An old register outside the 30-day window does not count.
      final oldTill = PlatformStoreRow(
          store: _store('c2'),
          subscription: _paid(30, tariff: Tariff.start),
          owner: owner,
          devices: [_dev('A', seen: _now), _dev('B', seen: _now.subtract(const Duration(days: 45)))]);
      expect(oldTill.healthAt(_now).reasons, isNot(contains(StoreHealthReason.tillsOverLimit)));

      final newPending = PlatformStoreRow(store: _store('d', created: _now.subtract(const Duration(days: 1))), subscription: null);
      expect(newPending.healthAt(_now).level, StoreHealthLevel.warn);
      final oldPending = PlatformStoreRow(store: _store('e', created: _now.subtract(const Duration(days: 5))), subscription: null);
      expect(oldPending.healthAt(_now).level, StoreHealthLevel.bad);
      expect(oldPending.healthAt(_now).reasons.first, StoreHealthReason.pendingLong);

      final expired = PlatformStoreRow(
          store: _store('f'),
          subscription: _paid(-30),
          owner: const PlatformProfile(uid: 'v', email: 'n@x.uz'),
          devices: [_dev('A', seen: _now.subtract(const Duration(days: 40)))]);
      final h = expired.healthAt(_now);
      expect(h.level, StoreHealthLevel.bad);
      expect(h.reasons.first, StoreHealthReason.expired);
      expect(h.reasons, contains(StoreHealthReason.ownerUnverified));
      expect(h.reasons, isNot(contains(StoreHealthReason.noUpload)), reason: 'an expired store is not expected to sell');

      final blockedOwner = PlatformStoreRow(
          store: _store('g'), subscription: _paid(30), owner: const PlatformProfile(uid: 'w', email: 'b@x.uz', blocked: true));
      expect(blockedOwner.healthAt(_now).reasons.first, StoreHealthReason.ownerBlocked);
    });
  });

  group('money', () {
    final a = PlatformStoreRow(store: _store('a'), subscription: _paid(20), payments: [
      _pay('a2', 600000, DateTime(2026, 12, 1, 12), months: 3),
      _pay('a1', 200000, DateTime(2026, 11, 1, 12)),
    ]);
    final b = PlatformStoreRow(store: _store('b'), subscription: _paid(-2), payments: [
      _pay('b1', 150000, DateTime(2026, 10, 15, 12)),
    ]);
    final c = PlatformStoreRow(store: _store('c'), subscription: _paid(-40), payments: [
      _pay('c1', 100000, DateTime(2025, 6, 1, 12)),
      _pay('c0', 50000, DateTime(2025, 5, 1, 12), months: 0),
    ]);
    final snap = PlatformSnapshot(rows: [a, b, c], fetchedAt: _now);

    test('every payment, newest first, with its store', () {
      expect(snap.payments.map((p) => p.payment.id), ['a2', 'a1', 'b1', 'c1', 'c0']);
      expect(snap.payments.first.row.id, 'a');
    });

    test('income by month: 12 calendar months, zero months included', () {
      final m = snap.incomeByMonth(now: _now);
      expect(m, hasLength(12));
      expect((m.first.year, m.first.month), (2026, 1));
      expect((m.last.year, m.last.month), (2026, 12));
      expect(m.last.amount('UZS'), 600000);
      expect(m[10].amount('UZS'), 200000);
      expect(m[9].amount('UZS'), 150000);
      expect(m[8].amount('UZS'), 0);
      expect(m.fold<int>(0, (s, x) => s + x.count), 3, reason: 'the 2025 payments are outside the window');
      expect(snap.thisMonth(_now).amount('UZS'), 600000);
      // Across a year boundary.
      final jan = snap.incomeByMonth(now: DateTime(2027, 1, 10), months: 3);
      expect([for (final x in jan) (x.year, x.month)], [(2026, 11), (2026, 12), (2027, 1)]);
    });

    test('monthly estimate from the latest payment that extended the term', () {
      expect(a.monthlyEquivalent, (amount: 200000, currency: 'UZS'));
      expect(c.monthlyEquivalent, (amount: 100000, currency: 'UZS'), reason: 'the payment without months is skipped');
      // Running paid terms only: a (active) and b (grace); c expired.
      expect(snap.monthlyEstimate(_now), {'UZS': 350000});
      expect(snap.estimatedStores(_now), 2);
      expect(snap.payingStores(_now), 2, reason: 'a payment within 90 days');
      expect(snap.paymentsBetween(DateTime(2026, 11, 1), DateTime(2026, 12, 1)).map((p) => p.payment.id), ['a1']);
    });

    test('payments of one day: the one recorded later first, then by id (snapshot and store)', () {
      // The dialog dates every payment at noon: two of one day tie on paidAt.
      final day = DateTime(2026, 12, 3, 12);
      PlatformPayment p(String id, int amount, int months, DateTime recorded) => PlatformPayment(
          id: id, amount: amount, currency: 'UZS', method: 'Перевод', paidAt: day, months: months, createdAt: recorded);
      final early = p('z-early', 300000, 1, DateTime(2026, 12, 3, 9));
      final late = p('a-late', 1800000, 12, DateTime(2026, 12, 3, 17));
      final twinA = p('m-twin-a', 1000, 0, DateTime(2026, 12, 3, 10));
      final twinB = p('m-twin-b', 1000, 0, DateTime(2026, 12, 3, 10));
      final listed = [early, twinB, late, twinA]..sort(platformPaymentsNewestFirst);
      expect(listed.map((x) => x.id), ['a-late', 'm-twin-a', 'm-twin-b', 'z-early']);

      final row = PlatformStoreRow(store: _store('s'), subscription: _paid(300), payments: listed);
      expect(row.lastPayment?.id, 'a-late');
      expect(row.monthlyEquivalent, (amount: 150000, currency: 'UZS'), reason: '1 800 000 ÷ 12, not the earlier 300 000');
      final other = PlatformStoreRow(store: _store('t'), subscription: _paid(30), payments: [
        p('t1', 5000, 0, DateTime(2026, 12, 3, 17)),
      ]);
      final snap = PlatformSnapshot(rows: [other, row], fetchedAt: _now);
      expect(snap.payments.map((x) => x.payment.id), ['a-late', 't1', 'm-twin-a', 'm-twin-b', 'z-early'],
          reason: 'same date and time: by id, then by store');
    });

    test('paying stores: the window of «Оплаты → 90 дней» (local midnight 89 days back)', () {
      final now = DateTime(2026, 12, 5, 10);
      PlatformStoreRow paid(String id, DateTime at) =>
          PlatformStoreRow(store: _store(id), subscription: _paid(30), payments: [_pay('$id-1', 100000, at)]);
      final snap = PlatformSnapshot(fetchedAt: now, rows: [
        // Exactly 90 days ago at noon: before the first day of the window.
        paid('out', DateTime(2026, 9, 6, 12)),
        paid('first-day', DateTime(2026, 9, 7, 12)),
        paid('today', DateTime(2026, 12, 5, 12)),
      ]);
      expect(snap.payingStores(now), 2);
      final from = DateTime(2026, 12, 5 - 89);
      expect(from, DateTime(2026, 9, 7));
      final inTab = {for (final p in snap.paymentsBetween(from, DateTime(9999))) p.row.id};
      expect(inTab, {'first-day', 'today'}, reason: 'every store counted has its payment in the tab');
    });

    test('last upload, active registers, overridden limit', () {
      final r = PlatformStoreRow(
          store: _store('x'),
          subscription: _paid(10, limits: {SubLimit.registers: 5}),
          devices: [_dev('A', seen: DateTime(2026, 12, 4)), _dev('B', seen: DateTime(2026, 12, 5, 9))]);
      expect(r.lastUpload, DateTime(2026, 12, 5, 9));
      expect(r.activeTillsAt(_now), 2);
      expect(r.tillLimit, 5);
      expect(r.tillLimitOverridden, isTrue);
      expect(const PlatformStoreRow(store: PlatformStore(id: 'y', name: '', environment: StoreEnvironment.test), subscription: null)
          .lastUpload, isNull);
    });
  });

  group('csv', () {
    test('separator, quotes, line breaks and formulas are escaped; numbers stay numbers', () {
      final csv = csvTable([
        ['Магазин', 'Сумма', 'Комментарий'],
        ['«Ташкент»; центр', 300000, 'строка\nвторая'],
        ['=HYPERLINK("x")', -5, '+998 90 123'],
        [null, 0, '@user'],
      ]);
      final lines = csv.split('\r\n');
      expect(lines[0], 'Магазин;Сумма;Комментарий');
      expect(lines[1], '"«Ташкент»; центр";300000;"строка\nвторая"', reason: 'a line break stays inside the quotes');
      expect(csv, contains('"\'=HYPERLINK(""x"")";-5;\'+998 90 123'));
      expect(lines.last, ";0;'@user");
      expect(csvBytes('a').take(3), [0xEF, 0xBB, 0xBF], reason: 'BOM for Excel');
    });
  });

  group('api', () {
    test('snapshot: every store with its subscription, owner, registers and payments', () async {
      final w = await seedPlatform();
      final api = platformTestApi(w.emu);
      await api.signIn(email: platformOwnerEmail, password: platformPassword);
      await api.changeSubscription(w.marketId!,
          action: 'create',
          summary: 'Оплачено',
          change: (_) => StoreSubscription(tariff: Tariff.business, paidUntil: DateTime.now().add(const Duration(days: 30))),
          payment: PlatformPaymentDraft(amount: 300000, paidAt: DateTime.now(), method: 'Наличные', months: 1),
          createOnly: true);
      final snap = await api.snapshot(parallel: 2);
      expect(snap.rows, hasLength(3));
      expect(snap.rows.map((r) => r.name), ['Магазин «Самарканд»', 'Магазин «Ташкент Маркет»', 'Тестовый магазин Азизы']);
      final market = snap.row(w.marketId!)!;
      expect(market.subscription?.tariff, Tariff.business);
      expect(market.devices.map((d) => d.code), ['A', 'B']);
      expect(market.payments.single.amount, 300000);
      expect(market.owner?.email, platformClientEmail);
      expect(market.bucketAt(DateTime.now()), StoreBucket.active);
      expect(snap.row(w.blockedStoreId!)!.bucketAt(DateTime.now()), StoreBucket.blocked);
      expect(snap.row(w.testStoreId!)!.bucketAt(DateTime.now()), StoreBucket.pending);
      // Metadata only: the change log is never read.
      expect(w.emu.requests.where((r) => r.url.path.contains('/changes')), isEmpty);
    });

    test('a retried operation (same id) never records the payment or the extension twice', () async {
      final w = await seedPlatform();
      final api = platformTestApi(w.emu);
      await api.signIn(email: platformOwnerEmail, password: platformPassword);
      final id = w.marketId!;
      await api.changeSubscription(id,
          action: 'create',
          summary: 'Подтверждён',
          change: (_) => StoreSubscription(tariff: Tariff.start, paidUntil: DateTime.utc(2027, 1, 1)),
          createOnly: true);
      final op = newPlatformOpId();
      Future<StoreSubscription> pay() => api.changeSubscription(id,
          action: 'payment',
          summary: 'Оплата',
          change: (c) => c.copyWith(paidUntil: addMonths(c.paidUntil!, 1)),
          payment: PlatformPaymentDraft(amount: 100000, paidAt: DateTime.now(), method: 'Перевод', months: 1),
          opId: op);
      final first = await pay();
      final again = await pay();
      expect(first.paidUntil, DateTime.utc(2027, 2, 1));
      expect(again.paidUntil, DateTime.utc(2027, 2, 1), reason: 'the retry returns what is there');
      expect(w.emu.docIds('stores/$id/payments'), [op]);
      expect(w.emu.fields('stores/$id/subscription/current')['rev'], 2);
      expect(w.emu.docIds('stores/$id/subscriptionLog'), hasLength(2));

      // An extension without payment, retried.
      final ext = newPlatformOpId();
      Future<void> extend() => api.changeSubscription(id,
          action: 'extend', summary: 'Продлено', change: (c) => c.copyWith(paidUntil: addMonths(c.paidUntil!, 2)), opId: ext);
      await extend();
      await extend();
      expect(DateTime.parse(w.emu.fields('stores/$id/subscription/current')['paidUntil']! as String), DateTime.utc(2027, 4, 1));
      expect(w.emu.fields('stores/$id/subscription/current')['rev'], 3);
    });

    test('summaryOf words the history entry from the document read inside the transaction', () async {
      final w = await seedPlatform();
      final api = platformTestApi(w.emu);
      await api.signIn(email: platformOwnerEmail, password: platformPassword);
      final id = w.marketId!;
      await api.changeSubscription(id,
          action: 'create',
          summary: 'Подтверждён',
          change: (_) => StoreSubscription(tariff: Tariff.start, paidUntil: DateTime.utc(2027, 1, 1)),
          createOnly: true);
      // What the console showed: 01.01.2027. Another admin extends meanwhile.
      final seen = (await api.subscription(id))!;
      await api.changeSubscription(id,
          action: 'extend', summary: 'Продлено', change: (c) => c.copyWith(paidUntil: addMonths(c.paidUntil!, 1)));
      StoreSubscription? before;
      final written = await api.changeSubscription(id,
          action: 'extend',
          summaryOf: (cur, next) {
            before = cur;
            return 'Продлено до ${next.paidUntil!.toIso8601String()}';
          },
          change: (c) => c.copyWith(paidUntil: addMonths(c.paidUntil!, 1)));
      expect(seen.paidUntil, DateTime.utc(2027, 1, 1));
      expect(before?.paidUntil, DateTime.utc(2027, 2, 1), reason: 'the fresh document, not what the console saw');
      expect(written.paidUntil, DateTime.utc(2027, 3, 1));
      final log = await api.subscriptionLog(id);
      expect(log.map((e) => e.summary), contains('Продлено до ${DateTime.utc(2027, 3, 1).toIso8601String()}'));
      await expectLater(api.changeSubscription(id, action: 'note', change: (c) => c), throwsA(anything));
    });
  });
}
