import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database.dart';
import '../../core/money.dart';
import '../../core/providers.dart';
import '../../core/design/design.dart';
import '../../core/permissions.dart';
import '../../core/widgets/pickers.dart';
import '../../core/widgets/widgets.dart';
import '../../modules/m06_stock/application/inventory_logic.dart';
import 'receipt_document.dart';
import 'stock_dialogs.dart';
import 'stock_tab.dart' show InvChipBar;
import 'stock_ui.dart';
import '../../l10n/l10n.dart';

/// Filter for the stock movement journal.
class MovementQuery {
  const MovementQuery({this.type, this.productId, this.from, this.to});
  final String? type;
  final String? productId;
  final DateTime? from;
  final DateTime? to; // exclusive

  @override
  bool operator ==(Object other) =>
      other is MovementQuery &&
      other.type == type &&
      other.productId == productId &&
      other.from == from &&
      other.to == to;
  @override
  int get hashCode => Object.hash(type, productId, from, to);
}

const movementsLimit = 500;

final movementsProvider = StreamProvider.family<List<StockMovement>, MovementQuery>((ref, q) {
  final db = ref.watch(databaseProvider);
  final sel = db.select(db.stockMovements)..where((m) => m.deletedAt.isNull());
  if (q.type != null) sel.where((m) => m.type.equals(q.type!));
  if (q.productId != null) sel.where((m) => m.productId.equals(q.productId!));
  if (q.from != null) sel.where((m) => m.createdAt.isBiggerOrEqualValue(q.from!));
  if (q.to != null) sel.where((m) => m.createdAt.isSmallerThanValue(q.to!));
  sel
    ..orderBy([(m) => OrderingTerm.desc(m.createdAt)])
    ..limit(movementsLimit);
  return sel.watch();
});

/// The movements of [q] with their products and the filter's product
/// (deleted ones too, live): the names, units and the current stock line.
/// A new list comes with its products, and the previous pair stays on
/// screen while they are read, so a row never shows without its name.
typedef MovementRows = ({List<StockMovement> list, Map<String, Product> products});

final movementRowsProvider = StreamProvider.autoDispose.family<MovementRows, MovementQuery>((ref, q) async* {
  final list = await ref.watch(movementsProvider(q).future);
  yield* watchProductsById(ref.watch(databaseProvider), InvIds([q.productId, ...list.map((m) => m.productId)]))
      .map((products) => (list: list, products: products));
});

enum _Period {
  today,
  week,
  month,
  all,
  custom;

  String labelIn(AppLocalizations l) => switch (this) {
    _Period.today => l.commonToday,
    _Period.week => l.invDays7,
    _Period.month => l.invDays30,
    _Period.all => l.invAllTime,
    _Period.custom => l.invPeriodCustom,
  };
}

/// «Движения» ↔ STK-03: stock movement journal in one list card.
class MovementsTab extends ConsumerStatefulWidget {
  const MovementsTab({super.key});
  @override
  ConsumerState<MovementsTab> createState() => _MovementsTabState();
}

class _MovementsTabState extends ConsumerState<MovementsTab> {
  String? _type;
  Product? _product;
  _Period _period = _Period.week;
  DateTimeRange? _range;

