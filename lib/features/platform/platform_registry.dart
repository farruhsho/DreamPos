// «Магазины» of the platform console (SCR-ADM-03; shell-console and
// ADM-03-orgs): the registry of every store, over the console's snapshot
// (one read of all stores, their subscriptions, owners, registers and
// payments, «данные на 14:32»).
//
//  * Status tabs with counts (Все · Ожидают подтверждения · Пробный период ·
//    Активные · Пилот · Льготный период · Истекли · Заблокированы), bound to
//    the console navigation: a tile of «Обзор» opens a tab already chosen.
//  * Filter bar: search by name, ID or owner e-mail, the health filter,
//    «Найдено N из M», the sort.
//  * Table: Магазин · Владелец · Статус и тариф · Оплачено до · Последняя
//    оплата · Кассы · Последняя выгрузка · Здоровье · Создан · «⋯». The
//    columns follow the room the card has, not the window: next to the
//    sidebar a 1920 px window leaves ~1440 px (everything), 1440 px ~1110
//    (no «Создан»), 1280 px ~980 (no «Последняя оплата» either), 1024 px
//    ~730 (no «Владелец» either, the health as a dot) — see [_Tier]. A
//    phone (or a card narrower than [_cardsBelow]) gets row cards.
//  * Row menu: Открыть · Подтвердить магазин · Записать оплату · Продлить ·
//    Скопировать ID. A store waiting for confirmation also has
//    «Подтвердить» right in its row: its registers do not sell until then.
//  * Pages of 50 on the client; «Экспорт» writes what the tab, the search
//    and the filter show (every page), as CSV.
//
// Metadata only: nothing here reads a store's sales.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/platform/platform_providers.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../../l10n/subscription_labels.dart';
import 'platform_flows.dart';
import 'platform_kit.dart';
import 'platform_shell.dart';
import 'platform_stores.dart';
import 'platform_widgets.dart';

/// Rows per page.
const _pageSize = 50;

/// Below this card width the rows become cards (as on a phone).
const _cardsBelow = 700.0;

/// The health filter of the filter bar.
enum _HealthFilter { all, bad, attention }

/// The sort of the list (the snapshot comes sorted by name).
enum _Sort { name, created, daysLeft, upload }

/// What the row menu does.
enum _RowAction { open, confirm, payment, extend, copy }

/// How many columns the table has room for (card width). The status
/// column keeps its width (the «Ждёт подтверждения» pill whole), the store
/// and owner columns share what is left.
enum _Tier {
  /// Everything (≥ 1280 px of card).
  full,

  /// Without «Создан» (a 1440 px window next to the sidebar).
  wide,

  /// Without «Создан» and «Последняя оплата» (1280–1366 px windows).
  medium,

  /// Without «Владелец», «Последняя оплата» and «Создан»; no avatar, the
  /// health as a dot before the name, not a column of its own (a 1024 px
  /// window next to the sidebar, a tablet with the rail): the store name
  /// keeps ~190 px, not ~120.
  narrow;

  bool get owner => this != narrow;
  bool get healthColumn => this != narrow;

  /// The store avatar only where the name has room beside it (1920): at
  /// 1280–1440 the name keeps the ~44 px (it was cut to «Магазин «Ташк…»).
  bool get avatar => this == full;
  bool get lastPayment => this == full || this == wide;
  bool get created => this == full;

  static _Tier forWidth(double w) => w >= 1280
      ? full
      : w >= 1060
          ? wide
          : w >= 960
              ? medium
              : narrow;
}

String _storeName(AppLocalizations l, PlatformStoreRow r) => r.name.trim().isEmpty ? l.platformStoreNoName : r.name;

bool _isTest(PlatformStoreRow r) => r.store.environment.wire == 'test';

DdTone? _tabTone(StoreBucket b) => switch (b) {
      StoreBucket.pending || StoreBucket.grace => DdTone.warning,
      StoreBucket.expired || StoreBucket.blocked => DdTone.danger,
      _ => null,
    };

/// The status word of a store (singular, for its pill and the export).
String _statusLabel(AppLocalizations l, StoreBucket b) => switch (b) {
      StoreBucket.pending => l.platformRegistryStatusPending,
      StoreBucket.trial => subStatusLabel(l, SubStatus.trial),
      StoreBucket.active => subStatusLabel(l, SubStatus.active),
      StoreBucket.pilot => subStatusLabel(l, SubStatus.pilot),
      StoreBucket.grace => subStatusLabel(l, SubStatus.grace),
      StoreBucket.expired => subStatusLabel(l, SubStatus.expired),
      StoreBucket.blocked => subStatusLabel(l, SubStatus.blocked),
    };

