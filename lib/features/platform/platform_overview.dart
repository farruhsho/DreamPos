// «Обзор» of the platform console (ADM-02, gap M7), money first.
//
//  * The head: how many stores, how many wait for the owner (confirmation,
//    money) and when the data was read.
//  * Row 1 of tiles: waiting for confirmation, needing payment, ending
//    within 7 days, received this month (with last month), and «≈ в месяц
//    по последним оплатам». Every tile opens the list behind its number
//    already filtered (through [platformNavProvider]).
//  * Row 2, smaller: trials, active (the pilot count beside it), blocked
//    stores, and the accounts / super admins counts of
//    [platformOverviewProvider].
//  * What to act on today: stores waiting for confirmation (their tills do
//    not sell until the owner confirms them, «Подтвердить» right here),
//    terms ending within 7 days («Продлить», «Записать оплату») and stores
//    whose payment is overdue («Записать оплату»), each with «Все →».
//  * The income of the last six months as a small bar strip.
//
// Everything comes from one [PlatformSnapshot] (store metadata only, never a
// store's sales). Prices are not stored: the monthly figure is an estimate
// from the recorded payments, never called MRR.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/money.dart';
import '../../core/platform/platform_providers.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../../l10n/subscription_labels.dart';
import 'platform_flows.dart';
import 'platform_kit.dart';
import 'platform_shell.dart';
import 'platform_stores.dart';
import 'platform_widgets.dart';

/// Rows a list card of the overview shows before «Показать все».
const _maxRows = 5;

/// Content width from which the two lists stand side by side.
const _sideBySide = 1280.0;

/// A list card at least this wide shows every column.
const _wideTable = 760.0;

const _gap = DdSpace.s16;
const _tileGap = DdSpace.s12;

String _storeName(AppLocalizations l, PlatformStoreRow r) => r.name.trim().isEmpty ? l.platformStoreNoName : r.name;

/// «1 250 000» (the currency goes beside it).
String _amount(int v) => Money.format(v, withSymbol: false, c: const CurrencyConfig());

/// «Бизнес» / «Бизнес · Пробный период».
String _tariff(AppLocalizations l, PlatformStoreRow r, DateTime now) {
  final s = r.subscription;
  if (s == null) return '';
  final t = tariffLabel(l, s.tariff);
  return r.bucketAt(now) == StoreBucket.trial ? '$t · ${l.platformBucketTrial}' : t;
}

class PlatformOverviewPage extends ConsumerWidget {
  const PlatformOverviewPage({super.key, required this.access});
  final PlatformAccess access;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final dd = context.dd;
    final now = DateTime.now();
    final async = ref.watch(platformSnapshotProvider);
    final snap = async.value;
    final email = ref.watch(platformSessionProvider).session?.email ?? '';
    void retry() => ref.invalidate(platformSnapshotProvider);

    final children = <Widget>[
      PlatformHead(title: l.platformTabOverview, subtitle: snap == null ? null : _facts(l, snap, now)),
    ];
    if (snap == null) {
      // «Повторить» after a failed first read: the skeletons while it runs.
      if (async.hasError && !async.isLoading) {
        children.add(PlatformErrorBox(async.error!, onRetry: retry));
      } else {
        children.addAll([
          _KpiRow(now: now, snap: null, access: access),
          const SizedBox(height: _gap),
          PlatformListCard(children: const [PlatformLoadingRows(rows: 4)]),
        ]);
      }
    } else {
      if (async.hasError) {
        final e = async.error!;
        children.addAll([
          platformIsOffline(e)
              ? DdBanner(
                  key: const ValueKey('platform-overview-offline'),
                  variant: DdBannerVariant.warning,
                  message: l.platformCloudOfflineAt(platformTime(snap.fetchedAt)),
                  actions: [DdBannerAction(label: l.commonRetry, onPressed: retry)],
                )
              : PlatformErrorBox(e, onRetry: retry),
          const SizedBox(height: _gap),
        ]);
      }
      final pending = snap.inBucket(StoreBucket.pending, now)
        ..sort((a, b) => (a.store.createdAt ?? now).compareTo(b.store.createdAt ?? now));
      final ending = snap.endingSoon(now);
      final needPay = snap.needingPayment(now)
        ..sort((a, b) => (b.daysOverdueAt(now) ?? 0).compareTo(a.daysOverdueAt(now) ?? 0));
      children.addAll([
        _KpiRow(now: now, snap: snap, access: access),
        const SizedBox(height: _gap),
        if (pending.isNotEmpty) ...[
          _PendingCard(rows: pending, now: now),
          const SizedBox(height: _gap),
        ],
        LayoutBuilder(builder: (context, box) {
          final a = _EndingCard(rows: ending, now: now);
          final b = _NeedPaymentCard(rows: needPay, now: now);
          if (box.maxWidth < _sideBySide) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [a, const SizedBox(height: _gap), b],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [Expanded(child: a), const SizedBox(width: _gap), Expanded(child: b)],
          );
        }),
        const SizedBox(height: _gap),
        _IncomeStrip(months: snap.incomeByMonth(now: now, months: 6)),
      ]);
    }
    children.addAll([
      const SizedBox(height: _gap),
      Text(
        '${access.isOwner ? l.platformSignedInAsOwner(email) : l.platformSignedInAsAdmin(email)} ${l.platformOverviewHint}',
        key: const ValueKey('platform-overview-signed-in'),
        style: dd.type.bodySm.copyWith(color: dd.colors.textTertiary),
      ),
    ]);
    return PlatformScrollPage(key: const ValueKey('platform-overview'), children: children);
  }

  /// «11 магазинов · 3 ждут подтверждения · 2 требуют оплаты · данные на 14:32».
  static String _facts(AppLocalizations l, PlatformSnapshot snap, DateTime now) {
    final counts = snap.countsAt(now);
    final pending = counts[StoreBucket.pending] ?? 0;
    final needPay = (counts[StoreBucket.grace] ?? 0) + (counts[StoreBucket.expired] ?? 0);
    return [
      l.platformOverviewStores(snap.rows.length),
      if (pending > 0) l.platformMenuCountPending(pending),
      if (needPay > 0) l.platformMenuCountNeedPayment(needPay),
      platformDataAt(l, snap.fetchedAt),
    ].join(' · ');
  }
}

