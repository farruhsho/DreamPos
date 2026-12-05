// The console's picture of the whole platform: every store with its
// subscription, its owner's account, its registers and its payments, read
// in one go by [PlatformApi.snapshot] and kept with the time it was read
// («данные на 14:32»). Every list, count, money figure and export of the
// console is computed from it here, in pure Dart (unit-tested without a
// widget). Metadata only: the console never reads a store's sales.
//
// Honest limits (docs/PLATFORM_OWNER.md «Консоль»):
//  * «Последняя выгрузка» is the latest `devices.lastSeenAt`: written by a
//    register only when it sends new changes, with its own clock. An idle
//    register that is online leaves no trace.
//  * Prices are not stored, so there is no MRR: money figures come from the
//    payments the platform admins recorded by hand.
import 'platform_models.dart';

/// Where a store stands for the platform owner (the console's status tabs).
/// Order = the order of the tabs.
enum StoreBucket {
  /// No subscription document yet: its registers do not sell until a
  /// platform admin confirms it («Ожидает подтверждения»).
  pending,
  trial,
  active,

  /// The free pilot tariff: everything on, no term.
  pilot,

  /// The term ended, the grace days run: still selling, payment overdue.
  grace,

  /// Grace days over: no new receipts unless `sellWhenExpired`.
  expired,

  /// Blocked by a platform admin (wins over everything else).
  blocked,
}

/// Colour of a store's health dot.
enum StoreHealthLevel { ok, warn, bad }

/// Why a store is not green, most serious first.
enum StoreHealthReason {
  blocked,
  expired,
  ownerBlocked,

  /// Waiting for confirmation longer than [PlatformStoreRow.pendingTooLong].
  pendingLong,
  grace,
  pending,
  endingSoon,

  /// No upload for longer than [PlatformStoreRow.uploadTooOld] on a store
  /// that sells (registered registers, a running term).
  noUpload,

  /// More registers active in 30 days than the tariff allows.
  tillsOverLimit,
  ownerUnverified,
}

class StoreHealth {
  const StoreHealth(this.level, this.reasons);
  final StoreHealthLevel level;

  /// Most serious first; empty when [level] is ok.
  final List<StoreHealthReason> reasons;

  static const ok = StoreHealth(StoreHealthLevel.ok, []);
}

/// A store with everything the console knows about it.
class PlatformStoreRow {
  const PlatformStoreRow({
    required this.store,
    required this.subscription,
    this.owner,
    this.devices = const [],
    this.payments = const [],
  });

  final PlatformStore store;

  /// Null: no document (the store waits for confirmation).
  final StoreSubscription? subscription;

  /// The owner account's profile (`stores.createdBy`); null when it never
  /// wrote one.
  final PlatformProfile? owner;
  final List<PlatformDevice> devices;

  /// Newest first.
  final List<PlatformPayment> payments;

  /// Confirmation older than this is «red».
  static const pendingTooLong = Duration(days: 3);

  /// A register that sold sends changes every 30 s; none for this long on a
  /// store that sells is worth a look (the 3-day offline limit of the
  /// registers is the same length).
  static const uploadTooOld = Duration(days: 3);

  /// «Активные кассы»: a register seen within this window (the registers'
  /// own tariff-limit rule, firebase_transport.dart).
  static const activeTillWindow = Duration(days: 30);

  String get id => store.id;
  String get name => store.name;
  bool get pending => subscription == null && !store.blocked;

  StoreBucket bucketAt(DateTime now) {
    if (store.blocked) return StoreBucket.blocked;
    final s = subscription;
    if (s == null) return StoreBucket.pending;
    return switch (s.statusAt(now)) {
      SubStatus.pilot => StoreBucket.pilot,
      SubStatus.trial => StoreBucket.trial,
      SubStatus.active => StoreBucket.active,
      SubStatus.grace => StoreBucket.grace,
      SubStatus.expired => StoreBucket.expired,
      SubStatus.blocked => StoreBucket.blocked,
    };
  }

  /// Whole days left of the running term (trial / paid / grace), else null.
  int? daysLeftAt(DateTime now) => store.blocked ? null : subscription?.daysLeftAt(now);

  /// Whole days since the term ended (grace and expired stores: «день 16
  /// просрочки»), else null.
  int? daysOverdueAt(DateTime now) {
    final end = subscription?.endsAt;
    if (end == null || !needsPaymentAt(now)) return null;
    final d = now.toUtc().difference(end.toUtc());
    return d.isNegative ? 0 : d.inDays;
  }

  /// Grace or expired: the platform owner is waiting for money.
  bool needsPaymentAt(DateTime now) {
    final b = bucketAt(now);
    return b == StoreBucket.grace || b == StoreBucket.expired;
  }

