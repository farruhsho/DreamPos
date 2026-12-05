// «Подписки» of the platform console (ADM-14, gap M1): whom the platform
// owner chases, from the one snapshot of the console. Tabs (bound to
// [PlatformNav.subsTab], so a tile of «Обзор» opens one of them):
// «Требуют оплаты» (grace and expired, most overdue first), «Истекают ≤ 7
// дн.», «Пробные», «Пилот», «Ожидают подтверждения» (longest waiting
// first) and «Все». Each row: the term, how many days are left or overdue,
// the end of the grace days and whether the tills sell after it, the last
// payment and «≈ в месяц» of it; «Записать оплату» / «Продлить» /
// «Подтвердить» open the console's safe dialogs (platform_flows.dart).
//
// Honest limits: prices are not stored, so the money is what the platform
// admins recorded by hand («≈ в месяц по последним оплатам», never MRR);
// there are no automatic reminders (SMS / e-mail need a server), so the
// «Требуют оплаты» banner names whom to contact today.
//
// Width: a table on a tablet / desktop (all columns from 1000 px of rows,
// store · status · term below), `dd-list` rows on a phone or a narrow pane.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/platform/platform_providers.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../../l10n/subscription_labels.dart';
import 'platform_flows.dart';
import 'platform_kit.dart';
import 'platform_shell.dart';
import 'platform_stores.dart' show openPlatformStore;
import 'platform_widgets.dart';

// ------------------------------------------------------------------ rows

/// The stores of [tab] at [now], most urgent first: the most overdue, then
/// the longest waiting for confirmation, then the soonest end of a term;
/// pilots and blocked stores last (by name).
List<PlatformStoreRow> platformSubsRows(PlatformSnapshot snap, PlatformSubsTab tab, DateTime now) {
  final rows = [for (final r in snap.rows) if (platformSubsInTab(r, tab, now)) r];
  final keys = {for (final r in rows) r.id: _urgency(r, now)};
  rows.sort((a, b) {
    final ka = keys[a.id]!, kb = keys[b.id]!;
    if (ka.$1 != kb.$1) return ka.$1.compareTo(kb.$1);
    final ta = ka.$2, tb = kb.$2;
    if (ta != tb) {
      if (ta == null) return 1;
      if (tb == null) return -1;
      return ta.compareTo(tb);
    }
    final n = a.name.toLowerCase().compareTo(b.name.toLowerCase());
    return n != 0 ? n : a.id.compareTo(b.id);
  });
  return rows;
}

/// Whether [r] is listed on [tab] at [now].
bool platformSubsInTab(PlatformStoreRow r, PlatformSubsTab tab, DateTime now) => switch (tab) {
      PlatformSubsTab.needPayment => r.needsPaymentAt(now),
      PlatformSubsTab.endingSoon => r.endingSoonAt(now),
      PlatformSubsTab.trial => r.bucketAt(now) == StoreBucket.trial,
      PlatformSubsTab.pilot => r.bucketAt(now) == StoreBucket.pilot,
      PlatformSubsTab.pending => r.bucketAt(now) == StoreBucket.pending,
      PlatformSubsTab.all => true,
    };

/// (group, time): the group of the bucket, then the earlier time first —
/// the end of the term for debtors (the earlier, the more overdue) and for
/// running terms (the earlier, the sooner), the creation for stores
/// waiting for confirmation.
(int, DateTime?) _urgency(PlatformStoreRow r, DateTime now) {
  final s = r.subscription;
  return switch (r.bucketAt(now)) {
    StoreBucket.expired || StoreBucket.grace => (0, s?.endsAt),
    StoreBucket.pending => (1, r.store.createdAt),
    StoreBucket.trial => (2, s?.trialUntil),
    StoreBucket.active => (2, s?.paidUntil),
    StoreBucket.pilot => (3, null),
    StoreBucket.blocked => (4, null),
  };
}