/// The line under the status pill: «Бизнес · ещё 18 дн.», «Старт · 4 дн.
/// долга», «Без срока» (pilot), the tariff and the reason of a block.
String _statusLine(AppLocalizations l, PlatformStoreRow r, StoreBucket b, DateTime now) {
  final s = r.subscription;
  final tariff = s == null || b == StoreBucket.pilot ? null : tariffLabel(l, s.tariff);
  final days = r.daysLeftAt(now);
  final overdue = r.daysOverdueAt(now);
  final reason = r.store.blockedReason ?? '';
  final extra = switch (b) {
    StoreBucket.pending => null,
    StoreBucket.pilot => l.platformSubNoTerm,
    StoreBucket.grace || StoreBucket.expired => overdue == null ? null : l.platformRegistryDaysOverdue(overdue),
    StoreBucket.blocked => reason.isEmpty ? null : l.platformReasonValue(reason),
    _ => days == null ? null : l.platformRegistryDaysLeft(days),
  };
  return [?tariff, ?extra].join(' · ');
}

/// The end of the term the «Оплачено до» column shows, and whether it is a
/// trial («пробный период»): the date the days of the status line count
/// from — the running trial or paid term, else (grace, expired, blocked)
/// the end of the term, the later of the paid term and the trial
/// ([StoreSubscription.endsAt]).
({DateTime? at, bool trial}) _term(PlatformStoreRow r, StoreBucket b) {
  final s = r.subscription;
  if (s == null) return (at: null, trial: false);
  switch (b) {
    case StoreBucket.trial:
      return (at: s.trialUntil, trial: true);
    case StoreBucket.active || StoreBucket.pilot || StoreBucket.pending:
      if (s.paidUntil == null && s.trialUntil != null) return (at: s.trialUntil, trial: true);
      return (at: s.paidUntil, trial: false);
    case StoreBucket.grace || StoreBucket.expired || StoreBucket.blocked:
      final p = s.paidUntil, t = s.trialUntil;
      final trial = t != null && (p == null || t.isAfter(p));
      return (at: s.endsAt, trial: trial);
  }
}

/// End of the running or last term for «По оставшимся дням»: overdue stores
/// first, then the soonest end; stores without a term (waiting, pilot,
/// blocked) last.
DateTime? _termEnd(PlatformStoreRow r, DateTime now) => switch (r.bucketAt(now)) {
      StoreBucket.pending || StoreBucket.pilot || StoreBucket.blocked => null,
      _ => r.subscription?.endsAt,
    };

/// [rows] in the order of [sort] (stable: ties keep the name order; empty
/// values last).
List<PlatformStoreRow> _sortRows(List<PlatformStoreRow> rows, _Sort sort, DateTime now) {
  if (sort == _Sort.name) return rows;
  DateTime? key(PlatformStoreRow r) => switch (sort) {
        _Sort.created => r.store.createdAt,
        _Sort.upload => r.lastUpload,
        _Sort.daysLeft => _termEnd(r, now),
        _Sort.name => null,
      };
  final newestFirst = sort != _Sort.daysLeft;
  final keyed = [for (final (i, r) in rows.indexed) (i, r, key(r))];
  keyed.sort((a, b) {
    final ka = a.$3, kb = b.$3;
    if (ka == null || kb == null) {
      if (ka == null && kb == null) return a.$1.compareTo(b.$1);
      return ka == null ? 1 : -1;
    }
    final c = newestFirst ? kb.compareTo(ka) : ka.compareTo(kb);
    return c != 0 ? c : a.$1.compareTo(b.$1);
  });
  return [for (final e in keyed) e.$2];
}

/// «Кассы»: registers ever registered («2»), or active in 30 days over the
/// tariff limit when it is exceeded or was changed for the store («4/2*»).
({String text, bool over, String hint}) _tills(AppLocalizations l, PlatformStoreRow r, DateTime now) {
  final total = r.store.deviceCount;
  final active = r.activeTillsAt(now);
  final limit = r.tillLimit;
  final over = limit != null && active > limit;
  final overridden = r.tillLimitOverridden;
  final text = limit != null && (over || overridden) ? '$active/$limit${overridden ? '*' : ''}' : '$total';
  final hint = [
    l.platformRegistryTillsActive('$total', '$active'),
    if (limit != null) l.platformRegistryTillsLimit('$limit'),
    if (overridden) l.platformRegistryTillsOverridden,
  ].join('\n');
  return (text: text, over: over, hint: hint);
}

// ------------------------------------------------------------------- page

class PlatformRegistryPage extends ConsumerStatefulWidget {
  const PlatformRegistryPage({super.key});

