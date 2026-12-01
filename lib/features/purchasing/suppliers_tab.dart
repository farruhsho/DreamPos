import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database.dart';
import '../../core/design/design.dart';
import '../../core/doc_number.dart';
import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../core/widgets/widgets.dart';
import '../stock/stock_ui.dart';
import 'orders_tab.dart';
import '../../modules/m07_purchasing/application/purchasing_logic.dart';
import 'supplier_dialogs.dart';
import 'supplier_ledger.dart';
import '../../l10n/l10n.dart';
import '../../app/subscription_ui.dart' show SubFeature, ensureFeature, ensureNewDocumentsAllowed;

/// «Поставщики» ↔ PUR-06: debt KPI, then the supplier list card (search,
/// «Только с долгом», rows) with the supplier card as master-detail.
class SuppliersTab extends ConsumerStatefulWidget {
  const SuppliersTab({super.key});
  @override
  ConsumerState<SuppliersTab> createState() => _SuppliersTabState();
}

class _SuppliersTabState extends ConsumerState<SuppliersTab> {
  String _q = '';
  bool _debtOnly = false;
  String? _selected;

  void _open(String id, bool wide) {
    if (wide) {
      setState(() => _selected = id);
    } else {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            appBar: AppBar(title: Text(context.l10n.commonSupplier)),
            body: Padding(
              padding: const EdgeInsets.all(DdSpace.s16),
              child: SupplierDetail(supplierId: id),
            ),
          ),
        ),
      );
    }
  }

  Future<void> _create(bool wide) async {
    final id = await showSupplierForm(context);
    if (id != null && mounted) _open(id, wide);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 1000;
        // Table layout when the list spans a tablet-wide pane.
        final table = !wide && box.maxWidth >= 720;
        final list = AsyncView(
          value: ref.watch(purSuppliersProvider),
          onRetry: () => ref.invalidate(purSuppliersProvider),
          data: (all) {
            final totalDebt = all.fold<int>(0, (s, x) => s + (x.balance > 0 ? x.balance : 0));
            final withDebt = all.where((x) => x.balance > 0).length;
            final q = _q.toLowerCase();
            final shown = all.where((s) {
              if (_debtOnly && s.balance <= 0) return false;
              if (q.isEmpty) return true;
              return s.name.toLowerCase().contains(q) ||
                  (s.phone ?? '').contains(q) ||
                  (s.contactPerson ?? '').toLowerCase().contains(q) ||
                  (s.taxId ?? '').contains(q);
            }).toList();
            final createBtn = FilledButton.icon(
              onPressed: () => _create(wide),
              icon: const DdIcon(DdIcons.plus, size: DdSizesTokens.iconSm),
              label: Text(l.commonSupplier),
            );
            // KPI «Мы должны поставщикам» (replaces the red bold line).
            final kpi = DdKpiCard(
              label: l.purWeOweSuppliers,
              icon: DdIcons.wallet,
              value: Money.format(totalDebt),
              foot: l.purSuppliersWithDebt('$withDebt'),
              compact: context.isCompact,
            );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(child: kpi),
                    const SizedBox(width: DdSpace.s12),
                    createBtn,
                  ],
                ),
                SizedBox(height: context.isCompact ? DdSpace.s16 : DdSpace.s24),
                Expanded(
                  child: DdListCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        DdFilterBar(
                          child: Row(
                            children: [
                              Expanded(
                                child: SearchField(hint: l.commonSearch, onChanged: (v) => setState(() => _q = v)),
                              ),
                              const SizedBox(width: DdSpace.s8),
                              ddFilterChip(
                                context,
                                label: Text(l.purDebtOnly),
                                selected: _debtOnly,
                                onSelected: (v) => setState(() => _debtOnly = v),
                              ),
                            ],
                          ),
                        ),
                        if (table && shown.isNotEmpty)
                          DdTableHeadRow(
                            trailingWidth: 32,
                            cells: [
                              DdHeadCell(l.commonSupplier, flex: 3),
                              DdHeadCell(l.purTaxId, width: 140),
                              DdHeadCell(l.purOurDebtToSupplier, width: 160, numeric: true),
                            ],
                          ),
                        Expanded(
                          child: all.isEmpty
                              ? DdEmptyState(
                                  title: l.purNoSuppliers,
                                  message: l.purNoSuppliersMessage,
                                  actionLabel: l.purAddSupplier,
                                  onAction: () => _create(wide),
                                )
                              : shown.isEmpty
                              ? DdEmptyState(kind: DdEmptyKind.noResults, title: l.commonNothingFound)
                              : ListView.builder(
                                  itemCount: shown.length,
                                  itemBuilder: (_, i) {
                                    final s = shown[i];
                                    final sel = wide && s.id == _selected;
                                    final sub = [?s.contactPerson, ?s.phone].join(' · ');
                                    if (table) {
                                      return DdTableRow(
                                        minHeight: DdSizesTokens.rowPos,
                                        selected: sel,
                                        onTap: () => _open(s.id, wide),
                                        children: [
                                          DdInitialsAvatar(s.name),
                                          const SizedBox(width: DdSpace.s12),
                                          Expanded(flex: 3, child: DdTitleCell(s.name, sub: sub)),
                                          Padding(
                                            padding: const EdgeInsetsDirectional.only(start: DdSpace.s12),
                                            child: SizedBox(
                                              width: 140,
                                              child: Text(s.taxId ?? '—',
                                                  style: t.mono.copyWith(
                                                      color: s.taxId == null ? c.textTertiary : c.textSecondary)),
                                            ),
                                          ),
                                          Padding(
                                            padding: const EdgeInsetsDirectional.only(start: DdSpace.s12),
                                            child: SizedBox(width: 160, child: _BalanceText(s.balance)),
                                          ),
                                          SizedBox(
                                            width: 32,
                                            child: DdIcon(DdIcons.chevronRight,
                                                size: DdSizesTokens.iconSm, color: c.textTertiary),
                                          ),
                                        ],
                                      );
                                    }
                                    return DdTableRow(
                                      minHeight: DdSizesTokens.rowPos,
                                      selected: sel,
                                      onTap: () => _open(s.id, wide),
                                      children: [
                                        DdInitialsAvatar(s.name),
                                        const SizedBox(width: DdSpace.s12),
                                        Expanded(child: DdTitleCell(s.name, sub: sub)),
                                        const SizedBox(width: DdSpace.s8),
                                        _BalanceText(s.balance),
                                      ],
                                    );
                                  },
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        );
        if (!wide) return list;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(width: 400, child: list),
            const SizedBox(width: DdSpace.s24),
            Expanded(
              child: _selected == null
                  ? DdListCard(child: DdEmptyState(title: l.purSelectSupplier))
                  : SupplierDetail(
                      key: ValueKey(_selected),
                      supplierId: _selected!,
                      onDeleted: () => setState(() => _selected = null),
                    ),
            ),
          ],
        );
      },
    );
  }
}