String _tabLabel(AppLocalizations l, PlatformSubsTab t) => switch (t) {
      PlatformSubsTab.needPayment => l.platformSubsTabNeedPayment,
      PlatformSubsTab.endingSoon => l.platformSubsTabEndingSoon('${SubscriptionState.warnDays}'),
      PlatformSubsTab.trial => l.platformSubsTabTrial,
      PlatformSubsTab.pilot => l.platformBucketPilot,
      PlatformSubsTab.pending => l.platformBucketPending,
      PlatformSubsTab.all => l.platformBucketAll,
    };

DdTone? _tabTone(PlatformSubsTab t) => switch (t) {
      PlatformSubsTab.needPayment => DdTone.danger,
      PlatformSubsTab.endingSoon || PlatformSubsTab.pending => DdTone.warning,
      _ => null,
    };

String _name(AppLocalizations l, PlatformStoreRow r) => r.name.trim().isEmpty ? l.platformStoreNoName : r.name;

/// The word of the status pill (and of the export).
String _statusLabel(AppLocalizations l, StoreBucket b) => switch (b) {
      StoreBucket.pending => l.platformRegistryStatusPending,
      StoreBucket.trial => l.subscriptionStatusTrial,
      StoreBucket.active => l.subscriptionStatusActive,
      StoreBucket.pilot => l.subscriptionStatusPilot,
      StoreBucket.grace => l.subscriptionStatusGrace,
      StoreBucket.expired => l.subscriptionStatusExpired,
      StoreBucket.blocked => l.subscriptionStatusBlocked,
    };

/// Whole days a store has waited for confirmation (null: creation unknown).
int? _waitingDays(PlatformStoreRow r, DateTime now) {
  final c = r.store.createdAt;
  if (c == null) return null;
  final d = now.difference(c);
  return d.isNegative ? 0 : d.inDays;
}

String? _date(DateTime? t) => t == null ? null : formatDate(t.toLocal());

/// «Бизнес · farid@market.test»: the tariff (none while waiting) and the
/// owner's e-mail (whom to contact).
/// «Бизнес · e-mail владельца»; a pilot store's pill already says «Пилот».
String _storeSub(AppLocalizations l, PlatformStoreRow r) => [
      if (r.subscription != null && r.subscription!.tariff != Tariff.pilot) tariffLabel(l, r.subscription!.tariff),
      if ((r.owner?.email ?? '').isNotEmpty) r.owner!.email,
    ].join(' · ');

/// The term of a row: its end, the note under it (left / overdue /
/// waiting) and the tone of the note.
class _Term {
  const _Term({this.until, this.note, this.tone, this.trial = false, this.noTerm = false});
  final DateTime? until;
  final String? note;
  final DdTone? tone;

  /// [until] is the end of a trial (else of a paid term).
  final bool trial;

  /// Pilot, or a tariff without a term: «Без срока».
  final bool noTerm;
}

_Term _termOf(AppLocalizations l, PlatformStoreRow r, DateTime now) {
  final s = r.subscription;
  final b = r.bucketAt(now);
  DdTone? soon(int d) => d <= SubscriptionState.warnDays ? DdTone.warning : null;
  bool trialEnd(StoreSubscription s) => s.paidUntil == null || (s.trialUntil != null && s.trialUntil!.isAfter(s.paidUntil!));
  switch (b) {
    case StoreBucket.pending:
      final days = _waitingDays(r, now);
      final created = r.store.createdAt;
      final long = created != null && now.difference(created) > PlatformStoreRow.pendingTooLong;
      return _Term(note: days == null ? null : l.platformSubsWaiting('$days'), tone: long ? DdTone.danger : DdTone.warning);
    case StoreBucket.pilot:
      return const _Term(noTerm: true);
    case StoreBucket.trial:
      final d = r.daysLeftAt(now) ?? 0;
      return _Term(until: s!.trialUntil, note: l.platformSubsDaysLeft('$d'), tone: soon(d), trial: true);
    case StoreBucket.active:
      if (s!.paidUntil == null) return const _Term(noTerm: true);
      final d = r.daysLeftAt(now) ?? 0;
      return _Term(until: s.paidUntil, note: l.platformSubsDaysLeft('$d'), tone: soon(d));
    case StoreBucket.grace:
    case StoreBucket.expired:
      return _Term(
        until: s!.endsAt,
        note: l.platformSubsOverdue('${r.daysOverdueAt(now) ?? 0}'),
        tone: b == StoreBucket.expired ? DdTone.danger : DdTone.warning,
        trial: trialEnd(s),
      );
    case StoreBucket.blocked:
      return _Term(until: s?.endsAt, trial: s != null && trialEnd(s));
  }
}

