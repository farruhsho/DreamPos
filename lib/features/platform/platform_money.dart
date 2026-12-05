// «Оплаты» (SCR-ADM-18, adm/ADM-B-18-payments) and «Поступления»
// (SCR-ADM-21, adm/ADM-B-21-revenue) of the platform console, over the
// platform snapshot: every payment the platform admins recorded by hand, by
// period, store and method, and the money by month.
//
// Honest limits (docs/PLATFORM_OWNER.md «Консоль»): tariff prices are not
// stored, so nothing here is MRR. The figures are the recorded payments
// («по записанным оплатам»); the monthly figure is an estimate (the latest
// payment that extended a term ÷ its months), «≈ в месяц по последним
// оплатам». The money math is pure Dart below the imports (unit-tested
// without a widget); the pages only lay it out.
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
import 'platform_stores.dart' show openPlatformStore;
import 'platform_widgets.dart';

const _uzs = PlatformSnapshot.currency;

// -------------------------------------------------------------- money math

/// The dates of a period of «Оплаты» at [now] (local calendar): from [from]
/// (inclusive) to [to] (exclusive); a null bound is open. «90 дней» is
/// today and the 89 days before it; «С начала года» the calendar year.
({DateTime? from, DateTime? to}) platformPaymentsRange(PlatformPaymentsPeriod period, DateTime now) {
  final n = now.toLocal();
  return switch (period) {
    PlatformPaymentsPeriod.thisMonth => (from: DateTime(n.year, n.month), to: DateTime(n.year, n.month + 1)),
    PlatformPaymentsPeriod.lastMonth => (from: DateTime(n.year, n.month - 1), to: DateTime(n.year, n.month)),
    PlatformPaymentsPeriod.days90 => (from: DateTime(n.year, n.month, n.day - 89), to: null),
    PlatformPaymentsPeriod.year => (from: DateTime(n.year), to: null),
    PlatformPaymentsPeriod.all => (from: null, to: null),
  };
}

/// The payments of [period] at [now], newest first.
List<StorePayment> platformPaymentsOf(PlatformSnapshot snap, PlatformPaymentsPeriod period, DateTime now) {
  final r = platformPaymentsRange(period, now);
  final from = r.from;
  if (from == null) return snap.payments;
  return snap.paymentsBetween(from, r.to ?? DateTime(9999));
}

/// Sums of a list of payments.
class PlatformPaymentTotals {
  const PlatformPaymentTotals._(this.count, this.byCurrency, this.stores, this._mainCount);

  factory PlatformPaymentTotals.of(Iterable<StorePayment> list) {
    final by = <String, int>{};
    final stores = <String>{};
    var n = 0;
    var main = 0;
    for (final p in list) {
      n++;
      by[p.payment.currency] = (by[p.payment.currency] ?? 0) + p.payment.amount;
      if (p.payment.currency == _uzs) main++;
      stores.add(p.row.id);
    }
    return PlatformPaymentTotals._(n, Map.unmodifiable(by), stores.length, main);
  }

  final int count;
  final Map<String, int> byCurrency;

  /// Stores with a payment in the list.
  final int stores;
  final int _mainCount;

  /// The sum in UZS (every payment is UZS today).
  int get amount => byCurrency[_uzs] ?? 0;

  /// The average UZS payment (0 when none).
  int get average => _mainCount == 0 ? 0 : (amount / _mainCount).round();

  /// Sums in other currencies («100 USD»), empty when there are none.
  List<String> get others => [
        for (final e in byCurrency.entries)
          if (e.key != _uzs) platformMoney(e.value, e.key),
      ];

  /// «1 850 000 UZS», plus the other currencies when there are any.
  String get text => [platformMoney(amount, _uzs), ...others].join(' + ');
}

/// A payment method of the filter chips: [key] matches case-insensitively
/// (a quick pick in any language is one key), [label] as first written, or
/// in the language of `l` when given.
typedef PlatformPaymentMethod = ({String key, String label, int count});

/// The methods used in [list], most used first.
List<PlatformPaymentMethod> platformPaymentMethods(Iterable<StorePayment> list, {AppLocalizations? l}) {
  final labels = <String, String>{};
  final counts = <String, int>{};
  for (final p in list) {
    final k = platformMethodKey(p.payment.method);
    if (k.isEmpty) continue;
    labels.putIfAbsent(k, () => l == null ? p.payment.method.trim() : platformPaymentMethodLabel(l, p.payment.method));
    counts[k] = (counts[k] ?? 0) + 1;
  }
  final keys = counts.keys.toList()
    ..sort((a, b) {
      final c = counts[b]!.compareTo(counts[a]!);
      return c != 0 ? c : a.compareTo(b);
    });
  return [for (final k in keys) (key: k, label: labels[k]!, count: counts[k]!)];
}

/// [list] filtered by a store [query] (name or ID, any case) and a method
/// key (null: every method).
List<StorePayment> platformFilterPayments(List<StorePayment> list, {String query = '', String? method}) {
  final q = query.trim().toLowerCase();
  return [
    for (final p in list)
      if ((method == null || platformMethodKey(p.payment.method) == method) &&
          (q.isEmpty || p.row.name.toLowerCase().contains(q) || p.row.id.toLowerCase().contains(q)))
        p,
  ];
}

/// Initials of a store name without its quotes («Аптека «Шифо»» → «АШ»).
String _initials(String name) => platformInitials(name.replaceAll(RegExp('[«»“”„"]'), ''));

String _storeName(AppLocalizations l, PlatformStore s) => s.name.trim().isEmpty ? l.platformStoreNoName : s.name;

/// «Экспорт» of «Оплаты»: what the table shows (header first). Amounts are
/// plain numbers, so a spreadsheet can add them up.
List<List<Object?>> platformPaymentsCsv(AppLocalizations l, List<StorePayment> list) => [
      [
        l.platformSubPaidAt,
        l.platformStore,
        l.platformStoreId,
        l.platformSubAmount,
        l.platformMoneyCurrency,
        l.platformSubMethod,
        l.platformMoneyMonthsExtended,
        l.platformSubComment,
        l.platformMoneyColRecorded,
      ],
      for (final p in list)
        [
          p.at == null ? null : formatDate(p.at!.toLocal()),
          _storeName(l, p.row.store),
          p.row.id,
          p.payment.amount,
          p.payment.currency,
          platformPaymentMethodLabel(l, p.payment.method),
          p.payment.months,
          p.payment.comment,
          p.payment.createdAt == null ? null : formatDateTime(p.payment.createdAt!.toLocal()),
        ],
    ];

