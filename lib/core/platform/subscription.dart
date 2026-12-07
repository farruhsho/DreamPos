// Store subscriptions (platform-plus R3): the tariff catalog, the cloud
// document `stores/{store}/subscription/current` and the status computed
// from its dates. Pure Dart: shared by the platform console (which writes
// the document) and the shop app (which reads it during sync, caches it in
// `sync_state` and enforces it).
//
// Rules of the game (docs/PLATFORM_OWNER.md «Подписки»):
//  * A store WITHOUT a subscription document is «Пилот»: every feature, no
//    limits, no expiry. The pilot shop keeps working exactly as before.
//  * The status is never stored: blocked (the existing store block) >
//    active (paid) > trial > grace (`graceDays` after the end) > expired.
//    A tariff without any end date is active without a term.
//  * Expired = read-only for NEW back-office documents (receipts of goods,
//    counts, write-offs, price changes, new products, purchase orders).
//    Existing data is never hidden or deleted; sync keeps running. Selling
//    stays allowed unless the platform owner switched `sellWhenExpired` off
//    for that store.
//  * Being offline never restricts anything by itself: the cached dates are
//    used, and after [SubscriptionState.staleAfter] without a successful
//    check the shop only sees a reminder to connect.
//
// The platform owner's control (owner decisions of 2026-12-04, prod builds
// only — `AppEnv.licenceEnforced`; dev and test builds keep the rules
// above): a store sells only when it is connected to DreamPOS, the platform
// owner confirmed it (wrote its subscription document) and a register
// checked it within [SubscriptionState.offlineLimit]. Otherwise
// ([LicenceIssue]) no new receipt is made and no new back-office document;
// the data, reports, returns, closing the shift, backup and the cloud
// settings stay. A block stops selling at once; an expired term after its
// grace days. See docs/PLATFORM_OWNER.md «Контроль магазинов».
import 'dart:convert';

/// Tariffs. [wire] is the value in the cloud document.
enum Tariff {
  start('start'),
  business('business'),
  network('network'),

  /// The pilot / legacy store: everything on, no expiry (also the meaning
  /// of a missing document).
  pilot('pilot');

  const Tariff(this.wire);
  final String wire;

  static Tariff? tryParse(Object? v) {
    for (final t in values) {
      if (t.wire == v) return t;
    }
    return null;
  }

  /// Tariffs the console offers (the pilot one is kept for the stores that
  /// have it).
  static const offered = [start, business, network];
}

/// Feature ids of the catalog (keys of the `features` override map).
abstract final class SubFeature {
  /// Android «Склад» / the app on a phone.
  static const mobileStock = 'mobile_stock';

  /// Customers, bonuses, gift cards, promotions and mailing.
  static const crmLoyalty = 'crm_loyalty';

  /// Sale on credit (customer debts).
  static const credit = 'credit';

  /// Analytics beyond the daily basics (staff, forecast, insights).
  static const reportsAdvanced = 'reports_advanced';

  /// Orders to suppliers.
  static const purchasing = 'purchasing';

  /// Warranty / service.
  static const warranty = 'warranty';

  /// Several stores for one owner (store profiles on one device).
  static const multiStore = 'multi_store';

  /// The features of the tariffs (the console's «Функции» list; the pilot
  /// tariff has all of them).
  static const all = [mobileStock, crmLoyalty, credit, reportsAdvanced, purchasing, warranty, multiStore];

  /// «Магазин телефонов» (the owner, 2026-12-05: the phone features only in
  /// phone shops, turned on by him as the platform owner): memory / RAM /
  /// colour chips in the product editor, «Шаблон телефона», «Добавить
  /// вариант». In no tariff and not in the pilot's «everything»: off until
  /// the platform owner switches it on for the store (its own switch in the
  /// console, never «по тарифу»). Registers of older versions drop the key
  /// (they keep only the ids they know). Dev and test builds follow
  /// [SubscriptionState.feature] as everywhere: a store without a document
  /// («Пилот») has it off too. Once a register saw it on it stays on until
  /// the document says false ([keepStoreSwitches]; the owner, 2026-12-07).
  static const phoneShop = 'phone_shop';

