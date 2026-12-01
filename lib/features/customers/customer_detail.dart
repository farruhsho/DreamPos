import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database.dart';
import '../../core/design/design.dart';
import '../../core/doc_number.dart';
import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../core/widgets/widgets.dart';
import '../../modules/m08_pos/domain/sale_service.dart' show paymentMethodLabel;
import '../../l10n/l10n.dart';
import 'crm_ui.dart';
import 'customer_dialogs.dart';
import 'customer_editor.dart';
import '../../modules/m10_crm/domain/customer_logic.dart';
import '../../modules/m10_crm/data/customer_repo.dart';
import '../../modules/m01_tenancy/domain/settings_logic.dart' show SettingKeys;

/// Tone of a sale status pill (CRM-03): paid = success, returns = warning,
/// voided = danger, held = neutral.
DdTone saleStatusTone(String status) => switch (status) {
  'completed' => DdTone.success,
  'returned' || 'partially_returned' => DdTone.warning,
  'voided' => DdTone.danger,
  _ => DdTone.neutral,
};

/// Mark of a sale status pill; null = 6px dot.
IconData? saleStatusMark(String status) => switch (status) {
  'returned' || 'partially_returned' => Icons.undo, // lucide: undo
  'voided' => Icons.block, // lucide: ban
  _ => null,
};

/// Full-screen card for narrow layouts (CRM-02-phone).
class CustomerDetailPage extends StatelessWidget {
  const CustomerDetailPage({super.key, required this.customerId});
  final String customerId;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: context.dd.colors.canvas,
    appBar: AppBar(title: Text(context.l10n.custCardTitle)),
    body: CustomerDetailView(customerId: customerId, onDeleted: () => Navigator.pop(context)),
  );
}

enum _DetailTab { sales, ledger, favorites }

/// Customer card (CRM-02): header, KPI strip, tabs (purchases, debts and
/// bonuses, favorite products).
class CustomerDetailView extends ConsumerStatefulWidget {
  const CustomerDetailView({super.key, required this.customerId, this.onDeleted, this.padding});
  final String customerId;
  final VoidCallback? onDeleted;

  /// Scroll padding; `s16` all round by default (phone page).
  final EdgeInsetsGeometry? padding;

  @override
  ConsumerState<CustomerDetailView> createState() => _CustomerDetailViewState();
}

class _CustomerDetailViewState extends ConsumerState<CustomerDetailView> {
  _DetailTab _tab = _DetailTab.sales;

  Future<void> _delete(Customer c) async {
    final l = context.l10n;
    if (c.debtBalance != 0) {
      showError(context, c.debtBalance > 0 ? l.custDeleteDebt(Money.format(c.debtBalance)) : l.custDeleteOverpaid);
      return;
    }
    final ok = await confirm(
      context,
      title: l.custDeleteTitle,
      message:
          l.custDeleteMessage(c.name) +
          (c.bonusBalance > 0 ? '\n${l.custDeleteBonusLost(Money.format(c.bonusBalance))}' : ''),
      ok: l.commonDelete,
      destructive: true,
    );
    if (!ok || !mounted) return;
    final done = await runGuarded(
      context,
      () => ref.read(customerRepoProvider).delete(c.id, userId: ref.read(sessionProvider)!.user.id),
      success: l.custDeleted,
    );
    if (done) widget.onDeleted?.call();
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(customerProvider(widget.customerId));
    return AsyncView<Customer?>(
      value: async,
      onRetry: () => ref.invalidate(customerProvider(widget.customerId)),
      data: (c) {
        if (c == null || c.deletedAt != null) {
          return Center(
            child: DdEmptyState(
              kind: DdEmptyKind.error,
              icon: Icons.person_off_outlined, // lucide: user-x
              title: context.l10n.custNotFoundOrDeleted,
            ),
          );
        }
        return _buildBody(c);
      },
    );
  }