/// «Экспорт» of «Поступления»: month («2026-12»), UZS, payments.
List<List<Object?>> platformIncomeCsv(AppLocalizations l, List<MonthIncome> months) => [
      [l.platformMoneyColMonth, '${l.platformSubAmount}, $_uzs', l.platformMoneyColPayments],
      for (final m in months) ['${m.year}-${m.month.toString().padLeft(2, '0')}', m.amount(_uzs), m.count],
    ];

/// Change of [current] against [previous] in whole percent; null when there
/// is nothing to compare with.
int? platformMoneyDeltaPercent(int current, int previous) =>
    previous <= 0 ? null : ((current - previous) * 100 / previous).round();

/// A running paid term (active or grace): the stores of
/// [PlatformSnapshot.monthlyEstimate].
bool _paidTerm(PlatformStoreRow r, DateTime now) {
  final b = r.bucketAt(now);
  return b == StoreBucket.active || b == StoreBucket.grace;
}

/// The payment behind [PlatformStoreRow.monthlyEquivalent]: the latest one
/// that extended the term.
PlatformPayment? platformEquivalentPayment(PlatformStoreRow r) {
  for (final p in r.payments) {
    if (p.months > 0) return p;
  }
  return null;
}

/// One row of «По тарифам».
class PlatformTariffIncome {
  const PlatformTariffIncome(this.tariff, this.stores, this.monthly, this.share);
  final Tariff tariff;

  /// Stores with a running paid term on this tariff.
  final int stores;

  /// Σ of their monthly equivalents, UZS.
  final int monthly;

  /// Part of the whole estimate, 0…1.
  final double share;
}

/// «По тарифам»: the stores of the estimate by tariff, the largest first.
/// The amounts add up to [PlatformSnapshot.monthlyEstimate] (UZS).
List<PlatformTariffIncome> platformIncomeByTariff(PlatformSnapshot snap, DateTime now) {
  final stores = <Tariff, int>{};
  final monthly = <Tariff, int>{};
  for (final r in snap.rows) {
    final s = r.subscription;
    if (s == null || !_paidTerm(r, now)) continue;
    stores[s.tariff] = (stores[s.tariff] ?? 0) + 1;
    final m = r.monthlyEquivalent;
    monthly[s.tariff] = (monthly[s.tariff] ?? 0) + (m != null && m.currency == _uzs ? m.amount : 0);
  }
  final total = monthly.values.fold(0, (a, b) => a + b);
  return [
    for (final t in stores.keys) PlatformTariffIncome(t, stores[t]!, monthly[t]!, total == 0 ? 0 : monthly[t]! / total),
  ]..sort((a, b) {
      var c = b.monthly.compareTo(a.monthly);
      if (c == 0) c = b.stores.compareTo(a.stores);
      return c != 0 ? c : a.tariff.index.compareTo(b.tariff.index);
    });
}

/// One row of «Месячный эквивалент по магазинам».
class PlatformStoreEquivalent {
  const PlatformStoreEquivalent(this.row, this.payment, this.monthly, this.currency);
  final PlatformStoreRow row;

  /// The latest payment that extended the term.
  final PlatformPayment payment;
  final int monthly;
  final String currency;
}

/// The stores of the estimate with their monthly equivalent, the largest
/// first (then by name).
List<PlatformStoreEquivalent> platformStoreEquivalents(PlatformSnapshot snap, DateTime now) {
  final out = <PlatformStoreEquivalent>[];
  for (final r in snap.rows) {
    if (!_paidTerm(r, now)) continue;
    final p = platformEquivalentPayment(r);
    final m = r.monthlyEquivalent;
    if (p == null || m == null) continue;
    out.add(PlatformStoreEquivalent(r, p, m.amount, m.currency));
  }
  return out
    ..sort((a, b) {
      final c = b.monthly.compareTo(a.monthly);
      return c != 0 ? c : a.row.name.toLowerCase().compareTo(b.row.name.toLowerCase());
    });
}

// ------------------------------------------------------------------ labels

String platformPaymentsPeriodLabel(AppLocalizations l, PlatformPaymentsPeriod p) => switch (p) {
      PlatformPaymentsPeriod.thisMonth => l.platformMoneyPeriodThisMonth,
      PlatformPaymentsPeriod.lastMonth => l.platformMoneyPeriodLastMonth,
      PlatformPaymentsPeriod.days90 => l.platformMoneyPeriodDays90,
      PlatformPaymentsPeriod.year => l.platformMoneyPeriodYear,
      PlatformPaymentsPeriod.all => l.platformMoneyPeriodAll,
    };

/// «янв» … «дек».
String platformMonthShort(AppLocalizations l, int month) => switch (month) {
      1 => l.platformMoneyMonthJan,
      2 => l.platformMoneyMonthFeb,
      3 => l.platformMoneyMonthMar,
      4 => l.platformMoneyMonthApr,
      5 => l.platformMoneyMonthMay,
      6 => l.platformMoneyMonthJun,
      7 => l.platformMoneyMonthJul,
      8 => l.platformMoneyMonthAug,
      9 => l.platformMoneyMonthSep,
      10 => l.platformMoneyMonthOct,
      11 => l.platformMoneyMonthNov,
      _ => l.platformMoneyMonthDec,
    };

/// «1 250 000» (no currency: the KPI tiles put it after the value).
String _num(int amount) => Money.format(amount, withSymbol: false, c: const CurrencyConfig());

/// [s] that never breaks over two lines («+3 мес.»).
String _keep(String s) => s.replaceAll(' ', '\u00A0');

/// «+12 %» / «−8 %» / «0 %».
/// In the UI language (\u00AB+12%\u00BB in en), never broken over two lines.
String _percent(AppLocalizations l, int p) =>
    _keep(l.platformOverviewDelta('${p > 0 ? '+' : p < 0 ? '\u2212' : ''}${p.abs()}'));

// ------------------------------------------------------------ shared parts

/// After a failed refresh the last snapshot stays on screen: a warning that
/// the data is from [PlatformSnapshot.fetchedAt] (offline), or the error
/// with «Повторить».
Widget? _staleNotice(BuildContext context, WidgetRef ref, AsyncValue<PlatformSnapshot> async, PlatformSnapshot snap) {
  final e = async.error;
  if (!async.hasError || e == null) return null;
  final l = context.l10n;
  void retry() => ref.invalidate(platformSnapshotProvider);
  return Padding(
    padding: const EdgeInsets.only(bottom: DdSpace.s16),
    child: platformIsOffline(e)
        ? DdBanner(
            key: const ValueKey('platform-money-offline'),
            variant: DdBannerVariant.warning,
            message: l.platformCloudOfflineAt(platformTime(snap.fetchedAt)),
            actions: [DdBannerAction(label: l.commonRetry, onPressed: retry)],
          )
        : PlatformErrorBox(e, onRetry: retry),
  );
}