  /// The platform owner's per-store switches: in no tariff. The console
  /// writes them as true / false, never «по тарифу»; registers keep one on
  /// until they read an explicit false ([keepStoreSwitches]).
  static const storeSwitches = [phoneShop];

  /// Every feature key the document may carry ([StoreSubscription.fromFields]
  /// keeps only these).
  static const known = [...all, ...storeSwitches];
}

/// Limit ids (keys of the `limits` override map).
abstract final class SubLimit {
  /// Registers / devices connected to the store in the cloud.
  static const registers = 'registers';

  /// Active staff accounts (users with a PIN).
  static const staff = 'staff';

  static const all = [registers, staff];
}

/// What a tariff includes. A null limit is unlimited.
class TariffSpec {
  const TariffSpec(this.tariff, this.features, this.limits);
  final Tariff tariff;
  final Set<String> features;
  final Map<String, int?> limits;
}

/// The catalog. Prices are not here: the platform owner records payments
/// by hand (no payment integration).
const Map<Tariff, TariffSpec> tariffCatalog = {
  Tariff.start: TariffSpec(Tariff.start, {SubFeature.purchasing}, {SubLimit.registers: 1, SubLimit.staff: 3}),
  Tariff.business: TariffSpec(Tariff.business, {
    SubFeature.mobileStock,
    SubFeature.crmLoyalty,
    SubFeature.credit,
    SubFeature.reportsAdvanced,
    SubFeature.purchasing,
    SubFeature.warranty,
  }, {
    SubLimit.registers: 3,
    SubLimit.staff: 10,
  }),
  Tariff.network: TariffSpec(Tariff.network, {
    SubFeature.mobileStock,
    SubFeature.crmLoyalty,
    SubFeature.credit,
    SubFeature.reportsAdvanced,
    SubFeature.purchasing,
    SubFeature.warranty,
    SubFeature.multiStore,
  }, {
    SubLimit.registers: 20,
    SubLimit.staff: 50,
  }),
  Tariff.pilot: TariffSpec(Tariff.pilot, {...SubFeature.all}, {SubLimit.registers: null, SubLimit.staff: null}),
};

/// Computed status of a subscription.
enum SubStatus { pilot, trial, active, grace, expired, blocked }

/// Default grace period after the end of the paid (or trial) term.
const int defaultGraceDays = 7;

/// Longest grace period the rules accept.
const int maxGraceDays = 60;

/// Longest note / contact the rules accept.
const int maxSubNoteLength = 500;
const int maxSubContactLength = 200;

/// Default length of a trial.
const int defaultTrialDays = 14;

DateTime? _time(Object? v) => switch (v) {
      final DateTime t => t.toUtc(),
      final String s => DateTime.tryParse(s)?.toUtc(),
      _ => null,
    };

int? _intOf(Object? v) => switch (v) {
      final int i => i,
      final num n when n == n.roundToDouble() => n.toInt(),
      _ => null,
    };

/// [d] plus [months] calendar months (the day is clamped to the month's
/// length: 31 Jan + 1 month = 28/29 Feb). Keeps the time of day, in UTC.
DateTime addMonths(DateTime d, int months) {
  final u = d.toUtc();
  final total = u.year * 12 + (u.month - 1) + months;
  final y = total ~/ 12, m = total % 12 + 1;
  final last = DateTime.utc(y, m + 1, 0).day;
  return DateTime.utc(y, m, u.day > last ? last : u.day, u.hour, u.minute, u.second, u.millisecond);
}

/// `stores/{store}/subscription/current`.
class StoreSubscription {
  const StoreSubscription({
    required this.tariff,
    this.trialUntil,
    this.paidUntil,
    this.graceDays = defaultGraceDays,
    this.sellWhenExpired = true,
    this.features = const {},
    this.limits = const {},
    this.note = '',
    this.contact = '',
    this.rev = 0,
    this.updatedAt,
    this.updatedBy,
  });

  /// What a store without a document has.
  static const pilot = StoreSubscription(tariff: Tariff.pilot);

