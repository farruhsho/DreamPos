import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database.dart';
import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../core/design/design.dart';
import '../../core/widgets/pickers.dart';
import '../../core/widgets/widgets.dart';
import '../../modules/m06_stock/application/inventory_logic.dart';
import 'stock_dialogs.dart';
import 'stock_ui.dart';
import '../../l10n/l10n.dart';

final _recentWriteOffsProvider = StreamProvider<List<StockMovement>>((ref) {
  final db = ref.watch(databaseProvider);
  final since = DateTime.now().subtract(const Duration(days: 30));
  return (db.select(db.stockMovements)
        ..where((m) => m.type.equals('writeoff') & m.createdAt.isBiggerOrEqualValue(since))
        ..orderBy([(m) => OrderingTerm.desc(m.createdAt)])
        ..limit(300))
      .watch();
});

/// The write-offs listed with their products (deleted ones too, live): a
/// new list comes with its products, and the previous pair stays on screen
/// while they are read, so a row never shows without its name.
final _writeOffRowsProvider =
    StreamProvider.autoDispose<({List<StockMovement> list, Map<String, Product> products})>((ref) async* {
  final list = await ref.watch(_recentWriteOffsProvider.future);
  yield* watchProductsById(ref.watch(databaseProvider), InvIds(list.map((m) => m.productId)))
      .map((products) => (list: list, products: products));
});

/// «Списание» ↔ STK-16 (form card) + STK-15 (journal of recent write-offs).
class WriteOffTab extends ConsumerWidget {
  const WriteOffTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final form = DdCard(
      title: l.invNewWriteoff,
      child: WriteOffForm(pickProduct: () => pickProduct(context, title: l.invWhatToWriteOff)),
    );
    const recent = _Recent();
    final gap = context.isCompact ? DdSpace.s16 : DdSpace.s24;
    return LayoutBuilder(
      builder: (context, c) {
        if (c.maxWidth >= 1000) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 2, child: SingleChildScrollView(child: form)),
              SizedBox(width: gap),
              const Expanded(flex: 3, child: SingleChildScrollView(child: recent)),
            ],
          );
        }
        return ListView(
          children: [
            form,
            SizedBox(height: gap),
            recent,
          ],
        );
      },
    );
  }
}

/// STK-15 card: title, total at cost (`moneyNegative`) in the header, then a
/// compact table on wide cards or `cp-item` rows on narrow ones.
class _Recent extends ConsumerWidget {
  const _Recent();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    final canCost = ref.watch(sessionProvider)?.can(Perm.viewCost) ?? false;
    final value = ref.watch(_writeOffRowsProvider);
    final products = value.value?.products ?? const <String, Product>{};
    final users = ref.watch(invUserNamesProvider).value ?? const {};
    final list = value.value?.list ?? const <StockMovement>[];
    final total = list.fold<int>(0, (s, m) => s + lineValue(-m.qty, m.unitCost));
    return DdListCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(DdSpace.s20, DdSpace.s16, DdSpace.s20, DdSpace.s12),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: DdSpace.s12,
              runSpacing: DdSpace.s4,
              children: [
                Text(l.invWriteoffs30, style: t.heading3.copyWith(color: c.textPrimary)),
                if (canCost && list.isNotEmpty)
                  Text(
                    l.invTotalAtCost(Money.format(total)),
                    style: t.numericStrong.copyWith(color: c.moneyNegative),
                  ),
              ],
            ),
          ),
          AsyncView(
            value: value,
            data: (pair) {
              final list = pair.list;
              if (list.isEmpty) {
                return DdEmptyState(title: l.invNoWriteoffs30);
              }
              final rows = [
                for (final m in list.take(100))
                  MovementRow(
                    m: m,
                    unit: products[m.productId]?.unit ?? 'pcs',
                    productName: products[m.productId]?.name ?? '—',
                    userName: users[m.userId],
                  ),
              ];
              return LayoutBuilder(
                builder: (context, box) {
                  if (box.maxWidth >= 640) {
                    return MovementTable(
                      rows: rows,
                      showType: false,
                      showProduct: true,
                      showUser: true,
                      showValue: canCost,
                      showAfter: false,
                      scrollable: false,
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (i, r) in rows.indexed)
                        DecoratedBox(
                          decoration: BoxDecoration(
                            border: Border(top: BorderSide(color: i == 0 ? c.borderDefault : c.borderSubtle)),
                          ),
                          child: r.tile(showType: false),
                        ),
                    ],
                  );
                },
              );
            },
          ),
        ],
      ),
    );
  }
}
