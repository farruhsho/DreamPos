import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../core/db/database.dart';
import '../../core/design/design.dart';
import '../../core/hardware/camera/camera_scan.dart';
import '../../core/hardware/ocr/invoice_ocr.dart';
import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../core/widgets/pickers.dart';
import '../../core/widgets/product_hooks.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../../modules/m06_stock/application/inventory_logic.dart';
import '../../modules/m06_stock/application/imei_providers.dart';
import '../../modules/m07_purchasing/application/invoice_import.dart' show openReceiptDraftsProvider;
import '../../modules/m22_data/application/subscription_providers.dart' show phoneShopProvider;
import 'imei_add.dart';
import 'imei_card.dart';
import 'invoice_capture_page.dart';
import 'receipt_drafts_view.dart';
import 'stock_ui.dart';

/// Phone «Склад» (plan_final §3): on a phone-width screen the stock section
/// opens on big tiles instead of five scrollable tabs. Desktop and tablet
/// keep the tabs.

/// Tabs of [InventoryScreen] (same order as `InventoryScreen.tabs`).
enum StockSection { balances, receipt, writeoff, count, movements }

/// The section the phone screen shows; null = the tiles. Kept while the
/// same user is signed in (back to the tiles after a re-login).
class StockPhoneSection extends Notifier<StockSection?> {
  @override
  StockSection? build() {
    ref.watch(sessionProvider.select((s) => s?.user.id));
    return null;
  }

  void open(StockSection? s) => state = s;
}

final stockPhoneSectionProvider = NotifierProvider<StockPhoneSection, StockSection?>(StockPhoneSection.new);

/// Products sent to the receipt form from elsewhere («В приход» on the
/// product lookup). The form takes them (+1 each) and clears the list.
class ReceiptInbox extends Notifier<List<Product>> {
  @override
  List<Product> build() => const [];

  void add(Product p) => state = [...state, p];

  List<Product> take() {
    final out = state;
    if (out.isNotEmpty) state = const [];
    return out;
  }
}

final receiptInboxProvider = NotifierProvider<ReceiptInbox, List<Product>>(ReceiptInbox.new);

/// True on phone-width screens (the shell's phone bar, < 600).
bool isPhoneWidth(BuildContext context) => MediaQuery.sizeOf(context).width < DdBreakpoints.tablet;

