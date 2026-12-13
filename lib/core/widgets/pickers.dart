import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../barcode/scan_code.dart';
import '../db/database.dart';
import '../db/text_search.dart';
import '../money.dart';
import '../providers.dart';
import '../design/design.dart';
import '../hardware/camera/camera_scan.dart';
import '../hardware/hid_scan_listener.dart';
import 'widgets.dart';

/// Search products by name / SKU / barcode (prefix + contains), active only.
Future<List<Product>> searchProducts(AppDatabase db, String query, {int limit = 50}) {
  final q = query.trim();
  final sel = db.select(db.products)
    ..where((p) => p.deletedAt.isNull() & p.isActive.equals(true));
  if (q.isNotEmpty) {
    // name / sku LIKE '%s%' (s without wildcards), sku or barcode = q
    final s = q.replaceAll('%', '').replaceAll('_', '');
    sel.where((p) => likeContains(p.name, s) | p.sku.equals(q) | p.barcode.equals(q) | likeContains(p.sku, s));
    sel.orderBy([for (final t in nameOrderOfSearch('products')) (_) => t]);
  } else {
    sel.orderBy([(p) => OrderingTerm.asc(p.name)]);
  }
  sel.limit(limit);
  return sel.get();
}

/// Exact barcode/SKU lookup (scanner input). Only when the exact code is not
/// found, its other spellings are tried ([scanCodeCandidates]: UPC-A <->
/// EAN-13, the GTIN inside a GS1 DataMatrix marking code), in that order, so
/// an exact hit never changes.
Future<Product?> findByCode(AppDatabase db, String code) async {
  final c = code.trim();
  if (c.isEmpty) return null;
  final exact = await productWithCode(db, c);
  if (exact != null) return exact;
  for (final o in scanCodeCandidates(c)) {
    if (o == c) continue;
    final hit = await productWithCode(db, o);
    if (hit != null) return hit;
  }
  return null;
}

/// The product (not deleted) whose barcode or SKU is [code]; of several,
/// the first in table order — the row `barcode = ? OR sku = ? LIMIT 1` gets
/// from its scan. Each side is looked up through its own index
/// (`ux_products_barcode`, `ix_products_sku`): the OR form cannot use the
/// partial barcode index and read every product on every scan.
Future<Product?> productWithCode(AppDatabase db, String code) async {
  final rows = await db.customSelect(
    'SELECT * FROM products WHERE rowid = (SELECT MIN(r) FROM ('
    'SELECT rowid AS r FROM products WHERE barcode = ?1 AND deleted_at IS NULL '
    'UNION ALL SELECT rowid AS r FROM products WHERE sku = ?1 AND deleted_at IS NULL))',
    variables: [Variable.withString(code)],
    readsFrom: {db.products},
  ).get();
  return rows.isEmpty ? null : db.products.map(rows.first.data);
}

/// Product by id (deleted ones too: a just-created product is never deleted).
Future<Product?> productById(AppDatabase db, String id) =>
    (db.select(db.products)..where((p) => p.id.equals(id))).getSingleOrNull();

/// Modal product picker. Returns the chosen product or null.
/// [title] defaults to «Выбор товара» in the UI language.
Future<Product?> pickProduct(BuildContext context, {String? title}) {
  return showFormDialog<Product>(context,
      title: title ?? context.l10n.corePickProductTitle, width: 640, child: const _ProductPicker());
}

class _ProductPicker extends ConsumerStatefulWidget {
  const _ProductPicker();
  @override
  ConsumerState<_ProductPicker> createState() => _ProductPickerState();
}