  /// Parses the document's fields (Firestore-decoded: timestamps are ISO
  /// strings). Tolerant: unknown keys are ignored, a non-bool feature value
  /// or a non-int limit is ignored, an unknown tariff reads as «Старт» (the
  /// smallest, never more than was sold). Null for something that is not a
  /// map.
  static StoreSubscription? fromFields(Object? f) {
    if (f is! Map) return null;
    final features = <String, bool>{};
    final rawF = f['features'];
    if (rawF is Map) {
      for (final e in rawF.entries) {
        if (e.key is String && e.value is bool && SubFeature.known.contains(e.key)) features[e.key as String] = e.value as bool;
      }
    }
    final limits = <String, int>{};
    final rawL = f['limits'];
    if (rawL is Map) {
      for (final e in rawL.entries) {
        final v = _intOf(e.value);
        if (e.key is String && v != null && v >= 0 && SubLimit.all.contains(e.key)) limits[e.key as String] = v;
      }
    }
    final grace = _intOf(f['graceDays']);
    return StoreSubscription(
      tariff: Tariff.tryParse(f['tariff']) ?? Tariff.start,
      trialUntil: _time(f['trialUntil']),
      paidUntil: _time(f['paidUntil']),
      graceDays: grace == null ? defaultGraceDays : grace.clamp(0, maxGraceDays),
      sellWhenExpired: f['sellWhenExpired'] is bool ? f['sellWhenExpired'] as bool : true,
      features: features,
      limits: limits,
      note: f['note'] is String ? f['note'] as String : '',
      contact: f['contact'] is String ? f['contact'] as String : '',
      rev: _intOf(f['rev']) ?? 0,
      updatedAt: _time(f['updatedAt']),
      updatedBy: f['updatedBy'] is String ? f['updatedBy'] as String : null,
    );
  }

  final Tariff tariff;
  final DateTime? trialUntil;
  final DateTime? paidUntil;
  final int graceDays;

  /// Selling (and returns) continue after the grace period.
  final bool sellWhenExpired;

  /// Per-store overrides: feature id → on / off (absent = the tariff's).
  final Map<String, bool> features;

  /// Per-store overrides: limit id → value (absent = the tariff's).
  final Map<String, int> limits;
  final String note;

  /// Who the shop contacts to pay (shown in «Доступно в тарифе …»).
  final String contact;

  /// +1 with every write (the rules check it).
  final int rev;
  final DateTime? updatedAt;
  final String? updatedBy;

  TariffSpec get spec => tariffCatalog[tariff]!;

  /// The feature is on: the store's override, else the tariff.
  bool feature(String id) => features[id] ?? spec.features.contains(id);

  /// The tariff's own value of [id] (no override).
  bool tariffFeature(String id) => spec.features.contains(id);

  /// The limit (null = unlimited): the store's override, else the tariff.
  int? limit(String id) => limits.containsKey(id) ? limits[id] : spec.limits[id];

  /// End of the paid or trial term, whichever is later (null: no term).
  DateTime? get endsAt {
    final p = paidUntil, t = trialUntil;
    if (p == null) return t;
    if (t == null) return p;
    return p.isAfter(t) ? p : t;
  }

  /// End of the grace period (null: no term).
  DateTime? get graceEndsAt => endsAt?.add(Duration(days: graceDays));

  /// Status at [now]. [blocked]: the store is blocked by a platform admin.
  SubStatus statusAt(DateTime now, {bool blocked = false}) {
    if (blocked) return SubStatus.blocked;
    if (tariff == Tariff.pilot) return SubStatus.pilot;
    final n = now.toUtc();
    final p = paidUntil, t = trialUntil;
    if (p != null && !n.isAfter(p)) return SubStatus.active;
    if (t != null && !n.isAfter(t)) return SubStatus.trial;
    final end = endsAt;
    if (end == null) return SubStatus.active;
    if (!n.isAfter(end.add(Duration(days: graceDays)))) return SubStatus.grace;
    return SubStatus.expired;
  }

  /// Whole days (rounded up) until the end of the current term: the paid /
  /// trial term while active / in trial, the grace period in grace. Null
  /// without a term, for the pilot tariff and once expired.
  int? daysLeftAt(DateTime now) {
    final status = statusAt(now);
    final DateTime? until = switch (status) {
      SubStatus.active => paidUntil,
      SubStatus.trial => trialUntil,
      SubStatus.grace => graceEndsAt,
      _ => null,
    };
    if (until == null) return null;
    final ms = until.difference(now.toUtc()).inMilliseconds;
    if (ms <= 0) return 0;
    return (ms / Duration.millisecondsPerDay).ceil();
  }