  Widget _buildBody(Customer c) {
    final session = ref.watch(sessionProvider)!;
    final overdue = ref.watch(overdueDebtsProvider).value?[c.id] ?? 0;
    // CANON §22 #5: a limit of 0 means «no limit» unless debt_requires_limit.
    final zeroIsNoCredit = ref.watch(settingProvider(SettingKeys.debtRequiresLimit)) == '1';
    final salesCount = ref.watch(customerSalesProvider(c.id)).value?.length;
    final canEdit = session.can(Perm.editCustomers);
    final canPay = session.can(Perm.manageDebts) || session.can(Perm.sell);
    final canBonus = session.can(Perm.managePromotions);
    final avg = c.visits > 0 ? (c.totalSpent / c.visits).round() : 0;
    final l = context.l10n;
    final dd = context.dd;
    final col = dd.colors;

    void pay() => showPayDebtDialog(context, c);
    void edit() => showCustomerEditor(context, customer: c);
    void remind() => showDebtReminderDialog(context, ref, c);
    void bonus() => showBonusAdjustDialog(context, c);

    return LayoutBuilder(
      builder: (context, box) {
        final shortTabs = box.maxWidth < 560;
        final split = box.maxWidth >= 1200;

        final kpis = CrmKpiStrip(
          cells: [
            CrmKpi(label: l.custKpiSpent, value: Money.format(c.totalSpent)),
            CrmKpi(label: l.custKpiVisits, value: '${c.visits}'),
            CrmKpi(label: l.custKpiAvg, value: Money.format(avg)),
            CrmKpi(
              label: l.custKpiLastVisit,
              value: c.lastVisitAt == null ? '—' : formatDate(c.lastVisitAt!),
              hint: c.lastVisitAt == null ? l.custNoPurchasesLower : _ago(c.lastVisitAt!, l),
            ),
            CrmKpi(
              label: l.commonDebt,
              value: Money.format(c.debtBalance),
              valueColor: c.debtBalance > 0 ? col.dangerText : null,
              hint: overdue > 0
                  ? l.custOverdueLower(Money.format(overdue))
                  : (c.debtLimit > 0
                      ? l.custLimitLower(Money.format(c.debtLimit))
                      : zeroIsNoCredit
                          ? l.custNoCreditLower
                          : l.custNoLimitLower),
              hintColor: overdue > 0 ? col.dangerText : null,
              hint2: overdue > 0 && c.debtLimit > 0 ? l.custLimitLower(Money.format(c.debtLimit)) : null,
            ),
            CrmKpi(label: l.commonBonuses, value: Money.format(c.bonusBalance)),
          ],
        );

        final tabs = CrmTabs<_DetailTab>(
          padding: EdgeInsets.zero,
          tabs: [
            CrmTab(
              _DetailTab.sales,
              shortTabs ? l.custTabSalesShort : l.custTabSales,
              count: shortTabs ? null : salesCount,
              tooltip: shortTabs ? l.custTabSales : null,
            ),
            CrmTab(
              _DetailTab.ledger,
              shortTabs ? l.custTabLedgerShort : l.custTabLedger,
              tooltip: shortTabs ? l.custTabLedger : null,
            ),
            CrmTab(
              _DetailTab.favorites,
              shortTabs ? l.custTabFavShort : l.custTabFav,
              tooltip: shortTabs ? l.custTabFav : null,
            ),
          ],
          selected: _tab,
          onSelected: (t) => setState(() => _tab = t),
        );

        final Widget tabBody = switch (_tab) {
          _DetailTab.sales => _SalesHistory(customerId: c.id, compact: shortTabs),
          _DetailTab.ledger => _LedgerHistory(customer: c, overdue: overdue, compact: box.maxWidth < 720),
          _DetailTab.favorites => _Favorites(customerId: c.id),
        };

        return ListView(
          padding: widget.padding ?? const EdgeInsets.all(DdSpace.s16),
          children: [
            if (shortTabs)
              _PhoneHeader(customer: c)
            else
              _Header(
                customer: c,
                actions: _desktopActions(
                  c,
                  canEdit: canEdit,
                  canPay: canPay,
                  canBonus: canBonus,
                  pay: pay,
                  edit: edit,
                  remind: remind,
                  bonus: bonus,
                ),
                actionsBelow: box.maxWidth < 760,
              ),
            const SizedBox(height: DdSpace.s16),
            if (shortTabs) ...[
              _PhoneActions(
                primary: c.debtBalance > 0
                    ? _perm(
                        canPay,
                        l.custNoPayPerm,
                        FilledButton.icon(
                          onPressed: canPay ? pay : null,
                          icon: const DdIcon(DdIcons.banknote),
                          label: Text(l.custAcceptDebtPayment),
                        ),
                      )
                    : null,
                actions: [
                  (DdIcons.pencil, l.commonEdit, canEdit ? edit : null, canEdit ? null : l.custNoEditPerm),
                  if (c.debtBalance > 0) (DdIcons.send, l.custRemind, remind, null),
                  (DdIcons.coins, l.commonBonuses, canBonus ? bonus : null, canBonus ? null : l.custNeedPromoPerm),
                ],
              ),
              const SizedBox(height: DdSpace.s16),
            ],
            if (overdue > 0) ...[
              DdBanner(
                variant: DdBannerVariant.danger,
                message: l.custOverdue(Money.format(overdue)),
                // the phone already shows «Напомнить» in its action tiles
                actions: shortTabs ? const [] : [DdBannerAction(label: l.custRemind, onPressed: remind)],
              ),
              const SizedBox(height: DdSpace.s16),
            ],
            kpis,
            const SizedBox(height: DdSpace.s24),
            tabs,
            const SizedBox(height: DdSpace.s16),
            if (split)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 7, child: tabBody),
                  const SizedBox(width: DdSpace.s16),
                  Expanded(
                    flex: 4,
                    child: _SideCards(
                      customer: c,
                      overdue: overdue,
                      onPay: c.debtBalance > 0 && canPay ? pay : null,
                      onRemind: c.debtBalance > 0 ? remind : null,
                      onBonus: canBonus ? bonus : null,
                    ),
                  ),
                ],
              )
            else
              tabBody,
          ],
        );
      },
    );
  }

  /// Edit, «⋯» (remind, bonuses, delete), primary «Принять оплату долга».
  List<Widget> _desktopActions(
    Customer c, {
    required bool canEdit,
    required bool canPay,
    required bool canBonus,
    required VoidCallback pay,
    required VoidCallback edit,
    required VoidCallback remind,
    required VoidCallback bonus,
  }) {
    final l = context.l10n;
    return [
      _perm(
        canEdit,
        l.custNoEditPerm,
        OutlinedButton.icon(
          onPressed: canEdit ? edit : null,
          icon: const DdIcon(DdIcons.pencil),
          label: Text(l.commonEdit),
        ),
      ),
      CrmMoreMenu<String>(
        small: false,
        tooltip: l.commonMore,
        onSelected: (v) => switch (v) {
          'remind' => remind(),
          'bonus' => bonus(),
          'delete' => _delete(c),
          _ => null,
        },
        itemBuilder: (_) => [
          if (c.debtBalance > 0)
            PopupMenuItem(
              value: 'remind',
              child: CrmMenuEntry(icon: DdIcons.send, label: l.custReminder),
            ),
          PopupMenuItem(
            value: 'bonus',
            enabled: canBonus,
            child: Tooltip(
              message: canBonus ? '' : l.custNeedPromoPerm,
              child: CrmMenuEntry(icon: DdIcons.coins, label: l.commonBonuses),
            ),
          ),
          // Destructive action lives in the overflow menu, after a divider.
          if (canEdit) ...[
            const PopupMenuDivider(),
            PopupMenuItem(
              value: 'delete',
              child: CrmMenuEntry(icon: DdIcons.trash, label: l.custDelete, danger: true),
            ),
          ],
        ],
      ),
      if (c.debtBalance > 0)
        _perm(
          canPay,
          l.custNoPayPerm,
          FilledButton.icon(
            onPressed: canPay ? pay : null,
            icon: const DdIcon(DdIcons.banknote),
            label: Text(l.custAcceptDebtPayment),
          ),
        ),
    ];
  }

  Widget _perm(bool allowed, String reason, Widget child) => allowed ? child : Tooltip(message: reason, child: child);
}

