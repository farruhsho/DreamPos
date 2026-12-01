import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/subscription_ui.dart' show SubFeature, ensureFeature, ensureNewDocumentsAllowed;
import '../../core/db/database.dart';
import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../core/reorder.dart';
import '../../core/design/design.dart';
import '../../core/widgets/widgets.dart';
import '../stock/stock_ui.dart';
import '../../modules/m07_purchasing/application/purchasing_logic.dart';
import '../../l10n/l10n.dart';

const _noSupplier = '';

class _Row {
  _Row(this.s) : qty = TextEditingController(text: Qty.format(s.suggestedQty));
  final ReorderSuggestion s;
  final TextEditingController qty;
  bool selected = true;
  double get q => QtyField.parse(qty.text) ?? 0;
}

/// «Автозаказ» ↔ PUR-05: what to buy, based on sales velocity and minimum stock.
class ReorderTab extends ConsumerStatefulWidget {
  const ReorderTab({super.key});
  @override
  ConsumerState<ReorderTab> createState() => _ReorderTabState();
}

class _ReorderTabState extends ConsumerState<ReorderTab> {
  late final _days = TextEditingController();
  int _target = defaultReorderTargetDays;
  int _lead = defaultReorderLeadDays;
  List<_Row>? _rows;
  Object? _error;
  bool _busy = false;
  final _assign = <String, String>{}; // group(no supplier) -> chosen supplier

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final db = ref.read(databaseProvider);
    _target = parseReorderDays(await db.getSetting(reorderTargetDaysKey), defaultReorderTargetDays, min: 1);
    _lead = parseReorderDays(await db.getSetting(reorderLeadDaysKey), defaultReorderLeadDays);
    _days.text = '$_target';
    await _load();
  }

  @override
  void dispose() {
    _days.dispose();
    for (final r in _rows ?? const <_Row>[]) {
      r.qty.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final old = _rows;
    setState(() {
      _error = null;
      _rows = null;
    });
    // Old rows are off screen now; release their controllers after the frame.
    if (old != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final r in old) {
          r.qty.dispose();
        }
      });
    }
    try {
      final list = await ref.read(purchasingRepoProvider).reorderSuggestions(targetDays: _target, leadDays: _lead);
      if (!mounted) return;
      setState(() => _rows = [for (final s in list) _Row(s)]);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _applyDays() async {
    if (_rows == null && _error == null) return; // already loading
    final d = int.tryParse(_days.text.trim());
    if (d == null || d < 1 || d > 365) {
      showError(context, context.l10n.purReorderDaysInvalid);
      return;
    }
    _target = d;
    await ref.read(databaseProvider).setSetting(reorderTargetDaysKey, '$d');
    await _load();
  }

  Future<void> _createOrders(Map<String, List<_Row>> groups, Map<String, String> names) async {
    // R3: new purchase orders need the feature and a valid subscription.
    if (!ensureNewDocumentsAllowed(context, ref) || !ensureFeature(context, ref, SubFeature.purchasing)) return;
    final payload = <String, List<PoLineInput>>{};
    var skipped = 0;
    for (final e in groups.entries) {
      final sel = e.value.where((r) => r.selected && r.q > 0).toList();
      if (sel.isEmpty) continue;
      final sid = e.key == _noSupplier ? _assign[_noSupplier] : e.key;
      if (sid == null || !names.containsKey(sid)) {
        skipped += sel.length;
        continue;
      }
      for (final r in sel) {
        if (!Qty.isFractional(r.s.product.unit) && r.q != r.q.roundToDouble()) {
          showError(context, context.l10n.purErrWholeQty(r.s.product.name));
          return;
        }
      }
      final lines = payload.putIfAbsent(sid, () => []);
      for (final r in sel) {
        final ex = lines.firstWhereOrNull((l) => l.productId == r.s.product.id);
        if (ex == null) lines.add(PoLineInput(productId: r.s.product.id, qty: r.q, unitCost: r.s.product.costPrice));
      }
    }
    if (payload.isEmpty) {
      showError(
        context,
        skipped > 0 ? context.l10n.purReorderAssignSupplier : context.l10n.purReorderNothingSelected,
      );
      return;
    }
    final loc = context.l10n;
    final ok = await confirm(
      context,
      title: loc.purReorderConfirmTitle,
      message:
          '${loc.purReorderConfirmHead('${payload.length}')}\n'
          '${payload.entries.map((e) => loc.purReorderConfirmLine('${names[e.key]}', '${e.value.length}')).join('\n')}'
          '${skipped > 0 ? '\n\n${loc.purReorderSkipped('$skipped')}' : ''}',
      ok: loc.commonCreate,
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    final done = await runGuarded(
      context,
      () => ref
          .read(purchasingRepoProvider)
          .createOrdersFromSuggestions(payload, userId: ref.read(sessionProvider)?.user.id),
      success: loc.purReorderCreated('${payload.length}'),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (done) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    final suppliers = ref.watch(purSuppliersProvider).value ?? const <Supplier>[];
    final names = {for (final s in suppliers) s.id: s.name};
    final canCost = ref.watch(sessionProvider)?.can(Perm.viewCost) ?? false;
    // `pu-params`: days field, «Пересчитать» and the hint.
    final toolbar = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: DdSpace.s12,
          runSpacing: DdSpace.s8,
          crossAxisAlignment: WrapCrossAlignment.end,
          children: [
            SizedBox(
              width: 200,
              child: DdTextField(
                label: l.purReorderDaysLabel,
                controller: _days,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                style: t.body.merge(t.numeric).copyWith(color: c.textPrimary),
                suffixText: l.purDaysSuffix,
                onSubmitted: (_) => _applyDays(),
              ),
            ),
            OutlinedButton.icon(
              onPressed: _applyDays,
              icon: const DdIcon(DdIcons.refresh, size: DdSizesTokens.iconSm),
              label: Text(l.purRecalculate),
            ),
          ],
        ),
        const SizedBox(height: DdSpace.s8),
        Text(l.purReorderHint('$_lead'), style: t.caption.copyWith(color: c.textTertiary)),
      ],
    );

    Widget body;
    if (_error != null) {
      body = ErrorView(error: _error!, onRetry: _load);
    } else if (_rows == null) {
      body = const LoadingView();
    } else if (_rows!.isEmpty) {
      body = DdEmptyState(title: l.purReorderEmpty, message: l.purReorderEmptyMessage);
    } else {
      final groups = groupBy<_Row, String>(_rows!, (r) {
        final sid = r.s.product.supplierId;
        return sid != null && names.containsKey(sid) ? sid : _noSupplier;
      });
      final keys = groups.keys.toList()
        ..sort(
          (a, b) => a == _noSupplier
              ? 1
              : b == _noSupplier
              ? -1
              : (names[a] ?? '').compareTo(names[b] ?? ''),
        );
      final selected = _rows!.where((r) => r.selected && r.q > 0).toList();
      final selectedCount = selected.length;
      final selectedSum = selected.fold<int>(0, (s, r) => s + (r.q * r.s.product.costPrice).round());
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // `dd-bulkbar`: selected count (+ sum) and «Создать заказы».
          Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s8),
            decoration: BoxDecoration(
              color: c.primarySubtle,
              border: Border(bottom: BorderSide(color: c.primaryBorder)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text.rich(
                    TextSpan(children: [
                      TextSpan(text: l.purSelectedCount('$selectedCount')),
                      if (canCost && selectedCount > 0)
                        TextSpan(
                          text: '  ·  ≈ ${Money.format(selectedSum)}',
                          style: t.body.merge(t.numeric).copyWith(color: c.textSecondary),
                        ),
                    ]),
                    style: t.bodyStrong.copyWith(color: c.textPrimary),
                  ),
                ),
                FilledButton.icon(
                  onPressed: _busy || selectedCount == 0 ? null : () => _createOrders(groups, names),
                  icon: const DdIcon(DdIcons.packagePlus, size: DdSizesTokens.iconSm),
                  label: Text(l.purCreateOrders),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(children: [for (final k in keys) _group(k, groups[k]!, suppliers, names, canCost)]),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        toolbar,
        SizedBox(height: context.isCompact ? DdSpace.s16 : DdSpace.s24),
        Expanded(child: DdListCard(child: body)),
      ],
    );
  }

  /// `pu-group`: a `surface2` header (checkbox, supplier, count, ≈ total);
  /// the unassigned group also gets the supplier select.
  Widget _group(String key, List<_Row> rows, List<Supplier> suppliers, Map<String, String> names, bool canCost) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    final total = rows.where((r) => r.selected).fold<int>(0, (s, r) => s + (r.q * r.s.product.costPrice).round());
    final allSel = rows.every((r) => r.selected);
    final chosen = rows.where((r) => r.selected).length;
    final unassigned = key == _noSupplier;
    final assigned = names.containsKey(_assign[_noSupplier]);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          constraints: const BoxConstraints(minHeight: 40),
          padding: const EdgeInsets.symmetric(horizontal: DdSpace.s8),
          decoration: BoxDecoration(
            color: c.surface2,
            border: Border(bottom: BorderSide(color: c.borderSubtle)),
          ),
          child: Row(
            children: [
              Checkbox(
                value: allSel,
                onChanged: (v) => setState(() {
                  for (final r in rows) {
                    r.selected = v ?? false;
                  }
                }),
              ),
              Flexible(
                child: Text(
                  unassigned ? l.purNoSupplier : names[key] ?? '—',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.bodyStrong.copyWith(color: c.textPrimary),
                ),
              ),
              const SizedBox(width: DdSpace.s8),
              Text('$chosen / ${rows.length}', style: t.bodySm.merge(t.numeric).copyWith(color: c.textTertiary)),
              const Spacer(),
              if (canCost)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: DdSpace.s8),
                  child: Text('≈ ${Money.format(total)}', style: t.numericStrong.copyWith(color: c.textPrimary)),
                ),
            ],
          ),
        ),
        if (unassigned)
          Padding(
            padding: const EdgeInsets.fromLTRB(DdSpace.s16, DdSpace.s12, DdSpace.s16, DdSpace.s8),
            child: DdField(
              label: l.purOrderFromSupplier,
              helper: l.purNoSupplierHelper,
              child: DropdownButtonFormField<String>(
                key: ValueKey('assign${suppliers.length}'),
                isExpanded: true,
                icon: DdIcon(DdIcons.chevronDown, size: DdSizesTokens.iconSm, color: c.textTertiary),
                decoration: InputDecoration(
                  // Unset: the warning outline from the artboard.
                  enabledBorder: assigned
                      ? null
                      : OutlineInputBorder(
                          borderRadius: DdRadius.borderMd,
                          borderSide: BorderSide(color: c.warningBorder),
                        ),
                ),
                initialValue: assigned ? _assign[_noSupplier] : null,
                items: [
                  for (final s in suppliers)
                    DropdownMenuItem(
                      value: s.id,
                      child: Text(s.name, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (v) => setState(() => v == null ? _assign.remove(_noSupplier) : _assign[_noSupplier] = v),
              ),
            ),
          ),
        for (final r in rows) _row(r, canCost),
      ],
    );
  }

  Widget _row(_Row r, bool canCost) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    final p = r.s.product;
    final cover = r.s.daysOfCover;
    final urgent = p.stockQty <= 0 || (cover != null && cover < 3);
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Flexible(
              child: Text(p.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.body.copyWith(color: c.textPrimary)),
            ),
            if (urgent) ...[const SizedBox(width: DdSpace.s8), DdBadge(label: l.purUrgent, tone: DdTone.danger)],
          ],
        ),
        Text(
          [
            l.purStockValue(Qty.format(p.stockQty, p.unit)),
            if (p.minStock > 0) l.purMinValue(Qty.format(p.minStock)),
            l.purSalesPerDay(r.s.avgDaily.toStringAsFixed(r.s.avgDaily >= 10 ? 0 : 2).replaceAll('.', ',')),
            cover == null
                ? l.purNoSales
                : l.purCoverDays(cover.toStringAsFixed(cover >= 10 ? 0 : 1).replaceAll('.', ',')),
            if (r.s.onOrder > 0) l.purOnOrderValue(Qty.format(r.s.onOrder)),
            l.purReorderTargetValue(Qty.format(r.s.target, p.unit)),
          ].join(' · '),
          style: t.bodySm.copyWith(color: urgent ? c.dangerText : c.textTertiary),
        ),
      ],
    );
    final qty = SizedBox(
      width: 110,
      child: TextField(
        controller: r.qty,
        enabled: r.selected,
        textAlign: TextAlign.right,
        style: t.body.merge(t.numeric).copyWith(color: c.textPrimary),
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          isDense: true,
          suffixText: Qty.unitLabel(p.unit),
          errorText: r.selected && _qtyError(r) != null ? _qtyError(r) : null,
        ),
        onChanged: (_) => setState(() {}),
      ),
    );
    final cost = canCost
        ? SizedBox(
            width: 110,
            child: Text(
              Money.format((r.q * p.costPrice).round()),
              textAlign: TextAlign.right,
              style: t.numeric.copyWith(color: r.selected ? c.textPrimary : c.textTertiary),
            ),
          )
        : null;
    final check = Checkbox(value: r.selected, onChanged: (v) => setState(() => r.selected = v ?? false));
    return Container(
      padding: const EdgeInsets.fromLTRB(DdSpace.s8, DdSpace.s6, DdSpace.s16, DdSpace.s6),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.borderSubtle))),
      child: LayoutBuilder(
        builder: (context, box) {
          if (box.maxWidth >= 560) {
            return Row(
              children: [
                check,
                Expanded(child: info),
                const SizedBox(width: DdSpace.s12),
                qty,
                if (cost != null) ...[const SizedBox(width: DdSpace.s12), cost],
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              check,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    info,
                    const SizedBox(height: DdSpace.s4),
                    Row(children: [qty, const Spacer(), ?cost]),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  String? _qtyError(_Row r) {
    final q = QtyField.parse(r.qty.text);
    if (q == null || q <= 0) return context.l10n.purQtyMoreThanZero;
    if (!Qty.isFractional(r.s.product.unit) && q != q.roundToDouble()) return context.l10n.purQtyWhole;
    return null;
  }
}