  @override
  ConsumerState<PlatformRegistryPage> createState() => _PlatformRegistryPageState();
}

class _PlatformRegistryPageState extends ConsumerState<PlatformRegistryPage> {
  final _search = TextEditingController();
  String _query = '';
  _HealthFilter _health = _HealthFilter.all;
  _Sort _sort = _Sort.name;
  int _page = 0;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool get _filtering => _query.trim().isNotEmpty || _health != _HealthFilter.all;

  void _retry() => ref.invalidate(platformSnapshotProvider);

  void _resetFilters() {
    _search.clear();
    setState(() {
      _query = '';
      _health = _HealthFilter.all;
      _page = 0;
    });
  }

  bool _matches(PlatformStoreRow r, String q, DateTime now) {
    if (_health != _HealthFilter.all) {
      final level = r.healthAt(now).level;
      if (level == StoreHealthLevel.ok) return false;
      if (_health == _HealthFilter.bad && level != StoreHealthLevel.bad) return false;
    }
    if (q.isEmpty) return true;
    return r.name.toLowerCase().contains(q) ||
        r.id.toLowerCase().contains(q) ||
        (r.owner?.email.toLowerCase().contains(q) ?? false);
  }

  Future<void> _act(PlatformStoreRow r, _RowAction a) async {
    final s = r.store;
    final sub = r.subscription;
    switch (a) {
      case _RowAction.open:
        await openPlatformStore(context, r.id);
      case _RowAction.confirm:
        await showConfirmStore(context, s);
      case _RowAction.payment:
        if (sub != null) await showRecordPayment(context, s, sub);
      case _RowAction.extend:
        if (sub != null) await showExtendSubscription(context, s, sub);
      case _RowAction.copy:
        final l = context.l10n;
        await Clipboard.setData(ClipboardData(text: r.id));
        if (mounted) showSuccess(context, l.platformRegistryIdCopied(r.id));
    }
  }

