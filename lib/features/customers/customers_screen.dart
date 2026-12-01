import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/commands.dart';
import '../../app/subscription_ui.dart' show SubFeature, ensureFeature;
import '../../core/db/database.dart';
import '../../core/design/design.dart';
import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import 'crm_ui.dart';
import 'customer_detail.dart';
import 'customer_editor.dart';
import '../../modules/m10_crm/domain/customer_logic.dart';
import '../../modules/m10_crm/data/customer_repo.dart';

/// CRM: customer list with segments, master-detail card, debts and bonuses
/// (artboards CRM-01, CRM-01-phone, -empty, -nofound).
class CustomersScreen extends ConsumerStatefulWidget {
  const CustomersScreen({super.key});

  @override
  ConsumerState<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends ConsumerState<CustomersScreen> {
  CustomerQuery _q = const CustomerQuery();
  String? _selectedId;
  final _searchFocus = FocusNode();
  // Owned here so «Сбросить фильтры» also clears the visible search text.
  final _search = TextEditingController();

  static const _wideBreakpoint = 900.0;

  /// Layout of the last build, for commands that arrive outside build.
  bool _wide = false;

  @override
  void initState() {
    super.initState();
    // «Новый клиент» from the command palette (SCR-SYS-04): same as Ctrl+N.
    listenShellCommand(ref, ShellCommand.newCustomer, mounted: () => mounted, run: () {
      if (ref.read(sessionProvider)?.can(Perm.editCustomers) ?? false) _create(_wide);
    });
  }

  @override
  void dispose() {
    _searchFocus.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _create(bool wide) async {
    // R3: no NEW customers outside the tariff (existing ones stay open).
    if (!ensureFeature(context, ref, SubFeature.crmLoyalty)) return;
    final id = await showCustomerEditor(context);
    if (id == null || !mounted) return;
    showSuccess(context, context.l10n.custCreated);
    _open(id, wide);
  }

  void _open(String id, bool wide) {
    if (wide) {
      setState(() => _selectedId = id);
    } else {
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => CustomerDetailPage(customerId: id)));
    }
  }

