// Till menu (POS-37-menu): opened from the POS bar «Меню» button or Ctrl+K.
// Replaces the back-office sidebar/rail on /pos: shift and receipt actions
// of the till plus every navigation destination the rail used to give
// (built by the shell with the same permission checks as nav.dart).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/design.dart';
import '../../../core/permissions.dart';
import '../../../core/providers.dart';
import '../../../l10n/l10n.dart';
import '../../../modules/m08_pos/application/cart_controller.dart';
import '../../../modules/m08_pos/application/parked_carts.dart';
import '../../../modules/m08_pos/application/receipt.dart' show receiptShareSupported;
import '../pos_actions.dart';
import 'pos_ui.dart';

/// One `ps-mitem` of the till menu.
class PosMenuEntry {
  const PosMenuEntry({
    required this.id,
    required this.icon,
    required this.label,
    required this.onSelected,
    this.sub,
    this.hotkey,
    this.badge = 0,
    this.enabled = true,
    this.danger = false,
  });

  /// Stable id: the tile gets `Key('pos-menu-<id>')`.
  final String id;
  final DdIconData icon;
  final String label;

  /// Runs after the menu has closed.
  final VoidCallback onSelected;
  final String? sub;
  final String? hotkey;
  final int badge;
  final bool enabled;
  final bool danger;
}

/// A captioned group of entries (`ps-mgroup`).
class PosMenuSection {
  const PosMenuSection({required this.title, required this.entries});
  final String title;
  final List<PosMenuEntry> entries;
}

/// Shows the till menu. [context] must be inside the till (POS density),
/// it also hosts the dialogs the till actions open; [ref] must outlive the
/// menu. [shift] is the «Смены» destination (shown in the shift group),
/// [sections] the navigation groups and «Прочее» built by the shell.
Future<void> showPosMenu(
  BuildContext context,
  WidgetRef ref, {
  required String subtitle,
  required List<PosMenuSection> sections,
  PosMenuEntry? shift,
}) async {
  // Till actions put focus back on the scanner field, as from the cart.
  final refocus = PosActions.scannerRefocus;
  final actions = PosActions(context, ref, refocus: refocus);
  final run = await showDialog<VoidCallback>(
    context: context,
    builder: (_) => _PosMenuDialog(
      actions: actions,
      subtitle: subtitle,
      sections: sections,
      shift: shift,
    ),
  );
  if (run == null) {
    // Dismissed: focus would stay on the Menu button and the next
    // barcode-wedge scan would be lost.
    refocus?.call();
  } else {
    run();
  }
}

class _PosMenuDialog extends ConsumerStatefulWidget {
  const _PosMenuDialog({
    required this.actions,
    required this.subtitle,
    required this.sections,
    required this.shift,
  });

  final PosActions actions;
  final String subtitle;
  final List<PosMenuSection> sections;
  final PosMenuEntry? shift;

  @override
  ConsumerState<_PosMenuDialog> createState() => _PosMenuDialogState();
}

class _PosMenuDialogState extends ConsumerState<_PosMenuDialog> {
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _select(PosMenuEntry e) {
    if (!e.enabled) return;
    Navigator.of(context).pop<VoidCallback>(e.onSelected);
  }

