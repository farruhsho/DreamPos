// Till picker category navigation after the OptomStroy catalog
// (`category_sidebar_item.dart`, `category_tile.dart`): the category column
// (collapsible to a rail of letter discs), the subcategory ribbon, the chip
// strips of narrow windows and the «Все категории» sheet.
//
// Categories have no pictures: a disc of the category colour (user data)
// with the first letter stands for one. Nothing here can take keyboard
// focus: the scanner field keeps it.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/database.dart';
import '../../../core/design/design.dart';
import '../../../core/widgets/widgets.dart';
import '../../../l10n/l10n.dart';
import '../pos_providers.dart';
import 'pos_ui.dart';

/// Width of the category column: the longest single word of [names] at the
/// tile label style plus 46, within 132..168, so words never break.
double posCategoryColumnWidth(Iterable<String> names, TextStyle style, TextScaler scaler) {
  var longest = 0.0;
  final tp = TextPainter(textDirection: TextDirection.ltr, textScaler: scaler, maxLines: 1);
  for (final n in names) {
    for (final w in n.split(RegExp(r'\s+'))) {
      if (w.isEmpty) continue;
      tp.text = TextSpan(text: w, style: style);
      tp.layout();
      longest = math.max(longest, tp.width);
    }
  }
  tp.dispose();
  return (longest + 46).clamp(DdSizesTokens.pickCategoryColumn, DdSizesTokens.pickCategoryColumnMax).toDouble();
}

/// Label style of a category tile (12/600).
TextStyle posCategoryLabelStyle(DdType t) => t.tableHead.copyWith(letterSpacing: 0);

/// Disc standing for a category: [color] at a light tint with the first
/// letter, or an [icon] (all products, favorites).
class PosCategoryDisc extends StatelessWidget {
  const PosCategoryDisc({super.key, this.category, this.icon, this.size = DdSizesTokens.avatarLg, this.tone});
  final Category? category;
  final DdIconData? icon;
  final double size;

  /// Icon disc tone: primary (all) or warning (favorites).
  final DdTone? tone;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final cat = category;
    final Color fill;
    final Color fg;
    if (cat != null) {
      // the category colour is user data; a light tint of it as the fill
      final color = Color(cat.color);
      fill = Color.lerp(c.surface, color, 0.15)!;
      fg = color;
    } else if (tone == DdTone.warning) {
      fill = c.warningSubtle;
      fg = c.warningText;
    } else {
      fill = c.primarySubtle;
      fg = c.primaryText;
    }
    final letter = cat == null || cat.name.trim().isEmpty ? '' : cat.name.trim().characters.first.toUpperCase();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: fill, shape: BoxShape.circle),
      child: cat == null
          ? DdIcon(icon ?? DdIcons.grid, size: size >= 56 ? DdSizesTokens.iconLg : DdSizesTokens.iconMd, color: fg)
          : Text(letter, style: (size >= 56 ? dd.type.heading2 : dd.type.bodyStrong).copyWith(color: fg)),
    );
  }
}

/// One category entry: disc + label (2 lines, wraps between words only),
/// at least 88 high; in the [rail] only the disc with a tooltip.
class PosCategoryTile extends StatelessWidget {
  const PosCategoryTile({
    super.key,
    required this.label,
    required this.disc,
    required this.selected,
    required this.onTap,
    this.rail = false,
    this.tooltip,
  });
  final String label;
  final Widget disc;
  final bool selected;
  final VoidCallback onTap;
  final bool rail;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final style = posCategoryLabelStyle(dd.type).copyWith(color: selected ? c.primaryText : c.textPrimary);
    final body = rail
        ? SizedBox(height: DdSizesTokens.avatarXl, child: Center(child: disc))
        : ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 88),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: DdSpace.s6, vertical: DdSpace.s8),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                disc,
                const SizedBox(height: DdSpace.s6),
                Text(label, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: style),
              ]),
            ),
          );
    return Tooltip(
      message: tooltip ?? label,
      waitDuration: Duration(milliseconds: rail ? 200 : 800),
      child: Semantics(
        selected: selected,
        button: true,
        label: rail ? label : null,
        child: Material(
          // a card per category (OptomStroy sidebar); the rail is discs only
          color: selected ? c.primarySubtle : (rail ? Colors.transparent : c.surface),
          shape: RoundedRectangleBorder(
            borderRadius: DdRadius.borderLg,
            side: BorderSide(
                color: selected ? c.primaryBorder : (rail ? Colors.transparent : c.borderDefault),
                width: selected ? 1.5 : 1),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            canRequestFocus: false,
            hoverColor: c.surface2,
            highlightColor: c.surface2,
            child: body,
          ),
        ),
      ),
    );
  }
}

