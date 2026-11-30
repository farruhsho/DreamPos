import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../core/design/design.dart';
import '../../core/widgets/widgets.dart';
import 'orders_tab.dart';
import 'price_tab.dart';
import 'reorder_tab.dart';
import 'suppliers_tab.dart';
import '../../l10n/l10n.dart';

/// Закупки: поставщики, заказы, автозаказ, контроль закупочных цен.
class PurchasingScreen extends ConsumerWidget {
  const PurchasingScreen({super.key});

  static List<Tab> tabsOf(AppLocalizations l) => [
    Tab(height: 40, text: l.purTabSuppliers),
    Tab(height: 40, text: l.purTabOrders),
    Tab(height: 40, text: l.purTabReorder),
    Tab(height: 40, text: l.purTabPrices),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final session = ref.watch(sessionProvider);
    if (session == null || !session.can(Perm.purchasing)) {
      return PageScaffold(
        title: l.purTitle,
        body: DdEmptyState(
          kind: DdEmptyKind.noAccess,
          title: l.purNoAccess,
          message: l.purNoAccessMessage,
        ),
      );
    }
    final tabs = tabsOf(l);
    return DefaultTabController(
      length: tabs.length,
      child: PageScaffold(
        title: l.purTitle,
        padding: _bodyPadding(context),
        bottom: TabBar(
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          // PageScaffold already insets the tab bar by the page gutter.
          padding: EdgeInsets.zero,
          labelPadding: const EdgeInsets.symmetric(horizontal: DdSpace.s12),
          labelStyle: context.dd.type.bodyStrong,
          unselectedLabelStyle: context.dd.type.bodyStrong,
          tabs: tabs,
        ),
        body: const TabBarView(
          physics: NeverScrollableScrollPhysics(),
          children: [SuppliersTab(), OrdersTab(), ReorderTab(), PriceControlTab()],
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