// ------------------------------------------------------------------ tiles

/// The two rows of tiles; [snap] null = the first read runs (skeletons).
class _KpiRow extends ConsumerWidget {
  const _KpiRow({required this.now, required this.snap, required this.access});
  final DateTime now;
  final PlatformSnapshot? snap;
  final PlatformAccess access;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final s = snap;
    final loading = s == null;
    PlatformNavNotifier nav() => ref.read(platformNavProvider.notifier);
    const cur = PlatformSnapshot.currency;

    final counts = s?.countsAt(now) ?? const <StoreBucket, int>{};
    int n(StoreBucket b) => counts[b] ?? 0;
    final pending = n(StoreBucket.pending);
    final grace = n(StoreBucket.grace);
    final expired = n(StoreBucket.expired);
    final ending = s?.endingSoon(now).length ?? 0;
    final months = s?.incomeByMonth(now: now, months: 2);
    final thisMonth = months?.last.amount(cur) ?? 0;
    final lastMonth = months?.first.amount(cur) ?? 0;
    final estimate = s?.monthlyEstimate(now)[cur] ?? 0;
    final estimated = s?.estimatedStores(now) ?? 0;

    // Change against last month (whole per cent; none without last month).
    String? delta;
    var up = true;
    if (lastMonth > 0) {
      final p = ((thisMonth - lastMonth) * 100 / lastMonth).round();
      up = p >= 0;
      delta = l.platformOverviewDelta(p > 0 ? '+$p' : (p < 0 ? '−${-p}' : '0'));
    }

    DdTone alert(int v, DdTone tone) => v > 0 ? tone : DdTone.neutral;

    final first = [
      _GridItem(
        flex: 3,
        child: _StatTile(
          key: const ValueKey('platform-kpi-pending'),
          label: l.platformBucketPending,
          value: '$pending',
          icon: DdIcons.hourglass,
          tone: alert(pending, DdTone.warning),
          caption: l.platformOverviewPendingHint,
          loading: loading,
          onTap: () => nav().openStores(StoreBucket.pending),
        ),
      ),
      _GridItem(
        flex: 3,
        child: _StatTile(
          key: const ValueKey('platform-kpi-need-payment'),
          label: l.platformOverviewNeedPayment,
          value: '${grace + expired}',
          icon: DdIcons.alertTriangle,
          tone: alert(grace + expired, DdTone.danger),
          caption: l.platformOverviewNeedPaymentHint('$grace', '$expired'),
          loading: loading,
          onTap: () => nav().openSubscriptions(PlatformSubsTab.needPayment),
        ),
      ),
      _GridItem(
        flex: 3,
        child: _StatTile(
          key: const ValueKey('platform-kpi-ending'),
          label: l.platformOverviewEnding,
          value: '$ending',
          icon: DdIcons.calendarClock,
          tone: alert(ending, DdTone.warning),
          caption: l.platformOverviewEndingHint,
          loading: loading,
          onTap: () => nav().openSubscriptions(PlatformSubsTab.endingSoon),
        ),
      ),
      _GridItem(
        flex: 4,
        child: _StatTile(
          key: const ValueKey('platform-kpi-this-month'),
          label: l.platformOverviewThisMonth,
          value: _amount(thisMonth),
          unit: cur,
          icon: DdIcons.banknote,
          delta: delta,
          deltaUp: up,
          caption: l.platformOverviewLastMonth(platformMoney(lastMonth, cur)),
          loading: loading,
          onTap: () => nav().openPayments(PlatformPaymentsPeriod.thisMonth),
        ),
      ),
      _GridItem(
        flex: 4,
        child: _StatTile(
          key: const ValueKey('platform-kpi-monthly'),
          label: l.platformOverviewMonthly,
          value: _amount(estimate),
          unit: cur,
          icon: DdIcons.trendingUp,
          caption: l.platformOverviewStores(estimated),
          loading: loading,
          onTap: () => nav().open(PlatformSection.income),
        ),
      ),
    ];