  Future<void> _export(List<Customer> list) async {
    if (list.isEmpty) {
      showError(context, context.l10n.custNoneToExport);
      return;
    }
    await Clipboard.setData(ClipboardData(text: customersCsv(list, context.l10n)));
    if (mounted) {
      showSuccess(context, context.l10n.custCsvCopied('${list.length}'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider)!;
    final canEdit = session.can(Perm.editCustomers);
    final all = ref.watch(customersListProvider);
    final overdue = ref.watch(overdueDebtsProvider).value ?? const <String, int>{};
    final now = DateTime.now();
    final filtered = applyCustomerQuery(all.value ?? const [], _q, now: now, overdue: overdue);
    final l = context.l10n;
    final dd = context.dd;
    final g = ddPageGutter(context);

    return LayoutBuilder(
      builder: (context, box) {
        final content = box.maxWidth - 2 * g;
        final wide = content >= _wideBreakpoint;
        _wide = wide;
        final overdueTotal = overdue.values.fold<int>(0, (s, v) => s + v);
        final subtitle = !all.hasValue
            ? null
            : [
                l.custTotalCount('${all.value!.length}'),
                if (overdueTotal > 0) l.custOverdueLower(Money.format(overdueTotal)),
              ].join(' · ');
        return CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.keyF, control: true): () => _searchFocus.requestFocus(),
            if (canEdit) const SingleActivator(LogicalKeyboardKey.keyN, control: true): () => _create(wide),
            // Browsers keep Ctrl+N (new window): Alt+N in the web build.
            if (canEdit && kIsWeb) const SingleActivator(LogicalKeyboardKey.keyN, alt: true): () => _create(wide),
          },
          child: Scaffold(
            backgroundColor: dd.colors.canvas,
            body: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(g, g, g, DdSpace.s16),
                  child: CrmPageHeader(
                    title: l.commonCustomers,
                    subtitle: subtitle,
                    compactActions: true,
                    actions: [
                      // lucide: download
                      IconButton(
                        tooltip: l.custExportTooltip,
                        onPressed: () => _export(filtered),
                        icon: const DdIcon(DdIcons.download),
                      ),
                      if (canEdit)
                        box.maxWidth < 480
                            ? IconButton.filled(
                                tooltip: kIsWeb ? l.webCustNewTooltip : l.custNewTooltip,
                                onPressed: () => _create(wide),
                                icon: const DdIcon(DdIcons.userPlus),
                              )
                            : FilledButton.icon(
                                onPressed: () => _create(wide),
                                icon: const DdIcon(DdIcons.userPlus),
                                label: Text(l.custNew),
                              ),
                    ],
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(g, 0, g, g),
                    child: AsyncView<List<Customer>>(
                      value: all,
                      onRetry: () => ref.invalidate(customersListProvider),
                      data: (customers) => _body(customers, filtered, overdue, wide, canEdit),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _body(List<Customer> customers, List<Customer> filtered, Map<String, int> overdue, bool wide, bool canEdit) {
    final l = context.l10n;
    final list = _ListPane(
      all: customers,
      filtered: filtered,
      overdue: overdue,
      query: _q,
      onQuery: (q) => setState(() => _q = q),
      selectedId: wide ? _selectedId : null,
      onOpen: (id) => _open(id, wide),
      onCreate: canEdit ? () => _create(wide) : null,
      searchFocus: _searchFocus,
      searchController: _search,
      wide: wide,
      onReset: () {
        _search.clear();
        setState(() => _q = CustomerQuery(sort: _q.sort));
      },
    );
    final kpis = customers.isEmpty
        ? null
        : _Kpis(
            all: customers,
            overdue: overdue,
            onDebtors: () =>
                setState(() => _q = _q.copyWith(segment: CustomerSegment.debtors, sort: CustomerSort.debt)),
          );
    Widget main = list;
    if (wide) {
      final selectedExists = _selectedId != null && customers.any((c) => c.id == _selectedId);
      main = LayoutBuilder(
        builder: (context, box) => Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(width: (box.maxWidth * 0.36).clamp(360.0, 480.0), child: list),
            const SizedBox(width: DdSpace.s16),
            Expanded(
              child: selectedExists
                  ? CustomerDetailView(
                      key: ValueKey(_selectedId),
                      customerId: _selectedId!,
                      padding: const EdgeInsets.only(bottom: DdSpace.s16),
                      onDeleted: () => setState(() => _selectedId = null),
                    )
                  : CrmListCard(
                      child: Center(
                        child: DdEmptyState(
                          icon: Icons.person_search_outlined, // lucide: user-search
                          title: l.custSelectTitle,
                          message: l.custSelectMessage,
                        ),
                      ),
                    ),
            ),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (kpis != null) ...[kpis, const SizedBox(height: DdSpace.s16)],
        Expanded(child: main),
      ],
    );
  }
}

/// KPI row (`dd-grid--4` of `dd-stat`) or, in narrow panes, the KPI strip.
class _Kpis extends StatelessWidget {
  const _Kpis({required this.all, required this.overdue, required this.onDebtors});
  final List<Customer> all;
  final Map<String, int> overdue;
  final VoidCallback onDebtors;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.dd.colors;
    final now = DateTime.now();
    final receivable = all.fold<int>(0, (s, c) => s + (c.debtBalance > 0 ? c.debtBalance : 0));
    final bonusLiability = all.fold<int>(0, (s, c) => s + c.bonusBalance);
    final overdueTotal = overdue.values.fold<int>(0, (s, v) => s + v);
    final sleeping = all.where((c) => isSleeping(c, now)).length;
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth < 720) {
          return CrmKpiStrip(
            columns: 3,
            dense: true,
            cells: [
              CrmKpi(label: l.custStatCustomers, value: '${all.length}'),
              CrmKpi(
                label: l.custStatReceivable,
                value: Money.format(receivable),
                valueColor: receivable > 0 ? c.dangerText : null,
                onTap: receivable > 0 ? onDebtors : null,
              ),
              CrmKpi(label: l.commonBonuses, value: Money.format(bonusLiability)),
            ],
            footnote: overdueTotal > 0 ? l.custOverdue(Money.format(overdueTotal)) : null,
          );
        }
        final cards = <Widget>[
          DdStatCard(
            label: l.custStatCustomers,
            value: '${all.length}',
            icon: Icons.people_outline, // lucide: users
          ),
          DdStatCard(
            label: l.custStatReceivable,
            value: Money.format(receivable),
            icon: Icons.menu_book_outlined, // lucide: notebook
            tone: receivable > 0 ? DdTone.danger : DdTone.neutral,
            comparison: overdueTotal > 0 ? l.custOverdueLower(Money.format(overdueTotal)) : null,
            onTap: onDebtors,
          ),
          DdStatCard(
            label: l.custStatBonusLiability,
            value: Money.format(bonusLiability),
            icon: Icons.toll_outlined, // lucide: coins
          ),
          if (box.maxWidth >= 960)
            DdStatCard(
              label: l.custSegSleeping,
              value: '$sleeping',
              icon: Icons.schedule, // lucide: clock
            ),
        ];
        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < cards.length; i++) ...[
                if (i > 0) const SizedBox(width: DdSpace.s16),
                Expanded(child: cards[i]),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _ListPane extends StatelessWidget {
  const _ListPane({
    required this.all,
    required this.filtered,
    required this.overdue,
    required this.query,
    required this.onQuery,
    required this.selectedId,
    required this.onOpen,
    required this.onCreate,
    required this.searchFocus,
    required this.searchController,
    required this.wide,
    required this.onReset,
  });

  final List<Customer> all;
  final List<Customer> filtered;
  final Map<String, int> overdue;
  final CustomerQuery query;
  final ValueChanged<CustomerQuery> onQuery;
  final String? selectedId;
  final ValueChanged<String> onOpen;
  final VoidCallback? onCreate;
  final FocusNode searchFocus;
  final TextEditingController searchController;

  /// Master pane of the master-detail layout (mouse/tablet): segment tabs
  /// wrap instead of hiding behind a horizontal strip.
  final bool wide;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final vipMin = vipThreshold(all);
    int count(CustomerSegment s) =>
        all.where((c) => inSegment(c, s, now: now, overdue: overdue, vipMin: vipMin)).length;
    final tags = allTags(all);
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;

    if (all.isEmpty) {
      return CrmListCard(
        child: Center(
          child: SingleChildScrollView(
            child: CrmEmpty(
              icon: DdIcons.users,
              title: l.custEmptyTitle,
              message: l.custEmptyMessage,
              actions: [
                if (onCreate != null)
                  FilledButton.icon(onPressed: onCreate, icon: const DdIcon(DdIcons.userPlus), label: Text(l.custAdd)),
              ],
            ),
          ),
        ),
      );
    }

    final search = SearchField(
      dense: true,
      focusNode: searchFocus,
      controller: searchController,
      hint: wide ? l.custSearchHintWide : l.custSearchHint,
      onChanged: (v) => onQuery(query.copyWith(search: v)),
      onSubmitted: (_) {
        if (filtered.length == 1) onOpen(filtered.first.id);
      },
    );
    final sortMenu = PopupMenuButton<CustomerSort>(
      tooltip: l.custSortTooltip(query.sort.labelIn(l)),
      initialValue: query.sort,
      onSelected: (s) => onQuery(query.copyWith(sort: s)),
      itemBuilder: (_) => [
        for (final s in CustomerSort.values)
          CheckedPopupMenuItem(value: s, checked: s == query.sort, child: Text(s.labelIn(l))),
      ],
      child: _ChipLike(icon: DdIcons.arrowUpDown, label: query.sort.labelIn(l)),
    );
    final tagMenu = tags.isEmpty
        ? null
        : PopupMenuButton<String>(
            tooltip: query.tag == null ? l.custTagFilter : l.custTagTooltip(query.tag!),
            onSelected: (t) => onQuery(query.copyWith(tag: () => t.isEmpty ? null : t)),
            itemBuilder: (_) => [
              CheckedPopupMenuItem(value: '', checked: query.tag == null, child: Text(l.custAllTags)),
              for (final t in tags) CheckedPopupMenuItem(value: t, checked: t == query.tag, child: Text(t)),
            ],
            child: _ChipLike(
              icon: DdIcons.tag,
              label: query.tag == null ? l.custTagFilter : '#${query.tag}',
              active: query.tag != null,
            ),
          );
    final tagChip = query.tag == null
        ? null
        : InputChip(
            label: Text('#${query.tag}'),
            deleteIcon: const DdIcon(DdIcons.x, size: DdSizesTokens.iconXs),
            onDeleted: () => onQuery(query.copyWith(tag: () => null)),
          );
    final summary = l.custShownCount('${filtered.length}', '${all.length}');

    return LayoutBuilder(
      builder: (context, box) {
        // the master pane (wide) is narrow but keeps the desktop list card
        final phone = !wide && box.maxWidth < DdBreakpoints.tablet;
        final table = !wide && box.maxWidth >= 760;
        final body = _buildList(context, now, table: table);
        if (phone) {
          // CRM-01-phone: search row, chip rail, caption, then the list card.
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: search),
                  const SizedBox(width: DdSpace.s4),
                  PopupMenuButton<CustomerSort>(
                    tooltip: l.custSortTooltip(query.sort.labelIn(l)),
                    icon: const DdIcon(DdIcons.arrowUpDown),
                    initialValue: query.sort,
                    onSelected: (s) => onQuery(query.copyWith(sort: s)),
                    itemBuilder: (_) => [
                      for (final s in CustomerSort.values)
                        CheckedPopupMenuItem(value: s, checked: s == query.sort, child: Text(s.labelIn(l))),
                    ],
                  ),
                  if (tags.isNotEmpty)
                    PopupMenuButton<String>(
                      tooltip: query.tag == null ? l.custTagFilter : l.custTagTooltip(query.tag!),
                      icon: Badge(isLabelVisible: query.tag != null, child: const DdIcon(DdIcons.tag)),
                      onSelected: (t) => onQuery(query.copyWith(tag: () => t.isEmpty ? null : t)),
                      itemBuilder: (_) => [
                        CheckedPopupMenuItem(value: '', checked: query.tag == null, child: Text(l.custAllTags)),
                        for (final t in tags) CheckedPopupMenuItem(value: t, checked: t == query.tag, child: Text(t)),
                      ],
                    ),
                ],
              ),
              const SizedBox(height: DdSpace.s8),
              CrmChipRail(
                padding: EdgeInsets.zero,
                children: [
                  for (final s in CustomerSegment.values)
                    Tooltip(
                      message: s.hintIn(l),
                      child: ChoiceChip(
                        label: Text('${s.labelIn(l)} ${count(s)}'),
                        selected: query.segment == s,
                        onSelected: (_) => onQuery(query.copyWith(segment: s)),
                      ),
                    ),
                  ?tagChip,
                ],
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: DdSpace.s8),
                child: Text(
                  '${query.sort.labelIn(l)} · $summary',
                  style: dd.type.caption.copyWith(color: c.textTertiary, fontWeight: FontWeight.w400),
                ),
              ),
              Expanded(child: CrmListCard(child: body)),
            ],
          );
        }
        return CrmListCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CrmTabs<CustomerSegment>(
                tabs: [
                  for (final s in CustomerSegment.values)
                    CrmTab(s, s.labelIn(l), count: count(s), tooltip: s.hintIn(l)),
                ],
                selected: query.segment,
                onSelected: (s) => onQuery(query.copyWith(segment: s)),
              ),
              CrmFilterBar(
                summary: summary,
                children: [
                  CrmSearchSlot(width: wide ? 260 : 280, child: search),
                  sortMenu,
                  ?tagMenu,
                  ?tagChip,
                ],
              ),
              Expanded(child: body),
            ],
          ),
        );
      },
    );
  }

  Widget _buildList(BuildContext context, DateTime now, {required bool table}) {
    final l = context.l10n;
    if (filtered.isEmpty) {
      return SingleChildScrollView(
        child: CrmEmpty(
          left: true,
          icon: DdIcons.search,
          title: l.custNotFoundTitle,
          message: query.search.isNotEmpty ? l.custNotFoundMessage : query.segment.hintIn(l),
          actions: [
            OutlinedButton.icon(onPressed: onReset, icon: const DdIcon(DdIcons.x), label: Text(l.custResetFilters)),
          ],
        ),
      );
    }
    if (table) {
      final cols = [
        CrmCol(l.commonCustomer, flex: 3),
        CrmCol(l.custTabSales, flex: 2, numeric: true),
        CrmCol(l.custKpiLastVisit, flex: 2),
        CrmCol(l.commonDebt, flex: 2, numeric: true),
        CrmCol(l.commonBonuses, flex: 2, numeric: true),
      ];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CrmTableHead(cols: cols),
          Expanded(
            child: ListView.builder(
              itemCount: filtered.length,
              itemBuilder: (context, i) => _CustomerTableRow(
                cols: cols,
                customer: filtered[i],
                overdue: overdue[filtered[i].id] ?? 0,
                now: now,
                onTap: () => onOpen(filtered[i].id),
              ),
            ),
          ),
        ],
      );
    }
    return ListView.builder(
      itemCount: filtered.length,
      itemBuilder: (context, i) => _CustomerTile(
        customer: filtered[i],
        overdue: overdue[filtered[i].id] ?? 0,
        selected: filtered[i].id == selectedId,
        now: now,
        last: i == filtered.length - 1,
        onTap: () => onOpen(filtered[i].id),
      ),
    );
  }
}