  Future<void> _export(List<PlatformStoreRow> rows, DateTime now) {
    final l = context.l10n;
    String date(DateTime? d) => d == null ? '' : formatDate(d.toLocal());
    String time(DateTime? d) => d == null ? '' : formatDateTime(d.toLocal());
    return exportPlatformCsv(context, ref, stem: 'stores', rows: [
      [
        l.platformStore,
        l.platformStoreId,
        l.platformEnvironment,
        l.platformRegistryCsvOwnerEmail,
        l.platformColStatus,
        l.platformSubTariff,
        l.platformSubPaidUntil,
        l.platformSubTrialUntil,
        l.platformRegistryCsvDaysLeft,
        l.platformRegistryCsvLastPaymentDate,
        l.platformRegistryCsvLastPaymentAmount,
        l.platformRegistryCsvCurrency,
        l.platformDevicesCount,
        l.platformRegistryCsvTillsActive,
        l.platformRegistryCsvTillsLimit,
        l.platformLastUpload,
        l.platformRegistryColHealth,
        l.platformRegistryCsvHealthReasons,
        l.platformCreatedAt,
      ],
      for (final r in rows)
        () {
          final b = r.bucketAt(now);
          final s = r.subscription;
          final p = r.lastPayment;
          final h = r.healthAt(now);
          return <Object?>[
            _storeName(l, r),
            r.id,
            r.store.environment.labelIn(l),
            r.owner?.email ?? '',
            _statusLabel(l, b),
            s == null ? '' : tariffLabel(l, s.tariff),
            date(s?.paidUntil),
            date(s?.trialUntil),
            r.daysLeftAt(now),
            date(p == null ? null : p.paidAt ?? p.createdAt),
            p?.amount,
            p?.currency ?? '',
            r.store.deviceCount,
            r.activeTillsAt(now),
            r.tillLimit,
            time(r.lastUpload),
            platformHealthLabel(l, h.level),
            [for (final x in h.reasons) platformHealthReasonLabel(l, x)].join(' · '),
            time(r.store.createdAt),
          ];
        }(),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final async = ref.watch(platformSnapshotProvider);
    final bucket = ref.watch(platformNavProvider.select((n) => n.storesBucket));
    final snap = async.value;
    final failed = async.hasError && !async.isLoading;

    final create = FilledButton.icon(
      key: const ValueKey('platform-create-store'),
      onPressed: () => showCreateStoreForClient(context, ref),
      icon: const DdIcon(DdIcons.plus),
      label: Text(l.platformCreateStore),
    );

    if (snap == null) {
      return PlatformScrollPage(
        key: const ValueKey('platform-stores'),
        children: [
          PlatformHead(title: l.platformTabStores, actions: [const PlatformExportButton(onPressed: null), create]),
          if (failed)
            PlatformErrorBox(async.error!, onRetry: _retry)
          else
            const PlatformListCard(children: [PlatformLoadingRows()]),
        ],
      );
    }

    final now = DateTime.now();
    final counts = snap.countsAt(now);
    final inTab = bucket == null ? snap.rows : snap.inBucket(bucket, now);
    final q = _query.trim().toLowerCase();
    final found = _sortRows([for (final r in inTab) if (_matches(r, q, now)) r], _sort, now);
    final pages = (found.length + _pageSize - 1) ~/ _pageSize;
    final page = pages == 0 ? 0 : _page.clamp(0, pages - 1);
    final shown = found.skip(page * _pageSize).take(_pageSize).toList();
    final pending = counts[StoreBucket.pending] ?? 0;
    final stale = failed ? async.error : null;

    final List<Widget> body;
    if (snap.rows.isEmpty) {
      body = [
        PlatformEmpty(
          key: const ValueKey('platform-stores-empty'),
          icon: DdIcons.building,
          title: l.platformStoresEmpty,
          message: l.platformStoresEmptyHint,
        ),
      ];
    } else if (found.isEmpty) {
      body = [
        PlatformEmpty(
          key: const ValueKey('platform-stores-nothing'),
          icon: _filtering ? DdIcons.searchX : DdIcons.building,
          compact: true,
          title: _filtering ? l.commonNothingFound : l.platformRegistryEmptyTab,
          action: _filtering
              ? OutlinedButton(
                  key: const ValueKey('platform-stores-reset'),
                  onPressed: _resetFilters,
                  child: Text(l.commonReset),
                )
              : null,
        ),
      ];
    } else {
      body = [
        LayoutBuilder(
          builder: (context, box) => _StoreList(
            key: const ValueKey('platform-stores-list'),
            rows: shown,
            now: now,
            cards: DdLayout.of(context).isPhone || box.maxWidth < _cardsBelow,
            tier: _Tier.forWidth(box.maxWidth),
            onOpen: (r) => _act(r, _RowAction.open),
            onAction: _act,
          ),
        ),
      ];
    }

    return PlatformScrollPage(
      key: const ValueKey('platform-stores'),
      children: [
        PlatformHead(
          title: l.platformTabStores,
          subtitle: [
            l.platformRegistryStoresCount(snap.rows.length),
            if (pending > 0) l.platformMenuCountPending(pending),
            platformDataAt(l, snap.fetchedAt),
          ].join(' · '),
          actions: [
            PlatformExportButton(onPressed: () => _export(found, now)),
            create,
          ],
        ),
        if (stale != null) ...[
          DdBanner(
            key: const ValueKey('platform-stores-stale'),
            variant: platformIsOffline(stale) ? DdBannerVariant.warning : DdBannerVariant.danger,
            message: platformIsOffline(stale) ? l.platformCloudOfflineAt(platformTime(snap.fetchedAt)) : errorText(stale),
            actions: [DdBannerAction(label: l.commonRetry, onPressed: _retry)],
          ),
          const SizedBox(height: DdSpace.s16),
        ],
        PlatformStatusTabs<StoreBucket?>(
          keyPrefix: 'platform-stores-tab',
          semanticLabel: l.platformColStatus,
          selected: bucket,
          onSelected: (b) {
            setState(() => _page = 0);
            ref.read(platformNavProvider.notifier).setStoresBucket(b);
          },
          tabs: [
            PlatformStatusTab<StoreBucket?>(null, l.platformBucketAll, count: snap.rows.length),
            for (final b in StoreBucket.values)
              PlatformStatusTab<StoreBucket?>(b, platformBucketLabel(l, b), count: counts[b] ?? 0, tone: _tabTone(b)),
          ],
        ),
        const SizedBox(height: DdSpace.s16),
        PlatformListCard(
          toolbar: PlatformToolbar(
            search: SearchField(
              key: const ValueKey('platform-stores-search'),
              controller: _search,
              // `--control-sm` next to the 32 px chips; touch size on a phone.
              dense: !DdLayout.of(context).isPhone,
              hint: l.platformRegistrySearch,
              onChanged: (v) => setState(() {
                _query = v;
                _page = 0;
              }),
            ),
            actions: [
              _MenuChip<_HealthFilter>(
                key: const ValueKey('platform-stores-health'),
                icon: DdIcons.activity,
                active: _health != _HealthFilter.all,
                label: _healthLabel(l, _health),
                value: _health,
                items: [for (final h in _HealthFilter.values) (h, _healthLabel(l, h), 'platform-stores-health-${h.name}')],
                onSelected: (h) => setState(() {
                  _health = h;
                  _page = 0;
                }),
              ),
              _MenuChip<_Sort>(
                key: const ValueKey('platform-stores-sort'),
                icon: DdIcons.arrowUpDown,
                label: _sortLabel(l, _sort),
                value: _sort,
                items: [for (final s in _Sort.values) (s, _sortLabel(l, s), 'platform-stores-sort-${s.name}')],
                onSelected: (s) => setState(() {
                  _sort = s;
                  _page = 0;
                }),
              ),
            ],
            summary: l.platformRegistryFound('${found.length}', '${inTab.length}'),
          ),
          footer: found.length > _pageSize
              ? _Pager(
                  from: page * _pageSize + 1,
                  to: page * _pageSize + shown.length,
                  total: found.length,
                  onPrev: page > 0 ? () => setState(() => _page = page - 1) : null,
                  onNext: page < pages - 1 ? () => setState(() => _page = page + 1) : null,
                )
              : null,
          children: body,
        ),
      ],
    );
  }
}

String _healthLabel(AppLocalizations l, _HealthFilter h) => switch (h) {
      _HealthFilter.all => l.platformRegistryHealthAll,
      _HealthFilter.bad => l.platformRegistryHealthBad,
      _HealthFilter.attention => l.platformRegistryHealthAttention,
    };

String _sortLabel(AppLocalizations l, _Sort s) => switch (s) {
      _Sort.name => l.platformRegistrySortName,
      _Sort.created => l.platformRegistrySortCreated,
      _Sort.daysLeft => l.platformRegistrySortDaysLeft,
      _Sort.upload => l.platformRegistrySortUpload,
    };

// ------------------------------------------------------------- filter bar

/// A filter-bar chip (`dd-chip`, active = primary-subtle) that opens a menu
/// of choices; the chosen one is checked.
class _MenuChip<T> extends StatelessWidget {
  const _MenuChip({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.items,
    required this.onSelected,
    this.active = false,
  });
  final DdIconData icon;
  final String label;
  final T value;

  /// Value, label and key of each choice.
  final List<(T, String, String)> items;
  final ValueChanged<T> onSelected;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final fg = active ? c.primaryText : c.textSecondary;
    final touch = DdLayout.of(context).isPhone;
    return PopupMenuButton<T>(
      tooltip: label,
      initialValue: value,
      onSelected: onSelected,
      position: PopupMenuPosition.under,
      itemBuilder: (_) => [
        for (final (v, text, key) in items)
          PopupMenuItem<T>(
            key: ValueKey(key),
            value: v,
            child: Row(
              children: [
                SizedBox(
                  width: DdSizesTokens.iconSm,
                  child: v == value ? DdIcon(DdIcons.check, size: DdSizesTokens.iconSm, color: c.primaryText) : null,
                ),
                const SizedBox(width: DdSpace.s8),
                Flexible(child: Text(text)),
              ],
            ),
          ),
      ],
      child: Container(
        constraints: BoxConstraints(minHeight: touch ? DdSizesTokens.controlLg : DdSizesTokens.controlSm),
        padding: const EdgeInsets.symmetric(horizontal: DdSpace.s12),
        decoration: BoxDecoration(
          color: active ? c.primarySubtle : c.surface,
          border: Border.all(color: active ? c.primaryBorder : c.borderDefault),
          borderRadius: DdRadius.borderFull,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            DdIcon(icon, size: DdSizesTokens.iconSm, color: active ? c.primaryText : c.textTertiary),
            const SizedBox(width: DdSpace.s6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: dd.type.bodySm.copyWith(color: fg, fontWeight: FontWeight.w500),
              ),
            ),
            const SizedBox(width: DdSpace.s4),
            DdIcon(DdIcons.chevronDown, size: DdSizesTokens.iconXs, color: fg),
          ],
        ),
      ),
    );
  }
}

