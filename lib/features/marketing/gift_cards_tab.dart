import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database.dart';
import '../../core/design/design.dart';
import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../customers/crm_ui.dart';
import 'gift_card_detail.dart';
import 'gift_card_pdf.dart';
import 'gift_sale_dialog.dart';
import 'gift_sales_list.dart';
import 'marketing_repo.dart';
import 'marketing_screen.dart' show MktTabToolbar;

export 'gift_card_pdf.dart';

/// Tone of a gift card status pill (LOY-07).
DdTone giftStatusTone(GiftStatus s) => switch (s) {
  GiftStatus.active => DdTone.success,
  GiftStatus.used => DdTone.neutral,
  GiftStatus.expired => DdTone.warning,
  GiftStatus.blocked => DdTone.danger,
};

/// Mark of a gift card status pill; null = dot.
IconData? giftStatusMark(GiftStatus s) => switch (s) {
  GiftStatus.expired => Icons.hourglass_empty, // lucide: hourglass
  GiftStatus.blocked => Icons.lock_outline, // lucide: lock
  _ => null,
};

Widget giftStatusPill(GiftStatus s, AppLocalizations l) =>
    DdStatusPill(label: s.labelIn(l), tone: giftStatusTone(s), icon: giftStatusMark(s));

/// LOY-07 / LOY-08: certificates and their sale documents.
class GiftCardsTab extends ConsumerStatefulWidget {
  const GiftCardsTab({super.key});
  @override
  ConsumerState<GiftCardsTab> createState() => _GiftCardsTabState();
}

class _GiftCardsTabState extends ConsumerState<GiftCardsTab> {
  GiftStatus? _filter;
  String _search = '';

  bool _salesView = false;

  /// «Выпустить» = the shared «Продажа сертификата» flow (also on the POS).
  Future<void> _issue() => sellGiftCard(context, ref);

  Future<void> _print(GiftCard g) async {
    final store = ref.read(settingProvider('store_name')) ?? 'DreamPOS';
    await runGuarded(context, () => printGiftCard(g, store: store));
  }

  Future<void> _toggleBlock(GiftCard g, bool block) async {
    final userId = ref.read(sessionProvider)!.user.id;
    if (block) {
      final reason = await promptText(
        context,
        title: context.l10n.mktBlockTitle(g.code),
        label: context.l10n.commonReason,
      );
      if (reason == null || !mounted) return;
      await runGuarded(
        context,
        () => ref.read(marketingRepoProvider).setGiftBlocked(g, true, userId: userId, reason: reason),
        success: context.l10n.mktGiftBlockedMsg,
      );
    } else {
      await runGuarded(
        context,
        () => ref.read(marketingRepoProvider).setGiftBlocked(g, false, userId: userId),
        success: context.l10n.mktGiftUnblockedMsg,
      );
    }
  }

  void _onAction(GiftCard g, String v) {
    final l = context.l10n;
    switch (v) {
      case 'details':
        showGiftCardDetail(context, g.id);
      case 'print':
        _print(g);
      case 'copy':
        Clipboard.setData(ClipboardData(text: g.code));
        showSuccess(context, l.mktCodeCopied);
      case 'block':
        _toggleBlock(g, true);
      case 'unblock':
        _toggleBlock(g, false);
    }
  }