/// The KPI strip (`dd-grid--4` of `dd-stat`): four in a row on a wide
/// page, two by two below; the tiles of a row are equally high.
class _KpiGrid extends StatelessWidget {
  const _KpiGrid({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final cols = box.maxWidth >= 880 ? 4 : 2;
        final rows = <Widget>[];
        for (var i = 0; i < children.length; i += cols) {
          final part = children.skip(i).take(cols).toList();
          rows.add(IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var j = 0; j < cols; j++) ...[
                  if (j > 0) const SizedBox(width: DdSpace.s12),
                  Expanded(child: j < part.length ? part[j] : const SizedBox.shrink()),
                ],
              ],
            ),
          ));
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0) const SizedBox(height: DdSpace.s12),
              rows[i],
            ],
          ],
        );
      });
}

/// A titled card (`dd-card` with `dd-card__header`) whose body runs edge
/// to edge (tables, rows) or is padded by the caller; [trailing] goes under
/// the title on a phone.
class _MoneyCard extends StatelessWidget {
  const _MoneyCard({super.key, required this.title, this.subtitle, this.trailing, required this.child});
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final phone = DdLayout.of(context).isPhone;
    final titles = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(header: true, child: Text(title, style: dd.type.heading3.copyWith(color: c.textPrimary))),
        if ((subtitle ?? '').isNotEmpty) ...[
          const SizedBox(height: DdSpace.s2),
          Text(subtitle!, style: dd.type.bodySm.copyWith(color: c.textTertiary)),
        ],
      ],
    );
    return DdCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(DdSpace.s20, DdSpace.s16, DdSpace.s20, DdSpace.s12),
            child: trailing == null
                ? titles
                : phone
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [titles, const SizedBox(height: DdSpace.s12), trailing!],
                      )
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [Expanded(child: titles), const SizedBox(width: DdSpace.s12), trailing!],
                      ),
          ),
          child,
        ],
      ),
    );
  }
}

/// Cells laid out like [PlatformTableHead] / [PlatformTableRow] (same
/// columns, same gaps), for the rows those do not cover (totals, compact
/// month rows).
Widget _tableLine(List<PlatformCol> cols, List<Widget> cells) => Row(
      children: [
        for (final (i, col) in cols.indexed) ...[
          if (i > 0) const SizedBox(width: DdSpace.s12),
          if (col.flex > 0)
            Expanded(
              flex: col.flex,
              child: Align(
                alignment: col.end ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
                child: i < cells.length ? cells[i] : const SizedBox.shrink(),
              ),
            )
          else
            SizedBox(
              width: col.width,
              child: Align(
                alignment: col.end ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
                child: i < cells.length ? cells[i] : const SizedBox.shrink(),
              ),
            ),
        ],
      ],
    );

/// A totals row (`surface-2`, strong figures) under a table.
class _TotalsRow extends StatelessWidget {
  const _TotalsRow({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    return Container(
      constraints: const BoxConstraints(minHeight: DdSizesTokens.rowComfortable),
      padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s8),
      decoration: BoxDecoration(color: c.surface2),
      child: child,
    );
  }
}

/// A line of secondary text in a cell, with an optional caption under it.
class _CellLines extends StatelessWidget {
  const _CellLines(this.text, {this.sub, this.end = false});
  final String text;
  final String? sub;
  final bool end;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final align = end ? TextAlign.end : TextAlign.start;
    return Column(
      crossAxisAlignment: end ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: align,
            style: dd.type.bodySm.copyWith(color: c.textSecondary, fontFeatures: const [FontFeature.tabularFigures()])),
        if ((sub ?? '').isNotEmpty)
          Text(sub!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: align,
              style: dd.type.caption.copyWith(color: c.textTertiary, fontFeatures: const [FontFeature.tabularFigures()])),
      ],
    );
  }
}

/// The page while the first snapshot loads or failed without one.
Widget _firstLoad(BuildContext context, WidgetRef ref, AsyncValue<PlatformSnapshot> async,
        {required Key key, required String title, required List<Widget> actions}) =>
    PlatformScrollPage(
      key: key,
      children: [
        PlatformHead(title: title, actions: actions),
        // «Повторить» after a failed first read: the rows load (not the old
        // error) while it runs.
        if (async.hasError && !async.isLoading)
          PlatformErrorBox(async.error!, onRetry: () => ref.invalidate(platformSnapshotProvider))
        else
          const PlatformListCard(children: [PlatformLoadingRows()]),
      ],
    );

// ----------------------------------------------------------------- «Оплаты»

/// «Оплаты» (ADM-18): every recorded payment by period (tabs bound to
/// [PlatformNav.paymentsPeriod], so «Обзор» deep-links), KPIs, a search by
/// store and the method chips, the table with a totals row, «Экспорт» and
/// «Записать оплату» (store picker → the payment dialog).
class PlatformPaymentsPage extends ConsumerStatefulWidget {
  const PlatformPaymentsPage({super.key});

  @override
  ConsumerState<PlatformPaymentsPage> createState() => _PlatformPaymentsPageState();
}

class _PlatformPaymentsPageState extends ConsumerState<PlatformPaymentsPage> {
  final _search = TextEditingController();
  String _query = '';
  String? _method;
  bool _recording = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _reset() {
    _search.clear();
    setState(() {
      _query = '';
      _method = null;
    });
  }