/// The tiles. Each is shown only with the right it needs.
class StockPhoneHub extends ConsumerWidget {
  const StockPhoneHub({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final session = ref.watch(sessionProvider);
    final stock = session?.can(Perm.stockOps) ?? false;
    final view = session?.can(Perm.viewProducts) ?? false;
    final sell = session?.can(Perm.sell) ?? false;
    final ocr = ref.watch(invoiceOcrSupportProvider);
    final drafts = stock ? ref.watch(openReceiptDraftsProvider).length : 0;
    final phoneShop = ref.watch(phoneShopProvider);
    void open(StockSection s) => ref.read(stockPhoneSectionProvider.notifier).open(s);
    final tiles = <Widget>[
      // «Продажа»: the till on the phone (camera scanning, payment, the
      // receipt to share), for those who may sell.
      if (sell)
        _HubTile(
          key: const ValueKey('hub-sell'),
          icon: DdIcons.cart,
          title: l.commonSale,
          subtitle: l.invHubSellHint,
          onTap: () => context.go(AppRoutes.pos),
        ),
      if (stock)
        _HubTile(
          key: const ValueKey('hub-receipt'),
          icon: DdIcons.packagePlus,
          title: l.invReceipt,
          subtitle: l.invHubReceiptHint,
          onTap: () => open(StockSection.receipt),
        ),
      if (stock && ocr)
        _HubTile(
          key: const ValueKey('hub-invoice'),
          icon: DdIcons.camera,
          title: l.invHubInvoicePhoto,
          subtitle: l.invHubInvoicePhotoHint,
          onTap: () => openInvoiceCapture(context),
        ),
      if (stock)
        _HubTile(
          key: const ValueKey('hub-drafts'),
          icon: DdIcons.fileText,
          title: l.invHubDrafts('$drafts'),
          subtitle: l.invHubDraftsHint,
          onTap: () => Navigator.of(context, rootNavigator: true)
              .push<void>(MaterialPageRoute(builder: (_) => const ReceiptDraftsPage())),
        ),
      if (stock)
        _HubTile(
          key: const ValueKey('hub-count'),
          icon: DdIcons.clipboardCheck,
          title: l.invCount,
          subtitle: l.invHubCountHint,
          onTap: () => open(StockSection.count),
        ),
      if (view)
        _HubTile(
          key: const ValueKey('hub-lookup'),
          icon: DdIcons.search,
          title: l.invLookupTitle,
          subtitle: l.invHubLookupHint,
          onTap: () => openProductLookup(context),
        ),
      // «Узнать по IMEI» (phone shops): was a phone sold, when, to whom.
      if (view && phoneShop)
        _HubTile(
          key: const ValueKey('hub-imei'),
          icon: DdIcons.smartphone,
          title: l.imeiLookupTitle,
          subtitle: l.imeiLookupHubHint,
          onTap: () => openImeiLookup(context),
        ),
      if (stock)
        _HubTile(
          key: const ValueKey('hub-balances'),
          icon: DdIcons.warehouse,
          title: l.invHubBalances,
          subtitle: l.invHubBalancesHint,
          onTap: () => open(StockSection.balances),
        ),
    ];
    return ListView.separated(
      padding: const EdgeInsets.only(bottom: DdSpace.s16),
      itemCount: tiles.length,
      separatorBuilder: (_, _) => const SizedBox(height: DdSpace.s12),
      itemBuilder: (_, i) => tiles[i],
    );
  }
}

class _HubTile extends StatelessWidget {
  const _HubTile({super.key, required this.icon, required this.title, required this.subtitle, required this.onTap});
  final DdIconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    final t = context.dd.type;
    return DdCard(
      onTap: onTap,
      semanticLabel: title,
      padding: const EdgeInsets.all(DdSpace.s16),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: c.primarySubtle, borderRadius: DdRadius.borderMd),
            child: DdIcon(icon, size: DdSizesTokens.iconMd, color: c.primaryText),
          ),
          const SizedBox(width: DdSpace.s16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: t.heading3.copyWith(color: c.textPrimary)),
                const SizedBox(height: DdSpace.s2),
                Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.bodySm.copyWith(color: c.textSecondary)),
              ],
            ),
          ),
          DdIcon(DdIcons.chevronRight, size: DdSizesTokens.iconSm, color: c.textTertiary),
        ],
      ),
    );
  }
}

/// Opens [ProductLookupPage] full screen; [scan] starts with the camera.
Future<void> openProductLookup(BuildContext context, {bool scan = false}) =>
    Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute(builder: (_) => ProductLookupPage(scanOnOpen: scan)),
    );

/// «Поиск товара»: search by name / SKU / barcode or the camera, then the
/// product card (stock, price; cost only with «Видеть себестоимость») with
/// «В приход», «Изменить» and, for an unknown code, «Создать товар».
class ProductLookupPage extends ConsumerStatefulWidget {
  const ProductLookupPage({super.key, this.scanOnOpen = false});
  final bool scanOnOpen;

  @override
  ConsumerState<ProductLookupPage> createState() => _ProductLookupPageState();
}

class _ProductLookupPageState extends ConsumerState<ProductLookupPage> {
  final _search = TextEditingController();
  String _q = '';
  Future<List<Product>>? _results;
  Product? _selected;
  String? _unknownCode;

