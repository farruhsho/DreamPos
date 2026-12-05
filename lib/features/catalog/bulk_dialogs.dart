import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database.dart';
import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../core/design/design.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../../modules/m04_catalog/domain/phone_name_convert.dart';
import '../../modules/m04_catalog/domain/product_logic.dart';
import 'phone_names_dialog.dart';
import 'phone_specs_ui.dart';
import 'price_labels.dart';
import 'product_ui.dart';
import 'product_widgets.dart';
import '../../modules/m04_catalog/data/products_repo.dart';

/// Moves the selected products to another category. Returns true if applied.
Future<bool> showBulkCategoryDialog(BuildContext context, WidgetRef ref, Set<String> ids) async {
  final cats = ref.read(productCategoriesProvider).value ?? const <Category>[];
  final l = context.l10n;
  String? target;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setS) => AlertDialog(
        title: Row(children: [
          const PIconTile(DdIcons.folder),
          const SizedBox(width: DdSpace.s12),
          Expanded(
            child: Text(l.prodBulkCategoryTitle('${ids.length}'),
                style: c.dd.type.heading2.copyWith(color: c.dd.colors.textPrimary)),
          ),
        ]),
        content: SizedBox(
          width: 400,
          child: DdField(
            label: l.prodNewCategory,
            child: DropdownButtonFormField<String?>(
              initialValue: target,
              isExpanded: true,
              items: [
                DropdownMenuItem(value: null, child: Text(l.prodNoCategory)),
                for (final cat in cats)
                  DropdownMenuItem(
                    value: cat.id,
                    child: Row(children: [
                      CategoryDot(color: cat.color),
                      const SizedBox(width: DdSpace.s8),
                      Flexible(child: Text(cat.name, overflow: TextOverflow.ellipsis)),
                    ]),
                  ),
              ],
              onChanged: (v) => setS(() => target = v),
            ),
          ),
        ),
        actions: [
          PBtn(variant: DdButtonVariant.ghost, onPressed: () => Navigator.pop(c, false), label: l.commonCancel),
          PBtn(onPressed: () => Navigator.pop(c, true), label: l.commonApply),
        ],
      ),
    ),
  );
  if (ok != true || !context.mounted) return false;
  return runGuarded(
    context,
    () => ref
        .read(productsRepoProvider)
        .setCategory(ids, target, userId: ref.read(sessionProvider)?.user.id),
    success: l.prodBulkCategoryDone('${ids.length}'),
  );
}

/// Bulk retail price change by percent with rounding, preview and confirm.
Future<bool> showBulkPriceDialog(BuildContext context, Set<String> ids) async {
  final r = await showFormDialog<bool>(context,
      title: context.l10n.prodBulkPriceTitle, width: 720, child: _BulkPriceDialog(ids: ids));
  return r ?? false;
}

class _BulkPriceDialog extends ConsumerStatefulWidget {
  const _BulkPriceDialog({required this.ids});
  final Set<String> ids;

  @override
  ConsumerState<_BulkPriceDialog> createState() => _BulkPriceDialogState();
}

class _BulkPriceDialogState extends ConsumerState<_BulkPriceDialog> {
  final _pct = TextEditingController();
  late final Future<List<Product>> _products = ref.read(productsRepoProvider).byIds(widget.ids);
  late int _step = Money.currency.decimals == 0 ? 100 : 1;
  RoundMode _mode = RoundMode.nearest;
  bool _busy = false;

  @override
  void dispose() {
    _pct.dispose();
    super.dispose();
  }

  double? get _percent {
    final v = parseDecimal(_pct.text);
    if (v == null || v <= -100 || v > 1000) return null;
    return v;
  }