/// Balance on the right of a supplier row: amount (`numericStrong`, plain
/// colour) and «наш долг» / «аванс» under it; «нет долга» when zero.
class _BalanceText extends StatelessWidget {
  const _BalanceText(this.balance);
  final int balance;
  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    final muted = t.caption.copyWith(color: c.textTertiary);
    if (balance == 0) {
      return Align(alignment: AlignmentDirectional.centerEnd, child: Text(l.purNoDebt, style: muted));
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          Money.format(balance.abs()),
          style: t.numericStrong.copyWith(color: balance > 0 ? c.textPrimary : c.successText),
        ),
        Text(balance > 0 ? l.purOurDebtLower : l.purAdvanceLower, style: muted),
      ],
    );
  }
}

/// Supplier card ↔ PUR-07: record header (avatar, name, requisites line,
/// actions), debt KPI + requisites, then the inner tabs.
class SupplierDetail extends ConsumerWidget {
  const SupplierDetail({super.key, required this.supplierId, this.onDeleted});
  final String supplierId;
  final VoidCallback? onDeleted;

  Future<void> _delete(BuildContext context, WidgetRef ref, Supplier s) async {
    final l = context.l10n;
    final ok = await confirm(
      context,
      title: l.purDeleteSupplierTitle(s.name),
      message: l.purDeleteSupplierMessage,
      ok: l.commonDelete,
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    final done = await runGuarded(
      context,
      () => ref.read(purchasingRepoProvider).deleteSupplier(s.id, userId: ref.read(sessionProvider)?.user.id),
      success: l.purSupplierDeleted,
    );
    if (done) {
      onDeleted?.call();
      if (onDeleted == null && context.mounted) Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    return AsyncView(
      value: ref.watch(purSupplierProvider(supplierId)),
      data: (s) {
        if (s == null || s.deletedAt != null) {
          return DdEmptyState(kind: DdEmptyKind.error, title: l.purSupplierNotFound);
        }
        final compact = context.isCompact;
        final subtitle = [
          if (s.taxId != null) l.purTaxIdValue(s.taxId!),
          ?s.contactPerson,
          ?s.phone,
        ].join(' · ');
        final edit = IconButton(
          tooltip: l.commonEdit,
          onPressed: () => showSupplierForm(context, supplier: s),
          icon: DdIcon(DdIcons.pencil, size: DdSizesTokens.iconSm, color: c.textSecondary),
        );
        final more = PopupMenuButton<String>(
          tooltip: l.commonMore,
          icon: DdIcon(DdIcons.moreHorizontal, size: DdSizesTokens.iconSm, color: c.textSecondary),
          onSelected: (v) {
            if (v == 'delete') _delete(context, ref, s);
          },
          itemBuilder: (_) => [
            PopupMenuItem(
              value: 'delete',
              child: ListTile(
                leading: DdIcon(DdIcons.trash, color: c.dangerText),
                title: Text(l.commonDelete, style: t.body.copyWith(color: c.dangerText)),
              ),
            ),
          ],
        );
        final pay = FilledButton.icon(
          onPressed: () => showSupplierPaymentDialog(context, s),
          icon: const DdIcon(DdIcons.wallet, size: DdSizesTokens.iconSm),
          label: Text(l.purPay),
        );
        final order = OutlinedButton.icon(
          onPressed: () async {
            if (!ensureNewDocumentsAllowed(context, ref)) return;
            if (!ensureFeature(context, ref, SubFeature.purchasing)) return;
            final id = await showPoEditor(context, supplierId: s.id);
            if (id != null && context.mounted) pushOrderPage(context, id);
          },
          icon: const DdIcon(DdIcons.plus, size: DdSizesTokens.iconSm),
          label: Text(l.purNewOrder),
        );
        // `pu-rec-head`: avatar 56, name in heading-1, requisites line.
        final recHead = Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DdInitialsAvatar(s.name, size: compact ? 44 : 56),
            const SizedBox(width: DdSpace.s16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(s.name, style: (compact ? t.heading2 : t.heading1).copyWith(color: c.textPrimary)),
                  if (subtitle.isNotEmpty) ...[
                    const SizedBox(height: DdSpace.s2),
                    Text(subtitle, style: t.bodySm.copyWith(color: c.textSecondary)),
                  ],
                ],
              ),
            ),
            edit,
            more,
            // Tablet/desktop: the actions sit in the header (`dd-page-header__actions`).
            if (!compact) ...[
              const SizedBox(width: DdSpace.s8),
              order,
              const SizedBox(width: DdSpace.s8),
              pay,
            ],
          ],
        );
        final debt = DdKpiCard(
          label: s.balance >= 0 ? l.purOurDebtToSupplier : l.purAdvanceWithSupplier,
          icon: DdIcons.wallet,
          value: Money.format(s.balance.abs()),
          compact: compact,
        );
        // «Реквизиты»: key/value list of the existing fields.
        // Phones: contact, phone and INN are already in the subtitle line.
        final kv = [
          if (!compact && s.contactPerson != null) (l.purContactPerson, s.contactPerson!),
          if (!compact && s.phone != null) (l.commonPhone, s.phone!),
          if (!compact && s.taxId != null) (l.purTaxId, s.taxId!),
          if (s.address != null) (l.commonAddress, s.address!),
          if (s.note != null) (l.commonNote, s.note!),
        ];
        final requisites = kv.isEmpty
            ? null
            : DdCard(
                padding: const EdgeInsets.fromLTRB(DdSpace.s20, DdSpace.s8, DdSpace.s20, DdSpace.s8),
                child: DdKvList(rows: kv),
              );
        final actions = Row(
          children: [
            Expanded(child: pay),
            const SizedBox(width: DdSpace.s8),
            Expanded(child: order),
          ],
        );
        final head = <Widget>[
          recHead,
          const SizedBox(height: DdSpace.s16),
          if (compact) ...[
            debt,
            if (requisites != null) ...[const SizedBox(height: DdSpace.s12), requisites],
            const SizedBox(height: DdSpace.s12),
            actions,
          ] else ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: 280, child: debt),
                if (requisites != null) ...[const SizedBox(width: DdSpace.s16), Expanded(child: requisites)],
              ],
            ),
          ],
          const SizedBox(height: DdSpace.s16),
        ];
        final tabBar = TabBar(
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          labelPadding: const EdgeInsets.symmetric(horizontal: DdSpace.s12),
          labelStyle: t.bodyStrong,
          unselectedLabelStyle: t.bodyStrong,
          tabs: [
            Tab(height: 40, text: l.purTabLedger),
            Tab(height: 40, text: l.purTabOrders),
            Tab(height: 40, text: l.purTabPayments),
          ],
        );
        final views = TabBarView(
          children: [
            SupplierLedgerView(supplierId: s.id),
            _Orders(supplierId: s.id),
            _Payments(supplierId: s.id),
          ],
        );
        // Phones: the header scrolls away and the tab bar stays pinned, so
        // the ledger gets the whole screen height.
        if (compact) {
          return DefaultTabController(
            length: 3,
            child: NestedScrollView(
              headerSliverBuilder: (context, _) => [
                SliverToBoxAdapter(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: head),
                ),
                SliverPersistentHeader(pinned: true, delegate: _PinnedTabBar(tabBar, c.canvas)),
              ],
              body: Padding(
                padding: const EdgeInsets.only(top: DdSpace.s12),
                child: views,
              ),
            ),
          );
        }
        return DefaultTabController(
          length: 3,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ...head,
              tabBar,
              const SizedBox(height: DdSpace.s16),
              Expanded(child: views),
            ],
          ),
        );
      },
    );
  }
}

