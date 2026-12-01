import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/commands.dart';
import '../../app/subscription_ui.dart' show SubFeature, ensureFeature;
import '../../core/db/database.dart';
import '../../core/permissions.dart';
import '../../core/design/design.dart';
import '../../core/providers.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../customers/crm_ui.dart';
import '../../modules/m11_marketing/data/marketing_repo.dart';
import 'marketing_screen.dart' show MktTabToolbar;
import 'promo_simulator.dart';
import 'promotion_editor.dart';
import '../../modules/m11_marketing/domain/promotion_logic.dart';

/// Tone of a promotion status pill (LOY-01).
DdTone promoStatusTone(PromoStatus s) => switch (s) {
  PromoStatus.active => DdTone.success,
  PromoStatus.scheduled => DdTone.info,
  PromoStatus.finished => DdTone.neutral,
  PromoStatus.disabled => DdTone.neutral,
};

/// Mark of a promotion status pill; null = dot.
IconData? promoStatusMark(PromoStatus s) => switch (s) {
  PromoStatus.scheduled => Icons.schedule, // lucide: clock
  PromoStatus.disabled => Icons.pause, // lucide: pause
  _ => null,
};

/// `crm-promo__type` icon of a promotion type.
DdIconData promoTypeIcon(String type) => switch (type) {
  'percent_category' => DdIcons.percent,
  'percent_product' => DdIcons.package,
  'promo_code' => DdIcons.ticket,
  'buy_x_get_y' => DdIcons.gift,
  _ => DdIcons.receiptText,
};

Widget promoStatusPill(PromoStatus s, AppLocalizations l) =>
    DdStatusPill(label: s.labelIn(l), tone: promoStatusTone(s), icon: promoStatusMark(s));

/// LOY-01: promotions as a grid of cards with status chips and search.
class PromotionsTab extends ConsumerStatefulWidget {
  const PromotionsTab({super.key});
  @override
  ConsumerState<PromotionsTab> createState() => _PromotionsTabState();
}

class _PromotionsTabState extends ConsumerState<PromotionsTab> {
  PromoStatus? _status;
  String _search = '';

  @override
  void initState() {
    super.initState();
    // «Новая акция» from the command palette (SCR-SYS-04): same as the
    // «Новая акция» button.
    listenShellCommand(ref, ShellCommand.newPromotion, mounted: () => mounted, run: () {
      if (ref.read(sessionProvider)?.can(Perm.managePromotions) ?? false) _create();
    });
  }

  Future<void> _create() async {
    // R3: no NEW promotions outside the tariff (existing ones stay open).
    if (!ensureFeature(context, ref, SubFeature.crmLoyalty)) return;
    final id = await showPromotionEditor(context);
    if (id != null && mounted) showSuccess(context, context.l10n.mktPromoSaved);
  }

