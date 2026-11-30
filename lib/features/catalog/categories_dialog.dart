import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database.dart';
import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../core/design/design.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../../modules/m04_catalog/domain/product_logic.dart';
import 'product_ui.dart';
import 'product_widgets.dart';
import '../../modules/m04_catalog/data/products_repo.dart';

/// Create ([category] == null) or rename/recolor a category.
/// Returns the category id on save.
Future<String?> showCategoryEditDialog(BuildContext context, {Category? category}) =>
    showDialog<String>(context: context, builder: (_) => _CategoryEditDialog(category: category));

class _CategoryEditDialog extends ConsumerStatefulWidget {
  const _CategoryEditDialog({this.category});
  final Category? category;

  @override
  ConsumerState<_CategoryEditDialog> createState() => _CategoryEditDialogState();
}

class _CategoryEditDialogState extends ConsumerState<_CategoryEditDialog> {
  final _key = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.category?.name ?? '');
  late int _color = widget.category?.color ?? categoryPalette.first;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || !_key.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      final id = await ref
          .read(productsRepoProvider)
          .saveCategory(id: widget.category?.id, name: _name.text, color: _color);
      if (mounted) Navigator.pop(context, id);
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        showError(context, e);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    return AlertDialog(
      title: Text(widget.category == null ? l.prodNewCategory : l.commonCategory,
          style: dd.type.heading2.copyWith(color: c.textPrimary)),
      content: Form(
        key: _key,
        child: SizedBox(
          width: 380,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            DdTextField(
              label: l.prodNameRequired,
              controller: _name,
              autofocus: true,
              maxLength: 120,
              textCapitalization: TextCapitalization.sentences,
              validator: (v) => (v ?? '').trim().isEmpty ? l.prodErrEnterNameShort : null,
              onSubmitted: (_) => _save(),
            ),
            const SizedBox(height: DdSpace.s16),
            Text(l.prodColor, style: dd.type.label.copyWith(color: c.textSecondary)),
            const SizedBox(height: DdSpace.s8),
            Wrap(spacing: DdSpace.s8, runSpacing: DdSpace.s8, children: [
              for (final pc in categoryPalette)
                Semantics(
                  label: l.prodColor,
                  selected: pc == _color,
                  button: true,
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => setState(() => _color = pc),
                    child: Container(
                      width: DdSpace.s32,
                      height: DdSpace.s32,
                      padding: const EdgeInsets.all(DdSpace.s2),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(width: 2, color: pc == _color ? c.focusRing : Colors.transparent),
                      ),
                      child: Container(
                        decoration: BoxDecoration(color: Color(pc), shape: BoxShape.circle),
                        alignment: Alignment.center,
                        child: pc == _color
                            ? DdIcon(DdIcons.check, color: c.onPrimary, size: DdSizesTokens.iconSm, strokeWidth: 2.5)
                            : null,
                      ),
                    ),
                  ),
                ),
            ]),
          ]),
        ),
      ),
      actions: [
        PBtn(variant: DdButtonVariant.ghost, onPressed: () => Navigator.pop(context), label: l.commonCancel),
        PBtn(onPressed: _busy ? null : _save, loading: _busy, label: l.commonSave),
      ],
    );
  }
}

/// Full categories management: list, reorder, edit, delete.
Future<void> showCategoriesManager(BuildContext context) => showFormDialog<void>(
      context,
      title: context.l10n.prodCategories,
      width: 560,
      child: const _CategoriesManager(),
    );

class _CategoriesManager extends ConsumerStatefulWidget {
  const _CategoriesManager();
  @override
  ConsumerState<_CategoriesManager> createState() => _CategoriesManagerState();
}

class _CategoriesManagerState extends ConsumerState<_CategoriesManager> {
  List<Category>? _local; // optimistic order while reordering