  @override
  void initState() {
    super.initState();
    if (widget.scanOnOpen) WidgetsBinding.instance.addPostFrameCallback((_) => _scan());
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _query(String v) => setState(() {
        _q = v.trim();
        _selected = null;
        _unknownCode = null;
        _results = _q.isEmpty ? null : searchProducts(ref.read(databaseProvider), _q, limit: 30);
      });

  Future<void> _scan() async {
    if (!mounted || !ref.read(cameraScanSupportProvider)) return;
    final code = await ref.read(cameraScannerProvider).scanOne(context, title: context.l10n.invLookupTitle);
    if (code != null) await _onCode(code);
  }

  Future<void> _onCode(String raw) async {
    final code = raw.trim();
    if (code.isEmpty) return;
    final p = await findByCode(ref.read(databaseProvider), code);
    if (!mounted) return;
    // A phone's IMEI (phone shops): the phone's card, not «Товар не найден».
    if (p == null && ref.read(phoneShopProvider) && ImeiNumber.isValid(code)) {
      final digits = ImeiNumber.strip(code);
      final hits = await ref.read(imeiLookupProvider).find(digits);
      if (!mounted) return;
      if (hits.length == 1) {
        await openImeiCard(context, hits.first.unit.id);
      } else {
        await openImeiLookup(context, query: digits);
      }
      return;
    }
    setState(() {
      _search.text = code;
      _q = code;
      _results = null;
      _selected = p;
      _unknownCode = p == null ? code : null;
    });
  }

  Future<void> _create(ProductCreator creator, String code) async {
    final id = await creator(context, barcode: code);
    if (id == null || !mounted) return;
    final p = await productById(ref.read(databaseProvider), id);
    if (!mounted) return;
    setState(() {
      _selected = p;
      _unknownCode = null;
    });
  }

  Future<void> _edit(ProductEditorHook editor, Product p) async {
    final id = await editor(context, p);
    if (id == null || !mounted) return;
    final fresh = await productById(ref.read(databaseProvider), id);
    if (mounted) setState(() => _selected = fresh);
  }

  /// «В приход»: the product goes to the receipt form (+1) and the stock
  /// screen opens on it.
  void _toReceipt(Product p) {
    ref.read(receiptInboxProvider.notifier).add(p);
    ref.read(stockPhoneSectionProvider.notifier).open(StockSection.receipt);
    final router = GoRouter.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final msg = context.l10n.invLookupAddedToReceipt(p.name);
    Navigator.of(context).pop();
    router.go(AppRoutes.stockBalances);
    messenger?.showSnackBar(SnackBar(content: Text(msg), duration: const Duration(seconds: 2)));
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    final session = ref.watch(sessionProvider);
    final creator = ref.watch(productCreatorProvider);
    final editor = ref.watch(productEditorProvider);
    final printLabels = ref.watch(priceLabelsProvider);
    final specCard = ref.watch(specCardProvider);
    final canStock = session?.can(Perm.stockOps) ?? false;
    final canCost = session?.can(Perm.viewCost) ?? false;
    final live =
        _selected == null ? null : ref.watch(invProductsByIdProvider(InvIds([_selected!.id]))).value?[_selected!.id] ?? _selected;

    Widget body;
    if (live != null) {
      body = ListView(
        children: [
          _ProductCard(
            product: live,
            canCost: canCost,
            actions: [
              if (canStock)
                FilledButton.icon(
                  key: const ValueKey('lookup-to-receipt'),
                  onPressed: () => _toReceipt(live),
                  icon: const DdIcon(DdIcons.packagePlus, size: DdSizesTokens.iconSm),
                  label: Text(l.invLookupToReceipt),
                ),
              // Print the price tag (and a phone's specs) from the phone:
              // the system print dialog (Wi‑Fi printer, or «Save as PDF»).
              if (printLabels != null)
                OutlinedButton.icon(
                  key: const ValueKey('lookup-print'),
                  onPressed: () => printLabels(context, {live.id}),
                  icon: const DdIcon(DdIcons.printer, size: DdSizesTokens.iconSm),
                  label: Text(l.prodPriceLabel),
                ),
              // …and the spec card («Печать характеристик»: A4 / A5 / A6).
              if (specCard != null)
                OutlinedButton.icon(
                  key: const ValueKey('lookup-spec-card'),
                  onPressed: () => specCard(context, live),
                  icon: const DdIcon(DdIcons.fileText, size: DdSizesTokens.iconSm),
                  label: Text(l.prodSpecs),
                ),
              // A phone of a phone shop without IMEIs yet: «Добавить IMEI».
              if (ref.watch(phoneShopProvider) &&
                  canAddImei(ref) &&
                  ((ref.watch(imeiTrackedProductsProvider).value?.contains(live.id) ?? false) ||
                      ref.watch(phoneNameReaderProvider)?.call(live.name) != null))
                OutlinedButton.icon(
                  key: const ValueKey('lookup-add-imei'),
                  onPressed: () => showAddImeiDialog(context, ref, live),
                  icon: const DdIcon(DdIcons.scan, size: DdSizesTokens.iconSm),
                  label: Text(l.imeiAddTitle),
                ),
              if (editor != null)
                OutlinedButton.icon(
                  key: const ValueKey('lookup-edit'),
                  onPressed: () => _edit(editor, live),
                  icon: const DdIcon(DdIcons.pencil, size: DdSizesTokens.iconSm),
                  label: Text(l.commonEdit),
                ),
            ],
          ),
        ],
      );
    } else if (_unknownCode != null) {
      body = DdEmptyState(
        kind: DdEmptyKind.noResults,
        title: l.invLookupNotFound(_unknownCode!),
        message: creator == null ? null : l.invLookupCreateHint,
        actionLabel: creator == null ? null : l.coreScanCreateProduct,
        onAction: creator == null ? null : () => _create(creator, _unknownCode!),
      );
    } else if (_results == null) {
      body = DdEmptyState(title: l.invLookupTitle, message: l.invLookupStartHint);
    } else {
      body = FutureBuilder<List<Product>>(
        future: _results,
        builder: (context, s) {
          if (s.hasError) return ErrorView(error: s.error!);
          if (!s.hasData) return const LoadingView();
          final list = s.data!;
          if (list.isEmpty) return DdEmptyState(kind: DdEmptyKind.noResults, title: l.commonNothingFound);
          return ListView.separated(
            itemCount: list.length,
            separatorBuilder: (_, _) => Divider(height: 1, color: c.borderSubtle),
            itemBuilder: (_, i) {
              final p = list[i];
              return ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: DdSpace.s4),
                title: Text(p.name, maxLines: 2, overflow: TextOverflow.ellipsis),
                subtitle: Text(
                  [if (p.barcode != null) p.barcode!, l.coreStockShort(Qty.format(p.stockQty, p.unit, l))].join(' · '),
                ),
                trailing: Text(Money.format(p.price), style: t.numericStrong.copyWith(color: c.textPrimary)),
                onTap: () => setState(() => _selected = p),
              );
            },
          );
        },
      );
    }