/// `dd-pagination`: «1–50 из 120», «Назад» / «Вперёд».
class _Pager extends StatelessWidget {
  const _Pager({required this.from, required this.to, required this.total, this.onPrev, this.onNext});
  final int from;
  final int to;
  final int total;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    final style = OutlinedButton.styleFrom(minimumSize: const Size(0, DdSizesTokens.controlSm));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s8),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: c.borderSubtle))),
      child: Row(
        children: [
          Expanded(
            child: Text(
              l.platformRegistryRange('$from', '$to', '$total'),
              key: const ValueKey('platform-stores-range'),
              style: dd.type.bodySm.copyWith(color: c.textSecondary, fontFeatures: const [FontFeature.tabularFigures()]),
            ),
          ),
          OutlinedButton.icon(
            key: const ValueKey('platform-stores-prev'),
            style: style,
            onPressed: onPrev,
            icon: const DdIcon(DdIcons.chevronLeft, size: DdSizesTokens.iconSm),
            label: Text(l.commonBack),
          ),
          const SizedBox(width: DdSpace.s8),
          OutlinedButton.icon(
            key: const ValueKey('platform-stores-next'),
            style: style,
            onPressed: onNext,
            iconAlignment: IconAlignment.end,
            icon: const DdIcon(DdIcons.chevronRight, size: DdSizesTokens.iconSm),
            label: Text(l.platformRegistryNext),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------- rows

/// The rows of the current page: a `dd-table` (with the columns the [tier]
/// has room for) or `dd-list` cards.
class _StoreList extends StatelessWidget {
  const _StoreList({
    super.key,
    required this.rows,
    required this.now,
    required this.cards,
    required this.tier,
    required this.onOpen,
    required this.onAction,
  });
  final List<PlatformStoreRow> rows;
  final DateTime now;
  final bool cards;
  final _Tier tier;
  final ValueChanged<PlatformStoreRow> onOpen;
  final void Function(PlatformStoreRow row, _RowAction action) onAction;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    if (cards) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final r in rows) _StoreCard(row: r, now: now, onOpen: onOpen, onAction: onAction),
        ],
      );
    }
    // Widths from the real figures: a date ~84 px («пробный период» under
    // it ~96), «2 400 000 UZS» ~108, the «Ждёт подтверждения» pill ~161;
    // the health reason gets two lines of ~125 px.
    final cols = [
      PlatformCol(l.platformStore, flex: 3),
      if (tier.owner) PlatformCol(l.platformStoreOwner, flex: 2),
      PlatformCol(l.platformRegistryColStatus, width: 164),
      PlatformCol(l.platformSubPaidUntil, width: 100),
      if (tier.lastPayment) PlatformCol(l.platformRegistryColLastPayment, width: 116, end: true),
      PlatformCol(l.platformColDevices, width: 56, end: true),
      tier == _Tier.full
          ? PlatformCol(l.platformLastUpload, width: 128)
          : PlatformCol(l.platformRegistryColUpload, width: 96),
      if (tier.healthColumn) PlatformCol(l.platformRegistryColHealth, width: tier == _Tier.full ? 180 : 150),
      if (tier.created) PlatformCol(l.platformCreatedAt, width: 88, end: true),
      const PlatformCol('', width: DdSizesTokens.controlMd),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PlatformTableHead(cols),
        for (final r in rows) _StoreRow(row: r, now: now, tier: tier, columns: cols, onOpen: onOpen, onAction: onAction),
      ],
    );
  }
}