    final accounts = ref.watch(platformOverviewProvider);
    final o = accounts.value;
    String count(int Function(PlatformOverview o) f) => o == null ? '—' : '${f(o)}';
    final accountsLoading = o == null && accounts.isLoading;
    final active = n(StoreBucket.active);
    final pilot = n(StoreBucket.pilot);
    final blocked = n(StoreBucket.blocked);
    final second = [
      _GridItem(
        child: _StatTile(
          key: const ValueKey('platform-kpi-trial'),
          small: true,
          label: l.platformOverviewTrials,
          value: '${n(StoreBucket.trial)}',
          icon: DdIcons.clock,
          loading: loading,
          onTap: () => nav().openStores(StoreBucket.trial),
        ),
      ),
      // The figure is what the tab it opens lists («Активные»); the pilot
      // stores (no term, their own tab) are named beside it.
      _GridItem(
        child: _StatTile(
          key: const ValueKey('platform-kpi-active'),
          small: true,
          label: l.platformBucketActive,
          value: '$active',
          icon: DdIcons.checkCircle,
          caption: pilot > 0 ? l.platformOverviewPilotAside('$pilot') : null,
          loading: loading,
          onTap: () => nav().openStores(StoreBucket.active),
        ),
      ),
      _GridItem(
        child: _StatTile(
          key: const ValueKey('platform-stat-blocked-stores'),
          small: true,
          label: l.platformBucketBlocked,
          value: '$blocked',
          icon: DdIcons.ban,
          tone: alert(blocked, DdTone.danger),
          loading: loading,
          onTap: () => nav().openStores(StoreBucket.blocked),
        ),
      ),
      _GridItem(
        child: _StatTile(
          key: const ValueKey('platform-stat-profiles'),
          small: true,
          label: l.platformStatProfiles,
          value: count((o) => o.profiles),
          icon: DdIcons.users,
          loading: accountsLoading,
          onTap: () => nav().open(PlatformSection.users),
        ),
      ),
      _GridItem(
        child: _StatTile(
          key: const ValueKey('platform-stat-blocked-profiles'),
          small: true,
          label: l.platformStatBlockedProfiles,
          value: count((o) => o.blockedProfiles),
          icon: DdIcons.userX,
          tone: alert(o?.blockedProfiles ?? 0, DdTone.danger),
          loading: accountsLoading,
          onTap: () => nav().open(PlatformSection.users),
        ),
      ),
      _GridItem(
        child: _StatTile(
          key: const ValueKey('platform-stat-admins'),
          small: true,
          label: l.platformStatAdmins,
          value: count((o) => o.activeAdmins),
          icon: DdIcons.idCard,
          loading: accountsLoading,
          onTap: access.isOwner ? () => nav().open(PlatformSection.admins) : null,
        ),
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _TileGrid(items: first, minWidth: 200),
        const SizedBox(height: _tileGap),
        _TileGrid(items: second, minWidth: 140),
      ],
    );
  }
}

class _GridItem {
  const _GridItem({required this.child, this.flex = 1});
  final Widget child;

  /// Share of a full row (a short last row and a phone split evenly).
  final int flex;
}

/// Tiles in balanced rows of equal height: as many columns as fit
/// [minWidth] (2 on a phone), the rows as even as possible, the tiles of a
/// row filling it.
class _TileGrid extends StatelessWidget {
  const _TileGrid({required this.items, required this.minWidth});
  final List<_GridItem> items;
  final double minWidth;

  @override
  Widget build(BuildContext context) {
    final phone = DdLayout.of(context).isPhone;
    return LayoutBuilder(builder: (context, box) {
      final fit = ((box.maxWidth + _tileGap) / (minWidth + _tileGap)).floor();
      var cols = (phone ? 2 : fit).clamp(1, items.length);
      final rows = (items.length / cols).ceil();
      cols = (items.length / rows).ceil();
      final out = <Widget>[];
      for (var r = 0; r < rows; r++) {
        final slice = items.skip(r * cols).take(cols).toList();
        final even = phone || slice.length < cols;
        if (r > 0) out.add(const SizedBox(height: _tileGap));
        out.add(IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, it) in slice.indexed) ...[
                if (i > 0) const SizedBox(width: _tileGap),
                Expanded(flex: even ? 1 : it.flex, child: it.child),
              ],
            ],
          ),
        ));
      }
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: out);
    });
  }
}