    return PageScaffold(
      title: l.invLookupTitle,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: SearchField(
                  controller: _search,
                  autofocus: !widget.scanOnOpen,
                  hint: l.invLookupHint,
                  onChanged: _query,
                  onSubmitted: _onCode,
                ),
              ),
              if (ref.watch(cameraScanSupportProvider)) ...[
                const SizedBox(width: DdSpace.s8),
                CameraScanButton(onCode: _onCode, title: l.invLookupTitle, expect: ScanExpect.product),
              ],
            ],
          ),
          const SizedBox(height: DdSpace.s16),
          Expanded(child: body),
        ],
      ),
    );
  }
}

class _ProductCard extends StatelessWidget {
  const _ProductCard({required this.product, required this.canCost, required this.actions});
  final Product product;
  final bool canCost;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    final p = product;
    final low = p.trackStock && p.stockQty <= p.minStock;
    return DdCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(p.name, style: t.heading2.copyWith(color: c.textPrimary)),
          const SizedBox(height: DdSpace.s12),
          Text(l.commonStock, style: t.label.copyWith(color: c.textSecondary)),
          Text(
            Qty.format(p.stockQty, p.unit, l),
            style: t.kpi.copyWith(color: p.stockQty < 0 ? c.dangerText : (low ? c.warningText : c.textPrimary)),
          ),
          const SizedBox(height: DdSpace.s12),
          DdKvList(
            rows: [
              (l.commonPrice, Money.format(p.price)),
              if (canCost) (l.commonCost, Money.format(p.costPrice)),
              if (p.minStock > 0) (l.invLookupMinStock, Qty.format(p.minStock, p.unit, l)),
              if (p.barcode != null && p.barcode!.isNotEmpty) (l.commonBarcode, p.barcode!),
              if (p.sku != null && p.sku!.isNotEmpty) (l.commonSku, p.sku!),
            ],
          ),
          if (actions.isNotEmpty) ...[
            const SizedBox(height: DdSpace.s16),
            Wrap(spacing: DdSpace.s8, runSpacing: DdSpace.s8, children: actions),
          ],
        ],
      ),
    );
  }
}
