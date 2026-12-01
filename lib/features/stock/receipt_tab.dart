import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database.dart';
import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../core/design/design.dart';
import '../../core/hardware/camera/camera_scan.dart';
import '../../core/widgets/pickers.dart';
import '../../core/widgets/product_hooks.dart';
import '../../core/widgets/widgets.dart';
import '../../domain/posting/command_context.dart';
import '../../modules/m06_stock/application/inventory_logic.dart';
import 'receipt_document.dart';
import 'receipt_documents_view.dart';
import 'stock_phone.dart' show receiptInboxProvider;
import 'stock_ui.dart';
import '../../l10n/l10n.dart';

class _Line {
  _Line(this.product)
    : qty = TextEditingController(text: '1'),
      cost = TextEditingController(text: Money.toInput(product.costPrice)),
      price = TextEditingController();
  final Product product;
  final TextEditingController qty;
  final TextEditingController cost;
  final TextEditingController price;
  final key = UniqueKey();

  double? get q => QtyField.parse(qty.text);
  int? get c => Money.parse(cost.text);
  int? get newPrice => price.text.trim().isEmpty ? null : Money.parse(price.text);
  int get total => (q ?? 0) <= 0 || c == null ? 0 : lineValue(q!, c!);

  void dispose() {
    qty.dispose();
    cost.dispose();
    price.dispose();
  }
}

enum _ReceiptView { form, documents }

/// «Приход»: new goods receipt (no purchase order) and the journal of
/// receipt documents, switched by a segmented control. Both views stay alive
/// so a half-filled receipt survives a look at the documents.
class ReceiptTab extends StatefulWidget {
  const ReceiptTab({super.key});
  @override
  State<ReceiptTab> createState() => _ReceiptTabState();
}

class _ReceiptTabState extends State<ReceiptTab> {
  _ReceiptView _view = _ReceiptView.form;

  @override
  Widget build(BuildContext context) {
    final compact = context.isCompact;
    final l = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // dd-segmented view switcher (text only), left-aligned from 600.
        Align(
          alignment: compact ? Alignment.center : AlignmentDirectional.centerStart,
          child: SegmentedButton<_ReceiptView>(
            showSelectedIcon: false,
            style: const ButtonStyle(visualDensity: VisualDensity.compact),
            segments: [
              ButtonSegment(value: _ReceiptView.form, label: Text(l.invNewReceipt)),
              ButtonSegment(value: _ReceiptView.documents, label: Text(l.invDocuments)),
            ],
            selected: {_view},
            onSelectionChanged: (v) => setState(() => _view = v.first),
          ),
        ),
        const SizedBox(height: DdSpace.s16),
        Expanded(
          child: IndexedStack(
            index: _view.index,
            sizing: StackFit.expand,
            children: const [_ReceiptForm(), ReceiptDocumentsView()],
          ),
        ),
      ],
    );
  }
}

/// New goods receipt document without a purchase order.
class _ReceiptForm extends ConsumerStatefulWidget {
  const _ReceiptForm();
  @override
  ConsumerState<_ReceiptForm> createState() => _ReceiptFormState();
}