/// `dd-stat`: the label (two lines kept, so the figures of a row line up)
/// with an icon, the figure, then a delta and / or a caption. The label is
/// the first Text and the figure the second. [small]: the second row (no
/// icon, so a long label keeps its words whole in a narrow tile).
///
/// The frame is drawn here (the `dd-card` look: surface, border, radius
/// 12, `border-strong` on hover) rather than with DdCard, so a tile fills
/// the height of its row.
class _StatTile extends StatefulWidget {
  const _StatTile({
    super.key,
    required this.label,
    required this.value,
    this.unit,
    this.icon,
    this.tone = DdTone.neutral,
    this.caption,
    this.delta,
    this.deltaUp = true,
    this.onTap,
    this.small = false,
    this.loading = false,
  });

  final String label;
  final String value;
  final String? unit;
  final DdIconData? icon;

  /// Colours the figure and the icon when something waits (warning, danger).
  final DdTone tone;
  final String? caption;
  final String? delta;
  final bool deltaUp;
  final VoidCallback? onTap;
  final bool small;
  final bool loading;

  @override
  State<_StatTile> createState() => _StatTileState();
}

class _StatTileState extends State<_StatTile> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final dd = context.dd;
    final c = dd.colors;
    final t = dd.type;
    final phone = DdLayout.of(context).isPhone;
    final accent = w.tone == DdTone.neutral ? null : w.tone.colors(c).text;
    final labelStyle = (w.small ? t.bodySm : t.label).copyWith(color: c.textSecondary, fontWeight: FontWeight.w500);
    final labelBox =
        MediaQuery.textScalerOf(context).scale(labelStyle.fontSize ?? DdSpace.s12) * (labelStyle.height ?? 1.3) * 2;
    final valueStyle = (w.small ? (phone ? t.heading2 : t.kpiSm) : (phone ? t.kpiSm : t.kpi)).copyWith(
      color: accent ?? c.textPrimary,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final captionStyle = t.caption.copyWith(color: c.textTertiary);
    final Widget figure = w.loading
        ? DdSkeleton.block(width: w.small ? 40 : 72, height: valueStyle.fontSize ?? DdSpace.s24)
        : w.unit == null
            ? Text(w.value, maxLines: 1, style: valueStyle)
            : Text.rich(
                TextSpan(
                  text: w.value,
                  children: [TextSpan(text: ' ${w.unit}', style: t.bodyStrong.copyWith(color: c.textSecondary))],
                ),
                style: valueStyle,
              );
    final deltaColor = w.deltaUp ? c.moneyPositive : c.moneyNegative;
    final icon = w.small ? null : w.icon;
    final interactive = w.onTap != null;
    final body = Padding(
      padding: w.small || phone
          ? const EdgeInsets.symmetric(vertical: DdSpace.s12, horizontal: DdSpace.s16)
          : const EdgeInsets.all(DdSpace.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: SizedBox(
                  height: labelBox,
                  child: Text(w.label, maxLines: 2, overflow: TextOverflow.ellipsis, style: labelStyle),
                ),
              ),
              if (icon != null) ...[
                const SizedBox(width: DdSpace.s8),
                DdIcon(icon, size: DdSizesTokens.iconSm, color: accent ?? c.textTertiary),
              ],
            ],
          ),
          SizedBox(height: w.small ? DdSpace.s4 : DdSpace.s8),
          figure,
          if (!w.loading && (w.delta != null || w.caption != null)) ...[
            const SizedBox(height: DdSpace.s4),
            Wrap(
              spacing: DdSpace.s6,
              runSpacing: DdSpace.s2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (w.delta != null)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      DdIcon(w.deltaUp ? DdIcons.trendingUp : DdIcons.trendingDown,
                          size: DdSizesTokens.iconXs, color: deltaColor),
                      const SizedBox(width: DdSpace.s2),
                      Text(w.delta!, style: t.delta.copyWith(color: deltaColor)),
                    ],
                  ),
                if (w.caption != null) Text(w.caption!, style: captionStyle),
              ],
            ),
          ],
        ],
      ),
    );
    return Semantics(
      button: interactive,
      label: interactive ? '${w.label}: ${w.value}${w.unit == null ? '' : ' ${w.unit}'}' : null,
      child: Material(
        color: c.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: DdRadius.borderLg,
          side: BorderSide(color: interactive && _hover ? c.borderStrong : c.borderDefault),
        ),
        child: InkWell(
          onTap: w.onTap,
          onHover: interactive ? (v) => setState(() => _hover = v) : null,
          hoverColor: Colors.transparent,
          splashFactory: NoSplash.splashFactory,
          highlightColor: c.surface2,
          focusColor: c.primarySubtle,
          child: body,
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ lists

/// A titled list card of the overview: the header with the count and
/// «Все →» (the full list), the rows, «Показать все (N)» when cut, or the
/// empty state.
class _ListCard extends StatelessWidget {
  const _ListCard({
    super.key,
    required this.id,
    required this.title,
    required this.subtitle,
    required this.total,
    required this.onAll,
    required this.rows,
    this.empty,
  });

  /// Key stem: `<id>-all`, `<id>-more`.
  final String id;
  final String title;
  final String subtitle;
  final int total;
  final VoidCallback onAll;
  final Widget rows;
  final Widget? empty;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.dd.colors;
    return DdCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.borderSubtle))),
            child: DdCardHeader(
              title: title,
              subtitle: subtitle,
              padding: const EdgeInsetsDirectional.fromSTEB(DdSpace.s20, DdSpace.s12, DdSpace.s8, DdSpace.s12),
              trailing: TextButton(
                key: ValueKey('$id-all'),
                onPressed: onAll,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(l.commonAll),
                    const SizedBox(width: DdSpace.s4),
                    const DdIcon(DdIcons.arrowRight, size: DdSizesTokens.iconSm),
                  ],
                ),
              ),
            ),
          ),
          if (total == 0 && empty != null) empty! else rows,
          if (total > _maxRows)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: DdSpace.s8, vertical: DdSpace.s4),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  key: ValueKey('$id-more'),
                  onPressed: onAll,
                  child: Text(l.platformOverviewShowAll('$total')),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A compact button of a table row (32 high); the default size on a phone