  Future<void> _apply(List<Product> products) async {
    if (_busy) return; // Enter pressed twice
    final pct = _percent;
    final l = context.l10n;
    if (pct == null || pct == 0) {
      showError(context, l.prodBulkPctError);
      return;
    }
    final map = {
      for (final p in products) p.id: applyPercentChange(p.price, pct, step: _step, mode: _mode),
    };
    final changed = products.where((p) => map[p.id] != p.price).length;
    if (changed == 0) {
      showError(context, l.prodBulkNoChange);
      return;
    }
    _busy = true;
    final ok = await confirm(context,
        title: l.prodBulkPriceConfirmQ('$changed'),
        message: l.prodBulkPriceConfirmMessage,
        ok: l.prodChangePrices);
    if (!mounted) return;
    if (!ok) {
      setState(() => _busy = false);
      return;
    }
    setState(() {});
    final sign = pct > 0 ? '+' : '';
    final success = await runGuarded(
      context,
      () => ref.read(productsRepoProvider).applyPrices(map,
          userId: ref.read(sessionProvider)?.user.id,
          // Audit note is stored in the DB: stays Russian.
          note: 'массово $sign${formatPercent(pct)}, ' // l10n-ignore
              '${roundingStepLabel(_step, Money.currency, L.of('ru')).toLowerCase()}'),
      success: l.prodBulkPriceDone('$changed'),
    );
    if (!mounted) return;
    if (success) {
      Navigator.pop(context, true);
    } else {
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final canCost = ref.watch(sessionProvider)?.can(Perm.viewCost) ?? false;
    final l = context.l10n;
    final steps = roundingStepsMinor(Money.currency);
    if (!steps.contains(_step)) _step = steps.first;
    return Padding(
      padding: const EdgeInsets.fromLTRB(DdSpace.s24, DdSpace.s8, DdSpace.s24, DdSpace.s20),
      child: FutureBuilder<List<Product>>(
        future: _products,
        builder: (context, s) {
          if (s.hasError) return ErrorView(error: s.error!);
          if (!s.hasData) return const SizedBox(height: 200, child: LoadingView());
          final products = s.data!;
          final pct = _percent;
          final preview = [
            for (final p in products)
              (p, pct == null ? p.price : applyPercentChange(p.price, pct, step: _step, mode: _mode)),
          ];
          final changed = preview.where((e) => e.$2 != e.$1.price).length;
          final belowCost = preview.where((e) => e.$1.costPrice > 0 && e.$2 < e.$1.costPrice).length;
          final tertiary = TextStyle(color: c.textTertiary);
          return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            FieldRow(children: [
              DdTextField(
                label: l.prodChangePct,
                controller: _pct,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,\-−]'))],
                numeric: true,
                hint: l.prodChangePctHint,
                helper: l.prodChangePctHelper,
                suffixText: '%',
                errorText: _pct.text.isNotEmpty && pct == null ? l.prodChangePctRange : null,
                onChanged: (v) {
                  if (v.contains('−')) _pct.text = v.replaceAll('−', '-');
                  setState(() {});
                },
                onSubmitted: (_) => _apply(products),
              ),
              DdField(
                label: l.prodRounding,
                child: DropdownButtonFormField<int>(
                  initialValue: _step,
                  items: [
                    for (final st in steps)
                      DropdownMenuItem(value: st, child: Text(roundingStepLabel(st, Money.currency, l))),
                  ],
                  onChanged: (v) => setState(() => _step = v ?? 1),
                ),
              ),
            ]),
            if (_step > 1) ...[
              const SizedBox(height: DdSpace.s12),
              SegmentedButton<RoundMode>(
                showSelectedIcon: false,
                segments: [for (final m in RoundMode.values) ButtonSegment(value: m, label: Text(m.labelIn(l)))],
                selected: {_mode},
                onSelectionChanged: (v) => setState(() => _mode = v.first),
              ),
            ],
            const SizedBox(height: DdSpace.s16),
            Wrap(spacing: DdSpace.s6, runSpacing: DdSpace.s6, children: [
              DdBadge(label: l.prodSelectedCount('${products.length}')),
              DdBadge(label: l.prodWillChange('$changed'), tone: DdTone.info),
              if (canCost && belowCost > 0)
                DdBadge(label: l.prodBelowCostCount('$belowCost'), tone: DdTone.danger),
            ]),
            const SizedBox(height: DdSpace.s12),
            Flexible(
              child: PMiniTable.builder(
                maxBodyHeight: 320,
                columns: [
                  PCol(l.commonProduct, flex: 4),
                  PCol(l.prodColWas, flex: 2, numeric: true),
                  PCol(l.prodColNow, flex: 2, numeric: true),
                  PCol(l.prodColDiff, flex: 2, numeric: true),
                  if (canCost) PCol(l.prodMargin, flex: 3, numeric: true),
                ],
                itemCount: preview.length,
                rowColor: (i) {
                  final (p, np) = preview[i];
                  return canCost && p.costPrice > 0 && np < p.costPrice ? c.dangerSubtle : null;
                },
                cellsBuilder: (i) {
                  final (p, np) = preview[i];
                  final diff = np != p.price;
                  final below = canCost && p.costPrice > 0 && np < p.costPrice;
                  final delta = p.price == 0 ? null : (np - p.price) / p.price * 100;
                  return [
                    Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                    Text(Money.format(p.price),
                        style: tertiary.copyWith(decoration: diff ? TextDecoration.lineThrough : null)),
                    Text(Money.format(np),
                        style: TextStyle(fontWeight: diff ? FontWeight.w600 : null, color: c.textPrimary)),
                    Text(
                      !diff || delta == null ? '—' : '${delta > 0 ? '+' : ''}${formatPercent(delta)}',
                      style: dd.type.delta.copyWith(color: !diff ? c.textTertiary : c.textSecondary),
                    ),
                    if (canCost)
                      Text(
                        '${formatPercent(marginPercent(p.price, p.costPrice))} → '
                        '${formatPercent(marginPercent(np, p.costPrice))}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: below ? c.dangerText : c.textSecondary),
                      ),
                  ];
                },
              ),
            ),
            const SizedBox(height: DdSpace.s20),
            Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              PBtn(variant: DdButtonVariant.ghost, onPressed: () => Navigator.pop(context, false), label: l.commonCancel),
              const SizedBox(width: DdSpace.s8),
              PBtn(
                onPressed: _busy || pct == null || changed == 0 ? null : () => _apply(products),
                loading: _busy,
                icon: DdIcons.percent,
                label: changed == 0 ? l.commonApply : l.prodApplyTo('$changed'),
              ),
            ]),
          ]);
        },
      ),
    );
  }
}