  /// JSON of the device cache (`sync_state.sub_json`); [fromJson] reads it.
  Map<String, Object?> toJson() => {
        'tariff': tariff.wire,
        if (trialUntil != null) 'trialUntil': trialUntil!.toIso8601String(),
        if (paidUntil != null) 'paidUntil': paidUntil!.toIso8601String(),
        'graceDays': graceDays,
        'sellWhenExpired': sellWhenExpired,
        if (features.isNotEmpty) 'features': features,
        if (limits.isNotEmpty) 'limits': limits,
        if (note.isNotEmpty) 'note': note,
        if (contact.isNotEmpty) 'contact': contact,
        'rev': rev,
        if (updatedAt != null) 'updatedAt': updatedAt!.toIso8601String(),
        if (updatedBy != null) 'updatedBy': updatedBy,
      };

  static StoreSubscription? fromJson(Object? j) => fromFields(j);

  StoreSubscription copyWith({
    Tariff? tariff,
    DateTime? trialUntil,
    bool clearTrial = false,
    DateTime? paidUntil,
    bool clearPaid = false,
    int? graceDays,
    bool? sellWhenExpired,
    Map<String, bool>? features,
    Map<String, int>? limits,
    String? note,
    String? contact,
  }) =>
      StoreSubscription(
        tariff: tariff ?? this.tariff,
        trialUntil: clearTrial ? null : (trialUntil ?? this.trialUntil),
        paidUntil: clearPaid ? null : (paidUntil ?? this.paidUntil),
        graceDays: graceDays ?? this.graceDays,
        sellWhenExpired: sellWhenExpired ?? this.sellWhenExpired,
        features: features ?? this.features,
        limits: limits ?? this.limits,
        note: note ?? this.note,
        contact: contact ?? this.contact,
        rev: rev,
        updatedAt: updatedAt,
        updatedBy: updatedBy,
      );

  @override
  bool operator ==(Object other) =>
      other is StoreSubscription && jsonEncode(other.toJson()) == jsonEncode(toJson());
  @override
  int get hashCode => jsonEncode(toJson()).hashCode;
  @override
  String toString() => 'StoreSubscription(${tariff.wire}, paid=$paidUntil, trial=$trialUntil, rev=$rev)';
}

/// The subscription as a register cached it (`sync_state.sub_json`): the
/// store it belongs to, the document (null = no document = «Пилот», in a
/// prod build «ожидает подтверждения»), the store's block and when it was
/// last read from the cloud (server time).
class CachedSubscription {
  const CachedSubscription({
    required this.storeId,
    required this.subscription,
    required this.fetchedAt,
    this.blocked = false,
    this.blockedReason,
  });

  final String storeId;

  /// Null: the store has no subscription document («Пилот»; in a prod build
  /// the platform owner has not confirmed the store yet).
  final StoreSubscription? subscription;
  final DateTime fetchedAt;

  /// The platform owner blocked the store (`stores/{id}.blocked`).
  final bool blocked;
  final String? blockedReason;

  String encode() => jsonEncode({
        'v': 2,
        'storeId': storeId,
        'doc': subscription?.toJson(),
        'fetchedAt': fetchedAt.toUtc().toIso8601String(),
        if (blocked) 'blocked': true,
        if (blocked && blockedReason != null) 'blockedReason': blockedReason,
      });

  /// Null for anything unreadable (then the store counts as «Пилот»).
  static CachedSubscription? decode(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final j = jsonDecode(raw);
      if (j is! Map || j['storeId'] is! String) return null;
      final at = _time(j['fetchedAt']);
      if (at == null) return null;
      final doc = j['doc'];
      return CachedSubscription(
        storeId: j['storeId'] as String,
        subscription: doc == null ? null : StoreSubscription.fromJson(doc),
        fetchedAt: at,
        blocked: j['blocked'] == true,
        blockedReason: j['blockedReason'] is String ? j['blockedReason'] as String : null,
      );
    } on Object {
      return null;
    }
  }
}