  /// Trial or paid term ending within [SubscriptionState.warnDays] days.
  bool endingSoonAt(DateTime now) {
    final b = bucketAt(now);
    if (b != StoreBucket.active && b != StoreBucket.trial) return false;
    final d = daysLeftAt(now);
    return d != null && d <= SubscriptionState.warnDays;
  }

  /// Latest upload of any register (its own clock), null when none.
  DateTime? get lastUpload {
    DateTime? out;
    for (final d in devices) {
      final t = d.lastSeenAt;
      if (t != null && (out == null || t.isAfter(out))) out = t;
    }
    return out;
  }

  /// Registers seen (else registered) within [activeTillWindow].
  int activeTillsAt(DateTime now) {
    final from = now.subtract(activeTillWindow);
    return devices.where((d) {
      final t = d.lastSeenAt ?? d.createdAt;
      return t != null && t.isAfter(from);
    }).length;
  }

  /// The registers limit (null = unlimited or not confirmed yet).
  int? get tillLimit => subscription?.limit(SubLimit.registers);

  /// The limit was changed for this store.
  bool get tillLimitOverridden => subscription?.limits.containsKey(SubLimit.registers) ?? false;

  PlatformPayment? get lastPayment => payments.isEmpty ? null : payments.first;

  /// Amount per month of the latest payment that extended the term
  /// (amount ÷ months), in its currency; null when none did.
  ({int amount, String currency})? get monthlyEquivalent {
    for (final p in payments) {
      if (p.months > 0) return (amount: (p.amount / p.months).round(), currency: p.currency);
    }
    return null;
  }

  StoreHealth healthAt(DateTime now) {
    final bad = <StoreHealthReason>[];
    final warn = <StoreHealthReason>[];
    final bucket = bucketAt(now);
    if (bucket == StoreBucket.blocked) bad.add(StoreHealthReason.blocked);
    if (bucket == StoreBucket.expired) bad.add(StoreHealthReason.expired);
    if (owner?.blocked == true) bad.add(StoreHealthReason.ownerBlocked);
    if (bucket == StoreBucket.pending) {
      final created = store.createdAt;
      if (created != null && now.difference(created) > pendingTooLong) {
        bad.add(StoreHealthReason.pendingLong);
      } else {
        warn.add(StoreHealthReason.pending);
      }
    }
    if (bucket == StoreBucket.grace) warn.add(StoreHealthReason.grace);
    if (endingSoonAt(now)) warn.add(StoreHealthReason.endingSoon);
    final selling = bucket == StoreBucket.active ||
        bucket == StoreBucket.trial ||
        bucket == StoreBucket.pilot ||
        bucket == StoreBucket.grace;
    if (selling && devices.isNotEmpty) {
      final last = lastUpload;
      if (last == null || now.difference(last) > uploadTooOld) warn.add(StoreHealthReason.noUpload);
    }
    final limit = tillLimit;
    if (limit != null && activeTillsAt(now) > limit) warn.add(StoreHealthReason.tillsOverLimit);
    if (owner != null && !owner!.emailVerified && !owner!.blocked) warn.add(StoreHealthReason.ownerUnverified);
    if (bad.isNotEmpty) return StoreHealth(StoreHealthLevel.bad, [...bad, ...warn]);
    if (warn.isNotEmpty) return StoreHealth(StoreHealthLevel.warn, warn);
    return StoreHealth.ok;
  }
}

/// Newest first: by the date a payment counts on (paid, else recorded),
/// then by when it was recorded (two payments of one day: the later one
/// first: the dialog dates every payment at noon), then by id (a stable
/// order whatever order the cloud listed them in).
int platformPaymentsNewestFirst(PlatformPayment a, PlatformPayment b) {
  final zero = DateTime.utc(1970);
  final c = (b.paidAt ?? b.createdAt ?? zero).compareTo(a.paidAt ?? a.createdAt ?? zero);
  if (c != 0) return c;
  final r = (b.createdAt ?? zero).compareTo(a.createdAt ?? zero);
  return r != 0 ? r : a.id.compareTo(b.id);
}

/// A payment with the store it was recorded for.
class StorePayment {
  const StorePayment(this.row, this.payment);
  final PlatformStoreRow row;
  final PlatformPayment payment;

  /// The date it counts on: when it was paid (chosen by the admin, may be
  /// back-dated), else when it was recorded.
  DateTime? get at => payment.paidAt ?? payment.createdAt;
}

/// Money of one calendar month (local time) by currency.
class MonthIncome {
  const MonthIncome(this.year, this.month, this.byCurrency, this.count);
  final int year;
  final int month;
  final Map<String, int> byCurrency;

  /// Payments counted.
  final int count;

  int amount(String currency) => byCurrency[currency] ?? 0;
}