  Future<void> _delete(Promotion p) async {
    final ok = await confirm(
      context,
      title: context.l10n.mktDeletePromoTitle,
      message: context.l10n.mktDeletePromoMessage(p.name),
      ok: context.l10n.commonDelete,
      destructive: true,
    );
    if (!ok || !mounted) return;
    await runGuarded(
      context,
      () => ref.read(marketingRepoProvider).deletePromotion(p, userId: ref.read(sessionProvider)!.user.id),
      success: context.l10n.mktPromoDeleted,
    );
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(promotionsProvider);
    final cats = {for (final c in ref.watch(categoriesListProvider).value ?? const <Category>[]) c.id: c.name};
    final prods = ref.watch(promoProductNamesProvider).value ?? const <String, String>{};
    final now = DateTime.now();
    final l = context.l10n;
    final g = ddPageGutter(context);

    final toolbar = MktTabToolbar(
      actions: [
        OutlinedButton.icon(
          onPressed: () => showPromoSimulator(context),
          icon: const DdIcon(DdIcons.calculator),
          label: Text(l.mktTestOnReceipt),
        ),
        FilledButton.icon(onPressed: _create, icon: const DdIcon(DdIcons.plus), label: Text(l.mktNewPromo)),
      ],
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(g, DdSpace.s16, g, 0),
      child: AsyncView<List<Promotion>>(
        value: async,
        onRetry: () => ref.invalidate(promotionsProvider),
        data: (all) {
          int count(PromoStatus s) => all.where((p) => statusOf(p, now) == s).length;
          final q = _search.toLowerCase();
          final list =
              all
                  .where((p) => _status == null || statusOf(p, now) == _status)
                  .where(
                    (p) => q.isEmpty || p.name.toLowerCase().contains(q) || (p.code ?? '').toLowerCase().contains(q),
                  )
                  .toList()
                // Dart's sort is not stable: tie-break by newest first so rows do
                // not jump around when the stream re-emits.
                ..sort((a, b) {
                  final r = statusOf(a, now).index.compareTo(statusOf(b, now).index);
                  return r != 0 ? r : b.createdAt.compareTo(a.createdAt);
                });

          final chips = [
            ChoiceChip(
              label: Text(l.mktChipAll('${all.length}')),
              selected: _status == null,
              onSelected: (_) => setState(() => _status = null),
            ),
            for (final s in PromoStatus.values)
              ChoiceChip(
                label: Text('${s.labelIn(l)} ${count(s)}'),
                selected: _status == s,
                onSelected: (_) => setState(() => _status = s),
              ),
          ];

          final Widget body;
          if (all.isEmpty) {
            body = SingleChildScrollView(
              child: CrmListCard(
                child: CrmEmpty(
                  icon: DdIcons.percent,
                  title: l.mktPromosEmptyTitle,
                  message: l.mktPromosEmptyMessage,
                  actions: [
                    FilledButton.icon(
                      onPressed: _create,
                      icon: const DdIcon(DdIcons.plus),
                      label: Text(l.mktCreatePromo),
                    ),
                  ],
                ),
              ),
            );
          } else if (list.isEmpty) {
            body = SingleChildScrollView(
              child: CrmListCard(
                child: CrmEmpty(left: true, icon: DdIcons.search, title: l.mktPromosNoMatch),
              ),
            );
          } else {
            body = LayoutBuilder(
              builder: (context, box) {
                final cols = box.maxWidth >= 1200 ? 3 : (box.maxWidth >= 720 ? 2 : 1);
                final rows = (list.length / cols).ceil();
                return ListView.separated(
                  padding: const EdgeInsets.only(bottom: DdSpace.s24),
                  itemCount: rows,
                  separatorBuilder: (_, _) => const SizedBox(height: DdSpace.s16),
                  // equal-height cards per row (no Spacer inside: DdCard
                  // lays its child out with unbounded height)
                  itemBuilder: (_, r) => IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = r * cols; i < r * cols + cols; i++) ...[
                          if (i > r * cols) const SizedBox(width: DdSpace.s16),
                          Expanded(child: i < list.length ? _card(list[i], now, cats, prods, l) : const SizedBox()),
                        ],
                      ],
                    ),
                  ),
                );
              },
            );
          }