/// The document [read] for [storeId] as the register caches it: a store
/// switch ([SubFeature.storeSwitches], «Магазин телефонов») that the
/// register's [previous] copy of the SAME store had on stays on when [read]
/// has no key for it. Only an explicit false turns it off (the owner,
/// 2026-12-07: «если один раз включил, то до конца работал»): a console of
/// 1.1.8 or older rewrites the whole document without the keys it does not
/// know, and the 1.1.9 / 1.1.10 console removed the key to switch it off.
/// A copy of another store is never carried over; no document (the rules
/// never let one be deleted) keeps nothing.
StoreSubscription? keepStoreSwitches(StoreSubscription? read, CachedSubscription? previous, String storeId) {
  final before = previous == null || previous.storeId != storeId ? null : previous.subscription;
  if (read == null || before == null) return read;
  final kept = {
    for (final id in SubFeature.storeSwitches)
      if (before.features[id] == true && !read.features.containsKey(id)) id: true,
  };
  if (kept.isEmpty) return read;
  return read.copyWith(features: {...read.features, ...kept});
}

/// Why a register of a prod build may not sell (the platform owner's
/// control, 2026-12-04). Checked in this order. A store that waits for its
/// first confirmation ([setupAllowed]) may still set up its catalog; the
/// others are read-only.
enum LicenceIssue {
  /// The platform owner blocked the store: selling stops at once.
  blocked,

  /// The store is not connected to DreamPOS (a store set up on this device
  /// only, or disconnected).
  notConnected,

  /// Connected, but this register has not read the store's state yet.
  unchecked,

  /// The device clock was set back (more than [SubscriptionState.clockBackTolerance]
  /// before the time this database already reached): only an online check
  /// sets it right.
  clockBack,

  /// No successful check for longer than [SubscriptionState.offlineLimit].
  offline,

  /// Connected and checked, but the platform owner has not confirmed the
  /// store yet (no subscription document).
  pending;

  /// The store waits for its first confirmation (not connected yet, not
  /// checked yet, or pending): products, prices, receipts and the rest of
  /// the back office are open so the shop can prepare its catalog — only
  /// selling waits (the owner, 2026-12-05). A blocked store, one not
  /// checked for three days or with its clock set back is read-only.
  bool get setupAllowed => this == notConnected || this == unchecked || this == pending;
}

/// What the shop app enforces (`subscriptionProvider`).
class SubscriptionState {
  const SubscriptionState({
    required this.subscription,
    required this.status,
    this.daysLeft,
    this.fetchedAt,
    this.now,
    this.licence,
    this.blockedReason,
    this.enforced = false,
  });

  /// No subscription known: «Пилот», nothing restricted.
  static const none = SubscriptionState(subscription: StoreSubscription.pilot, status: SubStatus.pilot);

  /// A prod-build register of a store that was never connected to DreamPOS.
  static const notConnected = SubscriptionState(
    subscription: StoreSubscription.pilot,
    status: SubStatus.pilot,
    licence: LicenceIssue.notConnected,
    enforced: true,
  );

  /// After this long without a successful check the shop is reminded to
  /// connect (nothing is restricted because of it; not in prod builds,
  /// where [offlineLimit] applies).
  static const staleAfter = Duration(days: 7);

  /// Prod builds: a register sells at most this long after its last
  /// successful check of the store (the owner's decision: 3 days).
  static const offlineLimit = Duration(days: 3);

  /// Prod builds: from this long after the last check the shop is warned
  /// that selling stops at [offlineLimit].
  static const offlineWarnAfter = Duration(days: 2);

  /// A device clock this far behind the time the database already reached
  /// counts as set back ([LicenceIssue.clockBack]); smaller differences are
  /// ordinary corrections.
  static const clockBackTolerance = Duration(hours: 1);

  /// Warnings start this many days before the end.
  static const warnDays = 7;