/// (touch).
ButtonStyle _rowButton(BuildContext context, {bool filled = false}) {
  final phone = DdLayout.of(context).isPhone;
  final min = Size(0, phone ? DdSizesTokens.controlMd : DdSizesTokens.controlSm);
  const pad = EdgeInsets.symmetric(horizontal: DdSpace.s12);
  // `dd-btn--sm`: 13/18.
  final text = context.dd.type.label;
  return filled
      ? FilledButton.styleFrom(minimumSize: min, padding: pad, visualDensity: VisualDensity.compact, textStyle: text)
      : OutlinedButton.styleFrom(minimumSize: min, padding: pad, visualDensity: VisualDensity.compact, textStyle: text);
}

/// Buttons of a row, at the end, wrapping when the column is narrow.
Widget _actions(List<Widget> buttons) => Wrap(
      alignment: WrapAlignment.end,
      spacing: DdSpace.s8,
      runSpacing: DdSpace.s6,
      children: buttons,
    );

/// Two lines at the end of a table cell: [top] (tabular) over [sub].
class _EndCell extends StatelessWidget {
  const _EndCell(this.top, {this.sub, this.subColor});
  final String top;
  final String? sub;
  final Color? subColor;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        PlatformNum(top, strong: true),
        if ((sub ?? '').isNotEmpty)
          Text(sub!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
              style: dd.type.caption.copyWith(color: subColor ?? dd.colors.textTertiary)),
      ],
    );
  }
}

/// «Ожидают подтверждения»: oldest first, «Подтвердить» (the platform
/// owner's control: their tills do not sell until then).
class _PendingCard extends ConsumerWidget {
  const _PendingCard({required this.rows, required this.now});
  final List<PlatformStoreRow> rows;
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final c = context.dd.colors;
    final shown = rows.take(_maxRows).toList();
    bool old(PlatformStoreRow r) {
      final t = r.store.createdAt;
      return t != null && now.difference(t) > PlatformStoreRow.pendingTooLong;
    }

    // «ждёт 6 дн.»; the first day «создан 3 ч назад».
    String waits(PlatformStoreRow r) {
      final t = r.store.createdAt;
      if (t == null) return '';
      final days = now.difference(t).inDays;
      return days >= 1 ? l.platformOverviewWaits('$days') : l.platformOverviewCreatedAgo(platformAgo(l, t, now: now));
    }

    Widget confirm(PlatformStoreRow r) => FilledButton(
          key: ValueKey('platform-overview-confirm-${r.id}'),
          style: _rowButton(context, filled: true),
          onPressed: () => showConfirmStore(context, r.store),
          child: Text(l.commonConfirm),
        );