/// The end of the grace days and whether the tills sell after it; the note
/// is red when an expired store has stopped selling, amber when it still
/// sells without paying.
({DateTime? until, String? note, DdTone? tone}) _graceOf(AppLocalizations l, PlatformStoreRow r, DateTime now) {
  final s = r.subscription;
  final b = r.bucketAt(now);
  if (s == null || s.endsAt == null || b == StoreBucket.pilot) return (until: null, note: null, tone: null);
  final sells = s.sellWhenExpired;
  return (
    until: s.graceEndsAt,
    note: sells ? l.platformSubsSellingYes : l.platformSubsSellingNo,
    tone: b == StoreBucket.expired ? (sells ? DdTone.warning : DdTone.danger) : null,
  );
}

String? _monthly(PlatformStoreRow r) {
  final m = r.monthlyEquivalent;
  return m == null ? null : platformMoney(m.amount, m.currency);
}

// ------------------------------------------------------------------ page

class PlatformSubscriptionsPage extends ConsumerStatefulWidget {
  const PlatformSubscriptionsPage({super.key});

  @override
  ConsumerState<PlatformSubscriptionsPage> createState() => _PlatformSubscriptionsPageState();
}

class _PlatformSubscriptionsPageState extends ConsumerState<PlatformSubscriptionsPage> {
  /// Stores whose dialog is open or whose write runs (a second tap waits).
  final _busy = <String>{};