/// «Оплаты» (`pu-list`): wallet tile, amount + meta, cancel action; a
/// cancelled payment is struck through with the «Отменена» badge.
class _Payments extends ConsumerWidget {
  const _Payments({required this.supplierId});
  final String supplierId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    final canCash = ref.watch(sessionProvider)?.can(Perm.cashInOut) ?? false;
    return AsyncView(
      value: ref.watch(purSupplierPaymentsProvider(supplierId)),
      onRetry: () => ref.invalidate(purSupplierPaymentsProvider(supplierId)),
      data: (list) => list.isEmpty
          ? DdEmptyState(title: l.purNoPaymentsYet)
          : DdListCard(
              child: ListView.builder(
                itemCount: list.length,
                itemBuilder: (_, i) {
                  final p = list[i];
                  final cancelled = p.cancelledAt != null;
                  final allowed = supplierPaymentCancelAllowed(p, canCash: canCash);
                  final meta = [
                    [formatDateTime(p.createdAt), paymentMethodLabelsOf(l)[p.method] ?? p.method, ?p.note].join(' · '),
                    if (cancelled)
                      l.purCancelledAt(formatDateTime(p.cancelledAt!)) +
                          (p.cancelReason == null ? '' : ': ${p.cancelReason}'),
                  ].join('\n');
                  return DdTableRow(
                    minHeight: DdSizesTokens.rowPos,
                    divider: i < list.length - 1,
                    children: [
                      DdIconTile(cancelled ? DdIcons.ban : DdIcons.wallet),
                      const SizedBox(width: DdSpace.s12),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: DdSpace.s8,
                              runSpacing: DdSpace.s2,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  Money.format(p.amount),
                                  style: t.numericStrong.copyWith(
                                    color: cancelled ? c.textTertiary : c.textPrimary,
                                    decoration: cancelled ? TextDecoration.lineThrough : null,
                                  ),
                                ),
                                if (cancelled) DdBadge(label: l.purCancelledFem),
                              ],
                            ),
                            Text(meta, style: t.bodySm.copyWith(color: c.textTertiary)),
                          ],
                        ),
                      ),
                      if (!cancelled)
                        IconButton(
                          tooltip: allowed ? l.purCancelPayment : l.purNoCashPermission,
                          onPressed: allowed ? () => cancelSupplierPaymentFlow(context, ref, p) : null,
                          icon: DdIcon(
                            DdIcons.undo,
                            size: DdSizesTokens.iconSm,
                            color: allowed ? c.dangerText : c.textDisabled,
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
    );
  }
}