    return _ListCard(
      key: const ValueKey('platform-overview-pending'),
      id: 'platform-overview-pending',
      title: l.platformBucketPending,
      subtitle: l.platformApproveHint,
      total: rows.length,
      onAll: () => ref.read(platformNavProvider.notifier).openStores(StoreBucket.pending),
      rows: DdLayout.of(context).isPhone
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final r in shown)
                  PlatformRowCard(
                    key: ValueKey('platform-overview-pending-${r.id}'),
                    onTap: () => openPlatformStore(context, r.id),
                    content: PlatformItemText(
                      title: _storeName(l, r),
                      lines: [
                        r.owner?.email ?? '',
                        [waits(r), l.platformOverviewTills('${r.devices.length}')].where((s) => s.isNotEmpty).join(' · '),
                      ],
                    ),
                    trailing: confirm(r),
                  ),
              ],
            )
          : Builder(builder: (context) {
              final cols = [
                PlatformCol(l.platformStore, flex: 1),
                PlatformCol(l.platformColDevices, width: 72, end: true),
                PlatformCol(l.platformCreatedAt, width: 128, end: true),
                const PlatformCol('', width: 152, end: true),
              ];
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PlatformTableHead(cols),
                  for (final r in shown)
                    PlatformTableRow(
                      key: ValueKey('platform-overview-pending-${r.id}'),
                      columns: cols,
                      onTap: () => openPlatformStore(context, r.id),
                      cells: [
                        PlatformCellText(_storeName(l, r), sub: r.owner?.email),
                        PlatformNum('${r.devices.length}'),
                        _EndCell(
                          r.store.createdAt == null ? '—' : formatDate(r.store.createdAt!.toLocal()),
                          sub: waits(r),
                          subColor: old(r) ? c.dangerText : null,
                        ),
                        _actions([confirm(r)]),
                      ],
                    ),
                ],
              );
            }),
    );
  }
}

/// «Записать оплату» of a store with a subscription.
Future<void> _pay(BuildContext context, PlatformStoreRow r) async {
  final s = r.subscription;
  if (s == null) return;
  await showRecordPayment(context, r.store, s);
}

/// «Заканчивается в ближайшие 7 дней»: soonest first, «Продлить» and
/// «Записать оплату».
class _EndingCard extends ConsumerWidget {
  const _EndingCard({required this.rows, required this.now});
  final List<PlatformStoreRow> rows;
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final c = context.dd.colors;
    final shown = rows.take(_maxRows).toList();
    // The date «осталось N дн.» counts to: the paid term of an active
    // store, the trial of a store in trial (not the later of the two).
    String ends(PlatformStoreRow r) {
      final s = r.subscription;
      final e = r.bucketAt(now) == StoreBucket.trial ? s?.trialUntil : s?.paidUntil;
      return e == null ? '—' : formatDate(e.toLocal());
    }

    String left(PlatformStoreRow r) => l.platformOverviewLeft('${r.daysLeftAt(now) ?? 0}');
    Color? leftColor(PlatformStoreRow r) => (r.daysLeftAt(now) ?? 0) <= 3 ? c.warningText : null;

    List<Widget> buttons(PlatformStoreRow r) => [
          OutlinedButton(
            key: ValueKey('platform-overview-ending-extend-${r.id}'),
            style: _rowButton(context),
            onPressed: () {
              final s = r.subscription;
              if (s != null) showExtendSubscription(context, r.store, s);
            },
            child: Text(l.platformSubExtend),
          ),
          OutlinedButton(
            key: ValueKey('platform-overview-ending-pay-${r.id}'),
            style: _rowButton(context),
            onPressed: () => _pay(context, r),
            child: Text(l.platformSubRecordPayment),
          ),
        ];