/// Everything the console shows, read at [fetchedAt].
class PlatformSnapshot {
  PlatformSnapshot({required List<PlatformStoreRow> rows, required this.fetchedAt})
      : rows = List.unmodifiable(rows);

  /// Sorted by name (case-insensitive), then id.
  final List<PlatformStoreRow> rows;
  final DateTime fetchedAt;

  /// Main currency of the money figures (every payment is UZS today).
  static const currency = 'UZS';

  PlatformStoreRow? row(String storeId) {
    for (final r in rows) {
      if (r.id == storeId) return r;
    }
    return null;
  }

  Map<StoreBucket, int> countsAt(DateTime now) {
    final out = {for (final b in StoreBucket.values) b: 0};
    for (final r in rows) {
      final b = r.bucketAt(now);
      out[b] = out[b]! + 1;
    }
    return out;
  }

  List<PlatformStoreRow> inBucket(StoreBucket b, DateTime now) => [for (final r in rows) if (r.bucketAt(now) == b) r];

  List<PlatformStoreRow> needingPayment(DateTime now) => [for (final r in rows) if (r.needsPaymentAt(now)) r];

  List<PlatformStoreRow> endingSoon(DateTime now) => [for (final r in rows) if (r.endingSoonAt(now)) r]
    ..sort((a, b) => (a.daysLeftAt(now) ?? 0).compareTo(b.daysLeftAt(now) ?? 0));

  /// Every payment of every store, newest first ([platformPaymentsNewestFirst],
  /// then by store).
  List<StorePayment> get payments {
    final out = [for (final r in rows) for (final p in r.payments) StorePayment(r, p)];
    out.sort((a, b) {
      final c = platformPaymentsNewestFirst(a.payment, b.payment);
      return c != 0 ? c : a.row.id.compareTo(b.row.id);
    });
    return out;
  }

  /// Money of the [months] calendar months up to the one of [now]
  /// (local time), oldest first; months without payments are zero.
  List<MonthIncome> incomeByMonth({required DateTime now, int months = 12}) {
    final local = now.toLocal();
    final keys = [
      for (var k = months - 1; k >= 0; k--)
        () {
          final total = local.year * 12 + local.month - 1 - k;
          return (total ~/ 12, total % 12 + 1);
        }(),
    ];
    final sums = {for (final k in keys) k: <String, int>{}};
    final counts = {for (final k in keys) k: 0};
    for (final p in payments) {
      final t = p.at?.toLocal();
      if (t == null) continue;
      final k = (t.year, t.month);
      final m = sums[k];
      if (m == null) continue;
      m[p.payment.currency] = (m[p.payment.currency] ?? 0) + p.payment.amount;
      counts[k] = counts[k]! + 1;
    }
    return [for (final k in keys) MonthIncome(k.$1, k.$2, sums[k]!, counts[k]!)];
  }

  /// Money of the month of [now] (local time).
  MonthIncome thisMonth(DateTime now) => incomeByMonth(now: now, months: 1).single;

  /// Payments whose date falls in [from, to) (local dates), newest first.
  List<StorePayment> paymentsBetween(DateTime from, DateTime to) => [
        for (final p in payments)
          if (p.at != null && !p.at!.isBefore(from) && p.at!.isBefore(to)) p,
      ];

  /// Stores with a payment in the last [days] days: today and the [days] − 1
  /// before it (local calendar, from midnight), the window of «Оплаты → 90
  /// дней», so every store counted has its payment in that tab.
  int payingStores(DateTime now, {int days = 90}) {
    final n = now.toLocal();
    final from = DateTime(n.year, n.month, n.day - (days - 1));
    return rows.where((r) => r.payments.any((p) {
          final t = p.paidAt ?? p.createdAt;
          return t != null && !t.isBefore(from);
        })).length;
  }

  /// «≈ в месяц»: the sum of [PlatformStoreRow.monthlyEquivalent] over the
  /// stores with a running paid term (active or grace), per currency. An
  /// estimate from recorded payments, not MRR (prices are not stored).
  Map<String, int> monthlyEstimate(DateTime now) {
    final out = <String, int>{};
    for (final r in rows) {
      final b = r.bucketAt(now);
      if (b != StoreBucket.active && b != StoreBucket.grace) continue;
      final m = r.monthlyEquivalent;
      if (m == null) continue;
      out[m.currency] = (out[m.currency] ?? 0) + m.amount;
    }
    return out;
  }

  /// Stores whose [PlatformStoreRow.monthlyEstimate] share is counted.
  int estimatedStores(DateTime now) => rows.where((r) {
        final b = r.bucketAt(now);
        return (b == StoreBucket.active || b == StoreBucket.grace) && r.monthlyEquivalent != null;
      }).length;
}