  Future<void> _delete(Category c, List<Category> all) async {
    final repo = ref.read(productsRepoProvider);
    final userId = ref.read(sessionProvider)?.user.id;
    final count = await repo.categoryProductCount(c.id);
    if (!mounted) return;
    final l = context.l10n;
    if (count == 0) {
      final ok = await confirm(context,
          title: l.prodDeleteCategoryQ(c.name),
          message: l.prodCategoryEmptyMsg,
          ok: l.commonDelete,
          destructive: true);
      if (!ok || !mounted) return;
      await runGuarded(context, () => repo.deleteCategory(c.id, userId: userId),
          success: l.prodCategoryDeleted);
      return;
    }
    // Has products: ask where to move them.
    String? target;
    final others = all.where((x) => x.id != c.id).toList();
    final ok = await showDialog<bool>(
      context: context,
      builder: (dc) => StatefulBuilder(
        builder: (dc, setS) => AlertDialog(
          title: Text(l.prodDeleteQ(c.name), style: dc.dd.type.heading2.copyWith(color: dc.dd.colors.textPrimary)),
          content: SizedBox(
            width: 400,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(l.prodCategoryMoveQ('$count')),
              const SizedBox(height: DdSpace.s16),
              DdField(
                label: l.prodMoveTo,
                child: DropdownButtonFormField<String?>(
                  initialValue: target,
                  isExpanded: true,
                  items: [
                    DropdownMenuItem(value: null, child: Text(l.prodNoCategory)),
                    for (final o in others)
                      DropdownMenuItem(
                        value: o.id,
                        child: Row(children: [
                          CategoryDot(color: o.color),
                          const SizedBox(width: DdSpace.s8),
                          Flexible(child: Text(o.name, overflow: TextOverflow.ellipsis)),
                        ]),
                      ),
                  ],
                  onChanged: (v) => setS(() => target = v),
                ),
              ),
            ]),
          ),
          actions: [
            PBtn(variant: DdButtonVariant.ghost, onPressed: () => Navigator.pop(dc, false), label: l.commonCancel),
            PBtn(
              variant: DdButtonVariant.danger,
              icon: DdIcons.trash,
              onPressed: () => Navigator.pop(dc, true),
              label: l.prodMoveAndDelete,
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    await runGuarded(
        context, () => repo.deleteCategory(c.id, moveTo: target, moveToNone: target == null, userId: userId),
        success: l.prodCategoryDeletedMoved);
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final canEdit = session?.can(Perm.editProducts) ?? false;
    final cats = ref.watch(productCategoriesProvider);
    final counts = ref.watch(categoryCountsProvider).value ?? const {};
    final l = context.l10n;
    final dd = context.dd;
    final cs = dd.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(DdSpace.s24, DdSpace.s4, DdSpace.s24, DdSpace.s20),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (canEdit)
          Align(
            alignment: Alignment.centerLeft,
            child: PBtn(
              variant: DdButtonVariant.secondary,
              icon: DdIcons.folderPlus,
              onPressed: () => showCategoryEditDialog(context),
              label: l.prodNewCategory,
            ),
          ),
        const SizedBox(height: DdSpace.s12),
        Flexible(
          child: AsyncView<List<Category>>(
            value: cats,
            data: (list) {
              if (_local != null && _local!.length == list.length) list = _local!;
              if (list.isEmpty) {
                return DdEmptyState(
                  title: l.prodNoCategoriesYet,
                  message: l.prodCategoriesHint,
                );
              }
              return Container(
                constraints: const BoxConstraints(minHeight: 120, maxHeight: 520),
                decoration: BoxDecoration(
                  borderRadius: DdRadius.borderLg,
                  border: Border.all(color: cs.borderDefault),
                ),
                clipBehavior: Clip.antiAlias,
                child: ReorderableListView.builder(
                  shrinkWrap: true,
                  buildDefaultDragHandles: false,
                  itemCount: list.length,
                  onReorder: !canEdit
                      ? (_, _) {}
                      : (from, to) {
                          final l = [...list];
                          if (to > from) to--;
                          l.insert(to, l.removeAt(from));
                          setState(() => _local = l);
                          ref
                              .read(productsRepoProvider)
                              .reorderCategories([for (final c in l) c.id]).whenComplete(() {
                            if (mounted) setState(() => _local = null);
                          });
                        },
                  itemBuilder: (_, i) {
                    final c = list[i];
                    return Material(
                      key: ValueKey(c.id),
                      color: cs.surface,
                      child: Container(
                        constraints: const BoxConstraints(minHeight: DdSizesTokens.controlLg),
                        padding: const EdgeInsets.symmetric(horizontal: DdSpace.s8, vertical: DdSpace.s2),
                        decoration: BoxDecoration(
                          border: i == list.length - 1 ? null : Border(bottom: BorderSide(color: cs.borderSubtle)),
                        ),
                        child: Row(children: [
                          if (canEdit)
                            ReorderableDragStartListener(
                              index: i,
                              child: Padding(
                                padding: const EdgeInsets.all(DdSpace.s4),
                                child: DdIcon(DdIcons.gripVertical, size: DdSizesTokens.iconSm, color: cs.textTertiary),
                              ),
                            )
                          else
                            const SizedBox(width: DdSpace.s8),
                          const SizedBox(width: DdSpace.s4),
                          CategoryDot(color: c.color, size: 10),
                          const SizedBox(width: DdSpace.s8),
                          Expanded(
                            child: Text(c.name,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: dd.type.bodyStrong.copyWith(color: cs.textPrimary)),
                          ),
                          const SizedBox(width: DdSpace.s8),
                          Text(l.prodCountLabel('${counts[c.id] ?? 0}'),
                              style: dd.type.bodySm.copyWith(
                                  color: cs.textTertiary, fontFeatures: const [FontFeature.tabularFigures()])),
                          if (canEdit) ...[
                            const SizedBox(width: DdSpace.s8),
                            PIconBtn(
                                small: true,
                                icon: DdIcons.pencil,
                                tooltip: l.commonEdit,
                                onPressed: () => showCategoryEditDialog(context, category: c)),
                            PIconBtn(
                                small: true,
                                icon: DdIcons.trash,
                                tooltip: l.commonDelete,
                                onPressed: () => _delete(c, list)),
                          ],
                        ]),
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ),
        if (canEdit)
          Padding(
            padding: const EdgeInsets.only(top: DdSpace.s12),
            child: Text(l.prodCategoriesFooter('${counts[null] ?? 0}'),
                style: dd.type.bodySm.copyWith(color: cs.textTertiary)),
          ),
      ]),
    );
  }
}