  Future<void> _run(String id, Future<void> Function() op) async {
    if (_busy.contains(id)) return;
    setState(() => _busy.add(id));
    try {
      await op();
    } finally {
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  void _pay(PlatformStoreRow r) => _run(r.id, () => showRecordPayment(context, r.store, r.subscription!));

  void _extend(PlatformStoreRow r) => _run(r.id, () => showExtendSubscription(context, r.store, r.subscription!));

  void _confirm(PlatformStoreRow r) => _run(r.id, () => showConfirmStore(context, r.store));

  Future<void> _export(PlatformSnapshot snap, PlatformSubsTab tab, DateTime now) {
    final l = context.l10n;
    final rows = platformSubsRows(snap, tab, now);
    return exportPlatformCsv(context, ref, stem: 'subscriptions', rows: [
      [
        l.platformStore,
        l.platformStoreId,
        l.platformStoreOwner,
        l.platformSubTariff,
        l.platformColStatus,
        l.platformSubPaidUntil,
        l.platformSubTrialUntil,
        l.platformSubsCsvDaysLeft,
        l.platformSubsCsvDaysOverdue,
        l.platformSubsColGraceEnd,
        l.platformSubSelling,
        l.platformSubsColLastPayment,
        l.platformSubsCsvLastAmount,
        l.platformSubsCsvCurrency,
        l.platformSubsCsvMonthly,
        l.platformCreatedAt,
      ],
      for (final r in rows)
        () {
          final s = r.subscription;
          final last = r.lastPayment;
          final month = r.monthlyEquivalent;
          final hasTerm = s != null && s.endsAt != null && r.bucketAt(now) != StoreBucket.pilot;
          return <Object?>[
            _name(l, r),
            r.id,
            r.owner?.email,
            s == null ? null : tariffLabel(l, s.tariff),
            _statusLabel(l, r.bucketAt(now)),
            _date(s?.paidUntil),
            _date(s?.trialUntil),
            r.daysLeftAt(now),
            r.daysOverdueAt(now),
            hasTerm ? _date(s.graceEndsAt) : null,
            s == null ? null : (s.sellWhenExpired ? l.commonYes : l.commonNo),
            _date(last?.paidAt ?? last?.createdAt),
            last?.amount,
            last?.currency ?? month?.currency,
            month?.amount,
            _date(r.store.createdAt),
          ];
        }(),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final async = ref.watch(platformSnapshotProvider);
    final tab = ref.watch(platformNavProvider.select((n) => n.subsTab));
    final snap = async.value;
    final now = DateTime.now();
    final rows = snap == null ? const <PlatformStoreRow>[] : platformSubsRows(snap, tab, now);

    String? subtitle;
    if (snap != null) {
      // Confirmed = has a subscription document (a blocked store that was
      // never confirmed is not counted).
      final confirmed = snap.rows.where((r) => r.subscription != null).length;
      final estimate = snap.monthlyEstimate(now);
      final money = [
        for (final e in estimate.entries.toList()
          ..sort((a, b) => a.key == PlatformSnapshot.currency ? -1 : (b.key == PlatformSnapshot.currency ? 1 : 0)))
          platformMoney(e.value, e.key),
      ];
      subtitle = [
        l.platformSubsConfirmed('$confirmed'),
        l.platformMenuCountNeedPayment(snap.needingPayment(now).length),
        if (money.isNotEmpty) l.platformSubsMonthly(money.join(' + ')),
        platformDataAt(l, snap.fetchedAt),
      ].join(' · ');
    }

    final error = async.hasError ? async.error : null;
    // «Повторить» after a failed first read: the rows load (not the old
    // error) while it runs.
    final retrying = snap == null && async.isLoading;
    return PlatformScrollPage(
      key: const ValueKey('platform-subs'),
      children: [
        PlatformHead(
          title: l.platformNavSubscriptions,
          subtitle: subtitle,
          actions: [PlatformExportButton(onPressed: snap == null ? null : () => _export(snap, tab, now))],
        ),
        if (error != null && snap == null && !retrying)
          PlatformErrorBox(error, onRetry: () => ref.invalidate(platformSnapshotProvider))
        else ...[
          if (error != null && snap != null) ...[
            if (platformIsOffline(error))
              DdBanner(
                key: const ValueKey('platform-subs-offline'),
                variant: DdBannerVariant.warning,
                message: l.platformCloudOfflineAt(platformTime(snap.fetchedAt)),
                actions: [DdBannerAction(label: l.commonRetry, onPressed: () => ref.invalidate(platformSnapshotProvider))],
              )
            else
              PlatformErrorBox(error, onRetry: () => ref.invalidate(platformSnapshotProvider)),
            const SizedBox(height: DdSpace.s16),
          ],
          PlatformStatusTabs<PlatformSubsTab>(
            keyPrefix: 'platform-subs-tab',
            semanticLabel: l.platformSubsTabs,
            selected: tab,
            onSelected: (t) => ref.read(platformNavProvider.notifier).setSubsTab(t),
            tabs: [
              for (final t in PlatformSubsTab.values)
                PlatformStatusTab(
                  t,
                  _tabLabel(l, t),
                  count: snap?.rows.where((r) => platformSubsInTab(r, t, now)).length,
                  tone: _tabTone(t),
                ),
            ],
          ),
          const SizedBox(height: DdSpace.s16),
          if (tab == PlatformSubsTab.needPayment && rows.isNotEmpty) ...[
            _RemindBanner(names: [for (final r in rows) _name(l, r)]),
            const SizedBox(height: DdSpace.s16),
          ],
          PlatformListCard(
            children: [
              if (snap == null)
                const PlatformLoadingRows()
              else if (rows.isEmpty)
                _Empty(tab: tab)
              else
                _SubsList(
                  tab: tab,
                  rows: rows,
                  now: now,
                  busy: _busy,
                  onPay: _pay,
                  onExtend: _extend,
                  onConfirm: _confirm,
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// «Кому напомнить сегодня: …» — nobody is reminded automatically.
class _RemindBanner extends StatelessWidget {
  const _RemindBanner({required this.names});
  final List<String> names;

  static const _shown = 3;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final list = names.take(_shown).join(', ');
    final more = names.length > _shown ? ' ${l.platformSubsRemindMore('${names.length - _shown}')}' : '';
    return DdBanner(
      key: const ValueKey('platform-subs-remind'),
      variant: DdBannerVariant.info,
      icon: Icons.notifications_none_outlined,
      title: l.platformSubsRemindTitle('$list$more'),
      message: l.platformSubsRemindOwnerHint,
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.tab});
  final PlatformSubsTab tab;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final days = '${SubscriptionState.warnDays}';
    final (icon, title, message) = switch (tab) {
      PlatformSubsTab.needPayment =>
        (DdIcons.checkCircle, l.platformSubsEmptyNeedPayment, l.platformSubsEmptyNeedPaymentHint),
      PlatformSubsTab.endingSoon => (DdIcons.calendarClock, l.platformSubsEmptyEndingSoon(days), null),
      PlatformSubsTab.trial => (DdIcons.hourglass, l.platformSubsEmptyTrial, null),
      PlatformSubsTab.pilot => (DdIcons.flask, l.platformSubsEmptyPilot, null),
      PlatformSubsTab.pending => (DdIcons.checkCheck, l.platformSubsEmptyPending, l.platformSubsEmptyPendingHint),
      PlatformSubsTab.all => (DdIcons.building, l.platformStoresEmpty, l.platformStoresEmptyHint),
    };
    return PlatformEmpty(key: const ValueKey('platform-subs-empty'), icon: icon, title: title, message: message);
  }
}

// ------------------------------------------------------------------ list

enum _Layout { cards, medium, full }

/// Rows of the card: a `dd-table` (all columns from 1000 px of cells,
/// store · status · term below) or `dd-list` rows on a phone / narrow pane.
class _SubsList extends StatelessWidget {
  const _SubsList({
    required this.tab,
    required this.rows,
    required this.now,
    required this.busy,
    required this.onPay,
    required this.onExtend,
    required this.onConfirm,
  });
  final PlatformSubsTab tab;
  final List<PlatformStoreRow> rows;
  final DateTime now;
  final Set<String> busy;
  final ValueChanged<PlatformStoreRow> onPay;
  final ValueChanged<PlatformStoreRow> onExtend;
  final ValueChanged<PlatformStoreRow> onConfirm;

  /// Width of the row cells (the table row has 16 px on each side) from
  /// which every column fits.
  static const _fullFrom = 1024.0;
  static const _tableFrom = 600.0;

  // The widest pill: «Ждёт подтверждения» (~161), ky «Жеңилдик мөөнөтү».
  static const _statusW = 164.0;
  static const _termW = 116.0;
  static const _graceW = 120.0;
  static const _lastW = 112.0;
  static const _monthW = 112.0;
  static const _tillsW = 72.0;
  static const _actionsW = 196.0;
  static const _confirmW = 148.0;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final phone = DdLayout.of(context).isPhone;
    return LayoutBuilder(builder: (context, box) {
      final cells = box.maxWidth - DdSpace.s16 * 2;
      final layout = phone || cells < _tableFrom
          ? _Layout.cards
          : (cells >= _fullFrom ? _Layout.full : _Layout.medium);
      Widget actions(PlatformStoreRow r, {required bool table}) => _RowActions(
            row: r,
            primaryPay: tab == PlatformSubsTab.needPayment,
            table: table,
            busy: busy.contains(r.id),
            onPay: () => onPay(r),
            onExtend: () => onExtend(r),
            onConfirm: () => onConfirm(r),
          );
      if (layout == _Layout.cards) {
        return Column(
          key: const ValueKey('platform-subs-list'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final r in rows)
              _SubsCard(row: r, now: now, actions: r.store.blocked ? null : actions(r, table: false)),
          ],
        );
      }
      final full = layout == _Layout.full;
      final pendingTab = tab == PlatformSubsTab.pending;
      final cols = pendingTab
          ? [
              PlatformCol(l.platformStore, flex: 1),
              PlatformCol(l.platformCreatedAt, width: _termW),
              PlatformCol(l.platformColDevices, width: _tillsW, end: true),
              const PlatformCol('', width: _confirmW, end: true),
            ]
          : [
              PlatformCol(l.platformStore, flex: 1),
              PlatformCol(l.platformColStatus, width: _statusW),
              PlatformCol(tab == PlatformSubsTab.trial ? l.platformSubsColTrialUntil : l.platformSubsColUntil,
                  width: _termW),
              if (full) ...[
                PlatformCol(l.platformSubsColGraceEnd, width: _graceW),
                PlatformCol(l.platformSubsColLastPayment, width: _lastW, end: true),
                PlatformCol(l.platformSubsColMonthly, width: _monthW, end: true),
              ],
              const PlatformCol('', width: _actionsW, end: true),
            ];
      return Column(
        key: const ValueKey('platform-subs-list'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PlatformTableHead(cols),
          for (final r in rows)
            PlatformTableRow(
              key: ValueKey('platform-subs-row-${r.id}'),
              columns: cols,
              onTap: () => openPlatformStore(context, r.id),
              cells: pendingTab
                  ? [
                      _StoreCell(row: r, now: now),
                      _TermCell(row: r, now: now, created: true),
                      PlatformNum('${r.devices.length}'),
                      actions(r, table: true),
                    ]
                  : [
                      _StoreCell(row: r, now: now),
                      _StatusPill(row: r, now: now),
                      _TermCell(row: r, now: now),
                      if (full) ...[
                        _GraceCell(row: r, now: now),
                        _LastPaymentCell(row: r),
                        PlatformNum(_monthly(r) ?? '—', strong: _monthly(r) != null),
                      ],
                      actions(r, table: true),
                    ],
            ),
        ],
      );
    });
  }
}

/// The status pill of a row.
class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.row, required this.now});
  final PlatformStoreRow row;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final b = row.bucketAt(now);
    return DdStatusPill(label: _statusLabel(context.l10n, b), tone: platformBucketTone(b));
  }
}

/// A test store is not a client to chase.
bool _testStore(PlatformStoreRow r) => r.store.environment.name == 'test';

/// The name and «Бизнес · e-mail владельца» (no avatar: the room goes to
/// the name, the status pill says what the avatar would).
class _StoreCell extends StatelessWidget {
  const _StoreCell({required this.row, required this.now});
  final PlatformStoreRow row;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Row(
      children: [
        Flexible(child: PlatformCellText(_name(l, row), sub: _storeSub(l, row), titleLines: 2)),
        if (_testStore(row)) ...[
          const SizedBox(width: DdSpace.s6),
          const DdBadge(label: 'TEST', tone: DdTone.warning),
        ],
      ],
    );
  }
}

/// A date (or «—») over a short note in its tone; [end] right-aligns both.
class _TwoLines extends StatelessWidget {
  const _TwoLines(this.title, {this.note, this.tone, this.end = false, this.tooltip});
  final String title;
  final String? note;
  final DdTone? tone;
  final bool end;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final align = end ? TextAlign.end : TextAlign.start;
    final body = Column(
      crossAxisAlignment: end ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: align,
            style: dd.type.numeric.copyWith(color: c.textPrimary)),
        if ((note ?? '').isNotEmpty)
          Text(note!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: align,
              style: dd.type.caption.copyWith(
                color: tone == null ? c.textTertiary : tone!.colors(c).text,
                fontWeight: tone == null ? null : FontWeight.w600,
              )),
      ],
    );
    return tooltip == null ? body : Tooltip(message: tooltip!, child: body);
  }
}