/// Square store avatar: initials, or the ban mark of a blocked store.
Widget _avatar(AppLocalizations l, PlatformStoreRow r) => PlatformAvatar(
      label: platformInitials(_storeName(l, r)),
      icon: r.store.blocked ? DdIcons.ban : null,
      tone: r.store.blocked ? DdTone.danger : DdTone.neutral,
      square: true,
    );

/// «TEST» (`dd-badge--warning`) of a test store.
class _TestBadge extends StatelessWidget {
  const _TestBadge();
  @override
  Widget build(BuildContext context) => Tooltip(
        message: context.l10n.syncEnvTest,
        child: const DdBadge(label: 'TEST', tone: DdTone.warning),
      );
}

/// The status pill (key `platform-store-sub-<id>`).
Widget _statusPill(AppLocalizations l, PlatformStoreRow r, StoreBucket b) => DdStatusPill(
      key: ValueKey('platform-store-sub-${r.id}'),
      label: _statusLabel(l, b),
      tone: platformBucketTone(b),
    );

/// «Подтвердить» right in the row of a store waiting for confirmation (its
/// registers do not sell until then): a small text button in a table row,
/// an outlined one on a card.
Widget _confirmButton(BuildContext context, PlatformStoreRow r, VoidCallback onPressed, {bool outlined = false}) {
  final l = context.l10n;
  final key = ValueKey('platform-store-confirm-${r.id}');
  const icon = DdIcon(DdIcons.checkCircle, size: DdSizesTokens.iconSm);
  final label = Text(l.commonConfirm, maxLines: 1, overflow: TextOverflow.ellipsis);
  if (outlined) {
    return OutlinedButton.icon(
      key: key,
      style: OutlinedButton.styleFrom(minimumSize: const Size(0, DdSizesTokens.controlMd)),
      onPressed: onPressed,
      icon: icon,
      label: label,
    );
  }
  return TextButton.icon(
    key: key,
    style: TextButton.styleFrom(
      minimumSize: const Size(0, DdSizesTokens.avatarMd),
      padding: const EdgeInsets.symmetric(horizontal: DdSpace.s6),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.compact,
      textStyle: context.dd.type.label,
    ),
    onPressed: onPressed,
    icon: icon,
    label: label,
  );
}