  String? _issueBlocked(AppLocalizations l) {
    final session = ref.watch(sessionProvider);
    final shift = ref.watch(currentShiftProvider).value;
    return session == null || !session.can(Perm.sell)
        ? l.mktNoSellRight
        : shift == null
        ? l.errOpenShiftToSellGift
        : null;
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final g = ddPageGutter(context);
    final issueBlocked = _issueBlocked(l);
    return Padding(
      padding: EdgeInsets.fromLTRB(g, DdSpace.s16, g, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MktTabToolbar(
            actions: [
              OutlinedButton.icon(
                onPressed: () => showGiftBalanceDialog(context),
                icon: const DdIcon(DdIcons.scan),
                label: Text(l.mktCheckBalance),
              ),
              Tooltip(
                message: issueBlocked ?? l.mktGiftSaleTooltip,
                child: FilledButton.icon(
                  key: const Key('gift-issue'),
                  onPressed: issueBlocked == null ? _issue : null,
                  icon: const DdIcon(DdIcons.gift),
                  label: Text(l.mktIssue),
                ),
              ),
            ],
          ),
          const SizedBox(height: DdSpace.s12),
          // Plain labels, no counts: the texts stay `find.text` targets.
          CrmTabs<bool>(
            padding: EdgeInsets.zero,
            tabs: [CrmTab(false, l.mktTabGiftCards), CrmTab(true, l.mktGiftSalesSegment)],
            selected: _salesView,
            onSelected: (v) => setState(() => _salesView = v),
          ),
          const SizedBox(height: DdSpace.s16),
          Expanded(
            child: _salesView
                ? const Padding(
                    padding: EdgeInsets.only(bottom: DdSpace.s24),
                    child: GiftSalesList(),
                  )
                : _cards(context, issueBlocked),
          ),
        ],
      ),
    );
  }

  Widget _cards(BuildContext context, String? issueBlocked) {
    final async = ref.watch(giftCardsProvider);
    final l = context.l10n;
    final names = ref.watch(customerNamesProvider).value ?? const <String, String>{};
    final now = DateTime.now();
    return AsyncView<List<GiftCard>>(
      value: async,
      onRetry: () => ref.invalidate(giftCardsProvider),
      data: (all) {
        if (all.isEmpty) {
          return SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: DdSpace.s24),
            child: CrmListCard(
              child: CrmEmpty(
                icon: DdIcons.gift,
                title: l.mktGiftsEmptyTitle,
                // a blocked call to action says why right here
                // (a tooltip needs hover / long-press)
                message: issueBlocked ?? l.mktGiftsEmptyMessage,
                actions: [
                  Tooltip(
                    message: issueBlocked ?? l.mktGiftSaleTooltip,
                    child: FilledButton.icon(
                      key: const Key('gift-issue-empty'),
                      onPressed: issueBlocked == null ? _issue : null,
                      icon: const DdIcon(DdIcons.gift),
                      label: Text(l.mktIssueGift),
                    ),
                  ),
                ],
              ),
            ),
          );
        }
        final active = all.where((g) => giftStatusOf(g, now) == GiftStatus.active).toList();
        final expired = all.where((g) => giftStatusOf(g, now) == GiftStatus.expired).length;
        final outstanding = active.fold<int>(0, (s, g) => s + g.balance);
        final q = _search.toUpperCase().replaceAll(RegExp(r'[\s-]'), '');
        final list = all
            .where((g) => _filter == null || giftStatusOf(g, now) == _filter)
            .where(
              (g) =>
                  q.isEmpty ||
                  g.code.contains(q) ||
                  (names[g.customerId] ?? '').toUpperCase().contains(_search.toUpperCase()),
            )
            .toList();

        return LayoutBuilder(
          builder: (context, box) {
            final narrow = box.maxWidth < 600;
            final table = box.maxWidth >= 900;
            // short viewports (tablet landscape, phones): the KPIs and filters
            // would leave the list a sliver, so the whole tab scrolls instead
            final scrollPage = !table && box.maxHeight < 640;
            final c = context.dd.colors;
            final kpis = narrow
                // Phones: two cells side by side, short labels.
                ? CrmKpiStrip(
                    columns: 2,
                    dense: true,
                    cells: [
                      CrmKpi(label: l.mktStatActiveShort, value: '${active.length}', hint: l.mktStatActiveHint),
                      CrmKpi(
                        label: l.mktStatOutstandingShort,
                        value: Money.format(outstanding),
                        hint: l.mktStatOutstandingHintShort,
                      ),
                    ],
                  )
                : Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final (i, card) in [
                          DdStatCard(
                            label: l.mktStatActive,
                            value: '${active.length}',
                            icon: Icons.card_giftcard, // lucide: gift
                            tone: DdTone.success,
                          ),
                          DdStatCard(
                            label: l.mktStatOutstanding,
                            value: Money.format(outstanding),
                            comparison: l.mktStatOutstandingHint,
                            icon: Icons.account_balance_wallet_outlined, // lucide: wallet
                            tone: DdTone.warning,
                          ),
                          if (expired > 0)
                            DdStatCard(
                              label: GiftStatus.expired.labelIn(l),
                              value: '$expired',
                              icon: Icons.hourglass_empty, // lucide: hourglass
                            ),
                        ].indexed) ...[
                          if (i > 0) const SizedBox(width: DdSpace.s16),
                          Flexible(
                            child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 300), child: card),
                          ),
                        ],
                      ],
                    ),
                  );
            final chips = [
              ChoiceChip(
                label: Text(l.mktChipAll('${all.length}')),
                selected: _filter == null,
                onSelected: (_) => setState(() => _filter = null),
              ),
              for (final s in GiftStatus.values)
                ChoiceChip(
                  label: Text('${s.labelIn(l)} ${all.where((g) => giftStatusOf(g, now) == s).length}'),
                  selected: _filter == s,
                  onSelected: (_) => setState(() => _filter = s),
                ),
            ];
            final search = SearchField(dense: true, hint: l.mktGiftSearchHint, onChanged: (v) => setState(() => _search = v));

            String? customer(GiftCard g) => g.customerId == null ? null : names[g.customerId] ?? l.mktCustomerLower;

            final Widget body;
            if (list.isEmpty) {
              final empty = CrmEmpty(left: true, icon: DdIcons.search, title: l.commonNothingFound);
              body = scrollPage ? empty : SingleChildScrollView(child: empty);
            } else if (table) {
              final cols = [
                CrmCol(l.mktColCode, flex: 3),
                CrmCol(l.mktColFaceValue, flex: 2, numeric: true),
                CrmCol(l.mktColBalance, flex: 3, numeric: true),
                CrmCol(l.commonStatus, flex: 2),
                CrmCol(l.mktColIssued, flex: 2),
                CrmCol(l.mktColValidUntil, flex: 2),
                CrmCol(l.commonCustomer, flex: 3),
                const CrmCol('', width: 56),
              ];
              body = Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  CrmTableHead(cols: cols),
                  Expanded(
                    child: ListView.builder(
                      itemCount: list.length,
                      itemBuilder: (_, i) {
                        final g = list[i];
                        final st = giftStatusOf(g, now);
                        final muted = st != GiftStatus.active;
                        final name = customer(g);
                        return CrmTableRow(
                          cols: cols,
                          divider: i < list.length - 1,
                          onTap: () => showGiftCardDetail(context, g.id),
                          cells: [
                            Text(
                              g.code,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.dd.type.mono.copyWith(color: c.textPrimary, fontWeight: FontWeight.w500),
                            ),
                            CrmCellText(Money.format(g.initialAmount), numeric: true),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                CrmBar(
                                  width: 64,
                                  value: g.initialAmount <= 0 ? 0 : g.balance / g.initialAmount,
                                  color: muted ? c.textTertiary : c.successText,
                                ),
                                const SizedBox(width: DdSpace.s8),
                                Flexible(
                                  child: CrmCellText(
                                    Money.format(g.balance),
                                    numeric: true,
                                    strong: true,
                                    style: muted ? TextStyle(color: c.textTertiary) : null,
                                  ),
                                ),
                              ],
                            ),
                            giftStatusPill(st, l),
                            CrmCellText(formatDate(g.createdAt)),
                            CrmCellText(g.expiresAt == null ? l.mktNoExpiryLower : formatDate(g.expiresAt!)),
                            name == null ? const CrmDash() : CrmCellText(name),
                            _GiftMenu(card: g, onAction: (v) => _onAction(g, v)),
                          ],
                        );
                      },
                    ),
                  ),
                ],
              );
            } else {
              Widget row(int i) {
                final g = list[i];
                return _GiftRow(
                  card: g,
                  status: giftStatusOf(g, now),
                  customerName: customer(g),
                  last: i == list.length - 1,
                  onTap: () => showGiftCardDetail(context, g.id),
                  onAction: (v) => _onAction(g, v),
                );
              }

              body = scrollPage
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [for (var i = 0; i < list.length; i++) row(i)],
                    )
                  : ListView.builder(itemCount: list.length, itemBuilder: (_, i) => row(i));
            }

            final filters = <Widget>[
              if (narrow)
                Padding(
                  padding: const EdgeInsets.fromLTRB(DdSpace.s12, DdSpace.s12, DdSpace.s12, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      search,
                      CrmChipRail(padding: EdgeInsets.zero, children: chips),
                    ],
                  ),
                )
              else
                CrmFilterBar(
                  children: [
                    CrmSearchSlot(child: search),
                    ...chips,
                  ],
                ),
            ];
            if (scrollPage) {
              return SingleChildScrollView(
                padding: const EdgeInsets.only(bottom: DdSpace.s24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    kpis,
                    const SizedBox(height: DdSpace.s16),
                    CrmListCard(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [...filters, body]),
                    ),
                  ],
                ),
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                kpis,
                const SizedBox(height: DdSpace.s16),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: DdSpace.s24),
                    child: CrmListCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ...filters,
                          Expanded(child: body),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