  /// The state of [cache] for [storeId] at [now] (server-corrected time,
  /// never below the database's time mark). A cache of another store, or
  /// none, is «Пилот».
  ///
  /// [enforced] (prod builds) applies the platform owner's control
  /// ([LicenceIssue]): [connected] says whether the store is connected now,
  /// [clock] is the server-corrected device clock before the time mark was
  /// applied (to see a clock set back) and [timeMark] the mark itself.
  factory SubscriptionState.of(
    CachedSubscription? cache, {
    required String? storeId,
    required DateTime now,
    bool enforced = false,
    bool connected = true,
    DateTime? clock,
    DateTime? timeMark,
  }) {
    final mine = cache != null && storeId != null && cache.storeId == storeId;
    if (!enforced) {
      if (!mine) return none;
      return SubscriptionState._of(cache, now: now);
    }
    if (storeId == null) return notConnected;
    final LicenceIssue? issue;
    if (mine && cache.blocked) {
      issue = LicenceIssue.blocked;
    } else if (!connected) {
      issue = LicenceIssue.notConnected;
    } else if (!mine) {
      issue = LicenceIssue.unchecked;
    } else if (clock != null && timeMark != null && clock.isBefore(timeMark.subtract(clockBackTolerance))) {
      issue = LicenceIssue.clockBack;
    } else if (now.difference(cache.fetchedAt) > offlineLimit) {
      issue = LicenceIssue.offline;
    } else if (cache.subscription == null) {
      issue = LicenceIssue.pending;
    } else {
      issue = null;
    }
    if (!mine) {
      return SubscriptionState(
        subscription: StoreSubscription.pilot,
        status: SubStatus.pilot,
        now: now,
        licence: issue,
        enforced: true,
      );
    }
    return SubscriptionState._of(cache, now: now, licence: issue, enforced: true);
  }

  factory SubscriptionState._of(CachedSubscription cache, {required DateTime now, LicenceIssue? licence, bool enforced = false}) {
    final s = cache.subscription ?? StoreSubscription.pilot;
    return SubscriptionState(
      subscription: s,
      status: licence == LicenceIssue.blocked ? SubStatus.blocked : s.statusAt(now),
      daysLeft: s.daysLeftAt(now),
      fetchedAt: cache.fetchedAt,
      now: now,
      licence: licence,
      blockedReason: cache.blocked ? cache.blockedReason : null,
      enforced: enforced,
    );
  }

  final StoreSubscription subscription;
  final SubStatus status;
  final int? daysLeft;
  final DateTime? fetchedAt;
  final DateTime? now;

  /// Prod builds: why this register may not sell now (null: it may, as far
  /// as the platform owner's control goes).
  final LicenceIssue? licence;

  /// The platform owner's reason of a block ([LicenceIssue.blocked]).
  final String? blockedReason;

  /// The platform owner's control applies (a prod build).
  final bool enforced;

  Tariff get tariff => subscription.tariff;

  bool feature(String id) => subscription.feature(id);
  int? limit(String id) => subscription.limit(id);

  /// New back-office documents are refused.
  bool get readOnly => (licence != null && !licence!.setupAllowed) || status == SubStatus.expired;

  /// Selling is allowed: never with a [licence] issue; otherwise always,
  /// except expired with selling switched off.
  bool get sellingAllowed => licence == null && (status != SubStatus.expired || subscription.sellWhenExpired);

  /// «Подписка заканчивается через N дн.» (paid or trial term).
  bool get endingSoon =>
      (status == SubStatus.active || status == SubStatus.trial) && daysLeft != null && daysLeft! <= warnDays;

  /// Days since the last successful check, when it is older than
  /// [staleAfter]; else null. Prod builds use [offlineDaysLeft] instead.
  int? get staleDays {
    if (enforced) return null;
    final f = fetchedAt, n = now;
    if (f == null || n == null) return null;
    final d = n.difference(f);
    return d > staleAfter ? d.inDays : null;
  }

  /// Prod builds: whole days (rounded up) until selling stops for want of a
  /// check, once [offlineWarnAfter] passed without one; else null.
  int? get offlineDaysLeft {
    if (!enforced || licence != null) return null;
    final f = fetchedAt, n = now;
    if (f == null || n == null) return null;
    final since = n.difference(f);
    if (since <= offlineWarnAfter) return null;
    final left = offlineLimit - since;
    return left.isNegative ? 0 : (left.inMilliseconds / Duration.millisecondsPerDay).ceil();
  }