/// «Срок до»: the end of the term with what is left / overdue (or how long
/// a store has waited for confirmation). [created]: the column is «Создан»
/// (the «Ожидают подтверждения» tab).
class _TermCell extends StatelessWidget {
  const _TermCell({required this.row, required this.now, this.created = false});
  final PlatformStoreRow row;
  final DateTime now;
  final bool created;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final t = _termOf(l, row, now);
    // A store waiting for confirmation has no term: when it was created
    // under «Создан», «—» (with «ждёт N дн.») under «Срок до».
    final title = row.pending
        ? (created ? (_date(row.store.createdAt) ?? '—') : '—')
        : t.noTerm
            ? l.platformSubNoTerm
            : (_date(t.until) ?? '—');
    final tip = t.until == null ? null : '${t.trial ? l.platformSubTrialUntil : l.platformSubPaidUntil}: $title';
    return _TwoLines(title, note: t.note, tone: t.tone, tooltip: tip);
  }
}

/// «Конец льготы» with «продажи после: да / нет».
class _GraceCell extends StatelessWidget {
  const _GraceCell({required this.row, required this.now});
  final PlatformStoreRow row;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final g = _graceOf(l, row, now);
    final sells = row.subscription?.sellWhenExpired ?? false;
    return _TwoLines(
      _date(g.until) ?? '—',
      note: g.note,
      tone: g.tone,
      tooltip: g.note == null ? null : '${l.platformSubSelling}: ${sells ? l.platformSubAllowed : l.platformSubForbidden}',
    );
  }
}