String _birthdayText(Customer c, AppLocalizations l) {
  final bday = daysUntilBirthday(c.birthday, DateTime.now());
  return '${formatDate(c.birthday!)}${bday == 0
      ? ' · ${l.custBdayToday}'
      : bday != null && bday < 7
      ? ' · ${l.custBdayIn('$bday')}'
      : ''}';
}

Future<void> _copy(BuildContext context, String text) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (context.mounted) showSuccess(context, context.l10n.custCopied(text));
}

/// Discount and tags as badges (`crm-tag`).
List<Widget> _badges(Customer c, AppLocalizations l) => [
  if (c.discountPercent > 0) DdBadge(label: l.custDiscountChip(formatPercent(c.discountPercent)), tone: DdTone.info),
  for (final tag in parseTags(c.tags)) DdBadge(label: tag),
];

/// CRM-02 record header: avatar xl, name + badges, facts with copy buttons,
/// note; actions on the right (or below in narrow panes).
class _Header extends StatelessWidget {
  const _Header({required this.customer, required this.actions, required this.actionsBelow});
  final Customer customer;
  final List<Widget> actions;
  final bool actionsBelow;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final col = dd.colors;
    final l = context.l10n;
    final c = customer;
    final actionBar = Wrap(
      spacing: DdSpace.s8,
      runSpacing: DdSpace.s8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: actions,
    );
    final main = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: DdSpace.s12,
          runSpacing: DdSpace.s6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SelectableText(c.name, style: dd.type.heading1.copyWith(color: col.textPrimary)),
            ..._badges(c, l),
          ],
        ),
        const SizedBox(height: DdSpace.s8),
        Wrap(
          spacing: DdSpace.s20,
          runSpacing: DdSpace.s4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (c.phone != null) _Fact(icon: DdIcons.phone, text: c.phone!, copy: true),
            if (c.email != null) _Fact(icon: DdIcons.mail, text: c.email!, copy: true),
            if (c.cardNumber != null) _Fact(icon: DdIcons.card, text: c.cardNumber!, copy: true, mono: true),
            if (c.birthday != null) _Fact(icon: DdIcons.cake, text: _birthdayText(c, l)),
          ],
        ),
        if (c.note != null) ...[
          const SizedBox(height: DdSpace.s8),
          Text(c.note!, style: dd.type.body.copyWith(color: col.textSecondary)),
        ],
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CrmAvatar(initials: initials(c.name), size: DdSizesTokens.avatarXl),
            const SizedBox(width: DdSpace.s20),
            Expanded(child: main),
            if (!actionsBelow) ...[const SizedBox(width: DdSpace.s16), actionBar],
          ],
        ),
        if (actionsBelow) ...[const SizedBox(height: DdSpace.s16), actionBar],
      ],
    );
  }
}