  /// [feature] is in the store's tariff but the platform owner switched it
  /// off for this store (a per-store override): the message must not offer
  /// a tariff the store already has.
  bool disabledForStore(String feature) => !subscription.feature(feature) && subscription.tariffFeature(feature);

  /// The cheapest offered tariff that includes [feature] (for «Доступно в
  /// тарифе …»).
  static Tariff tariffWith(String feature) =>
      Tariff.offered.firstWhere((t) => tariffCatalog[t]!.features.contains(feature), orElse: () => Tariff.network);
}

// ------------------------------------------------------------------ gate

/// The data-layer half of the enforcement: the permission guard (M03) asks
/// it before every guarded command, so a refused document is refused even
/// when a button was not hidden. One per database (installed by the app from
/// the cached subscription; never in tests unless they install one).
final class SubscriptionGate {
  SubscriptionGate(this.cache,
      {required this.storeId,
      Duration clockOffset = Duration.zero,
      DateTime Function()? clock,
      this.timeFloor,
      this.clockMark,
      this.enforced = false,
      this.connected = true})
      : _offset = clockOffset,
        _clock = clock ?? DateTime.now;

  final CachedSubscription? cache;
  final String? storeId;

  /// Prod builds: the platform owner's control ([LicenceIssue]) applies;
  /// [connected]: the store is connected to DreamPOS now.
  final bool enforced;
  final bool connected;

  /// The latest server time this database reached (`SyncStatus.clockMark`):
  /// the corrected clock far below it was set back.
  final DateTime? clockMark;
  final Duration _offset;
  final DateTime Function() _clock;

  /// The latest time this database is known to have reached
  /// (`SyncStatus.timeMark`): the enforcement time never goes below it, so
  /// a clock set back does not bring an expired subscription back.
  final DateTime? timeFloor;

  /// Highest enforcement time this gate handed out (monotonic while the app
  /// runs, also when the clock is set back in the meantime).
  DateTime? _highWater;

  /// The corrected clock of the last [now], before the floors (a clock set
  /// back shows here).
  DateTime? _rawNow;

  /// The highest corrected clock seen while the app runs, plus the time
  /// elapsed since (monotonic): the reference of a clock set back now.
  DateTime? _rawHigh;
  final Stopwatch _rawWatch = newStopwatch();

  /// Makes the monotonic stopwatch of [_rawHigh] (tests use one they wind
  /// on).
  static Stopwatch Function() newStopwatch = Stopwatch.new;

  static final Expando<SubscriptionGate> _byDb = Expando('SubscriptionGate');

  /// The receipt open in the till of a database, and whether selling was
  /// allowed when its first line was added.
  static final Expando<_OpenReceipt> _receiptByDb = Expando('SubscriptionGate.receipt');

  /// The gate of [db], or null (nothing restricted).
  static SubscriptionGate? of(Object db) => _byDb[db];

  /// Installs (or with null removes) the gate of [db]. The high-water mark
  /// of the replaced gate carries over (the enforcement time never goes
  /// back while the app runs).
  static void install(Object db, SubscriptionGate? gate) {
    final old = _byDb[db];
    if (gate != null && old != null) {
      gate._highWater = old._highWater;
      final h = old._rawHigh;
      if (h != null) {
        gate._rawHigh = h.add(old._rawWatch.elapsed);
        gate._rawWatch.start();
      }
    }
    _byDb[db] = gate;
  }

  /// The till's cart got its first line ([open] true) or became empty.
  /// A receipt opened while selling was allowed may still be paid after the
  /// subscription expired in the meantime («never over an open receipt»):
  /// only a NEW receipt is refused (the till shows the selling gate then).
  static void noteReceipt(Object db, {required bool open}) {
    if (!open) {
      _receiptByDb[db] = null;
      return;
    }
    if (_receiptByDb[db] != null) return;
    final g = of(db);
    _receiptByDb[db] = _OpenReceipt(g == null || g.state.sellingAllowed);
  }

  /// The registry error code refusing [key] on [db] now, or null (also
  /// without a gate). Used by the permission guard.
  static String? check(Object db, String key) =>
      of(db)?.refusal(key, openReceiptMaySell: _receiptByDb[db]?.maySell ?? false);