/// Row menu: sale document, blank, copy code, block / unblock.
class _GiftMenu extends StatelessWidget {
  const _GiftMenu({required this.card, required this.onAction});
  final GiftCard card;
  final ValueChanged<String> onAction;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return CrmMoreMenu<String>(
      tooltip: l.commonActions,
      onSelected: onAction,
      itemBuilder: (_) => [
        PopupMenuItem(
          value: 'details',
          child: CrmMenuEntry(icon: DdIcons.receiptText, label: l.mktSaleDocument),
        ),
        PopupMenuItem(
          value: 'print',
          child: CrmMenuEntry(icon: DdIcons.printer, label: l.mktGiftBlank),
        ),
        PopupMenuItem(
          value: 'copy',
          child: CrmMenuEntry(icon: DdIcons.copy, label: l.mktCopyCode),
        ),
        const PopupMenuDivider(),
        if (card.status == 'blocked')
          PopupMenuItem(
            value: 'unblock',
            child: CrmMenuEntry(icon: DdIcons.unlock, label: l.mktUnblock),
          )
        else
          PopupMenuItem(
            value: 'block',
            child: CrmMenuEntry(icon: DdIcons.lock, label: l.mktBlock, danger: true),
          ),
      ],
    );
  }
}

/// One certificate (`dd-list-item`): tinted gift tile, code, status and
/// dates; balance right-aligned.
class _GiftRow extends StatelessWidget {
  const _GiftRow({
    required this.card,
    required this.status,
    required this.customerName,
    required this.onAction,
    required this.onTap,
    required this.last,
  });
  final GiftCard card;
  final VoidCallback onTap;
  final GiftStatus status;
  final String? customerName;
  final ValueChanged<String> onAction;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    final g = card;
    final muted = status != GiftStatus.active;
    return CrmRow(
      onTap: onTap,
      divider: !last,
      padding: const EdgeInsets.fromLTRB(DdSpace.s16, DdSpace.s12, DdSpace.s8, DdSpace.s12),
      leading: CrmIconTile(icon: DdIcons.gift, tone: giftStatusTone(status), size: DdSizesTokens.avatarMd),
      title: Text(
        g.code,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: dd.type.mono.copyWith(color: c.textPrimary, fontWeight: FontWeight.w500),
      ),
      meta: [
        [
          l.mktIssuedOn(formatDate(g.createdAt)),
          g.expiresAt == null ? l.mktNoExpiryLower : l.mktUntil(formatDate(g.expiresAt!)),
          ?customerName,
        ].join(' · '),
      ],
      metaWidget: Align(alignment: AlignmentDirectional.centerStart, child: giftStatusPill(status, l)),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                Money.format(g.balance),
                style: dd.type.numericStrong.copyWith(color: muted ? c.textTertiary : c.textPrimary),
              ),
              Text(
                g.balance != g.initialAmount ? l.mktOfAmount(Money.format(g.initialAmount)) : l.mktFaceValueLower,
                style: dd.type.caption.copyWith(color: c.textTertiary, fontWeight: FontWeight.w400),
              ),
            ],
          ),
          const SizedBox(width: DdSpace.s4),
          _GiftMenu(card: g, onAction: onAction),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ balance