  /// «Записать оплату»: a confirmed store that is not blocked, then the
  /// payment dialog (which writes, and refreshes the snapshot).
  Future<void> _record(PlatformSnapshot snap) async {
    if (_recording) return;
    _recording = true;
    try {
      final rows = [for (final r in snap.rows) if (r.subscription != null && !r.store.blocked) r];
      final picked = await showDialog<Object>(
        context: context,
        builder: (_) => _StorePickerDialog(
          rows: rows,
          pending: snap.rows.where((r) => r.pending).length,
          now: DateTime.now(),
        ),
      );
      if (!mounted) return;
      if (picked is _OpenPending) {
        // A store waiting for confirmation is confirmed in «Магазины».
        ref.read(platformNavProvider.notifier).openStores(StoreBucket.pending);
        return;
      }
      if (picked is! PlatformStoreRow) return;
      await showRecordPayment(context, picked.store, picked.subscription!);
    } finally {
      _recording = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final async = ref.watch(platformSnapshotProvider);
    final period = ref.watch(platformNavProvider.select((n) => n.paymentsPeriod));
    final snap = async.value;
    if (snap == null) {
      return _firstLoad(context, ref, async, key: const ValueKey('platform-payments'), title: l.platformNavPayments, actions: [
        const PlatformExportButton(onPressed: null),
        FilledButton.icon(
          key: const ValueKey('platform-payments-record'),
          onPressed: null,
          icon: const DdIcon(DdIcons.plus),
          label: Text(l.platformSubRecordPayment),
        ),
      ]);
    }
    final now = DateTime.now();
    final inPeriod = platformPaymentsOf(snap, period, now);
    final totals = PlatformPaymentTotals.of(inPeriod);
    final methods = platformPaymentMethods(inPeriod, l: l);
    // A method chosen in another period that has none of it filters nothing.
    final method = methods.any((m) => m.key == _method) ? _method : null;
    final shown = platformFilterPayments(inPeriod, query: _query, method: method);
    final notice = _staleNotice(context, ref, async, snap);

    final List<Widget> body;
    if (inPeriod.isEmpty) {
      final none = snap.payments.isEmpty;
      body = [
        PlatformEmpty(
          key: const ValueKey('platform-payments-empty'),
          icon: DdIcons.wallet,
          title: none ? l.platformSubPaymentsEmpty : l.platformMoneyEmptyTitle,
          message: l.platformMoneyEmptyHint,
          action: none || period == PlatformPaymentsPeriod.all
              ? null
              : OutlinedButton(
                  key: const ValueKey('platform-payments-show-all'),
                  onPressed: () => ref.read(platformNavProvider.notifier).setPaymentsPeriod(PlatformPaymentsPeriod.all),
                  child: Text(l.platformMoneyShowAllTime),
                ),
        ),
      ];
    } else if (shown.isEmpty) {
      body = [
        PlatformEmpty(
          key: const ValueKey('platform-payments-nothing'),
          icon: DdIcons.searchX,
          compact: true,
          title: l.commonNothingFound,
          action: OutlinedButton(onPressed: _reset, child: Text(l.commonReset)),
        ),
      ];
    } else {
      body = [_PaymentsTable(payments: shown, totals: PlatformPaymentTotals.of(shown))];
    }

    return PlatformScrollPage(
      key: const ValueKey('platform-payments'),
      children: [
        ?notice,
        PlatformHead(
          title: l.platformNavPayments,
          subtitle: [
            l.platformMoneyPaymentsCount(totals.count),
            l.platformMoneyForPeriod(totals.text),
            platformDataAt(l, snap.fetchedAt),
          ].join(' · '),
          actions: [
            PlatformExportButton(
              onPressed: () => exportPlatformCsv(context, ref, stem: 'payments', rows: platformPaymentsCsv(l, shown)),
            ),
            FilledButton.icon(
              key: const ValueKey('platform-payments-record'),
              onPressed: () => _record(snap),
              icon: const DdIcon(DdIcons.plus),
              label: Text(l.platformSubRecordPayment),
            ),
          ],
        ),
        PlatformStatusTabs<PlatformPaymentsPeriod>(
          keyPrefix: 'platform-payments-tab',
          semanticLabel: l.platformMoneyPeriodLabel,
          selected: period,
          onSelected: (p) => ref.read(platformNavProvider.notifier).setPaymentsPeriod(p),
          tabs: [
            for (final p in PlatformPaymentsPeriod.values)
              PlatformStatusTab(p, platformPaymentsPeriodLabel(l, p), count: platformPaymentsOf(snap, p, now).length),
          ],
        ),
        const SizedBox(height: DdSpace.s16),
        _KpiGrid(children: [
          DdStatCard(
            key: const ValueKey('platform-payments-kpi-amount'),
            label: l.platformMoneyKpiReceived,
            value: _num(totals.amount),
            unit: _uzs,
            caption: totals.others.isEmpty ? null : '+ ${totals.others.join(' + ')}',
          ),
          DdStatCard(
            key: const ValueKey('platform-payments-kpi-count'),
            label: l.platformMoneyKpiCount,
            value: '${totals.count}',
          ),
          DdStatCard(
            key: const ValueKey('platform-payments-kpi-stores'),
            label: l.platformMoneyKpiStores,
            value: '${totals.stores}',
          ),
          DdStatCard(
            key: const ValueKey('platform-payments-kpi-average'),
            label: l.platformMoneyKpiAverage,
            value: _num(totals.average),
            unit: _uzs,
          ),
        ]),
        const SizedBox(height: DdSpace.s16),
        PlatformListCard(
          toolbar: _FilterBar(
            search: SearchField(
              key: const ValueKey('platform-payments-search'),
              controller: _search,
              // `--control-sm` next to the 32 px chips; touch size on a phone.
              dense: !DdLayout.of(context).isPhone,
              hint: l.platformMoneySearch,
              onChanged: (v) => setState(() => _query = v),
            ),
            chips: [
              if (methods.isNotEmpty) ...[
                _MethodChip(
                  key: const ValueKey('platform-payments-method-all'),
                  label: l.platformMoneyMethodAll,
                  selected: method == null,
                  onTap: () => setState(() => _method = null),
                ),
                for (final m in methods)
                  _MethodChip(
                    key: ValueKey('platform-payments-method-${m.key}'),
                    label: '${m.label} · ${m.count}',
                    selected: method == m.key,
                    onTap: () => setState(() => _method = method == m.key ? null : m.key),
                  ),
              ],
            ],
            // Always there (as on «Магазины»): a filter changes the figures,
            // not the bar's layout (the summary once pushed a chip onto a
            // second row the moment a method was picked).
            summary: l.platformMoneyFound('${shown.length}', '${inPeriod.length}'),
          ),
          children: body,
        ),
      ],
    );
  }
}

/// `dd-filterbar` of «Оплаты»: the search, the method chips (on one line
/// while they fit next to it) and «Найдено N из M» at the end; on a phone
/// they stack.
class _FilterBar extends StatelessWidget {
  const _FilterBar({required this.search, this.chips = const [], this.summary});
  final Widget search;
  final List<Widget> chips;
  final String? summary;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final text = summary == null
        ? null
        : Text(summary!, key: const ValueKey('platform-payments-found'), style: dd.type.bodySm.copyWith(color: dd.colors.textTertiary));
    final wrap = Wrap(
      spacing: DdSpace.s8,
      runSpacing: DdSpace.s8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: chips,
    );
    if (DdLayout.of(context).isPhone) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          search,
          if (chips.isNotEmpty) ...[const SizedBox(height: DdSpace.s8), wrap],
          if (text != null) ...[const SizedBox(height: DdSpace.s8), text],
        ],
      );
    }
    // The search gives way to the chips on a narrow card (rail, 1024); when
    // the chips wrap, the search and the summary stay on their first line.
    return LayoutBuilder(
      builder: (context, box) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: (box.maxWidth * 0.35).clamp(200.0, 320.0), child: search),
          const SizedBox(width: DdSpace.s12),
          Expanded(child: wrap),
          if (text != null) ...[
            const SizedBox(width: DdSpace.s12),
            SizedBox(height: dd.sizes.controlSm, child: Center(child: text)),
          ],
        ],
      ),
    );
  }
}