/// A store as a `dd-table` row (tablet / desktop).
class _StoreRow extends StatelessWidget {
  const _StoreRow({
    required this.row,
    required this.now,
    required this.tier,
    required this.columns,
    required this.onOpen,
    required this.onAction,
  });
  final PlatformStoreRow row;
  final DateTime now;
  final _Tier tier;
  final List<PlatformCol> columns;
  final ValueChanged<PlatformStoreRow> onOpen;
  final void Function(PlatformStoreRow row, _RowAction action) onAction;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    final r = row;
    final b = r.bucketAt(now);
    final narrow = tier == _Tier.narrow;
    final caption = dd.type.caption.copyWith(color: c.textTertiary);
    final term = _term(r, b);
    final owed = b == StoreBucket.grace || b == StoreBucket.expired;
    final pay = r.lastPayment;
    final tills = _tills(l, r, now);
    final line = _statusLine(l, r, b, now);

    Widget lines(Widget first, String? second, {bool end = false}) => Column(
          crossAxisAlignment: end ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            first,
            if ((second ?? '').isNotEmpty)
              Text(second!, maxLines: 1, overflow: TextOverflow.ellipsis, style: caption),
          ],
        );

    // The narrow table has no room for a health column: the health dot goes
    // before the name. A long name takes a second line.
    final storeCell = Row(
      children: [
        if (tier.avatar) ...[_avatar(l, r), const SizedBox(width: DdSpace.s12)],
        if (narrow) ...[
          PlatformHealthDot(r.healthAt(now), compact: true, key: ValueKey('platform-store-health-${r.id}')),
          const SizedBox(width: DdSpace.s8),
        ],
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Tooltip(
                      message: _storeName(l, r),
                      child: Text(
                        _storeName(l, r),
                        key: ValueKey('platform-store-name-${r.id}'),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: dd.type.bodyStrong.copyWith(color: c.textPrimary),
                      ),
                    ),
                  ),
                  if (_isTest(r)) ...[const SizedBox(width: DdSpace.s6), const _TestBadge()],
                ],
              ),
              Tooltip(
                message: r.id,
                child: Text(r.id,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: dd.type.monoSm.copyWith(color: c.textTertiary)),
              ),
            ],
          ),
        ),
      ],
    );

    final owner = r.owner;
    final ownerCell = owner == null
        ? Text('—', style: dd.type.bodySm.copyWith(color: c.textTertiary))
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Tooltip(
                message: owner.email,
                child: Text(owner.email,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: dd.type.bodySm.copyWith(color: c.textSecondary)),
              ),
              // `dd-badge` (tag) flags: they fit the e-mail's column.
              if (owner.blocked)
                Padding(
                  padding: const EdgeInsets.only(top: DdSpace.s2),
                  child: Tooltip(
                    message: l.platformAccountBlockedBadge,
                    child: DdBadge(label: l.platformBlocked, tone: DdTone.danger),
                  ),
                )
              else if (!owner.emailVerified)
                Padding(
                  padding: const EdgeInsets.only(top: DdSpace.s2),
                  child: Tooltip(
                    message: l.platformEmailUnverified,
                    child: DdBadge(label: l.platformRegistryOwnerUnverified, tone: DdTone.warning),
                  ),
                ),
            ],
          );

    final statusCell = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        _statusPill(l, r, b),
        if (r.pending)
          Padding(
            padding: const EdgeInsets.only(top: DdSpace.s2),
            child: _confirmButton(context, r, () => onAction(r, _RowAction.confirm)),
          )
        else if (line.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: DdSpace.s2),
            child: Text(line, maxLines: 2, overflow: TextOverflow.ellipsis, style: caption),
          ),
      ],
    );

    final termCell = term.at == null
        ? Text('—', style: dd.type.numeric.copyWith(color: c.textTertiary))
        : lines(
            Text(
              formatDate(term.at!.toLocal()),
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.fade,
              style: dd.type.numeric.copyWith(color: owed ? c.dangerText : c.textPrimary),
            ),
            term.trial ? l.platformRegistryTrial : null,
          );

    final payCell = pay == null
        ? Text('—', style: dd.type.numeric.copyWith(color: c.textTertiary))
        : lines(
            PlatformNum(platformMoney(pay.amount, pay.currency), strong: true),
            (pay.paidAt ?? pay.createdAt) == null ? null : formatDate((pay.paidAt ?? pay.createdAt)!.toLocal()),
            end: true,
          );

    final tillsCell = Tooltip(
      message: tills.hint,
      child: Text(
        tills.text,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.fade,
        style: dd.type.numericStrong.copyWith(color: tills.over ? c.warningText : c.textPrimary),
      ),
    );

    final uploadCell = Tooltip(
      message: l.platformLastUploadHint,
      child: Text(
        platformAgo(l, r.lastUpload, now: now),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: dd.type.bodySm.copyWith(color: r.lastUpload == null ? c.textTertiary : c.textSecondary),
      ),
    );

    return PlatformTableRow(
      key: ValueKey('platform-store-${r.id}'),
      columns: columns,
      onTap: () => onOpen(r),
      cells: [
        storeCell,
        if (tier.owner) ownerCell,
        statusCell,
        termCell,
        if (tier.lastPayment) payCell,
        tillsCell,
        uploadCell,
        if (tier.healthColumn) PlatformHealthDot(r.healthAt(now), key: ValueKey('platform-store-health-${r.id}')),
        if (tier.created)
          PlatformNum(r.store.createdAt == null ? '—' : formatDate(r.store.createdAt!.toLocal())),
        _RowMenu(row: r, onAction: onAction),
      ],
    );
  }
}