    return _ListCard(
      key: const ValueKey('platform-overview-ending'),
      id: 'platform-overview-ending',
      title: l.platformOverviewEndingTitle,
      subtitle: l.platformOverviewStores(rows.length),
      total: rows.length,
      onAll: () => ref.read(platformNavProvider.notifier).openSubscriptions(PlatformSubsTab.endingSoon),
      empty: PlatformEmpty(
        key: const ValueKey('platform-overview-ending-empty'),
        icon: DdIcons.calendarClock,
        compact: true,
        title: l.platformOverviewEndingEmpty,
      ),
      rows: DdLayout.of(context).isPhone
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final r in shown)
                  PlatformRowCard(
                    key: ValueKey('platform-overview-ending-${r.id}'),
                    onTap: () => openPlatformStore(context, r.id),
                    content: PlatformItemText(
                      title: _storeName(l, r),
                      lines: [
                        [_tariff(l, r, now), l.subscriptionUntil(ends(r)), left(r)].join(' · '),
                        r.owner?.email ?? '',
                      ],
                    ),
                    trailing: _actions(buttons(r)),
                  ),
              ],
            )
          : LayoutBuilder(builder: (context, box) {
              final wide = box.maxWidth >= _wideTable;
              final cols = [
                PlatformCol(l.platformStore, flex: 1),
                if (wide) PlatformCol(l.platformSubTariff, width: 140),
                PlatformCol(l.platformOverviewColEnds, width: 112, end: true),
                if (wide) PlatformCol(l.platformOverviewColLeft, width: 96, end: true),
                const PlatformCol('', width: 248, end: true),
              ];
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PlatformTableHead(cols),
                  for (final r in shown)
                    PlatformTableRow(
                      key: ValueKey('platform-overview-ending-${r.id}'),
                      columns: cols,
                      onTap: () => openPlatformStore(context, r.id),
                      cells: [
                        PlatformCellText(
                          _storeName(l, r),
                          sub: wide
                              ? r.owner?.email
                              : [_tariff(l, r, now), ?r.owner?.email].where((s) => s.isNotEmpty).join(' · '),
                        ),
                        if (wide) PlatformCellText(_tariff(l, r, now)),
                        wide ? PlatformNum(ends(r), strong: true) : _EndCell(ends(r), sub: left(r), subColor: leftColor(r)),
                        if (wide)
                          Text(l.platformOverviewDays('${r.daysLeftAt(now) ?? 0}'),
                              maxLines: 1,
                              textAlign: TextAlign.end,
                              style: context.dd.type.numeric.copyWith(color: leftColor(r) ?? c.textSecondary)),
                        _actions(buttons(r)),
                      ],
                    ),
                ],
              );
            }),
    );
  }
}

/// «Требуют оплаты»: the longest overdue first, «Записать оплату».
class _NeedPaymentCard extends ConsumerWidget {
  const _NeedPaymentCard({required this.rows, required this.now});
  final List<PlatformStoreRow> rows;
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final shown = rows.take(_maxRows).toList();
    Widget pill(PlatformStoreRow r) {
      final s = r.subscription;
      final b = r.bucketAt(now);
      return DdStatusPill(
        label: s == null ? platformBucketLabel(l, b) : subStatusLabel(l, s.statusAt(now)),
        tone: platformBucketTone(b),
      );
    }

    // A count of whole days («просрочено 4 дн.»), as «Подписки» says it.
    String overdue(PlatformStoreRow r) => l.platformSubsOverdue('${r.daysOverdueAt(now) ?? 0}');
    String paidOn(PlatformPayment p) => formatDate((p.paidAt ?? p.createdAt ?? now).toLocal());

    Widget pay(PlatformStoreRow r) => OutlinedButton(
          key: ValueKey('platform-overview-need-pay-${r.id}'),
          style: _rowButton(context),
          onPressed: () => _pay(context, r),
          child: Text(l.platformSubRecordPayment),
        );

    return _ListCard(
      key: const ValueKey('platform-overview-need-payment'),
      id: 'platform-overview-need-payment',
      title: l.platformOverviewNeedPayment,
      subtitle: l.platformOverviewStores(rows.length),
      total: rows.length,
      onAll: () => ref.read(platformNavProvider.notifier).openSubscriptions(PlatformSubsTab.needPayment),
      empty: PlatformEmpty(
        key: const ValueKey('platform-overview-need-payment-empty'),
        icon: DdIcons.checkCircle,
        compact: true,
        title: l.platformOverviewNeedPaymentEmpty,
      ),
      rows: DdLayout.of(context).isPhone
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final r in shown)
                  PlatformRowCard(
                    key: ValueKey('platform-overview-need-payment-${r.id}'),
                    onTap: () => openPlatformStore(context, r.id),
                    content: PlatformItemText(
                      title: _storeName(l, r),
                      badges: [pill(r)],
                      lines: [
                        [_tariff(l, r, now), overdue(r)].where((s) => s.isNotEmpty).join(' · '),
                        switch (r.lastPayment) {
                          final PlatformPayment p =>
                            l.platformOverviewLastPaymentLine(paidOn(p), platformMoney(p.amount, p.currency)),
                          null => l.platformOverviewNoPayments,
                        },
                      ],
                    ),
                    trailing: pay(r),
                  ),
              ],
            )
          : LayoutBuilder(builder: (context, box) {
              final wide = box.maxWidth >= _wideTable;
              final cols = [
                PlatformCol(l.platformStore, flex: 1),
                if (wide) PlatformCol(l.platformSubTariff, width: 120),
                PlatformCol(l.platformColStatus, width: 160),
                PlatformCol(l.platformOverviewColLastPayment, width: 128, end: true),
                const PlatformCol('', width: 160, end: true),
              ];
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PlatformTableHead(cols),
                  for (final r in shown)
                    PlatformTableRow(
                      key: ValueKey('platform-overview-need-payment-${r.id}'),
                      columns: cols,
                      onTap: () => openPlatformStore(context, r.id),
                      cells: [
                        PlatformCellText(
                          _storeName(l, r),
                          sub: wide
                              ? r.owner?.email
                              : [_tariff(l, r, now), ?r.owner?.email].where((s) => s.isNotEmpty).join(' · '),
                        ),
                        if (wide) PlatformCellText(_tariff(l, r, now)),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            pill(r),
                            const SizedBox(height: DdSpace.s2),
                            Text(overdue(r),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: context.dd.type.caption.copyWith(color: context.dd.colors.textTertiary)),
                          ],
                        ),
                        switch (r.lastPayment) {
                          final PlatformPayment p => _EndCell(paidOn(p), sub: platformMoney(p.amount, p.currency)),
                          null => _EndCell('—', sub: l.platformOverviewNoPayments),
                        },
                        _actions([pay(r)]),
                      ],
                    ),
                ],
              );
            }),
    );
  }
}