/// The date and the amount of the last payment.
class _LastPaymentCell extends StatelessWidget {
  const _LastPaymentCell({required this.row});
  final PlatformStoreRow row;

  @override
  Widget build(BuildContext context) {
    final p = row.lastPayment;
    if (p == null) return const PlatformNum('—');
    return _TwoLines(_date(p.paidAt ?? p.createdAt) ?? '—', note: platformMoney(p.amount, p.currency), end: true);
  }
}

/// «Подтвердить» for a store waiting for confirmation; «Записать оплату»
/// (primary on «Требуют оплаты») and «Продлить» for a confirmed one;
/// nothing for a blocked store.
class _RowActions extends StatelessWidget {
  const _RowActions({
    required this.row,
    required this.primaryPay,
    required this.table,
    required this.busy,
    required this.onPay,
    required this.onExtend,
    required this.onConfirm,
  });
  final PlatformStoreRow row;
  final bool primaryPay;

  /// In a table row: 32 px buttons, «Продлить» as an icon.
  final bool table;
  final bool busy;
  final VoidCallback onPay;
  final VoidCallback onExtend;
  final VoidCallback onConfirm;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final id = row.id;
    if (row.store.blocked) return const SizedBox.shrink();
    // `dd-btn--sm` in a table row: 32 high, 13 px, 12 px sides.
    final size = table ? const Size(0, DdSizesTokens.controlSm) : const Size(0, DdSizesTokens.touchMin);
    final padding = table ? const EdgeInsets.symmetric(horizontal: DdSpace.s12) : null;
    final text = table ? context.dd.type.label : null;
    Text label(String s) => Text(s, maxLines: 1, overflow: TextOverflow.ellipsis);
    if (row.pending) {
      return FilledButton.icon(
        key: ValueKey('platform-subs-confirm-$id'),
        style: FilledButton.styleFrom(minimumSize: size, padding: padding, textStyle: text),
        onPressed: busy ? null : onConfirm,
        icon: const DdIcon(DdIcons.check, size: DdSizesTokens.iconSm),
        label: label(l.platformSubsConfirm),
      );
    }
    // Words only on the money buttons: «Записать оплату» keeps its whole
    // label in a table cell and next to «Продлить» on a phone.
    final pay = primaryPay
        ? FilledButton(
            key: ValueKey('platform-subs-pay-$id'),
            style: FilledButton.styleFrom(minimumSize: size, padding: padding, textStyle: text),
            onPressed: busy ? null : onPay,
            child: label(l.platformSubRecordPayment),
          )
        : OutlinedButton(
            key: ValueKey('platform-subs-pay-$id'),
            style: OutlinedButton.styleFrom(minimumSize: size, padding: padding, textStyle: text),
            onPressed: busy ? null : onPay,
            child: label(l.platformSubRecordPayment),
          );
    final extend = table
        ? IconButton.outlined(
            key: ValueKey('platform-subs-extend-$id'),
            tooltip: l.platformSubExtend,
            style: IconButton.styleFrom(
              minimumSize: const Size.square(DdSizesTokens.controlSm),
              fixedSize: const Size.square(DdSizesTokens.controlSm),
              padding: EdgeInsets.zero,
            ),
            onPressed: busy ? null : onExtend,
            icon: const DdIcon(DdIcons.calendarClock, size: DdSizesTokens.iconSm),
          )
        : OutlinedButton(
            key: ValueKey('platform-subs-extend-$id'),
            style: OutlinedButton.styleFrom(minimumSize: size),
            onPressed: busy ? null : onExtend,
            child: label(l.platformSubExtend),
          );
    if (!table) {
      // Under the text of a card (always there, whatever the width: see
      // [_SubsCard]): one line, the primary on the right taking the room.
      return Row(children: [extend, const SizedBox(width: DdSpace.s8), Expanded(child: pay)]);
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(child: pay),
        const SizedBox(width: DdSpace.s6),
        extend,
      ],
    );
  }
}