/// «Заказы» of a supplier: № + date, total on the right and the status pill.
class _Orders extends ConsumerWidget {
  const _Orders({required this.supplierId});
  final String supplierId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    final partly = ref.watch(purPartlyReceivedOrderIdsProvider).value ?? const <String>{};
    return AsyncView(
      value: ref.watch(purSupplierOrdersProvider(supplierId)),
      data: (list) => list.isEmpty
          ? DdEmptyState(title: l.purNoOrdersYet)
          : DdListCard(
              child: ListView.builder(
                itemCount: list.length,
                itemBuilder: (_, i) {
                  final o = list[i];
                  return DdTableRow(
                    minHeight: DdSizesTokens.rowPos,
                    divider: i < list.length - 1,
                    onTap: () => pushOrderPage(context, o.id),
                    children: [
                      Expanded(
                        child: DdTitleCell(
                          l.purOrderNumber(docNo(o.number, o.deviceCode)),
                          sub: formatDate(o.createdAt),
                        ),
                      ),
                      // Amount right-aligned next to the status, like other lists.
                      Text(Money.format(o.total), style: t.numericStrong.copyWith(color: c.textPrimary)),
                      const SizedBox(width: DdSpace.s12),
                      poStatusChip(poDisplayStatus(o.status, anyReceived: partly.contains(o.id))),
                    ],
                  );
                },
              ),
            ),
    );
  }
}

class _PinnedTabBar extends SliverPersistentHeaderDelegate {
  _PinnedTabBar(this.bar, this.color);
  final TabBar bar;
  final Color color;

  @override
  double get minExtent => bar.preferredSize.height;
  @override
  double get maxExtent => bar.preferredSize.height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) =>
      // The sliver geometry must match the extent exactly.
      SizedBox(height: maxExtent, child: ColoredBox(color: color, child: bar));

  @override
  bool shouldRebuild(_PinnedTabBar old) => old.bar != bar || old.color != color;
}