          return LayoutBuilder(
            builder: (context, box) {
              final phone = box.maxWidth < DdBreakpoints.tablet;
              final search = SearchField(dense: true, hint: l.mktPromoSearchHint, onChanged: (v) => setState(() => _search = v));
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  toolbar,
                  const SizedBox(height: DdSpace.s16),
                  if (phone) ...[
                    search,
                    const SizedBox(height: DdSpace.s8),
                    CrmChipRail(padding: EdgeInsets.zero, children: chips),
                  ] else
                    Wrap(
                      spacing: DdSpace.s8,
                      runSpacing: DdSpace.s8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SizedBox(width: 280, child: search),
                        ...chips,
                      ],
                    ),
                  const SizedBox(height: DdSpace.s16),
                  Expanded(child: body),
                ],
              );
            },
          );
        },
      ),
    );
  }

  Widget _card(Promotion p, DateTime now, Map<String, String> cats, Map<String, String> prods, AppLocalizations l) {
    final target = p.type == 'percent_category' ? cats[p.targetId] : prods[p.targetId];
    return _PromoCard(
      promotion: p,
      status: statusOf(p, now),
      description: describePromo(p, targetName: target, l: l),
      onEdit: () => showPromotionEditor(context, promotion: p),
      onDuplicate: () {
        if (ensureFeature(context, ref, SubFeature.crmLoyalty)) {
          showPromotionEditor(context, promotion: p, duplicate: true);
        }
      },
      onDelete: () => _delete(p),
      onToggle: (v) => runGuarded(
        context,
        () => ref.read(marketingRepoProvider).setPromotionActive(p, v, userId: ref.read(sessionProvider)!.user.id),
      ),
    );
  }
}

/// `crm-promo`: type caption + status pill, title, description, period, and
/// a footer with the on/off switch and the «⋯» menu.
class _PromoCard extends StatelessWidget {
  const _PromoCard({
    required this.promotion,
    required this.status,
    required this.description,
    required this.onEdit,
    required this.onDuplicate,
    required this.onDelete,
    required this.onToggle,
  });

  final Promotion promotion;
  final PromoStatus status;
  final String description;
  final VoidCallback onEdit;
  final VoidCallback onDuplicate;
  final VoidCallback onDelete;
  final ValueChanged<bool> onToggle;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    final p = promotion;
    final off = status == PromoStatus.disabled || status == PromoStatus.finished;
    return DdCard(
      onTap: onEdit,
      padding: const EdgeInsets.fromLTRB(DdSpace.s20, DdSpace.s16, DdSpace.s12, DdSpace.s12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: CrmIconText(
                  icon: promoTypeIcon(p.type),
                  iconSize: DdSizesTokens.iconSm,
                  text: promoTypeLabel(p.type, l),
                  style: dd.type.caption,
                ),
              ),
              const SizedBox(width: DdSpace.s8),
              promoStatusPill(status, l),
            ],
          ),
          const SizedBox(height: DdSpace.s8),
          Text(
            p.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: dd.type.heading3.copyWith(color: off ? c.textTertiary : c.textPrimary),
          ),
          const SizedBox(height: DdSpace.s4),
          Text(description, style: dd.type.bodySm.copyWith(color: off ? c.textTertiary : c.textSecondary)),
          const SizedBox(height: DdSpace.s8),
          CrmIconText(
            icon: DdIcons.calendar,
            text: formatPeriod(p.startsAt, p.endsAt, l),
            color: c.textTertiary,
            style: dd.type.caption.copyWith(fontWeight: FontWeight.w400),
          ),
          const SizedBox(height: DdSpace.s12),
          Container(
            padding: const EdgeInsets.only(top: DdSpace.s8),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: c.borderSubtle)),
            ),
            child: Row(
              children: [
                const Spacer(),
                Tooltip(
                  message: p.isActive ? l.mktTurnOff : l.mktTurnOn,
                  child: DdSwitch(value: p.isActive, onChanged: onToggle),
                ),
                const SizedBox(width: DdSpace.s4),
                CrmMoreMenu<String>(
                  tooltip: l.commonActions,
                  onSelected: (v) => switch (v) {
                    'edit' => onEdit(),
                    'dup' => onDuplicate(),
                    _ => onDelete(),
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 'edit',
                      child: CrmMenuEntry(icon: DdIcons.pencil, label: l.commonEdit),
                    ),
                    PopupMenuItem(
                      value: 'dup',
                      child: CrmMenuEntry(icon: DdIcons.copy, label: l.mktDuplicate),
                    ),
                    const PopupMenuDivider(),
                    PopupMenuItem(
                      value: 'del',
                      child: CrmMenuEntry(icon: DdIcons.trash, label: l.commonDelete, danger: true),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