  /// The enforcement time: the clock corrected by the server difference,
  /// never below [timeFloor] nor below a time handed out before.
  DateTime get now {
    var t = _clock().add(_offset);
    _rawNow = t;
    final rh = _rawHigh;
    final going = rh?.add(_rawWatch.elapsed);
    if (going == null || t.isAfter(going)) {
      _rawHigh = t;
      _rawWatch
        ..reset()
        ..start();
    }
    final f = timeFloor, h = _highWater;
    if (f != null && f.isAfter(t)) t = f;
    if (h != null && h.isAfter(t)) t = h;
    _highWater = t;
    return t;
  }

  /// Permission keys of NEW back-office documents, refused once expired
  /// (`subscription_readonly`): receipts of goods (and their drafts),
  /// counts, write-offs and adjustments, price changes.
  static const readOnlyKeys = {
    'stock.receive',
    'stock.count.post',
    'stock.writeoff',
    'stock.adjust',
    'catalog.price.edit',
  };

  /// Selling, refused once expired when the store's `sellWhenExpired` is off
  /// (`pos_blocked_subscription`). Returns stay allowed.
  static const sellKeys = {'pos.sell', 'pos.sell.debt', 'gift_cards.sell'};

  /// The keys of paying the till's open receipt: the only ones an open
  /// receipt ([noteReceipt]) waives. A gift card sale leaves the cart alone,
  /// so a receipt kept open must not let it through.
  static const receiptKeys = {'pos.sell', 'pos.sell.debt'};

  /// Keys of a feature the store's tariff may not include
  /// (`module_not_in_plan`).
  static const featureKeys = {
    'pos.sell.debt': SubFeature.credit,
    'loyalty.bonus.adjust': SubFeature.crmLoyalty,
    'gift_cards.sell': SubFeature.crmLoyalty,
  };

  /// Error codes (registry, lib/core/registries/error_codes.g.dart).
  static const codeReadOnly = 'subscription_readonly';
  static const codeSelling = 'pos_blocked_subscription';
  static const codeFeature = 'module_not_in_plan';

  SubscriptionState get state {
    final n = now;
    return SubscriptionState.of(cache,
        storeId: storeId,
        now: n,
        enforced: enforced,
        connected: connected,
        // A clock set back shows as [_rawNow] far below the server-time
        // mark or the highest clock seen while the app runs (advanced by the
        // time elapsed since) — never the raw device times of unsynced
        // changes, which a clock running ahead writes.
        clock: _rawNow,
        timeMark: _later(clockMark, _rawHigh?.add(_rawWatch.elapsed)));
  }

  static DateTime? _later(DateTime? a, DateTime? b) => a == null ? b : (b == null || a.isAfter(b) ? a : b);

  /// The registry error code refusing [key] now, or null when allowed.
  /// [openReceiptMaySell]: the receipt being paid was opened while selling
  /// was allowed ([noteReceipt]); selling it is not refused.
  String? refusal(String key, {bool openReceiptMaySell = false}) {
    final s = state;
    if (s.licence != null) {
      if (readOnlyKeys.contains(key) && !s.licence!.setupAllowed) return codeReadOnly;
      if (sellKeys.contains(key) && !(openReceiptMaySell && receiptKeys.contains(key))) return codeSelling;
      return null;
    }
    if (s.status == SubStatus.pilot) return null;
    final f = featureKeys[key];
    if (f != null && !s.feature(f)) return codeFeature;
    if (s.readOnly && readOnlyKeys.contains(key)) return codeReadOnly;
    if (!s.sellingAllowed && sellKeys.contains(key) && !(openReceiptMaySell && receiptKeys.contains(key))) {
      return codeSelling;
    }
    return null;
  }

  /// The feature [key] belongs to (for the message), or null.
  static String? featureOf(String key) => featureKeys[key];
}

final class _OpenReceipt {
  const _OpenReceipt(this.maySell);
  final bool maySell;
}

/// The enforcement time of the shop app: [clock] (already corrected by the
/// server difference), never below [floor] (`SyncStatus.timeMark`).
DateTime subscriptionNow(DateTime clock, DateTime? floor) => floor != null && floor.isAfter(clock) ? floor : clock;