/// Entries of the category navigation: «Все товары», «Избранное» (when any
/// product is a favorite) and the roots.
typedef _NavEntry = ({String? id, String label, Widget disc});

List<_NavEntry> _rootEntries(BuildContext context, PosCategoryTree? tree, bool hasFav, {double disc = 40}) {
  final l = context.l10n;
  return [
    (id: null, label: l.posAllProducts, disc: PosCategoryDisc(icon: DdIcons.grid, size: disc)),
    if (hasFav)
      (id: kFavorites, label: l.posFavorites, disc: PosCategoryDisc(icon: DdIcons.star, size: disc, tone: DdTone.warning)),
    for (final c in tree?.roots ?? const <Category>[]) (id: c.id, label: c.name, disc: PosCategoryDisc(category: c, size: disc)),
  ];
}

/// The selected root (the column highlight) for a selected category.
String? posSelectedRoot(PosCategoryTree? tree, String? selected) {
  if (selected == null || selected == kFavorites || tree == null) return selected;
  return tree.rootOf(selected)?.id ?? selected;
}

/// Category column of wide windows (OptomStroy sidebar): «Каталог», the
/// tiles, and a collapse button at its foot (the 72 rail).
class PosCategoryColumn extends ConsumerWidget {
  const PosCategoryColumn({super.key, required this.selected, required this.onSelected, this.refocus});
  final String? selected;
  final ValueChanged<String?> onSelected;

  /// Gives the scanner field its focus back (after the rail toggle).
  final VoidCallback? refocus;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    final tree = ref.watch(posCategoryTreeProvider).value;
    final hasFav = ref.watch(posHasFavoritesProvider).value ?? false;
    final rail = ref.watch(posPickerRailProvider) == PosRail.collapsed;
    final entries = _rootEntries(context, tree, hasFav);
    final root = posSelectedRoot(tree, selected);
    final width = rail
        ? DdSizesTokens.pickCategoryRail
        : posCategoryColumnWidth(entries.map((e) => e.label), posCategoryLabelStyle(dd.type), MediaQuery.textScalerOf(context));
    return Container(
      key: const Key('pos-category-column'),
      width: width,
      decoration: BoxDecoration(border: Border(right: BorderSide(color: c.borderDefault))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (!rail)
          Padding(
            padding: const EdgeInsets.fromLTRB(DdSpace.s12, DdSpace.s12, DdSpace.s12, DdSpace.s4),
            child: Text(l.posCatalog,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: dd.type.heading2.copyWith(color: c.textPrimary)),
          ),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.all(DdSpace.s8),
            itemCount: entries.length,
            separatorBuilder: (_, _) => const SizedBox(height: DdSpace.s4),
            itemBuilder: (context, i) {
              final e = entries[i];
              return PosCategoryTile(
                key: ValueKey('pos-cat-${e.id ?? 'all'}'),
                label: e.label,
                disc: e.disc,
                rail: rail,
                selected: root == e.id,
                onTap: () => onSelected(e.id),
              );
            },
          ),
        ),
        Container(
          decoration: BoxDecoration(border: Border(top: BorderSide(color: c.borderSubtle))),
          padding: const EdgeInsets.all(DdSpace.s8),
          alignment: rail ? Alignment.center : AlignmentDirectional.centerEnd,
          child: PosIconButton(
            key: const Key('pos-rail-toggle'),
            icon: rail ? DdIcons.panelLeftOpen : DdIcons.panelLeftClose,
            tooltip: rail ? l.posExpandCategories : l.posCollapseCategories,
            size: DdSizesTokens.controlLg,
            onPressed: () {
              ref.read(posPickerRailProvider.notifier).set(rail ? PosRail.expanded : PosRail.collapsed);
              refocus?.call();
            },
          ),
        ),
      ]),
    );
  }
}