/// A `dd-chip`-looking trigger for a popup menu (sort, tag).
class _ChipLike extends StatelessWidget {
  const _ChipLike({required this.icon, required this.label, this.active = false});
  final DdIconData icon;
  final String label;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    return Container(
      height: DdSizesTokens.controlSm,
      padding: const EdgeInsets.symmetric(horizontal: DdSpace.s12),
      decoration: BoxDecoration(
        color: active ? c.primarySubtle : c.surface,
        borderRadius: DdRadius.borderFull,
        border: Border.all(color: active ? c.primaryBorder : c.borderDefault),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          DdIcon(icon, size: DdSizesTokens.iconSm, color: active ? c.primaryText : c.textSecondary),
          const SizedBox(width: DdSpace.s6),
          Text(label, style: dd.type.label.copyWith(color: active ? c.primaryText : c.textPrimary)),
          const SizedBox(width: DdSpace.s4),
          DdIcon(DdIcons.chevronDown, size: DdSizesTokens.iconXs, color: c.textTertiary),
        ],
      ),
    );
  }
}

/// Birthday mark next to a name (`cake`, `warning-text`).
Widget? _birthdayMark(BuildContext context, Customer c, DateTime now) {
  final bday = daysUntilBirthday(c.birthday, now);
  if (bday == null || bday >= birthdayWindowDays) return null;
  final l = context.l10n;
  return Tooltip(
    message: bday == 0 ? l.custBirthdayToday : l.custBirthdayIn('$bday'),
    child: DdIcon(DdIcons.cake, size: DdSizesTokens.iconXs, color: context.dd.colors.warningText),
  );
}