/// LOY-10: check a certificate balance by its code.
Future<void> showGiftBalanceDialog(BuildContext context) => showFormDialog<void>(
  context,
  title: context.l10n.mktGiftBalanceTitle,
  width: DdSizesTokens.dialogMd,
  child: const _BalanceCheck(),
);

class _BalanceCheck extends ConsumerStatefulWidget {
  const _BalanceCheck();
  @override
  ConsumerState<_BalanceCheck> createState() => _BalanceCheckState();
}

class _BalanceCheckState extends ConsumerState<_BalanceCheck> {
  final _code = TextEditingController();
  GiftCard? _card;
  bool _searched = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _find() async {
    final c = await ref.read(marketingRepoProvider).giftByCode(_code.text);
    if (mounted) {
      setState(() {
        _card = c;
        _searched = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    final g = _card;
    final st = g == null ? null : giftStatusOf(g, DateTime.now());
    final soon = g?.expiresAt != null && g!.expiresAt!.difference(DateTime.now()).inDays <= 30;
    return CrmDialogBody(
      children: [
        TextField(
          controller: _code,
          autofocus: true,
          textCapitalization: TextCapitalization.characters,
          style: dd.type.mono.copyWith(color: c.textPrimary, fontWeight: FontWeight.w500),
          decoration: InputDecoration(
            labelText: l.mktCodeEnterOrScan,
            errorText: _searched && g == null ? l.errGiftNotFound : null,
            prefixIcon: const CrmFieldIcon(DdIcons.scan),
            suffixIcon: Padding(
              padding: const EdgeInsetsDirectional.only(end: DdSpace.s6),
              child: TextButton(onPressed: _find, child: Text(l.mktFind)),
            ),
          ),
          onSubmitted: (_) => _find(),
        ),
        if (g != null && st != null)
          // `crm-gccheck`: green for a usable card, red otherwise.
          CrmInset(
            tone: st == GiftStatus.active ? DdTone.success : (st == GiftStatus.used ? null : DdTone.danger),
            radius: DdRadius.borderLg,
            padding: const EdgeInsets.all(DdSpace.s16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    giftStatusPill(st, l),
                    const Spacer(),
                    Text(
                      l.mktFaceValueAmount(Money.format(g.initialAmount)),
                      style: dd.type.caption.copyWith(color: c.textSecondary, fontFeatures: crmTabular),
                    ),
                  ],
                ),
                const SizedBox(height: DdSpace.s6),
                Text(
                  Money.format(g.balance),
                  style: dd.type.display.copyWith(color: c.textPrimary, fontFeatures: crmTabular),
                ),
                const SizedBox(height: DdSpace.s6),
                Text(
                  g.expiresAt == null ? l.mktNoExpiry : l.mktValidUntil(formatDate(g.expiresAt!)),
                  style: dd.type.bodySm.copyWith(color: soon ? c.warningText : c.textSecondary),
                ),
                Text(g.code, style: dd.type.monoSm.copyWith(color: c.textTertiary)),
              ],
            ),
          ),
      ],
    );
  }
}