// ----------------------------------------------------------------- income

/// «Поступления за 6 месяцев»: a bar per calendar month (this month in
/// primary), the sum above each bar when there is room, every sum in the
/// tooltip; «Все →» opens «Поступления».
class _IncomeStrip extends ConsumerWidget {
  const _IncomeStrip({required this.months});
  final List<MonthIncome> months;

  static const _barMax = 88.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    const cur = PlatformSnapshot.currency;
    final sums = [for (final m in months) m.amount(cur)];
    final total = sums.fold<int>(0, (a, b) => a + b);
    final top = sums.fold<int>(0, math.max);
    return _ListCard(
      key: const ValueKey('platform-overview-income'),
      id: 'platform-overview-income',
      title: l.platformOverviewIncomeTitle,
      subtitle: l.platformOverviewIncomeHint(platformMoney(total, cur)),
      total: 0,
      onAll: () => ref.read(platformNavProvider.notifier).open(PlatformSection.income),
      // No payment in 6 months: the empty state the cards above use, not
      // six «0» over grey stubs.
      rows: total == 0
          ? PlatformEmpty(
              key: const ValueKey('platform-overview-income-empty'),
              icon: DdIcons.chart,
              compact: true,
              title: l.platformMoneyEmptyTitle,
            )
          : Padding(
            padding: const EdgeInsets.fromLTRB(DdSpace.s12, DdSpace.s16, DdSpace.s12, DdSpace.s12),
            child: LayoutBuilder(builder: (context, box) {
              final roomy = box.maxWidth / months.length >= 88;
              return Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final (i, m) in months.indexed)
                    Expanded(
                      child: _Bar(
                        key: ValueKey('platform-overview-income-${m.year}-${m.month}'),
                        month: l.platformOverviewMonth('m${m.month}'),
                        amount: sums[i],
                        height: top == 0 ? 0 : _barMax * sums[i] / top,
                        maxHeight: _barMax,
                        current: i == months.length - 1,
                        showAmount: roomy,
                        tooltip: '${l.platformOverviewMonth('m${m.month}')} ${m.year}: ${platformMoney(sums[i], cur)}',
                        colors: c,
                      ),
                    ),
                ],
              );
            }),
          ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({
    super.key,
    required this.month,
    required this.amount,
    required this.height,
    required this.maxHeight,
    required this.current,
    required this.showAmount,
    required this.tooltip,
    required this.colors,
  });
  final String month;
  final int amount;
  final double height;
  final double maxHeight;
  final bool current;
  final bool showAmount;
  final String tooltip;
  final DdColors colors;

  @override
  Widget build(BuildContext context) {
    final t = context.dd.type;
    final c = colors;
    final h = amount == 0 ? DdSpace.s2 : math.max(DdSpace.s4, height);
    return Tooltip(
      message: tooltip,
      child: Semantics(
        label: tooltip,
        excludeSemantics: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (showAmount)
              Text(
                _amount(amount),
                maxLines: 1,
                overflow: TextOverflow.fade,
                softWrap: false,
                style: t.caption.copyWith(
                  color: current ? c.textPrimary : c.textTertiary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            const SizedBox(height: DdSpace.s4),
            SizedBox(
              height: maxHeight,
              child: Align(
                alignment: Alignment.bottomCenter,
                child: FractionallySizedBox(
                  widthFactor: 0.56,
                  child: Container(
                    height: h,
                    decoration: BoxDecoration(
                      color: amount == 0 ? c.borderDefault : (current ? c.primary : c.primaryBorder),
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(DdRadius.xs)),
                    ),
                  ),
                ),
              ),
            ),
            Container(height: 1, color: c.chartAxis),
            const SizedBox(height: DdSpace.s6),
            Text(
              month,
              maxLines: 1,
              style: t.caption.copyWith(
                color: current ? c.textPrimary : c.textTertiary,
                fontWeight: current ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