String _line1(Customer c, AppLocalizations l) => [
  if (c.phone != null) c.phone!,
  if (c.cardNumber != null) l.custTileCard(c.cardNumber!),
  if (c.discountPercent > 0) l.custDiscountLower('${formatPercent(c.discountPercent)}%'),
].join(' · ');

class _CustomerTile extends StatelessWidget {
  const _CustomerTile({
    required this.customer,
    required this.overdue,
    required this.selected,
    required this.now,
    required this.onTap,
    required this.last,
  });

  final Customer customer;
  final int overdue;
  final bool selected;
  final DateTime now;
  final VoidCallback onTap;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final col = dd.colors;
    final c = customer;
    final l = context.l10n;
    final mark = _birthdayMark(context, c, now);
    final line2 = [
      l.custTilePurchases(Money.format(c.totalSpent)),
      l.custTileVisits('${c.visits}'),
      c.lastVisitAt == null ? l.custTileNeverBought : l.custTileLastVisit(formatDate(c.lastVisitAt!)),
    ].join(' · ');
    return CrmRow(
      selected: selected,
      onTap: onTap,
      divider: !last,
      leading: CrmAvatar(initials: initials(c.name)),
      title: Row(
        children: [
          Flexible(child: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis)),
          if (mark != null) ...[const SizedBox(width: DdSpace.s4), mark],
        ],
      ),
      // Each line ellipsizes on its own, so a long phone/card line never
      // pushes the purchases summary out of a narrow master pane.
      meta: [_line1(c, l), line2],
      trailing: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (c.debtBalance > 0)
            Text(
              l.custTileDebt(Money.format(c.debtBalance)),
              style: dd.type.numericStrong.copyWith(color: col.dangerText),
            ),
          if (overdue > 0) ...[
            const SizedBox(height: DdSpace.s2),
            DdStatusPill(label: l.custTileOverdueChip, tone: DdTone.danger),
          ],
          if (c.bonusBalance > 0)
            Text(
              l.custTileBonus(Money.format(c.bonusBalance)),
              style: dd.type.caption.copyWith(color: col.textTertiary, fontFeatures: crmTabular),
            ),
        ],
      ),
    );
  }
}