class _MethodChip extends StatelessWidget {
  const _MethodChip({super.key, required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => FilterChip(
        label: Text(label),
        selected: selected,
        showCheckmark: false,
        onSelected: (_) => onTap(),
      );
}

/// The payments as a table (tablet / desktop) or as rows (phone), with the
/// totals at the bottom. The columns follow the room the card has: all
/// seven from 900 px; below it the comment goes under the store and the
/// months under the method; below 600 px «Записано» goes too.
class _PaymentsTable extends StatelessWidget {
  const _PaymentsTable({required this.payments, required this.totals});
  final List<StorePayment> payments;
  final PlatformPaymentTotals totals;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    final countText = [l.platformMoneyPaymentsCount(totals.count), ...totals.others].join(' · ');
    if (DdLayout.of(context).isPhone) {
      return Column(
        key: const ValueKey('platform-payments-list'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final p in payments) _PaymentTile(p),
          _TotalsRow(
            key: const ValueKey('platform-payments-total'),
            child: Row(
              children: [
                Expanded(
                  child: Text('${l.commonTotal} · $countText',
                      style: dd.type.bodySm.copyWith(color: c.textSecondary, fontWeight: FontWeight.w500)),
                ),
                const SizedBox(width: DdSpace.s12),
                PlatformNum(platformMoney(totals.amount, _uzs), strong: true),
              ],
            ),
          ),
        ],
      );
    }
    return LayoutBuilder(builder: (context, box) {
      final full = box.maxWidth >= 900;
      final recorded = box.maxWidth >= 600;
      final cols = [
        PlatformCol(l.platformSubPaidAt, width: 96),
        PlatformCol(l.platformStore, flex: 3),
        PlatformCol(l.platformSubAmount, width: 132, end: true),
        PlatformCol(l.platformMoneyColMethod, flex: 2),
        if (full) PlatformCol(l.platformMoneyColMonths, width: 56, end: true),
        if (full) PlatformCol(l.platformSubComment, flex: 2),
        if (recorded) PlatformCol(l.platformMoneyColRecorded, width: 96, end: true),
      ];
      return Column(
        key: const ValueKey('platform-payments-list'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PlatformTableHead(cols),
          for (final p in payments)
            () {
              final pay = p.payment;
              final at = p.at?.toLocal();
              final months = pay.months > 0 ? l.platformSubPaymentExtended('${pay.months}') : null;
              final comment = pay.comment.trim();
              final tariff = p.row.subscription == null ? null : tariffLabel(l, p.row.subscription!.tariff);
              final created = pay.createdAt?.toLocal();
              return PlatformTableRow(
                key: ValueKey('platform-payment-${pay.id}'),
                columns: cols,
                onTap: () => openPlatformStore(context, p.row.id),
                cells: [
                  PlatformNum(at == null ? '—' : formatDate(at), strong: true),
                  PlatformCellText(_storeName(l, p.row.store), sub: full || comment.isEmpty ? tariff : comment),
                  PlatformNum(platformMoney(pay.amount, pay.currency), strong: true),
                  _CellLines(pay.method.trim().isEmpty ? '—' : platformPaymentMethodLabel(l, pay.method), sub: full ? null : months),
                  if (full) PlatformNum(pay.months > 0 ? '+${pay.months}' : '—'),
                  if (full)
                    comment.isEmpty
                        ? _CellLines('—')
                        : Tooltip(message: comment, child: _CellLines(comment)),
                  if (recorded)
                    _CellLines(created == null ? '—' : formatDate(created),
                        sub: created == null ? null : formatTime(created), end: true),
                ],
              );
            }(),
          _TotalsRow(
            key: const ValueKey('platform-payments-total'),
            child: _tableLine(cols, [
              Text(l.commonTotal, style: dd.type.bodyStrong.copyWith(color: c.textPrimary)),
              Text(countText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: dd.type.bodySm.copyWith(color: c.textSecondary)),
              PlatformNum(platformMoney(totals.amount, _uzs), strong: true),
            ]),
          ),
        ],
      );
    });
  }
}

/// A payment as a phone row: store, date · method · months, the comment;
/// the amount on the right.
class _PaymentTile extends StatelessWidget {
  const _PaymentTile(this.p);
  final StorePayment p;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final pay = p.payment;
    final at = p.at?.toLocal();
    return PlatformRowCard(
      key: ValueKey('platform-payment-${pay.id}'),
      onTap: () => openPlatformStore(context, p.row.id),
      content: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: PlatformItemText(
              title: _storeName(l, p.row.store),
              lines: [
                [
                  at == null ? '—' : formatDate(at),
                  if (pay.method.trim().isNotEmpty) platformPaymentMethodLabel(l, pay.method),
                  if (pay.months > 0) _keep(l.platformSubPaymentExtended('${pay.months}')),
                ].join(' · '),
                pay.comment.trim(),
              ],
            ),
          ),
          const SizedBox(width: DdSpace.s12),
          PlatformNum(platformMoney(pay.amount, pay.currency), strong: true),
        ],
      ),
      trailing: const PlatformChevron(),
    );
  }
}

/// What the picker returns for «N ждут подтверждения».
class _OpenPending {
  const _OpenPending();
}

/// «Записать оплату» step one: a searchable list of the confirmed stores
/// that are not blocked. Returns the chosen [PlatformStoreRow], or
/// [_OpenPending] when the admin goes to confirm a store first (the stores
/// waiting for confirmation are not here: their tills do not sell yet).
class _StorePickerDialog extends StatefulWidget {
  const _StorePickerDialog({required this.rows, required this.pending, required this.now});
  final List<PlatformStoreRow> rows;

  /// Stores waiting for confirmation.
  final int pending;
  final DateTime now;

  @override
  State<_StorePickerDialog> createState() => _StorePickerDialogState();
}

class _StorePickerDialogState extends State<_StorePickerDialog> {
  String _query = '';
  final _list = ScrollController();