/// `crm-fact`: 16px icon, text, 20px copy button.
class _Fact extends StatelessWidget {
  const _Fact({required this.icon, required this.text, this.copy = false, this.mono = false});
  final DdIconData icon;
  final String text;
  final bool copy;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final col = dd.colors;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        DdIcon(icon, size: DdSizesTokens.iconSm, color: col.textTertiary),
        const SizedBox(width: DdSpace.s6),
        Text(
          text,
          style: (mono ? dd.type.mono : dd.type.bodySm.copyWith(fontFeatures: crmTabular)).copyWith(
            color: col.textSecondary,
          ),
        ),
        if (copy) ...[
          const SizedBox(width: DdSpace.s2),
          IconButton(
            tooltip: context.l10n.custCopy,
            onPressed: () => _copy(context, text),
            iconSize: DdSizesTokens.iconXs,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 20, height: 20),
            style: IconButton.styleFrom(
              minimumSize: const Size.square(20),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: const RoundedRectangleBorder(borderRadius: DdRadius.borderXs),
            ),
            icon: DdIcon(DdIcons.copy, size: DdSizesTokens.iconXs, color: col.textTertiary),
          ),
        ],
      ],
    );
  }
}

/// CRM-02-phone header: avatar, name, badges, contacts as a list card.
class _PhoneHeader extends StatelessWidget {
  const _PhoneHeader({required this.customer});
  final Customer customer;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final col = dd.colors;
    final l = context.l10n;
    final c = customer;
    final badges = _badges(c, l);
    final contacts = <(DdIconData, String, String, bool, bool)>[
      if (c.phone != null) (DdIcons.phone, c.phone!, l.commonPhone, true, false),
      if (c.email != null) (DdIcons.mail, c.email!, 'Email', true, false),
      if (c.cardNumber != null) (DdIcons.card, c.cardNumber!, l.custCardNumber, true, true),
      if (c.birthday != null) (DdIcons.cake, _birthdayText(c, l), l.custBirthday, false, false),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            CrmAvatar(initials: initials(c.name), size: DdSizesTokens.avatarXl),
            const SizedBox(width: DdSpace.s12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SelectableText(c.name, style: dd.type.heading2.copyWith(color: col.textPrimary)),
                  if (badges.isNotEmpty) ...[
                    const SizedBox(height: DdSpace.s4),
                    Wrap(spacing: DdSpace.s6, runSpacing: DdSpace.s4, children: badges),
                  ],
                ],
              ),
            ),
          ],
        ),
        if (contacts.isNotEmpty) ...[
          const SizedBox(height: DdSpace.s16),
          CrmListCard(
            child: Column(
              children: [
                for (var i = 0; i < contacts.length; i++)
                  CrmRow(
                    minHeight: DdSizesTokens.rowComfortable,
                    divider: i < contacts.length - 1,
                    padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s8),
                    leading: DdIcon(contacts[i].$1, size: DdSizesTokens.iconMd, color: col.textTertiary),
                    title: Text(
                      contacts[i].$2,
                      style: contacts[i].$5 ? dd.type.mono : TextStyle(fontFeatures: crmTabular),
                    ),
                    meta: [contacts[i].$3],
                    trailing: contacts[i].$4
                        ? Tooltip(
                            message: l.custCopy,
                            child: DdIcon(DdIcons.copy, size: DdSizesTokens.iconSm, color: col.textTertiary),
                          )
                        : null,
                    onTap: contacts[i].$4 ? () => _copy(context, contacts[i].$2) : null,
                  ),
              ],
            ),
          ),
        ],
        if (c.note != null) ...[
          const SizedBox(height: DdSpace.s12),
          Text(c.note!, style: dd.type.body.copyWith(color: col.textSecondary)),
        ],
      ],
    );
  }
}

