import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../core/design/design.dart';
import '../../core/widgets/widgets.dart';
import '../../modules/m22_data/application/subscription_providers.dart' show phoneShopProvider;
import 'counts_tab.dart';
import 'imei_card.dart';
import 'movements_tab.dart';
import 'receipt_tab.dart';
import 'stock_phone.dart';
import 'stock_tab.dart';
import 'writeoff_tab.dart';
import '../../l10n/l10n.dart';

/// Склад: остатки, приход, списание, инвентаризация, движения.
class InventoryScreen extends ConsumerStatefulWidget {
  const InventoryScreen({super.key});

  static List<Tab> tabs(AppLocalizations l) => [
    Tab(height: 40, text: l.invStockTab),
    Tab(height: 40, text: l.invReceipt),
    Tab(height: 40, text: l.invWriteoff),
    Tab(height: 40, text: l.invCount),
    Tab(height: 40, text: l.invMovements),
  ];

  @override
  ConsumerState<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends ConsumerState<InventoryScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(
      length: 5,
      vsync: this,
      initialIndex: ref.read(stockPhoneSectionProvider)?.index ?? 0,
    );
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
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
    final tabList = InventoryScreen.tabs(l);
    // Phone: the tiles first (plan_final §3); a tile opens its tab, the back
    // arrow (and the system back) returns to the tiles. The tabs stay alive
    // behind the tiles, so a half-filled receipt or count survives a look
    // at the tiles.
    ref.listen(stockPhoneSectionProvider, (_, s) {
      if (s != null && _tabs.index != s.index) _tabs.index = s.index;
    });
    final phone = isPhoneWidth(context);
    final section = phone ? ref.watch(stockPhoneSectionProvider) : null;
    void toHub() => ref.read(stockPhoneSectionProvider.notifier).open(null);
    // «Узнать по IMEI» (phone shops; phones have the tile).
    final imeiLookup = !phone && ref.watch(phoneShopProvider)
        ? [
            OutlinedButton.icon(
              key: const ValueKey('stock-imei-lookup'),
              onPressed: () => openImeiLookup(context),
              icon: const DdIcon(DdIcons.smartphone, size: DdSizesTokens.iconSm),
              label: Text(l.imeiLookupTitle),
            ),
          ]
        : const <Widget>[];
    final tabsPage = PageScaffold(
      title: l.navInventory,
      actions: imeiLookup,
      leading: !phone
          ? null
          : IconButton(
              key: const ValueKey('stock-hub-back'),
              tooltip: l.invHubBack,
              onPressed: toHub,
              icon: DdIcon(DdIcons.arrowLeft, color: context.dd.colors.textPrimary),
            ),
      padding: _bodyPadding(context),
      bottom: TabBar(
        controller: _tabs,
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
      body: TabBarView(
        controller: _tabs,
        physics: const NeverScrollableScrollPhysics(),
        children: const [StockTab(), ReceiptTab(), WriteOffTab(), CountsTab(), MovementsTab()],
      ),
    );
    if (!phone) return tabsPage;
    return PopScope(
      canPop: section == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) toHub();
      },
      child: IndexedStack(
        index: section == null ? 0 : 1,
        sizing: StackFit.expand,
        children: [
          PageScaffold(title: l.navInventory, body: const StockPhoneHub()),
          tabsPage,
        ],
      ),
    );
  }
}

/// Page gutter at the sides (16 / 24 / 40) and below; `s16` under the tabs.
EdgeInsets _bodyPadding(BuildContext context) {
  final g = ddPageGutter(context);
  return EdgeInsets.fromLTRB(g, DdSpace.s16, g, g);
}