class _ReceiptFormState extends ConsumerState<_ReceiptForm> {
  /// Command id of this form (plan_engine §7): kept across retries until it
  /// posts, so a repeated press finds the document the first one posted.
  String _commandId = newId();
  final _formKey = GlobalKey<FormState>();
  final _lines = <_Line>[];
  final _scan = TextEditingController();
  final _scanFocus = FocusNode();
  final _note = TextEditingController();
  final _invoice = TextEditingController();
  String? _supplierId;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _takeInbox());
  }

  /// Products sent here by «В приход» (product lookup): +1 each.
  void _takeInbox() {
    if (!mounted) return;
    for (final p in ref.read(receiptInboxProvider.notifier).take()) {
      _add(p);
    }
  }

  @override
  void dispose() {
    for (final l in _lines) {
      l.dispose();
    }
    _scan.dispose();
    _scanFocus.dispose();
    _note.dispose();
    _invoice.dispose();
    super.dispose();
  }

  void _add(Product p) {
    setState(() {
      final existing = _lines.where((l) => l.product.id == p.id).firstOrNull;
      if (existing != null) {
        final q = (existing.q ?? 0) + 1;
        existing.qty.text = Qty.format(q);
      } else {
        _lines.add(_Line(p));
      }
    });
  }

  Future<void> _onScan(String code) async {
    if (code.trim().isEmpty) return;
    final p = await findByCode(ref.read(databaseProvider), code);
    if (!mounted) return;
    if (p == null) {
      showError(context, context.l10n.invScanNotFound(code.trim()));
    } else {
      _add(p);
    }
    _scan.clear();
    _scanFocus.requestFocus();
  }

  /// Camera (continuous): the same +1 as a hardware scan, with the result
  /// on the scanner page; an unknown code offers «Создать товар» (only with
  /// the right to edit products, [productCreatorProvider]).
  Future<ScanFeedback> _onCameraCode(String code) async {
    final l = context.l10n;
    final c = code.trim();
    final p = await findByCode(ref.read(databaseProvider), c);
    if (!mounted) return ScanFeedback.error(l.invScanNotFound(c));
    if (p != null) return _addFeedback(p);
    final creator = ref.read(productCreatorProvider);
    return ScanFeedback.unknown(
      l.invScanNotFound(c),
      onCreate: creator == null
          ? null
          : (scanner) async {
              final id = await creator(scanner, barcode: c);
              if (id == null || !mounted) return null;
              final created = await productById(ref.read(databaseProvider), id);
              if (created == null || !mounted) return null;
              return _addFeedback(created);
            },
    );
  }

  /// Adds one [p] (+1 on its line) and describes the line for the scanner.
  ScanFeedback _addFeedback(Product p) {
    _add(p);
    return _lineFeedback(p);
  }

  ScanFeedback _lineFeedback(Product p) {
    final l = context.l10n;
    final line = _lines.where((x) => x.product.id == p.id).firstOrNull;
    if (line == null) return ScanFeedback.error(l.invScanNotFound(p.name));
    final q = line.q ?? 0;
    return ScanFeedback.ok(
      '${p.name}: ${Qty.format(q, p.unit, l)}',
      qty: q,
      unit: p.unit,
      onPlusOne: () async => mounted ? _addFeedback(p) : null,
      onSetQty: (v) async {
        if (!mounted) return null;
        final err = validateQty(v, p.unit);
        if (err != null) return ScanFeedback.error(err);
        setState(() => line.qty.text = Qty.format(v));
        return _lineFeedback(p);
      },
    );
  }

  Future<void> _pick() async {
    final p = await pickProduct(context, title: context.l10n.invAddToReceipt);
    if (p != null) _add(p);
  }

  void _remove(_Line l) => setState(() {
    _lines.remove(l);
    l.dispose();
  });

  Future<void> _clear() async {
    if (_lines.isEmpty) return;
    final l = context.l10n;
    final ok = await confirm(
      context,
      title: l.invClearDocTitle,
      message: l.invClearDocMessage,
      ok: l.commonClear,
      destructive: true,
    );
    if (!ok) return;
    setState(() {
      for (final l in _lines) {
        l.dispose();
      }
      _lines.clear();
      _note.clear();
      _invoice.clear();
      _supplierId = null;
    });
  }

  int get _total => _lines.fold(0, (s, l) => s + l.total);

  Future<void> _post(List<Supplier> suppliers) async {
    if (_busy) return;
    final l = context.l10n;
    if (_lines.isEmpty) {
      showError(context, l.invAddAtLeastOneLine);
      return;
    }
    if (!_formKey.currentState!.validate()) {
      showError(context, l.invCheckFields);
      return;
    }
    final sup = suppliers.where((s) => s.id == _supplierId).firstOrNull;
    final total = _total;
    final ok = await confirm(
      context,
      title: l.invPostReceiptTitle,
      message: [
        l.invPostReceiptMessage('${_lines.length}', Money.format(total)),
        if (sup != null) l.invPostReceiptDebt(sup.name, Money.format(total)),
      ].join('\n\n'),
      ok: l.invPost,
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    final canPrices = ref.read(sessionProvider)?.can(Perm.editPrices) ?? false;
    final lines = [
      for (final l in _lines)
        ReceiptLine(product: l.product, qty: l.q!, unitCost: l.c!, newPrice: canPrices ? l.newPrice : null),
    ];
    PostedReceipt? posted;
    final invoice = _invoice.text.trim();
    final done = await runGuarded(
      context,
      () async => posted = await ref
          .read(inventoryRepoProvider)
          .postReceiptDoc(
            lines: lines,
            supplierId: _supplierId,
            userId: ref.read(sessionProvider)?.user.id,
            note: _note.text,
            supplierInvoice: invoice.isEmpty ? null : invoice,
            canEditPrices: canPrices,
            ctx: CommandContext.of(ref.read(sessionProvider)?.user.id, commandId: _commandId),
          ),
    );
    if (!mounted) return;
    if (done && posted != null) {
      showReceiptPosted(context, posted!, details: l.invLinesFor('${lines.length}', Money.format(posted!.total)));
    }
    setState(() {
      _busy = false;
      if (done) {
        // The next receipt of this form is a new command.
        _commandId = newId();
        for (final l in _lines) {
          l.dispose();
        }
        _lines.clear();
        _note.clear();
        _invoice.clear();
      }
    });
  }

  Widget _postButton(List<Supplier> suppliers) {
    final l = context.l10n;
    final c = context.dd.colors;
    return FilledButton.icon(
      onPressed: _lines.isEmpty || _busy ? null : () => _post(suppliers),
      icon: _busy
          ? SizedBox.square(
              dimension: DdSizesTokens.iconSm,
              child: CircularProgressIndicator(strokeWidth: 2, color: c.onPrimary),
            )
          : const DdIcon(DdIcons.check, size: DdSizesTokens.iconSm),
      label: Text(l.invPostReceipt),
    );
  }

  /// Phones: total on its own line, then two full-width buttons (2 : 3).
  Widget _compactFooter(List<Supplier> suppliers) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(l.invTotalLine(Money.format(_total)), style: t.heading3.copyWith(color: c.textPrimary)),
            ),
            Text(l.invPositionsLower('${_lines.length}'), style: t.bodySm.copyWith(color: c.textSecondary)),
          ],
        ),
        const SizedBox(height: DdSpace.s8),
        Row(
          children: [
            Expanded(
              flex: 2,
              child: OutlinedButton(onPressed: _lines.isEmpty || _busy ? null : _clear, child: Text(l.commonClear)),
            ),
            const SizedBox(width: DdSpace.s8),
            Expanded(flex: 3, child: _postButton(suppliers)),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    final session = ref.watch(sessionProvider);
    final canPrices = session?.can(Perm.editPrices) ?? false;
    final suppliers = ref.watch(invSuppliersProvider).value ?? const <Supplier>[];
    final narrowScreen = context.width < 700;
    final sup = DdField(
      label: l.commonSupplier,
      helper: l.invSupplierHelper,
      helperMaxLines: 2,
      child: DropdownButtonFormField<String?>(
        key: ValueKey('sup$_supplierId${suppliers.length}'),
        initialValue: suppliers.any((s) => s.id == _supplierId) ? _supplierId : null,
        isExpanded: true,
        icon: DdIcon(DdIcons.chevronDown, size: DdSizesTokens.iconSm, color: c.textTertiary),
        items: [
          DropdownMenuItem(value: null, child: Text(l.invNoSupplier)),
          for (final s in suppliers)
            DropdownMenuItem(
              value: s.id,
              child: Text(s.name, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (v) => setState(() => _supplierId = v),
      ),
    );
    // Shorter labels on phones, where the long ones were cut off.
    final invoice = DdTextField(
      label: narrowScreen ? l.invInvoiceNoShort : l.invInvoiceNoLong,
      controller: _invoice,
      maxLength: 60,
      mono: true,
    );
    final note = DdTextField(label: l.commonComment, controller: _note);
    final scan = DdTextField(
      controller: _scan,
      focusNode: _scanFocus,
      autofocus: true,
      hint: narrowScreen ? l.invScanShort : l.invScanLong,
      semanticLabel: narrowScreen ? l.invScanShort : l.invScanLong,
      prefixIcon: DdIcon(DdIcons.scan, size: DdSizesTokens.iconSm, color: c.textTertiary),
      onSubmitted: _onScan,
    );

    ref.listen(receiptInboxProvider, (_, next) {
      if (next.isNotEmpty) WidgetsBinding.instance.addPostFrameCallback((_) => _takeInbox());
    });
    final cameraScan = ref.watch(cameraScanSupportProvider);
    final camera = CameraScanButton(onScan: _onCameraCode, title: l.invReceipt);

    // Card «Реквизиты» (STK-05): supplier, invoice №, comment.
    final requisites = DdCard(
      title: l.invDocRequisites,
      child: LayoutBuilder(
        builder: (context, box) {
          if (box.maxWidth < 560) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                sup,
                const SizedBox(height: DdSpace.s12),
                Row(
                  children: [
                    Expanded(child: invoice),
                    const SizedBox(width: DdSpace.s8),
                    Expanded(child: note),
                  ],
                ),
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 3, child: sup),
              const SizedBox(width: DdSpace.s16),
              Expanded(flex: 2, child: invoice),
              const SizedBox(width: DdSpace.s16),
              Expanded(flex: 3, child: note),
            ],
          );
        },
      ),
    );

    var units = 0.0;
    for (final ln in _lines) {
      units += ln.q ?? 0;
    }
    final supName = suppliers.where((s) => s.id == _supplierId).firstOrNull?.name;
    // Aside «Итого» (340): total in `dd-stat__value`, then positions/units.
    final aside = DdCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(l.commonTotal, style: t.label.copyWith(color: c.textSecondary)),
          const SizedBox(height: DdSpace.s4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(Money.format(_total), style: t.kpi.copyWith(color: c.textPrimary)),
          ),
          const SizedBox(height: DdSpace.s8),
          DdKvList(
            rows: [
              (l.invPositionsHeader, '${_lines.length}'),
              (l.commonQty, Qty.format(units)),
              (l.commonSupplier, supName ?? l.invNoSupplier),
            ],
          ),
        ],
      ),
    );

    // Card «Позиции · N»: scan + add product, then the lines.
    final positions = DdListCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DdFilterBar(
            border: _lines.isNotEmpty,
            child: LayoutBuilder(
              builder: (context, box) {
                final title = Text(
                  '${l.invPositionsTitle} · ${_lines.length}',
                  style: t.heading3.copyWith(color: c.textPrimary),
                );
                if (box.maxWidth < 700) {
                  // Scan field and the add button share a row (icon-only on
                  // phones) so the document lines start higher on the screen.
                  final compactPick = IconButton.outlined(
                    tooltip: l.invAddProduct,
                    onPressed: _pick,
                    icon: const DdIcon(DdIcons.plus),
                    style: IconButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      shape: const RoundedRectangleBorder(borderRadius: DdRadius.borderMd),
                      side: BorderSide(color: context.dd.colors.borderDefault),
                    ),
                  );
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      title,
                      const SizedBox(height: DdSpace.s12),
                      Row(
                        children: [
                          Expanded(child: scan),
                          const SizedBox(width: DdSpace.s8),
                          if (cameraScan) ...[camera, const SizedBox(width: DdSpace.s8)],
                          compactPick,
                        ],
                      ),
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: title),
                    const SizedBox(width: DdSpace.s12),
                    Flexible(
                      flex: 2,
                      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 380), child: scan),
                    ),
                    const SizedBox(width: DdSpace.s8),
                    if (cameraScan) ...[camera, const SizedBox(width: DdSpace.s8)],
                    OutlinedButton.icon(
                      onPressed: _pick,
                      icon: const DdIcon(DdIcons.plus, size: DdSizesTokens.iconSm),
                      label: Text(l.invAddProduct),
                    ),
                  ],
                );
              },
            ),
          ),
          if (_lines.isEmpty)
            DdEmptyState(title: l.invEmptyDoc, message: l.invEmptyDocMessage)
          else
            LayoutBuilder(
              builder: (context, box) {
                final table = box.maxWidth >= _LineRow.tableWidth;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (table)
                      DdTableHeadRow(
                        trailingWidth: _LineRow.wRemove,
                        cells: [
                          DdHeadCell(l.commonProduct),
                          DdHeadCell(l.invQtyShort, width: _LineRow.wQty, numeric: true),
                          DdHeadCell(l.invPurchasePrice, width: _LineRow.wCost, numeric: true),
                          DdHeadCell(l.commonAmount, width: _LineRow.wTotal, numeric: true),
                          DdHeadCell(l.invNewPrice, width: _LineRow.wPrice, numeric: true),
                        ],
                      ),
                    for (var i = 0; i < _lines.length; i++)
                      _LineRow(
                        key: _lines[i].key,
                        index: i + 1,
                        line: _lines[i],
                        canPrices: canPrices,
                        table: table,
                        last: i == _lines.length - 1 && !table,
                        onChanged: () => setState(() {}),
                        onRemove: () => _remove(_lines[i]),
                      ),
                    if (table)
                      Container(
                        constraints: const BoxConstraints(minHeight: DdSizesTokens.rowComfortable),
                        padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s8),
                        color: c.surface2,
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${l.commonTotal} · ${l.invPositionsLower('${_lines.length}')}',
                                style: t.bodyStrong.copyWith(color: c.textSecondary),
                              ),
                            ),
                            DdNumCell(Qty.format(units), width: _LineRow.wQty, strong: true),
                            const SizedBox(width: _LineRow.wCost + DdSpace.s12),
                            DdNumCell(Money.format(_total), width: _LineRow.wTotal, strong: true),
                            const SizedBox(width: _LineRow.wPrice + DdSpace.s12 + _LineRow.wRemove),
                          ],
                        ),
                      ),
                  ],
                );
              },
            ),
        ],
      ),
    );

    final gap = context.isCompact ? DdSpace.s16 : DdSpace.s24;
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ListView(
              children: [
                LayoutBuilder(
                  builder: (context, box) {
                    if (box.maxWidth >= 1000) {
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: requisites),
                          SizedBox(width: gap),
                          SizedBox(width: 340, child: aside),
                        ],
                      );
                    }
                    return requisites;
                  },
                ),
                SizedBox(height: gap),
                positions,
                SizedBox(height: gap),
              ],
            ),
          ),
          // Footer bar: total on the left, Clear + «Провести приход».
          Container(
            padding: const EdgeInsets.only(top: DdSpace.s12),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: c.borderDefault)),
            ),
            child: context.isCompact
                ? _compactFooter(suppliers)
                : Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: DdSpace.s12,
                    runSpacing: DdSpace.s8,
                    children: [
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: l.invTotalLine(Money.format(_total)),
                              style: t.heading3.copyWith(color: c.textPrimary),
                            ),
                            TextSpan(
                              text: '  ·  ${l.invPositionsLower('${_lines.length}')}',
                              style: t.body.copyWith(color: c.textSecondary),
                            ),
                          ],
                        ),
                      ),
                      Wrap(
                        spacing: DdSpace.s8,
                        children: [
                          OutlinedButton(
                            onPressed: _lines.isEmpty || _busy ? null : _clear,
                            child: Text(l.commonClear),
                          ),
                          _postButton(suppliers),
                        ],
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _LineRow extends StatelessWidget {
  const _LineRow({
    super.key,
    required this.index,
    required this.line,
    required this.canPrices,
    required this.table,
    required this.last,
    required this.onChanged,
    required this.onRemove,
  });
  final int index;
  final _Line line;
  final bool canPrices;
  final bool table;
  final bool last;
  final VoidCallback onChanged;
  final VoidCallback onRemove;

  static const double wQty = 96;
  static const double wCost = 132;
  static const double wTotal = 130;
  static const double wPrice = 140;
  static const double wRemove = 40;
  static const double tableWidth = 860;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    final p = line.product;
    // Inline `dd-input--sm` cells in the table: hint instead of a label
    // (the label stays the field's semantics label).
    Widget numField(
      String label, {
      required TextEditingController controller,
      required FormFieldValidator<String> validator,
      String? suffix,
      String? hint,
      String? helper,
      Color? helperColor,
      bool enabled = true,
    }) => DdTextField(
      controller: controller,
      label: table ? null : label,
      semanticLabel: label,
      hint: table ? (hint ?? label) : hint,
      dense: table,
      numeric: true,
      enabled: enabled,
      textAlign: table ? TextAlign.end : TextAlign.start,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      suffixText: suffix,
      helper: helper,
      helperColor: helperColor,
      onChanged: (_) => onChanged(),
      validator: validator,
    );
    final qty = numField(
      l.invQtyShort,
      controller: line.qty,
      suffix: table ? null : Qty.unitLabel(p.unit, l),
      validator: (v) => validateQty(QtyField.parse(v ?? ''), p.unit),
    );
    final cost = numField(
      l.invPurchasePrice,
      controller: line.cost,
      suffix: table ? null : Money.currency.symbol,
      validator: (v) {
        if ((v ?? '').trim().isEmpty) return l.invSpecifyPurchasePrice;
        final m = Money.parse(v!);
        if (m == null) return l.commonInvalidAmount;
        if (m < 0) return l.commonCannotBeNegative;
        return null;
      },
    );
    final np = line.newPrice;
    // «было X · +N %» under a changed retail price (presentational).
    String? priceNote;
    if (np != null && np != p.price && p.price > 0) {
      final pct = (np - p.price) * 100 / p.price;
      priceNote = '${l.invWasPrice(Money.format(p.price))} · ${pct >= 0 ? '+' : ''}${pct.toStringAsFixed(0)}%';
    }
    final price = numField(
      l.invNewPrice,
      controller: line.price,
      enabled: canPrices,
      hint: Money.toInput(p.price),
      suffix: table ? null : Money.currency.symbol,
      helper: canPrices ? priceNote : l.invNoPricePermission,
      helperColor: canPrices ? c.infoText : c.textTertiary,
      validator: (v) {
        if ((v ?? '').trim().isEmpty) return null;
        final m = Money.parse(v!);
        if (m == null || m <= 0) return l.invInvalidPrice;
        return null;
      },
    );
    final margin = line.c != null && line.c! > 0 ? ((line.newPrice ?? p.price) - line.c!) * 100 / line.c! : null;
    final total = Text(Money.format(line.total), style: t.numericStrong.copyWith(color: c.textPrimary));
    final remove = IconButton(
      onPressed: onRemove,
      icon: DdIcon(DdIcons.trash, size: DdSizesTokens.iconSm, color: c.textSecondary),
      tooltip: l.invDeleteLine,
    );
    final title = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$index. ${p.name}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: t.bodyStrong.copyWith(color: c.textPrimary),
        ),
        Text(
          [
            l.invLineInfo(Qty.format(p.stockQty, p.unit), Money.format(p.price)),
            if (margin != null) l.invMarkupPart(margin.toStringAsFixed(0)),
          ].join(' · '),
          style: t.bodySm.copyWith(color: margin != null && margin < 0 ? c.dangerText : c.textTertiary),
        ),
      ],
    );
    if (table) {
      Widget cell(double w, Widget child) => Padding(
        padding: const EdgeInsetsDirectional.only(start: DdSpace.s12),
        child: SizedBox(width: w, child: child),
      );
      return DdTableRow(
        minHeight: DdSizesTokens.rowPos,
        divider: true,
        children: [
          Expanded(child: title),
          cell(wQty, qty),
          cell(wCost, cost),
          cell(wTotal, Align(alignment: AlignmentDirectional.centerEnd, child: total)),
          cell(wPrice, price),
          SizedBox(width: wRemove, child: remove),
        ],
      );
    }
    final body = LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth >= 520) {
          // Tablet: title on top, all inputs + line total in one row.
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: title),
                  remove,
                ],
              ),
              const SizedBox(height: DdSpace.s8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 2, child: qty),
                  const SizedBox(width: DdSpace.s8),
                  Expanded(flex: 3, child: cost),
                  const SizedBox(width: DdSpace.s8),
                  Expanded(flex: 3, child: price),
                  const SizedBox(width: DdSpace.s12),
                  SizedBox(
                    width: 120,
                    child: Padding(
                      padding: const EdgeInsets.only(top: DdSpace.s12),
                      child: Align(alignment: AlignmentDirectional.centerEnd, child: total),
                    ),
                  ),
                ],
              ),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: title),
                remove,
              ],
            ),
            const SizedBox(height: DdSpace.s8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: qty),
                const SizedBox(width: DdSpace.s8),
                Expanded(child: cost),
              ],
            ),
            const SizedBox(height: DdSpace.s8),
            Row(
              children: [
                Expanded(child: price),
                const SizedBox(width: DdSpace.s12),
                total,
              ],
            ),
          ],
        );
      },
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s12),
      decoration: BoxDecoration(
        border: last ? null : Border(bottom: BorderSide(color: c.borderSubtle)),
      ),
      child: body,
    );
  }
}