/// Phone action bar: the primary action full width, everyday actions as
/// equal-width icon tiles in one row (thumb-sized, no ragged wrapping).
class _PhoneActions extends StatelessWidget {
  const _PhoneActions({required this.primary, required this.actions});
  final Widget? primary;
  final List<(DdIconData, String, VoidCallback?, String?)> actions;

  @override
  Widget build(BuildContext context) {
    final t = context.dd.type;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (primary != null) ...[
          SizedBox(height: DdSizesTokens.controlLg, child: primary),
          const SizedBox(height: DdSpace.s8),
        ],
        Row(
          children: [
            for (var i = 0; i < actions.length; i++) ...[
              if (i > 0) const SizedBox(width: DdSpace.s8),
              Expanded(
                child: Tooltip(
                  message: actions[i].$4 ?? actions[i].$2,
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 60),
                      padding: const EdgeInsets.symmetric(horizontal: DdSpace.s4, vertical: DdSpace.s8),
                    ),
                    onPressed: actions[i].$3,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        DdIcon(actions[i].$1, size: DdSizesTokens.iconMd),
                        const SizedBox(height: DdSpace.s4),
                        Text(actions[i].$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.caption),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

/// Right column of a wide card (CRM-02/03 `crm-split`): debt and bonus
/// summaries. No «Принять оплату» text button here: the pay dialog has a
/// button with the same label.
class _SideCards extends StatelessWidget {
  const _SideCards({required this.customer, required this.overdue, this.onPay, this.onRemind, this.onBonus});
  final Customer customer;
  final int overdue;
  final VoidCallback? onPay;
  final VoidCallback? onRemind;
  final VoidCallback? onBonus;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final col = dd.colors;
    final l = context.l10n;
    final c = customer;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (c.debtBalance > 0) ...[
          DdCard(
            title: l.commonDebt,
            trailing: overdue > 0 ? DdStatusPill(label: l.custTileOverdueChip, tone: DdTone.danger) : null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  Money.format(c.debtBalance),
                  style: dd.type.heading1.copyWith(color: col.dangerText, fontFeatures: crmTabular),
                ),
                if (c.debtLimit > 0) ...[
                  const SizedBox(height: DdSpace.s8),
                  CrmBar(value: c.debtBalance / c.debtLimit, height: 8, color: col.danger),
                  const SizedBox(height: DdSpace.s4),
                  Text(
                    l.custLimit(Money.format(c.debtLimit)),
                    style: dd.type.caption.copyWith(color: col.textTertiary, fontWeight: FontWeight.w400),
                  ),
                ],
                if (overdue > 0) ...[
                  const SizedBox(height: DdSpace.s8),
                  CrmKv(label: l.custSegOverdue, value: Money.format(overdue), valueColor: col.dangerText),
                ],
                const SizedBox(height: DdSpace.s12),
                Row(
                  children: [
                    if (onPay != null)
                      DdIconButton(
                        icon: Icons.payments_outlined, // lucide: banknote
                        tooltip: l.custAcceptDebtPayment,
                        outline: true,
                        size: DdIconButtonSize.sm,
                        onPressed: onPay,
                      ),
                    if (onRemind != null) ...[
                      const SizedBox(width: DdSpace.s8),
                      DdIconButton(
                        icon: Icons.send_outlined, // lucide: send
                        tooltip: l.custReminder,
                        size: DdIconButtonSize.sm,
                        onPressed: onRemind,
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: DdSpace.s16),
        ],
        DdCard(
          title: l.commonBonuses,
          trailing: onBonus == null
              ? null
              : DdIconButton(
                  icon: Icons.edit_outlined, // lucide: pencil
                  tooltip: l.custLedgerBonusAdjust,
                  size: DdIconButtonSize.sm,
                  onPressed: onBonus,
                ),
          child: Text(
            Money.format(c.bonusBalance),
            style: dd.type.heading1.copyWith(color: col.textPrimary, fontFeatures: crmTabular),
          ),
        ),
      ],
    );
  }
}

String _ago(DateTime d, AppLocalizations l) {
  final days = DateTime.now().difference(d).inDays;
  if (days <= 0) return l.custAgoToday;
  if (days == 1) return l.custAgoYesterday;
  return l.custAgoDays('$days');
}

// ------------------------------------------------------------------ history

/// CRM-03: receipts with expandable lines.
class _SalesHistory extends ConsumerWidget {
  const _SalesHistory({required this.customerId, required this.compact});
  final String customerId;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    return AsyncView<List<Sale>>(
      value: ref.watch(customerSalesProvider(customerId)),
      data: (sales) {
        if (sales.isEmpty) {
          return CrmListCard(
            child: CrmEmpty(icon: DdIcons.receiptText, title: l.custSalesEmptyTitle, message: l.custSalesEmptyMessage),
          );
        }
        final cols = [
          const CrmCol('', width: 52),
          CrmCol(l.commonReceipt, flex: 3),
          CrmCol(l.commonAmount, flex: 2, numeric: true),
          CrmCol(l.commonBonuses, flex: 2, numeric: true),
          CrmCol(l.commonStatus, flex: 2),
        ];
        return CrmListCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!compact) CrmTableHead(cols: cols),
              for (final s in sales) _SaleTile(sale: s, cols: compact ? null : cols, last: s == sales.last),
            ],
          ),
        );
      },
    );
  }
}