/// Subcategory ribbon (OptomStroy): «Все товары» of [root] first, then its
/// children; round arrows on the side that overflows scroll by 3 cards.
/// [compact]: 64 high cards with the disc beside the label (short windows).
class PosSubcategoryRibbon extends StatefulWidget {
  const PosSubcategoryRibbon({
    super.key,
    required this.root,
    required this.children,
    required this.selected,
    required this.onSelected,
    this.compact = false,
  });
  final Category root;
  final List<Category> children;
  final String? selected;
  final ValueChanged<String?> onSelected;
  final bool compact;

  @override
  State<PosSubcategoryRibbon> createState() => _PosSubcategoryRibbonState();
}

class _PosSubcategoryRibbonState extends State<PosSubcategoryRibbon> {
  final _scroll = ScrollController();
  bool _canBack = false;
  bool _canForward = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_sync);
    WidgetsBinding.instance.addPostFrameCallback((_) => _sync());
  }

  @override
  void didUpdateWidget(PosSubcategoryRibbon old) {
    super.didUpdateWidget(old);
    WidgetsBinding.instance.addPostFrameCallback((_) => _sync());
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _sync() {
    if (!mounted || !_scroll.hasClients) return;
    final pos = _scroll.position;
    final back = pos.pixels > 1;
    final fwd = pos.pixels < pos.maxScrollExtent - 1;
    if (back != _canBack || fwd != _canForward) {
      setState(() {
        _canBack = back;
        _canForward = fwd;
      });
    }
  }

  double get _cardWidth => widget.compact ? 170 : DdSizesTokens.pickRibbonCardW;

  void _page(int dir) {
    if (!_scroll.hasClients) return;
    final pos = _scroll.position;
    final to = (pos.pixels + dir * 3 * (_cardWidth + DdSpace.s8)).clamp(0.0, pos.maxScrollExtent);
    _scroll.animateTo(to, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  }

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    final entries = <({String id, String label, Widget disc})>[
      (id: widget.root.id, label: l.posAllProducts, disc: PosCategoryDisc(icon: DdIcons.grid, size: widget.compact ? 40 : 56)),
      for (final ch in widget.children)
        (id: ch.id, label: ch.name, disc: PosCategoryDisc(category: ch, size: widget.compact ? 40 : 56)),
    ];
    final height = widget.compact ? DdSizesTokens.pickRibbonCompactH : DdSizesTokens.pickRibbonCardH;
    final scaler = MediaQuery.textScalerOf(context);
    final extra = widget.compact ? 0.0 : (scaler.scale(12) - 12) * 2 * 1.4;
    Widget card(({String id, String label, Widget disc}) e) {
      final sel = widget.selected == e.id;
      final style = (widget.compact ? dd.type.label : posCategoryLabelStyle(dd.type))
          .copyWith(color: sel ? c.primaryText : c.textPrimary);
      final body = widget.compact
          ? Padding(
              padding: const EdgeInsets.symmetric(horizontal: DdSpace.s12),
              child: Row(children: [
                e.disc,
                const SizedBox(width: DdSpace.s8),
                Expanded(child: Text(e.label, maxLines: 2, overflow: TextOverflow.ellipsis, style: style)),
              ]),
            )
          : Padding(
              padding: const EdgeInsets.all(DdSpace.s8),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                e.disc,
                const SizedBox(height: DdSpace.s8),
                Text(e.label, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: style),
              ]),
            );
      return SizedBox(
        key: ValueKey('pos-sub-${e.id == widget.root.id ? 'all' : e.id}'),
        width: _cardWidth,
        child: Tooltip(
          message: e.label,
          waitDuration: const Duration(milliseconds: 800),
          child: Material(
            color: sel ? c.primarySubtle : c.surface,
            shape: RoundedRectangleBorder(
              borderRadius: DdRadius.borderLg,
              side: BorderSide(color: sel ? c.primaryBorder : c.borderDefault),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              canRequestFocus: false,
              hoverColor: c.surface2,
              onTap: () => widget.onSelected(e.id),
              child: body,
            ),
          ),
        ),
      );
    }

    return SizedBox(
      height: height + extra,
      child: Stack(children: [
        ListView.separated(
          controller: _scroll,
          scrollDirection: Axis.horizontal,
          itemCount: entries.length,
          separatorBuilder: (_, _) => const SizedBox(width: DdSpace.s8),
          itemBuilder: (_, i) => card(entries[i]),
        ),
        if (_canBack)
          PositionedDirectional(
            start: 0,
            top: 0,
            bottom: 0,
            child: Center(child: _Arrow(icon: DdIcons.chevronLeft, tooltip: context.l10n.posScrollBack, onTap: () => _page(-1))),
          ),
        if (_canForward)
          PositionedDirectional(
            end: 0,
            top: 0,
            bottom: 0,
            child: Center(child: _Arrow(icon: DdIcons.chevronRight, tooltip: context.l10n.posScrollForward, onTap: () => _page(1))),
          ),
      ]),
    );
  }
}