/// Gives store barcodes (R1, `201…`) to the products [ids] that have none,
/// or, when [ids] is null, to every active product without one; then offers
/// to print their price tags. Existing barcodes are never changed. Returns
/// true when codes were written.
Future<bool> generateBarcodesAction(BuildContext context, WidgetRef ref, {Set<String>? ids}) async {
  final repo = ref.read(productsRepoProvider);
  final l = context.l10n;
  final int count;
  try {
    count = await repo.countMissingBarcodes(ids: ids);
  } catch (e) {
    if (context.mounted) showError(context, e);
    return false;
  }
  if (!context.mounted) return false;
  if (count == 0) {
    showSuccess(context, l.prodGenBarcodesNone);
    return false;
  }
  final ok = await confirm(context,
      title: l.prodGenBarcodesQ, message: l.prodGenBarcodesMessage('$count'), ok: l.prodGenBarcodes);
  if (!ok || !context.mounted) return false;
  List<(String, String)> made = const [];
  final done = await runGuarded(context, () async {
    made = await repo.generateMissingBarcodes(ids: ids, userId: ref.read(sessionProvider)?.user.id);
  });
  if (!done || !context.mounted) return false;
  if (made.isEmpty) {
    showSuccess(context, l.prodGenBarcodesNone);
    return false;
  }
  final print = await confirm(context,
      title: l.prodGenBarcodesDone('${made.length}'),
      message: l.prodGenBarcodesDoneMessage,
      ok: l.prodGenBarcodesPrint,
      cancel: l.commonClose);
  if (print && context.mounted) {
    await showPriceLabelsDialog(context, {for (final m in made) m.$1});
  }
  return true;
}

/// «Привести телефоны к формату» (phone shops, the catalog's «Ещё»): every
/// active product whose name carries phone memory typed by hand («Poco C85
/// 5G 8/256 black») gets the chips-format name in the UI language («Poco C85
/// 5G, 256 ГБ, ОЗУ 8 ГБ, Чёрный»); the preview shows «было → станет» and the
/// ticked ones are renamed (synced and audited like an edit; barcodes,
/// prices and stock stay). Returns true when something was renamed.
Future<bool> convertPhoneNamesAction(BuildContext context, WidgetRef ref) async {
  final repo = ref.read(productsRepoProvider);
  final l = context.l10n;
  final List<ProductBrief> briefs;
  try {
    briefs = await repo.productBriefs();
  } catch (e) {
    if (context.mounted) showError(context, e);
    return false;
  }
  if (!context.mounted) return false;
  final items = planPhoneRenames(briefs, phoneSpecLabels(l), formats: phoneSpecLabelSets(l));
  if (items.isEmpty) {
    showSuccess(context, l.prodPhoneNamesNone);
    return false;
  }
  return showPhoneNamesPreview(context, items, apply: (chosen) async {
    var done = 0;
    final ok = await runGuarded(context, () async {
      done = await repo.renameProducts({for (final i in chosen) i.id: (from: i.from, to: i.to)},
          userId: ref.read(sessionProvider)?.user.id);
    });
    if (ok && context.mounted) {
      final skipped = chosen.length - done;
      showSuccess(context, skipped > 0 ? l.prodPhoneNamesSkipped('$done', '$skipped') : l.prodPhoneNamesDone('$done'));
    }
    return ok;
  });
}