class _ProductPickerState extends ConsumerState<_ProductPicker> {
  String _q = '';
  Future<List<Product>>? _f;
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// Camera (single): a known code picks the product, an unknown one stays
  /// in the search field.
  Future<void> _onCamera(String code) async {
    final p = await findByCode(ref.read(databaseProvider), code);
    if (!mounted) return;
    if (p != null) {
      Navigator.pop(context, p);
      return;
    }
    setState(() {
      _search.text = code.trim();
      _q = code.trim();
      _load();
    });
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() => _f = searchProducts(ref.read(databaseProvider), _q);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(DdSpace.s16, DdSpace.s8, DdSpace.s16, DdSpace.s16),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Expanded(
            child: SearchField(
              controller: _search,
              autofocus: true,
              hint: context.l10n.corePickProductHint,
              onChanged: (v) => setState(() {
                _q = v;
                _load();
              }),
              onSubmitted: (v) async {
                final p = await findByCode(ref.read(databaseProvider), v);
                if (p != null && context.mounted) Navigator.pop(context, p);
              },
            ),
          ),
          CameraScanButton(onCode: _onCamera, outlined: false, expect: ScanExpect.product),
        ]),
        const SizedBox(height: DdSpace.s8),
        SizedBox(
          height: 420,
          child: FutureBuilder<List<Product>>(
            future: _f,
            builder: (context, s) {
              if (s.hasError) return ErrorView(error: s.error!);
              if (!s.hasData) return const LoadingView();
              final list = s.data!;
              if (list.isEmpty) {
                return EmptyState(icon: DdEmptyKind.noResults.icon, title: context.l10n.commonNothingFound);
              }
              return ListView.separated(
                itemCount: list.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (_, i) {
                  final p = list[i];
                  return ListTile(
                    title: Text(p.name),
                    subtitle: Text([
                      if (p.barcode != null) p.barcode!,
                      if (p.sku != null) context.l10n.coreSkuShort(p.sku!),
                      context.l10n.coreStockShort(Qty.format(p.stockQty, p.unit, context.l10n)),
                    ].join(' · ')),
                    trailing: Text(Money.format(p.price),
                        style: context.dd.type.numericStrong
                            .copyWith(color: context.dd.colors.textPrimary)),
                    onTap: () => Navigator.pop(context, p),
                  );
                },
              );
            },
          ),
        ),
      ]),
    );
  }
}

/// Search customers by name / phone / card.
Future<List<Customer>> searchCustomers(AppDatabase db, String query, {int limit = 50}) {
  final q = query.trim();
  final sel = db.select(db.customers)..where((c) => c.deletedAt.isNull());
  if (q.isNotEmpty) {
    final like = '%${q.replaceAll('%', '')}%';
    final digits = q.replaceAll(RegExp(r'\D'), '');
    sel.where((c) =>
        c.name.like(like) |
        c.cardNumber.equals(q) |
        c.phone.like(like) |
        (digits.length >= 3 ? c.phone.like('%$digits%') : const Constant(false)));
  }
  sel
    ..orderBy([(c) => OrderingTerm.desc(c.lastVisitAt), (c) => OrderingTerm.asc(c.name)])
    ..limit(limit);
  return sel.get();
}

/// Modal customer picker with quick "new customer" creation.
Future<Customer?> pickCustomer(BuildContext context) =>
    showFormDialog<Customer>(context,
        title: context.l10n.commonCustomer, width: 600, child: const _CustomerPicker());

class _CustomerPicker extends ConsumerStatefulWidget {
  const _CustomerPicker();
  @override
  ConsumerState<_CustomerPicker> createState() => _CustomerPickerState();
}

class _CustomerPickerState extends ConsumerState<_CustomerPicker> {
  String _q = '';
  late Future<List<Customer>> _f = searchCustomers(ref.read(databaseProvider), '');