class _Arrow extends StatelessWidget {
  const _Arrow({required this.icon, required this.tooltip, required this.onTap});
  final DdIconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    return DecoratedBox(
      decoration: BoxDecoration(shape: BoxShape.circle, color: c.surface, boxShadow: context.dd.shadows.md),
      child: PosIconButton(icon: icon, tooltip: tooltip, onPressed: onTap, size: DdSizesTokens.avatarLg, round: true, outline: true),
    );
  }
}

/// `dd-chip--pos` (radius full; active primary-subtle + primary border).
Widget _chip(
  BuildContext context, {
  Key? key,
  required String label,
  required bool sel,
  required VoidCallback onTap,
  Widget? avatar,
}) {
  final dd = context.dd;
  final c = dd.colors;
  final compact = context.isCompact;
  return ChoiceChip(
    key: key,
    avatar: avatar,
    label: Text(label),
    selected: sel,
    showCheckmark: false,
    onSelected: (_) => onTap(),
    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    visualDensity: VisualDensity.standard,
    padding: EdgeInsets.symmetric(horizontal: compact ? DdSpace.s12 : DdSpace.s16, vertical: DdSpace.s8),
    labelPadding: const EdgeInsets.symmetric(horizontal: DdSpace.s4),
    shape: const StadiumBorder(),
    side: BorderSide(color: sel ? c.primary : c.borderDefault),
    backgroundColor: c.surface,
    selectedColor: c.primarySubtle,
    surfaceTintColor: Colors.transparent,
    labelStyle: (sel ? dd.type.bodyStrong : dd.type.body).copyWith(color: sel ? c.primaryText : c.textPrimary),
  );
}

/// A horizontal row of chips with a soft fade at the end (more chips).
class _ChipRow extends StatelessWidget {
  const _ChipRow({required this.chips});
  final List<Widget> chips;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    return SizedBox(
      height: DdSizesTokens.controlLg,
      child: ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (r) => LinearGradient(
          colors: [c.textPrimary, c.textPrimary, Colors.transparent],
          stops: [0, r.width <= 32 ? 0 : 1 - 32 / r.width, 1],
        ).createShader(r),
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsetsDirectional.only(end: 32),
          itemCount: chips.length,
          separatorBuilder: (_, _) => const SizedBox(width: DdSpace.s8),
          itemBuilder: (_, i) => Center(child: chips[i]),
        ),
      ),
    );
  }
}