  @override
  void dispose() {
    _list.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    final q = _query.toLowerCase();
    final shown = [
      for (final r in widget.rows)
        if (q.isEmpty || r.name.toLowerCase().contains(q) || r.id.toLowerCase().contains(q)) r,
    ];
    return AlertDialog(
      key: const ValueKey('platform-payments-pick-dialog'),
      titlePadding: platformDialogTitlePadding,
      contentPadding: platformDialogContentPadding,
      actionsPadding: platformDialogActionsPadding,
      title: PlatformDialogTitle(l.platformSubRecordPayment, icon: DdIcons.wallet),
      // A short window (1024×768, a phone) scrolls the whole dialog rather
      // than squeezing the list.
      scrollable: true,
      content: SizedBox(
        width: platformDialogWidth(context),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PlatformDialogLead(l.platformMoneyPickLead),
            const SizedBox(height: DdSpace.s12),
            SearchField(
              key: const ValueKey('platform-payments-pick-search'),
              hint: l.platformStoresSearch,
              debounce: Duration.zero,
              onChanged: (v) => setState(() => _query = v),
            ),
            const SizedBox(height: DdSpace.s8),
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: (MediaQuery.sizeOf(context).height - 480).clamp(160.0, 360.0)),
              child: shown.isEmpty
                  ? PlatformEmpty(
                      icon: widget.rows.isEmpty ? DdIcons.building : DdIcons.searchX,
                      compact: true,
                      title: widget.rows.isEmpty ? l.platformMoneyPickEmpty : l.commonNothingFound,
                    )
                  // The list scrolls inside a framed box with its scrollbar
                  // shown: a cut that falls between two rows no longer
                  // reads as the end of the list.
                  : DecoratedBox(
                      key: const ValueKey('platform-payments-pick-list'),
                      decoration: BoxDecoration(
                        border: Border.symmetric(horizontal: BorderSide(color: c.borderSubtle)),
                      ),
                      child: Scrollbar(
                        controller: _list,
                        thumbVisibility: true,
                        child: SingleChildScrollView(
                          controller: _list,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (final r in shown)
                                InkWell(
                                  key: ValueKey('platform-payments-pick-${r.id}'),
                                  borderRadius: DdRadius.borderMd,
                                  hoverColor: c.surface3,
                                  onTap: () => Navigator.pop(context, r),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: DdSpace.s8, vertical: DdSpace.s8),
                                    child: Row(
                                      children: [
                                        PlatformAvatar(label: _initials(_storeName(l, r.store))),
                                        const SizedBox(width: DdSpace.s12),
                                        Expanded(
                                          child: PlatformItemText(
                                            title: _storeName(l, r.store),
                                            lines: [
                                              subscriptionSummary(l, r.subscription, blocked: false, now: widget.now),
                                              if (r.lastPayment != null)
                                                l.platformMoneyLastPayment([
                                                  formatDate((r.lastPayment!.paidAt ?? r.lastPayment!.createdAt ?? widget.now)
                                                      .toLocal()),
                                                  platformMoney(r.lastPayment!.amount, r.lastPayment!.currency),
                                                ].join(' · ')),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: DdSpace.s8),
                                        const PlatformChevron(),
                                      ],
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
            ),
            if (widget.pending > 0) ...[
              const SizedBox(height: DdSpace.s8),
              Text(l.platformMoneyPickPendingHint,
                  key: const ValueKey('platform-payments-pick-hint'),
                  style: dd.type.bodySm.copyWith(color: c.textTertiary)),
            ],
          ],
        ),
      ),
      actions: platformDialogActions(context, [
        if (widget.pending > 0)
          TextButton(
            key: const ValueKey('platform-payments-pick-pending'),
            onPressed: () => Navigator.pop(context, const _OpenPending()),
            child: Text(l.platformMenuCountPending(widget.pending)),
          ),
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l.commonCancel)),
      ], primaryLast: false),
    );
  }
}

// ------------------------------------------------------------- «Поступления»

/// «Поступления» (ADM-21, the honest stand-in for «Доходы»): the money by
/// month from recorded payments, the monthly estimate by tariff and by
/// store. Never called MRR.
class PlatformIncomePage extends ConsumerWidget {
  const PlatformIncomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final async = ref.watch(platformSnapshotProvider);
    final snap = async.value;
    if (snap == null) {
      return _firstLoad(context, ref, async,
          key: const ValueKey('platform-income'),
          title: l.platformNavIncome,
          actions: const [PlatformExportButton(onPressed: null)]);
    }
    final now = DateTime.now();
    final months = snap.incomeByMonth(now: now);
    final current = months.last.amount(_uzs);
    final previous = months[months.length - 2].amount(_uzs);
    final delta = platformMoneyDeltaPercent(current, previous);
    final year = months.fold(0, (a, m) => a + m.amount(_uzs));
    final yearCount = months.fold(0, (a, m) => a + m.count);
    final estimate = snap.monthlyEstimate(now)[_uzs] ?? 0;
    final notice = _staleNotice(context, ref, async, snap);

    return PlatformScrollPage(
      key: const ValueKey('platform-income'),
      children: [
        ?notice,
        PlatformHead(
          title: l.platformNavIncome,
          subtitle: '${l.platformMoneyIncomeFacts} · ${platformDataAt(l, snap.fetchedAt)}',
          actions: [
            PlatformExportButton(
              onPressed: () => exportPlatformCsv(context, ref, stem: 'income', rows: platformIncomeCsv(l, months)),
            ),
          ],
        ),
        _KpiGrid(children: [
          DdStatCard(
            key: const ValueKey('platform-income-kpi-month'),
            label: l.platformMoneyKpiThisMonth,
            value: _num(current),
            unit: _uzs,
            delta: delta == null ? null : _percent(l, delta),
            deltaDirection: delta == null || delta == 0
                ? DdDeltaDirection.flat
                : (delta > 0 ? DdDeltaDirection.up : DdDeltaDirection.down),
            comparison: delta == null ? l.platformMoneyNoLastMonth : l.platformMoneyVsLastMonth,
          ),
          DdStatCard(
            key: const ValueKey('platform-income-kpi-year'),
            label: l.platformMoneyKpiYear,
            value: _num(year),
            unit: _uzs,
            caption: l.platformMoneyPaymentsCount(yearCount),
          ),
          DdStatCard(
            key: const ValueKey('platform-income-kpi-estimate'),
            label: l.platformMoneyKpiEstimate,
            value: _num(estimate),
            unit: _uzs,
            caption: l.platformMoneyEstimateStores(snap.estimatedStores(now)),
          ),
          DdStatCard(
            key: const ValueKey('platform-income-kpi-paying'),
            label: l.platformMoneyKpiPaying,
            value: '${snap.payingStores(now)}',
            caption: l.platformMoneyKpiPayingHint,
          ),
        ]),
        const SizedBox(height: DdSpace.s16),
        _IncomeChartCard(months: months),
        const SizedBox(height: DdSpace.s16),
        _TariffCard(items: platformIncomeByTariff(snap, now)),
        const SizedBox(height: DdSpace.s16),
        _EquivalentsCard(items: platformStoreEquivalents(snap, now), total: estimate, now: now),
      ],
    );
  }
}

/// «Поступления по месяцам»: 12 bars (the current month in primary) with
/// the amounts in tooltips, or the same numbers as a table («График /
/// Таблица»).
class _IncomeChartCard extends StatefulWidget {
  const _IncomeChartCard({required this.months});

  /// Oldest first; the last one is the current month.
  final List<MonthIncome> months;

  @override
  State<_IncomeChartCard> createState() => _IncomeChartCardState();
}