/// A row as a `dd-list` item (phone, narrow pane): name and status, the
/// tariff and owner, the term, the grace days and the money.
class _SubsCard extends StatelessWidget {
  const _SubsCard({required this.row, required this.now, required this.actions});
  final PlatformStoreRow row;
  final DateTime now;
  final Widget? actions;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    final r = row;
    final caption = dd.type.caption.copyWith(color: c.textTertiary);
    TextStyle toned(DdTone? t) =>
        t == null ? caption : caption.copyWith(color: t.colors(c).text, fontWeight: FontWeight.w600);
    final t = _termOf(l, r, now);
    final g = _graceOf(l, r, now);
    final last = r.lastPayment;
    final month = _monthly(r);

    final termLead = r.pending
        ? (r.store.createdAt == null ? null : '${l.platformCreatedAt}: ${_date(r.store.createdAt)}')
        : t.noTerm
            ? l.platformSubNoTerm
            : t.until == null
                ? null
                : '${t.trial ? l.platformSubTrialUntil : l.platformSubPaidUntil}: ${_date(t.until)}';
    final lines = <InlineSpan>[
      if (termLead != null || t.note != null)
        TextSpan(children: [
          if (termLead != null) TextSpan(text: termLead),
          if (termLead != null && t.note != null) const TextSpan(text: ' · '),
          if (t.note != null) TextSpan(text: t.note, style: toned(t.tone)),
          if (r.pending) TextSpan(text: ' · ${l.platformSubsTills('${r.devices.length}')}'),
        ]),
      if (g.until != null)
        TextSpan(children: [
          TextSpan(text: l.platformSubsGraceUntil(_date(g.until)!)),
          if (g.note != null) ...[
            const TextSpan(text: ' · '),
            TextSpan(text: g.note, style: toned(g.tone)),
          ],
        ]),
      if (last != null || month != null)
        TextSpan(
          text: [
            if (last != null)
              l.platformSubsLastPayment(_date(last.paidAt ?? last.createdAt) ?? '—', platformMoney(last.amount, last.currency)),
            if (month != null) l.platformSubsPerMonth(month),
          ].join(' · '),
        ),
    ];
    final sub = _storeSub(l, r);
    return PlatformRowCard(
      key: ValueKey('platform-subs-row-${r.id}'),
      onTap: () => openPlatformStore(context, r.id),
      // The cards are chosen for a phone or a narrow pane (a tablet
      // between 600 and ~750 px): the buttons always go under the text.
      compact: true,
      trailing: actions ?? const PlatformChevron(),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Wrap(
            spacing: DdSpace.s6,
            runSpacing: DdSpace.s4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(_name(l, r), style: dd.type.bodyStrong.copyWith(color: c.textPrimary)),
              _StatusPill(row: r, now: now),
              if (_testStore(r)) const DdBadge(label: 'TEST', tone: DdTone.warning),
            ],
          ),
          if (sub.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: DdSpace.s2),
              child: Text(sub, style: caption),
            ),
          for (final s in lines)
            Padding(
              padding: const EdgeInsets.only(top: DdSpace.s2),
              child: Text.rich(TextSpan(style: caption, children: [s])),
            ),
        ],
      ),
    );
  }
}