  /// Till groups (shift, receipt) followed by the shell's sections.
  List<PosMenuSection> _sections(AppLocalizations l) {
    final a = widget.actions;
    final cart = ref.watch(cartProvider);
    final session = ref.watch(sessionProvider);
    final hasShift = ref.watch(currentShiftProvider).value != null;
    final parked = ref.watch(parkedCartsProvider).value?.length ?? 0;
    final canOpenShift = session?.can(Perm.openCloseShift) ?? false;
    final canSellGift = session?.can(Perm.sell) ?? false;
    final keys = posIsDesktop;

    final shift = <PosMenuEntry>[
      if (!hasShift && canOpenShift)
        PosMenuEntry(id: 'open-shift', icon: DdIcons.play, label: l.posOpenShift, onSelected: a.openShift),
      ?widget.shift,
    ];
    final receipt = <PosMenuEntry>[
      PosMenuEntry(
        id: 'precheck',
        icon: DdIcons.printer,
        label: l.posPreCheck,
        hotkey: keys ? 'Shift+F12' : null,
        enabled: cart.isNotEmpty,
        onSelected: a.preCheck,
      ),
      if (receiptShareSupported)
        PosMenuEntry(
          id: 'precheck-share',
          icon: DdIcons.share,
          label: l.posSharePreCheck,
          enabled: cart.isNotEmpty,
          onSelected: () => a.preCheck(share: true),
        ),
      PosMenuEntry(
        id: 'park',
        icon: DdIcons.pause,
        label: l.posPark,
        hotkey: keys ? 'F8' : null,
        enabled: cart.isNotEmpty,
        onSelected: a.park,
      ),
      PosMenuEntry(
        id: 'parked',
        icon: DdIcons.history,
        label: l.posParkedShort,
        hotkey: keys ? 'F9' : null,
        badge: parked,
        onSelected: a.showParked,
      ),
      PosMenuEntry(id: 'seller', icon: DdIcons.userCheck, label: l.posSeller, onSelected: a.chooseSeller),
      PosMenuEntry(
        id: 'gift',
        icon: DdIcons.gift,
        label: l.posSellGiftCard,
        sub: giftSaleMenuHint(canSell: canSellGift, hasShift: hasShift, l: l),
        enabled: canSellGift,
        onSelected: a.sellGiftCard,
      ),
      PosMenuEntry(
        id: 'clear',
        icon: DdIcons.trash,
        label: l.posClearCart,
        danger: true,
        enabled: cart.isNotEmpty,
        onSelected: a.clearCart,
      ),
    ];
    return [
      if (shift.isNotEmpty) PosMenuSection(title: l.posMenuShift, entries: shift),
      PosMenuSection(title: l.commonReceipt, entries: receipt),
      ...widget.sections,
    ];
  }

  List<PosMenuSection> _filter(List<PosMenuSection> all) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return all;
    bool hit(String? s) => s != null && s.toLowerCase().contains(q);
    final out = <PosMenuSection>[];
    for (final s in all) {
      final entries = hit(s.title)
          ? s.entries
          : [for (final e in s.entries) if (hit(e.label) || hit(e.sub) || hit(e.hotkey)) e];
      if (entries.isNotEmpty) out.add(PosMenuSection(title: s.title, entries: entries));
    }
    return out;
  }

  void _submitSearch(List<PosMenuSection> visible) {
    for (final s in visible) {
      for (final e in s.entries) {
        if (e.enabled) {
          _select(e);
          return;
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    final visible = _filter(_sections(l));
    return PosAlertDialog(
      width: 1320,
      header: PosDialogHeader(
        title: l.posMenuTitle,
        subtitle: widget.subtitle,
        closeTooltip: l.posCloseEsc,
        onClose: () => Navigator.of(context).pop(),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('pos-menu-search'),
            controller: _search,
            autofocus: posIsDesktop,
            textInputAction: TextInputAction.go,
            style: dd.type.posBody.copyWith(color: c.textPrimary),
            decoration: posInputDecoration(
              context,
              hint: l.posMenuSearchHint,
              prefix: SizedBox(
                width: DdSizesTokens.touchPos,
                child: Center(child: DdIcon(DdIcons.search, size: DdSizesTokens.iconLg, color: c.textSecondary)),
              ),
            ).copyWith(
              prefixIconConstraints:
                  const BoxConstraints(minWidth: DdSizesTokens.touchPos, minHeight: DdSizesTokens.controlLg),
              contentPadding: const EdgeInsets.symmetric(horizontal: DdSpace.s4, vertical: DdSpace.s16),
            ),
            onChanged: (v) => setState(() => _query = v),
            onSubmitted: (_) => _submitSearch(visible),
          ),
          const SizedBox(height: DdSpace.s20),
          if (visible.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: DdSpace.s24),
              child: Text(
                l.commonNothingFound,
                textAlign: TextAlign.center,
                style: dd.type.posBody.copyWith(color: c.textTertiary),
              ),
            )
          else
            LayoutBuilder(
              builder: (context, box) {
                const minCol = 220.0;
                final fit = ((box.maxWidth + DdSpace.s16) / (minCol + DdSpace.s16)).floor();
                final cols = fit.clamp(1, visible.length);
                // floored so rounding never pushes the last column to a new run
                final colW = ((box.maxWidth - DdSpace.s16 * (cols - 1)) / cols).floorToDouble();
                return Wrap(
                  spacing: DdSpace.s16,
                  runSpacing: DdSpace.s20,
                  children: [
                    for (final s in visible)
                      SizedBox(
                        width: colW,
                        child: _MenuGroup(section: s, onSelect: _select),
                      ),
                  ],
                );
              },
            ),
        ],
      ),
      footer: PosDialogFooter(
        actions: [
          DdButton(
            key: const Key('pos-menu-close'),
            label: l.commonClose,
            variant: DdButtonVariant.secondary,
            size: DdButtonSize.pos,
            hotkey: posIsDesktop ? 'Esc' : null,
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }
}

/// `ps-mgroup`: caption and the entries, 6 px apart.
class _MenuGroup extends StatelessWidget {
  const _MenuGroup({required this.section, required this.onSelect});
  final PosMenuSection section;
  final ValueChanged<PosMenuEntry> onSelect;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    return Semantics(
      container: true,
      label: section.title,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(DdSpace.s4, 0, DdSpace.s4, DdSpace.s4),
            child: ExcludeSemantics(
              child: Text(
                section.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: dd.type.label.copyWith(color: dd.colors.textTertiary),
              ),
            ),
          ),
          for (var i = 0; i < section.entries.length; i++) ...[
            if (i > 0) const SizedBox(height: DdSpace.s6),
            _MenuTile(entry: section.entries[i], onSelect: onSelect),
          ],
        ],
      ),
    );
  }
}