class _IncomeChartCardState extends State<_IncomeChartCard> {
  bool _table = false;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final dd = context.dd;
    final empty = widget.months.every((m) => m.count == 0);
    return _MoneyCard(
      key: const ValueKey('platform-income-chart'),
      title: l.platformMoneyChartTitle,
      subtitle: l.platformMoneyChartHint,
      trailing: SegmentedButton<bool>(
        showSelectedIcon: false,
        style: ButtonStyle(
          visualDensity: VisualDensity.compact,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          textStyle: WidgetStatePropertyAll(dd.type.label),
          // The theme's colours: the selected view tinted primary, as every
          // other segmented control of the console (a white selected and a
          // grey idle segment read the other way round).
        ),
        segments: [
          ButtonSegment(
            value: false,
            icon: const DdIcon(DdIcons.chart, size: DdSizesTokens.iconSm),
            label: Text(l.platformMoneyViewChart, key: const ValueKey('platform-income-view-chart')),
          ),
          ButtonSegment(
            value: true,
            icon: const DdIcon(DdIcons.table, size: DdSizesTokens.iconSm),
            label: Text(l.platformMoneyViewTable, key: const ValueKey('platform-income-view-table')),
          ),
        ],
        selected: {_table},
        onSelectionChanged: (s) => setState(() => _table = s.first),
      ),
      child: _table
          ? _IncomeTable(months: widget.months)
          : Padding(
              padding: const EdgeInsets.fromLTRB(DdSpace.s20, DdSpace.s4, DdSpace.s20, DdSpace.s20),
              child: empty
                  ? PlatformEmpty(icon: DdIcons.chart, compact: true, title: l.platformMoneyChartEmpty)
                  : _IncomeBars(months: widget.months),
            ),
    );
  }
}

/// «дек 2026: 1 850 000 UZS · 3 оплаты».
String _monthTip(AppLocalizations l, MonthIncome m) =>
    '${platformMonthShort(l, m.month)} ${m.year}: ${platformMoney(m.amount(_uzs), _uzs)} · ${l.platformMoneyPaymentsCount(m.count)}';

/// The bars of [_IncomeChartCard]: gridlines at the top (labelled with the
/// largest month), the middle and the axis; a short month under each bar.
class _IncomeBars extends StatelessWidget {
  const _IncomeBars({required this.months});
  final List<MonthIncome> months;

  static const _height = 180.0;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    final top = months.fold(0, (m, x) => math.max(m, x.amount(_uzs)));
    final last = months.length - 1;
    return Semantics(
      label: l.platformMoneyChartTitle,
      container: true,
      child: LayoutBuilder(builder: (context, box) {
        final slot = box.maxWidth / months.length;
        final barWidth = (slot * 0.6).clamp(DdSpace.s6, DdSpace.s40);
        // A narrow chart (phone) labels every other month, ending with
        // the current one, so the labels never touch.
        final sparse = slot < DdSpace.s32 + DdSpace.s2;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(platformMoney(top, _uzs),
                key: const ValueKey('platform-income-chart-max'),
                style: dd.type.caption.copyWith(color: c.textTertiary, fontFeatures: const [FontFeature.tabularFigures()])),
            const SizedBox(height: DdSpace.s4),
            SizedBox(
              height: _height,
              child: CustomPaint(
                painter: _GridPainter(grid: c.chartGrid, axis: c.chartAxis),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < months.length; i++)
                      Expanded(
                        child: Tooltip(
                          message: _monthTip(l, months[i]),
                          child: Semantics(
                            label: _monthTip(l, months[i]),
                            excludeSemantics: true,
                            child: ColoredBox(
                              key: ValueKey('platform-income-bar-$i'),
                              color: Colors.transparent,
                              child: Align(
                                alignment: Alignment.bottomCenter,
                                child: Container(
                                  width: barWidth,
                                  height: top == 0 || months[i].amount(_uzs) <= 0
                                      ? 0
                                      : math.max(DdSpace.s2, _height * months[i].amount(_uzs) / top),
                                  decoration: BoxDecoration(
                                    color: i == last ? c.primary : c.primaryBorder,
                                    borderRadius: const BorderRadius.vertical(top: Radius.circular(DdRadius.xs)),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: DdSpace.s6),
            ExcludeSemantics(
              child: Row(
                children: [
                  for (var i = 0; i < months.length; i++)
                    Expanded(
                      child: Text(
                        sparse && (last - i).isOdd ? '' : platformMonthShort(l, months[i].month),
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.clip,
                        softWrap: false,
                        style: dd.type.caption.copyWith(
                          color: i == last ? c.primaryText : c.textTertiary,
                          fontWeight: i == last ? FontWeight.w600 : null,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      }),
    );
  }
}

/// Gridlines of the bar chart: top and middle (`chart-grid`), the axis
/// (`chart-axis`) at the bottom; 1 px, solid.
class _GridPainter extends CustomPainter {
  const _GridPainter({required this.grid, required this.axis});
  final Color grid;
  final Color axis;

  @override
  void paint(Canvas canvas, Size size) {
    final g = Paint()
      ..color = grid
      ..strokeWidth = 1;
    canvas.drawLine(const Offset(0, 0.5), Offset(size.width, 0.5), g);
    canvas.drawLine(Offset(0, size.height / 2), Offset(size.width, size.height / 2), g);
    canvas.drawLine(Offset(0, size.height - 0.5), Offset(size.width, size.height - 0.5),
        Paint()
          ..color = axis
          ..strokeWidth = 1);
  }

  @override
  bool shouldRepaint(_GridPainter old) => old.grid != grid || old.axis != axis;
}

/// The months as a table, newest first (the accessible view of the chart).
class _IncomeTable extends StatelessWidget {
  const _IncomeTable({required this.months});
  final List<MonthIncome> months;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    final cols = [
      PlatformCol(l.platformMoneyColMonth, flex: 2),
      PlatformCol(l.platformSubAmount, flex: 3, end: true),
      PlatformCol(l.platformMoneyColPayments, width: 72, end: true),
    ];
    final last = months.isEmpty ? null : months.last;
    return Column(
      key: const ValueKey('platform-income-table'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PlatformTableHead(cols),
        for (final m in months.reversed)
          Container(
            key: ValueKey('platform-income-month-${m.year}-${m.month}'),
            constraints: const BoxConstraints(minHeight: DdSizesTokens.rowComfortable),
            padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s6),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.borderSubtle))),
            child: _tableLine(cols, [
              Text('${platformMonthShort(l, m.month)} ${m.year}',
                  style: (identical(m, last) ? dd.type.bodyStrong : dd.type.body).copyWith(color: c.textPrimary)),
              PlatformNum(platformMoney(m.amount(_uzs), _uzs), strong: identical(m, last)),
              PlatformNum('${m.count}'),
            ]),
          ),
      ],
    );
  }
}

/// «По тарифам»: stores, «≈ в месяц» and the share of the estimate.
class _TariffCard extends StatelessWidget {
  const _TariffCard({required this.items});
  final List<PlatformTariffIncome> items;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    final phone = DdLayout.of(context).isPhone;
    Widget share(PlatformTariffIncome t) => Row(
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: DdRadius.borderFull,
                child: Container(
                  height: DdSpace.s8,
                  color: c.surface3,
                  alignment: AlignmentDirectional.centerStart,
                  child: FractionallySizedBox(
                    widthFactor: t.share.clamp(0.0, 1.0),
                    heightFactor: 1,
                    child: ColoredBox(color: c.primary),
                  ),
                ),
              ),
            ),
            const SizedBox(width: DdSpace.s8),
            SizedBox(
              width: DdSpace.s48,
              child: Text(_percent(l, (t.share * 100).round()).replaceFirst('+', ''),
                  textAlign: TextAlign.end,
                  style: dd.type.bodySm.copyWith(color: c.textSecondary, fontFeatures: const [FontFeature.tabularFigures()])),
            ),
          ],
        );
    final cols = [
      PlatformCol(l.platformSubTariff, flex: 2),
      PlatformCol(l.platformMoneyColStores, width: 96, end: true),
      PlatformCol(l.platformMoneyColMonthly, width: 150, end: true),
      PlatformCol(l.platformMoneyColShare, flex: 3),
    ];
    return _MoneyCard(
      key: const ValueKey('platform-income-tariffs'),
      title: l.platformMoneyByTariff,
      subtitle: l.platformMoneyByTariffHint,
      child: items.isEmpty
          ? Padding(
              padding: const EdgeInsets.only(bottom: DdSpace.s8),
              child: PlatformEmpty(icon: DdIcons.tag, compact: true, title: l.platformMoneyByTariffEmpty),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!phone) PlatformTableHead(cols),
                for (final t in items)
                  Container(
                    key: ValueKey('platform-income-tariff-${t.tariff.wire}'),
                    padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s12),
                    decoration: BoxDecoration(border: Border(top: BorderSide(color: c.borderSubtle))),
                    child: phone
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: PlatformCellText(tariffLabel(l, t.tariff),
                                        sub: l.platformMoneyStoresCount(t.stores)),
                                  ),
                                  const SizedBox(width: DdSpace.s12),
                                  PlatformNum(platformMoney(t.monthly, _uzs), strong: true),
                                ],
                              ),
                              const SizedBox(height: DdSpace.s8),
                              share(t),
                            ],
                          )
                        : _tableLine(cols, [
                            Text(tariffLabel(l, t.tariff), style: dd.type.bodyStrong.copyWith(color: c.textPrimary)),
                            PlatformNum('${t.stores}'),
                            PlatformNum(platformMoney(t.monthly, _uzs), strong: true),
                            share(t),
                          ]),
                  ),
              ],
            ),
    );
  }
}