  MovementQuery get _query {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final (from, to) = switch (_period) {
      _Period.today => (today, null),
      _Period.week => (today.subtract(const Duration(days: 6)), null),
      _Period.month => (today.subtract(const Duration(days: 29)), null),
      _Period.all => (null, null),
      _Period.custom => (_range?.start, _range?.end.add(const Duration(days: 1))),
    };
    return MovementQuery(type: _type, productId: _product?.id, from: from, to: to);
  }

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final r = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 5),
      lastDate: now,
      initialDateRange: _range,
      helpText: context.l10n.invMovementsPeriod,
    );
    if (r != null) {
      setState(() {
        _range = r;
        _period = _Period.custom;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    final canCost = ref.watch(sessionProvider)?.can(Perm.viewCost) ?? false;
    final q = _query;
    final rows = ref.watch(movementRowsProvider(q));
    final products = rows.value?.products ?? const <String, Product>{};
    final users = ref.watch(invUserNamesProvider).value ?? const {};
    final receiptNumbers = ref.watch(goodsReceiptNumbersProvider).value ?? const <String, String>{};
    // Filter-bar select (`dd-select--sm`): no visible label, as in the
    // canvas; «Все типы» names the filter, the label is for screen readers.
    final typeField = Semantics(
      label: l.invType,
      child: DropdownButtonFormField<String?>(
        initialValue: _type,
        isExpanded: true,
        isDense: true,
        icon: DdIcon(DdIcons.chevronDown, size: DdSizesTokens.iconSm, color: c.textTertiary),
        decoration: const InputDecoration(
          isDense: true,
          contentPadding: EdgeInsets.symmetric(horizontal: DdSpace.s12, vertical: DdSpace.s8),
        ),
        items: [
          DropdownMenuItem(value: null, child: Text(l.invAllTypes)),
          for (final e in movementTypeLabelsOf(l).entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
        ],
        onChanged: (v) => setState(() => _type = v),
      ),
    );
    // Product as a dd-chip: active (removable) when a product is set.
    final active = _product != null;
    final productChip = InputChip(
      selected: active,
      showCheckmark: false,
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      backgroundColor: c.surface,
      selectedColor: c.primarySubtle,
      side: BorderSide(color: active ? c.primaryBorder : c.borderDefault),
      shape: const StadiumBorder(),
      avatar: DdIcon(DdIcons.package, size: DdSizesTokens.iconXs, color: active ? c.primaryText : c.textSecondary),
      label: Text(
        _product?.name ?? l.invAllProducts,
        overflow: TextOverflow.ellipsis,
        style: t.label.copyWith(color: active ? c.primaryText : c.textSecondary),
      ),
      onPressed: () async {
        final p = await pickProduct(context, title: l.invFilterByProduct);
        if (p != null) setState(() => _product = p);
      },
      deleteIcon: DdIcon(DdIcons.x, size: DdSizesTokens.iconXs, color: c.primaryText),
      onDeleted: _product == null ? null : () => setState(() => _product = null),
      deleteButtonTooltipMessage: l.commonReset,
    );
    final periods = [
      for (final p in _Period.values)
        ddChoiceChip(
          context,
          icon: p == _Period.custom ? DdIcons.calendar : null,
          label: p == _Period.custom && _range != null && _period == _Period.custom
              ? '${formatDate(_range!.start)} – ${formatDate(_range!.end)}'
              : p.labelIn(l),
          selected: _period == p,
          onSelected: (_) => p == _Period.custom ? _pickRange() : setState(() => _period = p),
        ),
    ];
    // Phones: type + product on one line, periods as one scrolling chip row.
    final filters = context.isCompact
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: typeField),
                  const SizedBox(width: DdSpace.s8),
                  Flexible(child: productChip),
                ],
              ),
              const SizedBox(height: DdSpace.s8),
              InvChipBar(children: periods),
            ],
          )
        : Wrap(
            spacing: DdSpace.s8,
            runSpacing: DdSpace.s8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(width: 220, child: typeField),
              productChip,
              ...periods,
            ],
          );
    return DdListCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DdFilterBar(child: filters),
          Expanded(
            child: AsyncView(
              value: rows,
              onRetry: () => ref.invalidate(movementsProvider(q)),
              data: (pair) {
                final list = pair.list;
                if (list.isEmpty) {
                  return DdEmptyState(
                    kind: DdEmptyKind.noResults,
                    title: l.invNoMovements,
                    message: l.invChangeFiltersOrPeriod,
                  );
                }
                var inQty = 0.0, outQty = 0.0;
                for (final m in list) {
                  if (m.qty > 0) {
                    inQty += m.qty;
                  } else {
                    outQty += m.qty;
                  }
                }
                MovementRow rowOf(StockMovement m) {
                  final p = products[m.productId];
                  final reference = movementReference(m, receiptNumbers);
                  return MovementRow(
                    m: m,
                    unit: p?.unit ?? 'pcs',
                    productName: p?.name ?? l.invDeletedProduct,
                    userName: users[m.userId],
                    reference: reference,
                    onTap: reference == null ? null : () => showReceiptDocument(context, m.refId!),
                  );
                }

                final rows = [for (final m in list) rowOf(m)];
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // `dd-filterbar__summary`: records count (+ in/out).
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s8),
                      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.borderSubtle))),
                      child: Text(
                        [
                          list.length >= movementsLimit
                              ? l.invRecordsLimited('${list.length}', '$movementsLimit')
                              : l.invRecords('${list.length}'),
                          if (_product != null) l.invInOut(Qty.format(inQty), Qty.format(outQty)),
                        ].join(' · '),
                        style: t.bodySm.copyWith(color: c.textTertiary),
                      ),
                    ),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, box) {
                          if (box.maxWidth >= 900) {
                            return MovementTable(
                              rows: rows,
                              showProduct: true,
                              showUser: true,
                              showCost: canCost && box.maxWidth >= 1100,
                            );
                          }
                          return ListView.builder(
                            itemCount: rows.length,
                            itemBuilder: (context, i) => DecoratedBox(
                              decoration: BoxDecoration(
                                border: i == 0 ? null : Border(top: BorderSide(color: c.borderSubtle)),
                              ),
                              child: rows[i].tile(),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          if (_product != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s8),
              decoration: BoxDecoration(
                color: c.surface2,
                border: Border(top: BorderSide(color: c.borderDefault)),
              ),
              child: Text(
                l.invCurrentStockOf(
                  _product!.name,
                  Qty.format(products[_product!.id]?.stockQty ?? _product!.stockQty, _product!.unit),
                ),
                style: t.bodyStrong.copyWith(color: c.textPrimary),
              ),
            ),
        ],
      ),
    );
  }
}