/// Root chips of narrow windows: [Все] [★] [root…] [⋯ Все категории].
class CategoryChips extends ConsumerWidget {
  const CategoryChips({super.key, required this.selected, required this.onSelected});
  final String? selected;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.dd.colors;
    final l = context.l10n;
    final tree = ref.watch(posCategoryTreeProvider).value;
    final hasFav = ref.watch(posHasFavoritesProvider).value ?? false;
    final root = posSelectedRoot(tree, selected);
    return _ChipRow(chips: [
      _chip(context, label: l.commonAll, sel: selected == null, onTap: () => onSelected(null)),
      if (hasFav)
        _chip(context,
            avatar: DdIcon(DdIcons.star, size: 18, color: c.warningText),
            label: l.posFavorites,
            sel: selected == kFavorites,
            onTap: () => onSelected(kFavorites)),
      for (final cat in tree?.roots ?? const <Category>[])
        _chip(context,
            avatar: Container(
              width: 12,
              height: 12,
              // the category colour is user data
              decoration: BoxDecoration(color: Color(cat.color), borderRadius: DdRadius.borderFull),
            ),
            label: cat.name,
            sel: root == cat.id,
            onTap: () => onSelected(root == cat.id ? null : cat.id)),
      if ((tree?.roots.length ?? 0) > 0)
        _chip(context,
            key: const Key('pos-all-categories'),
            avatar: DdIcon(DdIcons.moreHorizontal, size: 18, color: c.textSecondary),
            label: l.posAllCategories,
            sel: false,
            onTap: () => showPosCategorySheet(context, selected: selected, onSelected: onSelected)),
    ]);
  }
}

/// Second chip row: the children of the selected root (when it has any).
class SubcategoryChips extends ConsumerWidget {
  const SubcategoryChips({super.key, required this.selected, required this.onSelected});
  final String? selected;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tree = ref.watch(posCategoryTreeProvider).value;
    final root = posSelectedRoot(tree, selected);
    if (tree == null || root == null || root == kFavorites) return const SizedBox.shrink();
    final children = tree.childrenOf(root);
    if (children.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: DdSpace.s8),
      child: _ChipRow(chips: [
        _chip(context,
            key: const Key('pos-sub-all'),
            label: context.l10n.posAllProducts,
            sel: selected == root,
            onTap: () => onSelected(root)),
        for (final ch in children)
          _chip(context, key: ValueKey('pos-sub-${ch.id}'), label: ch.name, sel: selected == ch.id, onTap: () => onSelected(ch.id)),
      ]),
    );
  }
}

/// «Все категории»: a sheet with a grid of category tiles (3 per row on a
/// phone, 4 otherwise); picking one closes it.
Future<void> showPosCategorySheet(
  BuildContext context, {
  required String? selected,
  required ValueChanged<String?> onSelected,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
    builder: (ctx) => Consumer(builder: (ctx, ref, _) {
      final dd = ctx.dd;
      final tree = ref.watch(posCategoryTreeProvider).value;
      final hasFav = ref.watch(posHasFavoritesProvider).value ?? false;
      final entries = <_NavEntry>[
        ..._rootEntries(ctx, tree, hasFav),
        for (final r in tree?.roots ?? const <Category>[])
          for (final ch in tree!.childrenOf(r.id)) (id: ch.id, label: ch.name, disc: PosCategoryDisc(category: ch)),
      ];
      final cols = ctx.isCompact ? 3 : 4;
      // browsing the groups is still the till: a scan adds to the receipt
      return PosTillPart(
        child: SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(DdSpace.s16, 0, DdSpace.s16, DdSpace.s8),
            child: Text(ctx.l10n.posAllCategories, style: dd.type.heading2.copyWith(color: dd.colors.textPrimary)),
          ),
          Flexible(
            child: GridView.builder(
              key: const Key('pos-category-sheet'),
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(DdSpace.s16, 0, DdSpace.s16, DdSpace.s16),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: cols,
                mainAxisSpacing: DdSpace.s8,
                crossAxisSpacing: DdSpace.s8,
                mainAxisExtent: 88 + (MediaQuery.textScalerOf(ctx).scale(12) - 12) * 2 * 1.4 + DdSpace.s8,
              ),
              itemCount: entries.length,
              itemBuilder: (_, i) {
                final e = entries[i];
                return PosCategoryTile(
                  label: e.label,
                  disc: e.disc,
                  selected: selected == e.id,
                  onTap: () {
                    Navigator.of(ctx).pop();
                    onSelected(e.id);
                  },
                );
              },
            ),
          ),
        ]),
        ),
      );
    }),
  );
}