/// Desktop table row (CRM-01 `dd-table`): customer, purchases, last visit,
/// debt, bonuses.
class _CustomerTableRow extends StatelessWidget {
  const _CustomerTableRow({
    required this.cols,
    required this.customer,
    required this.overdue,
    required this.now,
    required this.onTap,
  });
  final List<CrmCol> cols;
  final Customer customer;
  final int overdue;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final col = dd.colors;
    final l = context.l10n;
    final c = customer;
    final mark = _birthdayMark(context, c, now);
    final line1 = _line1(c, l);
    return CrmTableRow(
      cols: cols,
      onTap: onTap,
      cells: [
        Row(
          children: [
            CrmAvatar(initials: initials(c.name)),
            const SizedBox(width: DdSpace.s12),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          c.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: dd.type.bodyStrong.copyWith(color: col.textPrimary),
                        ),
                      ),
                      if (mark != null) ...[const SizedBox(width: DdSpace.s4), mark],
                    ],
                  ),
                  if (line1.isNotEmpty)
                    Text(
                      line1,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: dd.type.caption.copyWith(color: col.textTertiary, fontWeight: FontWeight.w400),
                    ),
                ],
              ),
            ),
          ],
        ),
        CrmCellText(Money.format(c.totalSpent), numeric: true, sub: l.custTileVisits('${c.visits}')),
        CrmCellText(c.lastVisitAt == null ? l.custTileNeverBought : formatDate(c.lastVisitAt!)),
        c.debtBalance > 0
            ? CrmCellText(
                Money.format(c.debtBalance),
                numeric: true,
                strong: true,
                style: TextStyle(color: col.dangerText),
                sub: overdue > 0 ? l.custTileOverdueChip : null,
                subColor: col.dangerText,
              )
            : const CrmDash(),
        c.bonusBalance > 0 ? CrmCellText(Money.format(c.bonusBalance), numeric: true) : const CrmDash(),
      ],
    );
  }
}