class _SaleTile extends StatefulWidget {
  const _SaleTile({required this.sale, required this.cols, required this.last});
  final Sale sale;

  /// Table columns; null = phone list row.
  final List<CrmCol>? cols;
  final bool last;

  @override
  State<_SaleTile> createState() => _SaleTileState();
}

class _SaleTileState extends State<_SaleTile> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final col = dd.colors;
    final s = widget.sale;
    final l = context.l10n;
    final voided = s.status == 'voided';
    final pill = DdStatusPill(
      label: saleStatusLabel(s.status, l),
      tone: saleStatusTone(s.status),
      icon: saleStatusMark(s.status),
    );
    final receipt = l.custReceiptNo(docNo(s.number, s.deviceCode));
    final sub = [
      if (s.discountTotal > 0) l.custDiscountLower(Money.format(s.discountTotal)),
      if (s.refundedTotal > 0) l.custReturnLower(Money.format(s.refundedTotal)),
    ].join(' · ');
    final totalStyle = TextStyle(
      decoration: voided ? TextDecoration.lineThrough : null,
      color: voided ? col.textTertiary : null,
    );
    void toggle() => setState(() => _open = !_open);
    final chevron = DdIcon(
      _open ? DdIcons.chevronDown : DdIcons.chevronRight,
      size: DdSizesTokens.iconMd,
      color: col.textTertiary,
    );

    final Widget row;
    final cols = widget.cols;
    if (cols != null) {
      row = CrmTableRow(
        cols: cols,
        onTap: toggle,
        divider: !widget.last || _open,
        cells: [
          chevron,
          CrmCellText(
            receipt,
            sub: formatDateTime(s.createdAt),
            style: dd.type.mono.copyWith(color: col.primaryText),
          ),
          CrmCellText(Money.format(s.total), numeric: true, strong: true, sub: sub, style: totalStyle),
          s.bonusEarned > 0
              ? CrmCellText('+${Money.format(s.bonusEarned)}', numeric: true, style: TextStyle(color: col.successText))
              : const CrmDash(),
          pill,
        ],
      );
    } else {
      row = CrmRow(
        onTap: toggle,
        divider: !widget.last || _open,
        leading: chevron,
        title: Text(
          receipt,
          style: dd.type.mono.copyWith(color: col.textPrimary, fontWeight: FontWeight.w500),
        ),
        meta: [formatDateTime(s.createdAt), sub],
        trailing: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(Money.format(s.total), style: dd.type.numericStrong.merge(totalStyle)),
            const SizedBox(height: DdSpace.s4),
            pill,
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row,
        if (_open)
          Container(
            decoration: BoxDecoration(
              color: col.surface2,
              border: widget.last ? null : Border(bottom: BorderSide(color: col.borderSubtle)),
            ),
            padding: EdgeInsets.fromLTRB(cols != null ? 68 : DdSpace.s16, DdSpace.s8, DdSpace.s16, DdSpace.s12),
            child: _SaleLines(sale: s),
          ),
      ],
    );
  }
}