  Future<void> _create() async {
    final db = ref.read(databaseProvider);
    final name = TextEditingController(text: RegExp(r'\d').hasMatch(_q) ? '' : _q);
    final phone = TextEditingController(text: RegExp(r'\d').hasMatch(_q) ? _q : '');
    final key = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      barrierColor: context.dd.colors.scrim,
      builder: (c) => AlertDialog(
        insetPadding: const EdgeInsets.all(DdSpace.s16),
        title: Text(c.l10n.coreNewCustomer,
            style: c.dd.type.heading2.copyWith(color: c.dd.colors.textPrimary)),
        content: Form(
          key: key,
          child: SizedBox(
            width: 360,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              DdTextField(
                  controller: name,
                  autofocus: true,
                  label: c.l10n.coreNameRequiredLabel,
                  validator: (v) => (v ?? '').trim().isEmpty ? c.l10n.commonEnterName : null),
              const SizedBox(height: DdSpace.s16),
              DdTextField(
                  controller: phone,
                  keyboardType: TextInputType.phone,
                  label: c.l10n.commonPhone),
            ]),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              style: TextButton.styleFrom(foregroundColor: c.dd.colors.textPrimary),
              child: Text(c.l10n.commonCancel)),
          FilledButton(
              onPressed: () {
                if (key.currentState!.validate()) Navigator.pop(c, true);
              },
              child: Text(c.l10n.commonCreate)),
        ],
      ),
    );
    if (ok != true) return;
    final id = newId();
    await db.into(db.customers).insert(CustomersCompanion.insert(
        id: id,
        name: name.text.trim(),
        phone: Value(phone.text.trim().isEmpty ? null : phone.text.trim())));
    await db.markDirty('customers', id);
    final c = await (db.select(db.customers)..where((t) => t.id.equals(id))).getSingle();
    if (mounted) Navigator.pop(context, c);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(DdSpace.s16, DdSpace.s8, DdSpace.s16, DdSpace.s16),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            // a customer card is scanned straight into the search (§7.5 п. 3)
            child: HidScanZone.input(
              child: SearchField(
                autofocus: true,
                hint: context.l10n.coreCustomerSearchHint,
                onChanged: (v) => setState(() {
                  _q = v;
                  _f = searchCustomers(ref.read(databaseProvider), v);
                }),
              ),
            ),
          ),
          const SizedBox(width: DdSpace.s8),
          OutlinedButton.icon(
              onPressed: _create, icon: const DdIcon(DdIcons.userPlus), label: Text(context.l10n.commonNew)),
        ]),
        const SizedBox(height: DdSpace.s8),
        SizedBox(
          height: 400,
          child: FutureBuilder<List<Customer>>(
            future: _f,
            builder: (context, s) {
              if (s.hasError) return ErrorView(error: s.error!);
              if (!s.hasData) return const LoadingView();
              if (s.data!.isEmpty) {
                return EmptyState(
                  icon: DdEmptyKind.noResults.icon,
                  title: context.l10n.commonCustomerNotFound,
                  action: FilledButton(onPressed: _create, child: Text(context.l10n.coreCreateCustomer)),
                );
              }
              return ListView.separated(
                itemCount: s.data!.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (_, i) {
                  final c = s.data![i];
                  return ListTile(
                    leading: CircleAvatar(
                      radius: 18,
                      backgroundColor: context.dd.colors.primarySubtle,
                      foregroundColor: context.dd.colors.primaryText,
                      child: Text(c.name.characters.first.toUpperCase(),
                          style: context.dd.type.bodyStrong),
                    ),
                    title: Text(c.name),
                    subtitle: Text([
                      if (c.phone != null) c.phone!,
                      if (c.cardNumber != null) context.l10n.coreCardShort(c.cardNumber!),
                      if (c.discountPercent > 0)
                        context.l10n.coreDiscountShort(c.discountPercent.toStringAsFixed(0)),
                    ].join(' · ')),
                    trailing: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        if (c.debtBalance > 0)
                          Text(context.l10n.coreDebtShort(Money.format(c.debtBalance)),
                              style: context.dd.type.caption.copyWith(color: context.dd.colors.moneyNegative)),
                        if (c.bonusBalance > 0)
                          Text(context.l10n.coreBonusShort(Money.format(c.bonusBalance)),
                              style: context.dd.type.caption.copyWith(color: context.dd.colors.successText)),
                      ],
                    ),
                    onTap: () => Navigator.pop(context, c),
                  );
                },
              );
            },
          ),
        ),
      ]),
    );
  }
}
