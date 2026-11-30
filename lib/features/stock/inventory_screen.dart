import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../core/design/design.dart';
import '../../core/widgets/widgets.dart';
import 'counts_tab.dart';
import 'movements_tab.dart';
import 'receipt_tab.dart';
import 'stock_tab.dart';
import 'writeoff_tab.dart';
import '../../l10n/l10n.dart';

/// Склад: остатки, приход, списание, инвентаризация, движения.
class InventoryScreen extends ConsumerWidget {
  const InventoryScreen({super.key});

  static List<Tab> tabs(AppLocalizations l) => [
    Tab(height: 40, text: l.invStockTab),
    Tab(height: 40, text: l.invReceipt),
    Tab(height: 40, text: l.invWriteoff),
    Tab(height: 40, text: l.invCount),
    Tab(height: 40, text: l.invMovements),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final session = ref.watch(sessionProvider);
    if (session == null || !session.can(Perm.stockOps)) {
      return PageScaffold(
        title: l.navInventory,
        body: DdEmptyState(
          kind: DdEmptyKind.noAccess,
          title: l.invNoAccess,
          message: l.invNoAccessMessage,
        ),
      );
    }
    final tabList = tabs(l);
    return DefaultTabController(
      length: tabList.length,
      child: PageScaffold(
        title: l.navInventory,
        padding: _bodyPadding(context),
        bottom: TabBar(
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          // First label lines up with the page title and body (gutter).
          // PageScaffold already insets the tab bar by the page gutter.
          padding: EdgeInsets.zero,
          labelPadding: const EdgeInsets.symmetric(horizontal: DdSpace.s12),
          labelStyle: context.dd.type.bodyStrong,
          unselectedLabelStyle: context.dd.type.bodyStrong,
          tabs: tabList,
        ),
        body: const TabBarView(
          physics: NeverScrollableScrollPhysics(),
          children: [StockTab(), ReceiptTab(), WriteOffTab(), CountsTab(), MovementsTab()],
        ),
      ),
    );
  }
}

/// Page gutter at the sides (16 / 24 / 40) and below; `s16` under the tabs.
EdgeInsets _bodyPadding(BuildContext context) {
  final g = ddPageGutter(context);
  return EdgeInsets.fromLTRB(g, DdSpace.s16, g, g);
}