/// A store as a `dd-list` card (phone): name with its pills, one line of
/// facts, the health and the menu (plus «Подтвердить» while it waits).
class _StoreCard extends StatelessWidget {
  const _StoreCard({required this.row, required this.now, required this.onOpen, required this.onAction});
  final PlatformStoreRow row;
  final DateTime now;
  final ValueChanged<PlatformStoreRow> onOpen;
  final void Function(PlatformStoreRow row, _RowAction action) onAction;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final r = row;
    final b = r.bucketAt(now);
    final tills = _tills(l, r, now);
    final facts = [
      _statusLine(l, r, b, now),
      l.platformRegistryRowFacts(tills.text, platformAgo(l, r.lastUpload, now: now)),
    ].where((s) => s.isNotEmpty).join(' · ');
    return PlatformRowCard(
      key: ValueKey('platform-store-${r.id}'),
      onTap: () => onOpen(r),
      leading: _avatar(l, r),
      content: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                PlatformItemText(
                  title: _storeName(l, r),
                  badges: [_statusPill(l, r, b), if (_isTest(r)) const _TestBadge()],
                  lines: [facts],
                ),
                const SizedBox(height: DdSpace.s6),
                PlatformHealthDot(r.healthAt(now)),
                if (r.pending) ...[
                  const SizedBox(height: DdSpace.s8),
                  _confirmButton(context, r, () => onAction(r, _RowAction.confirm), outlined: true),
                ],
              ],
            ),
          ),
          const SizedBox(width: DdSpace.s4),
          _RowMenu(row: r, onAction: onAction),
        ],
      ),
    );
  }
}

/// «⋯» of a row: Открыть · Подтвердить магазин (waiting) · Записать оплату
/// and Продлить (confirmed, not blocked) · Скопировать ID.
class _RowMenu extends StatelessWidget {
  const _RowMenu({required this.row, required this.onAction});
  final PlatformStoreRow row;
  final void Function(PlatformStoreRow row, _RowAction action) onAction;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.dd.colors;
    final money = row.subscription != null && !row.store.blocked;
    PopupMenuItem<_RowAction> item(_RowAction a, DdIconData icon, String text) => PopupMenuItem<_RowAction>(
          key: ValueKey('platform-store-action-${a.name}'),
          value: a,
          child: Row(
            children: [
              DdIcon(icon, size: DdSizesTokens.iconSm, color: c.textSecondary),
              const SizedBox(width: DdSpace.s12),
              Flexible(child: Text(text)),
            ],
          ),
        );
    return PopupMenuButton<_RowAction>(
      key: ValueKey('platform-store-menu-${row.id}'),
      tooltip: l.commonActions,
      padding: EdgeInsets.zero,
      style: IconButton.styleFrom(
        minimumSize: const Size.square(DdSizesTokens.controlMd),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      icon: DdIcon(DdIcons.moreHorizontal, size: DdSizesTokens.iconMd, color: c.textSecondary),
      onSelected: (a) => onAction(row, a),
      itemBuilder: (_) => [
        item(_RowAction.open, DdIcons.externalLink, l.platformRegistryOpen),
        if (row.pending) item(_RowAction.confirm, DdIcons.checkCircle, l.platformApprove),
        if (money) item(_RowAction.payment, DdIcons.wallet, l.platformSubRecordPayment),
        if (money) item(_RowAction.extend, DdIcons.calendarClock, l.platformSubExtend),
        item(_RowAction.copy, DdIcons.copy, l.platformRegistryCopyId),
      ],
    );
  }
}