/// Lines of an expanded receipt (`crm-expand`), loaded lazily.
class _SaleLines extends ConsumerWidget {
  const _SaleLines({required this.sale});
  final Sale sale;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dd = context.dd;
    final col = dd.colors;
    final l = context.l10n;
    final s = sale;
    final items = ref.watch(saleItemsProvider(s.id));
    return items.when(
      loading: () => const Padding(
        padding: EdgeInsets.symmetric(vertical: DdSpace.s12),
        child: LinearProgressIndicator(minHeight: 2),
      ),
      error: (e, _) => Text(errorText(e), style: dd.type.bodySm.copyWith(color: col.dangerText)),
      data: (list) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final i in list)
            Container(
              padding: const EdgeInsets.symmetric(vertical: DdSpace.s6),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: col.borderSubtle)),
              ),
              // Name and "qty × price" stacked so long names are not
              // squeezed to a few pixels on phones.
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(i.productName, style: dd.type.bodySm.copyWith(color: col.textPrimary)),
                        Text(
                          [
                            '${Qty.format(i.qty)} × ${Money.format(i.unitPrice)}',
                            if (i.discount > 0) '−${Money.format(i.discount)}',
                            if (i.returnedQty > 0) l.custReturnedQty(Qty.format(i.returnedQty)),
                          ].join(' · '),
                          style: dd.type.caption.copyWith(
                            color: i.returnedQty > 0 ? col.warningText : col.textTertiary,
                            fontWeight: FontWeight.w400,
                            fontFeatures: crmTabular,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: DdSpace.s12),
                  Text(Money.format(i.total), style: dd.type.numericStrong.copyWith(color: col.textPrimary)),
                ],
              ),
            ),
          if (s.bonusEarned > 0)
            Padding(
              padding: const EdgeInsets.only(top: DdSpace.s8),
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: Text(
                  l.custBonusEarned(Money.format(s.bonusEarned)),
                  style: dd.type.caption.copyWith(color: col.successText),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// CRM-04: debt and bonus balances, then the ledger operations.
class _LedgerHistory extends ConsumerWidget {
  const _LedgerHistory({required this.customer, required this.overdue, required this.compact});
  final Customer customer;
  final int overdue;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = DateTime.now();
    final l = context.l10n;
    final dd = context.dd;
    final col = dd.colors;
    final c = customer;
    Widget balance(DdIconData icon, String label, String value, {Color? color, String? hint}) => Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s12),
        decoration: BoxDecoration(
          color: col.surface,
          borderRadius: DdRadius.borderLg,
          border: Border.all(color: col.borderDefault),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CrmIconText(icon: icon, text: label, iconSize: DdSizesTokens.iconSm, style: dd.type.label),
            const SizedBox(height: DdSpace.s4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text(value, style: dd.type.kpiSm.copyWith(color: color ?? col.textPrimary)),
            ),
            if (hint != null) Text(hint, style: dd.type.caption.copyWith(color: col.dangerText)),
          ],
        ),
      ),
    );
    final balances = IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          balance(
            DdIcons.notebook,
            l.commonDebt,
            Money.format(c.debtBalance),
            color: c.debtBalance > 0 ? col.dangerText : null,
            hint: overdue > 0 ? l.custOverdue(Money.format(overdue)) : null,
          ),
          const SizedBox(width: DdSpace.s12),
          balance(DdIcons.coins, l.commonBonuses, Money.format(c.bonusBalance)),
        ],
      ),
    );

    return AsyncView<List<LedgerEntry>>(
      value: ref.watch(customerLedgerProvider(c.id)),
      data: (list) {
        final Widget table;
        if (list.isEmpty) {
          table = CrmListCard(
            child: CrmEmpty(icon: DdIcons.history, title: l.custLedgerEmpty),
          );
        } else if (compact) {
          table = CrmListCard(
            child: Column(
              children: [
                for (final e in list)
                  CrmRow(
                    divider: e != list.last,
                    leading: CrmIconTile(
                      icon: isDebtKind(e.kind) ? DdIcons.notebook : DdIcons.coins,
                      tone: isDebtKind(e.kind) ? DdTone.danger : DdTone.success,
                      size: DdSizesTokens.avatarMd,
                      round: true,
                    ),
                    title: Text(ledgerKindLabel(e.kind, l)),
                    meta: [
                      [
                        formatDateTime(e.createdAt),
                        if (e.paymentMethod != null) paymentMethodLabel(e.paymentMethod!, l),
                        if (e.dueDate != null) l.custDueUntil(formatDate(e.dueDate!)),
                        if (e.note != null) e.note!,
                      ].join(' · '),
                    ],
                    trailing: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(_amount(e), style: dd.type.numericStrong.copyWith(color: _amountColor(col, e))),
                        Text(
                          l.custBalanceAfter(Money.format(e.balanceAfter)),
                          style: dd.type.caption.copyWith(color: col.textTertiary, fontFeatures: crmTabular),
                        ),
                        if (_duePassed(e, now))
                          Text(l.custDuePassed, style: dd.type.caption.copyWith(color: col.dangerText)),
                      ],
                    ),
                  ),
              ],
            ),
          );
        } else {
          final cols = [
            CrmCol(l.commonDate, flex: 3),
            CrmCol(l.custColOperation, flex: 3),
            const CrmCol('', flex: 2),
            CrmCol(l.custColMethodDue, flex: 4),
            CrmCol(l.commonAmount, flex: 3, numeric: true),
            CrmCol(l.custColBalanceAfter, flex: 3, numeric: true),
          ];
          table = CrmListCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                CrmTableHead(cols: cols),
                for (final e in list)
                  CrmTableRow(
                    cols: cols,
                    divider: e != list.last,
                    minHeight: DdSizesTokens.rowCompact,
                    cells: [
                      Text(
                        formatDateTime(e.createdAt),
                        maxLines: 1,
                        style: dd.type.bodySm.copyWith(color: col.textSecondary, fontFeatures: crmTabular),
                      ),
                      Text(ledgerKindLabel(e.kind, l), maxLines: 2, overflow: TextOverflow.ellipsis),
                      _Account(debt: isDebtKind(e.kind)),
                      Text.rich(
                        TextSpan(
                          text: [
                            if (e.paymentMethod != null) paymentMethodLabel(e.paymentMethod!, l),
                            if (e.dueDate != null) l.custDueUntil(formatDate(e.dueDate!)),
                            if (e.note != null) e.note!,
                          ].join(' · '),
                          children: [
                            if (_duePassed(e, now))
                              TextSpan(
                                text: ' · ${l.custDuePassed}',
                                style: TextStyle(color: col.dangerText),
                              ),
                          ],
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: dd.type.bodySm.copyWith(color: col.textSecondary),
                      ),
                      Text(_amount(e), style: dd.type.numericStrong.copyWith(color: _amountColor(col, e))),
                      Text(Money.format(e.balanceAfter), style: dd.type.numeric.copyWith(color: col.textPrimary)),
                    ],
                  ),
              ],
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            balances,
            const SizedBox(height: DdSpace.s16),
            table,
          ],
        );
      },
    );
  }

  static bool _duePassed(LedgerEntry e, DateTime now) =>
      e.kind == 'debt_sale' && e.dueDate != null && e.dueDate!.isBefore(now);

  static String _amount(LedgerEntry e) => e.amount > 0 ? '+${Money.format(e.amount)}' : '−${Money.format(-e.amount)}';

  static Color _amountColor(DdColors c, LedgerEntry e) {
    if (isDebtKind(e.kind)) return e.amount > 0 ? c.dangerText : c.successText;
    return e.amount > 0 ? c.successText : c.warningText;
  }
}