/// «Месячный эквивалент по магазинам»: store, the payment behind it, its
/// months and «≈ в месяц», the largest first; a row opens the store; the
/// total equals the «≈ в месяц» tile.
class _EquivalentsCard extends StatelessWidget {
  const _EquivalentsCard({required this.items, required this.total, required this.now});
  final List<PlatformStoreEquivalent> items;
  final int total;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    final phone = DdLayout.of(context).isPhone;
    String status(PlatformStoreRow r) => [
          if (r.subscription != null) tariffLabel(l, r.subscription!.tariff),
          if (r.subscription != null) subStatusLabel(l, r.subscription!.statusAt(now)),
        ].join(' · ');
    String paid(PlatformPayment p) {
      final at = p.paidAt ?? p.createdAt;
      return at == null ? '—' : formatDate(at.toLocal());
    }

    final cols = [
      PlatformCol(l.platformStore, flex: 3),
      PlatformCol(l.platformMoneyColPayment, flex: 2, end: true),
      PlatformCol(l.platformMoneyColMonthsShort, width: 48, end: true),
      PlatformCol(l.platformMoneyColMonthly, width: 150, end: true),
      const PlatformCol('', width: DdSizesTokens.iconSm),
    ];
    final List<Widget> rows;
    if (items.isEmpty) {
      rows = [
        Padding(
          padding: const EdgeInsets.only(bottom: DdSpace.s8),
          child: PlatformEmpty(icon: DdIcons.wallet, compact: true, title: l.platformMoneyByStoreEmpty),
        ),
      ];
    } else {
      rows = [
        if (!phone) PlatformTableHead(cols) else Divider(height: 1, thickness: 1, color: c.borderSubtle),
        for (final e in items)
          phone
              ? PlatformRowCard(
                  key: ValueKey('platform-income-store-${e.row.id}'),
                  onTap: () => openPlatformStore(context, e.row.id),
                  content: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: PlatformItemText(
                          title: _storeName(l, e.row.store),
                          lines: [
                            status(e.row),
                            l.platformMoneyPerMonths(platformMoney(e.payment.amount, e.payment.currency), '${e.payment.months}'),
                            paid(e.payment),
                          ],
                        ),
                      ),
                      const SizedBox(width: DdSpace.s12),
                      PlatformNum(platformMoney(e.monthly, e.currency), strong: true),
                    ],
                  ),
                  trailing: const PlatformChevron(),
                )
              : PlatformTableRow(
                  key: ValueKey('platform-income-store-${e.row.id}'),
                  columns: cols,
                  onTap: () => openPlatformStore(context, e.row.id),
                  cells: [
                    PlatformCellText(_storeName(l, e.row.store), sub: status(e.row)),
                    _CellLines(platformMoney(e.payment.amount, e.payment.currency), sub: paid(e.payment), end: true),
                    PlatformNum('${e.payment.months}'),
                    PlatformNum(platformMoney(e.monthly, e.currency), strong: true),
                    const PlatformChevron(),
                  ],
                ),
        _TotalsRow(
          key: const ValueKey('platform-income-stores-total'),
          child: Row(
            children: [
              Expanded(
                child: Text('${l.commonTotal} · ${l.platformMoneyStoresCount(items.length)}',
                    style: dd.type.bodySm.copyWith(color: c.textSecondary, fontWeight: FontWeight.w500)),
              ),
              const SizedBox(width: DdSpace.s12),
              PlatformNum(platformMoney(total, _uzs), strong: true),
              if (!phone) const SizedBox(width: DdSpace.s12 + DdSizesTokens.iconSm),
            ],
          ),
        ),
      ];
    }
    return _MoneyCard(
      key: const ValueKey('platform-income-stores'),
      title: l.platformMoneyByStore,
      subtitle: l.platformMoneyByStoreHint,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows),
    );
  }
}