/// `ps-mitem`: 56 px tile, border-default, radius lg; hover border-strong on
/// surface-2, keyboard focus primary border on primary-subtle.
class _MenuTile extends StatefulWidget {
  const _MenuTile({required this.entry, required this.onSelect});
  final PosMenuEntry entry;
  final ValueChanged<PosMenuEntry> onSelect;

  @override
  State<_MenuTile> createState() => _MenuTileState();
}

class _MenuTileState extends State<_MenuTile> {
  bool _hover = false;
  bool _focus = false;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final e = widget.entry;
    final fg = !e.enabled
        ? c.textDisabled
        : e.danger
        ? c.dangerText
        : c.textPrimary;
    final iconColor = !e.enabled
        ? c.textDisabled
        : e.danger
        ? c.dangerText
        : c.textSecondary;
    final borderColor = _focus
        ? c.primary
        : _hover && e.enabled
        ? c.borderStrong
        : c.borderDefault;
    final bg = _focus
        ? c.primarySubtle
        : _hover && e.enabled
        ? c.surface2
        : c.surface;
    return Material(
      key: Key('pos-menu-${e.id}'),
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: DdRadius.borderLg,
        side: BorderSide(color: borderColor, width: _focus ? 2 : 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: e.enabled ? () => widget.onSelect(e) : null,
        onHover: (v) => setState(() => _hover = v),
        onFocusChange: (v) => setState(() => _focus = v),
        hoverColor: Colors.transparent,
        focusColor: Colors.transparent,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: DdSizesTokens.touchPos),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: DdSpace.s12, vertical: DdSpace.s6),
            child: Row(
              children: [
                DdIcon(e.icon, size: DdSizesTokens.iconMd, color: iconColor),
                const SizedBox(width: DdSpace.s12),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        e.label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: dd.type.posBodyStrong.copyWith(color: fg),
                      ),
                      if (e.sub != null || e.hotkey != null)
                        Padding(
                          padding: const EdgeInsets.only(top: DdSpace.s2),
                          child: Wrap(
                            spacing: DdSpace.s6,
                            runSpacing: DdSpace.s2,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              if (e.hotkey != null) PosKbd(e.hotkey!),
                              if (e.sub != null)
                                Text(
                                  e.sub!,
                                  style: dd.type.caption.copyWith(color: c.textTertiary),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                if (e.badge > 0) ...[const SizedBox(width: DdSpace.s8), PosCountBadge(e.badge)],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