/// `crm-acc`: account dot + name (debt / bonuses).
class _Account extends StatelessWidget {
  const _Account({required this.debt});
  final bool debt;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final col = dd.colors;
    final chart = col.chart;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: debt ? chart[2 % chart.length] : chart[0], shape: BoxShape.circle),
        ),
        const SizedBox(width: DdSpace.s6),
        Flexible(
          child: Text(
            debt ? context.l10n.commonDebt : context.l10n.commonBonuses,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: dd.type.bodySm.copyWith(color: col.textSecondary),
          ),
        ),
      ],
    );
  }
}

/// «Любимые товары» (`crm-fav`): rank, name with share bar, total.
class _Favorites extends ConsumerWidget {
  const _Favorites({required this.customerId});
  final String customerId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dd = context.dd;
    final col = dd.colors;
    return AsyncView<List<FavoriteProduct>>(
      value: ref.watch(favoriteProductsProvider(customerId)),
      data: (list) {
        if (list.isEmpty) {
          return CrmListCard(
            child: CrmEmpty(icon: DdIcons.star, title: context.l10n.custFavEmpty),
          );
        }
        final maxQ = list.first.qty;
        return CrmListCard(
          child: Column(
            children: [
              for (var i = 0; i < list.length; i++)
                CrmRow(
                  divider: i < list.length - 1,
                  minHeight: DdSizesTokens.rowComfortable,
                  padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s8),
                  leading: Container(
                    width: 24,
                    height: 24,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: col.surface2, borderRadius: DdRadius.borderSm),
                    child: Text(
                      '${i + 1}',
                      style: dd.type.caption.copyWith(
                        color: col.textSecondary,
                        fontWeight: FontWeight.w600,
                        fontFeatures: crmTabular,
                      ),
                    ),
                  ),
                  title: Text(
                    list[i].name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: dd.type.body.copyWith(color: col.textPrimary),
                  ),
                  metaWidget: CrmBar(value: maxQ <= 0 ? 0 : list[i].qty / maxQ, color: col.chart[0]),
                  trailing: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(Money.format(list[i].total), style: dd.type.numericStrong.copyWith(color: col.textPrimary)),
                      Text(
                        context.l10n.custBought(Qty.format(list[i].qty)),
                        style: dd.type.caption.copyWith(color: col.textTertiary, fontWeight: FontWeight.w400),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
