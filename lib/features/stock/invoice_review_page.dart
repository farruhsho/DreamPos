import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database.dart';
import '../../core/design/design.dart';
import '../../core/hardware/camera/camera_scan.dart';
import '../../core/hardware/ocr/invoice_ocr.dart' show invoiceImage;
import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../core/widgets/pickers.dart';
import '../../core/widgets/product_hooks.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../../modules/m06_stock/application/inventory_logic.dart';
import '../../modules/m07_purchasing/application/invoice_import.dart';
import '../../modules/m07_purchasing/domain/invoice/invoice_duplicates.dart';
import '../../modules/m07_purchasing/domain/invoice/invoice_model.dart';
import '../../modules/m07_purchasing/domain/invoice/product_matcher.dart';
import '../../modules/m07_purchasing/domain/invoice/receipt_draft.dart';
import '../../modules/m22_data/application/providers.dart' show syncServiceProvider;
import 'receipt_drafts_view.dart';

/// Review of a recognized invoice (plan_final §4): supplier, №, date, the
/// lines with their matched products (colour = confidence), totals check
/// and duplicate warnings. «Создать черновик прихода» saves a DRAFT and
/// opens it in the receipt form; nothing is ever posted from here.
class InvoiceReviewPage extends ConsumerStatefulWidget {
  const InvoiceReviewPage({
    super.key,
    required this.review,
    this.draft,
    this.imagePath,
    this.imageHash,
    this.ocrText,
    this.ocrMode,
  });

  final InvoiceReview review;

  /// The saved draft this review edits (opened from the drafts list).
  final ReceiptDraft? draft;
  final String? imagePath;
  final String? imageHash;
  final String? ocrText;
  final String? ocrMode;

  @override
  ConsumerState<InvoiceReviewPage> createState() => _InvoiceReviewPageState();
}

class _InvoiceReviewPageState extends ConsumerState<InvoiceReviewPage> {
  late final InvoiceReview _r = widget.review;
  late final _no = TextEditingController(text: _r.invoiceNo ?? '');
  late final _date = TextEditingController(text: _r.date == null ? '' : formatDate(_r.date!));
  late final _total = TextEditingController(text: _r.total == null ? '' : Money.toInput(_r.total!));
  final _formKey = GlobalKey<FormState>();
  List<InvoiceDuplicate> _dups = const [];
  ReceiptDraft? _draft;
  bool _busy = false;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _draft = widget.draft;
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkDuplicates());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _no.dispose();
    _date.dispose();
    _total.dispose();
    super.dispose();
  }

  DateTime? _parseDate(String s) {
    final m = RegExp(r'^(\d{1,2})\.(\d{1,2})\.(\d{4})$').firstMatch(s.trim());
    if (m == null) return null;
    final d = DateTime(int.parse(m[3]!), int.parse(m[2]!), int.parse(m[1]!));
    return d.day == int.parse(m[1]!) ? d : null;
  }

  void _headerChanged() {
    _r.invoiceNo = _no.text.trim().isEmpty ? null : _no.text.trim();
    _r.date = _parseDate(_date.text);
    _r.total = _total.text.trim().isEmpty ? null : Money.parse(_total.text);
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), _checkDuplicates);
    setState(() {});
  }

  Future<void> _checkDuplicates() async {
    final hits = await ref.read(invoiceDuplicateCheckerProvider).check(
          supplierId: _r.supplierId,
          invoiceNo: _r.invoiceNo,
          invoiceDate: _r.date,
          total: _r.total ?? _r.linesTotal,
          excludeDraftId: _draft?.id,
        );
    if (mounted) setState(() => _dups = hits);
  }

  Future<void> _pickProduct(ReviewLine line) async {
    final p = await pickProduct(context, title: line.rawName.isEmpty ? null : line.rawName);
    if (p == null || !mounted) return;
    setState(() => line.choose(p.id, p.name, p.unit));
  }

  Future<void> _create(ProductCreator creator, ReviewLine line) async {
    // The printed name goes into the editor: its «похожий товар» warning
    // then shows the catalogue's look-alikes before a duplicate is made.
    final id = await creator(context, barcode: line.barcode, name: line.rawName.trim().isEmpty ? null : line.rawName);
    if (id == null || !mounted) return;
    final p = await productById(ref.read(databaseProvider), id);
    if (p == null || !mounted) return;
    setState(() => line.choose(p.id, p.name, p.unit));
  }

  void _undoMerge() {
    final before = _r.unmerged;
    if (before == null) return;
    setState(() {
      _r.lines = [for (final l in before) l.copy()];
      _r.merged = 0;
      _r.unmerged = null;
    });
  }

  /// «Добавить строку сканером»: each scan adds +1 to the product's line or
  /// a new line (D4).
  Future<void> _scanLines() async {
    final l = context.l10n;
    await ref.read(cameraScannerProvider).scanMany(
          context,
          title: l.invReviewTitle,
          onCode: (code) async {
            final p = await findByCode(ref.read(databaseProvider), code);
            if (!mounted) return ScanFeedback.error(l.invScanNotFound(code));
            if (p == null) return ScanFeedback.unknown(l.invScanNotFound(code));
            ReviewLine? line;
            setState(() {
              line = _r.lines.where((x) => x.productId == p.id).firstOrNull;
              if (line != null) {
                line!.qty += 1;
              } else {
                line = ReviewLine(rawName: p.name, barcode: code, qty: 1, unitCost: p.costPrice)
                  ..choose(p.id, p.name, p.unit)
                  // A camera hit, not a name to learn as an alias.
                  ..kind = MatchKind.code;
                _r.lines = [..._r.lines, line!];
              }
            });
            return ScanFeedback.ok('${p.name}: ${Qty.format(line!.qty, p.unit, l)}', qty: line!.qty, unit: p.unit);
          },
        );
  }

  /// Validates, runs D1 (with an override reason for a posted duplicate),
  /// saves the draft, learns aliases, starts a sync. [open]: then open it in
  /// the receipt form.
  Future<void> _save({required bool open}) async {
    if (_busy) return;
    final l = context.l10n;
    if (!_formKey.currentState!.validate()) {
      showError(context, l.invCheckFields);
      return;
    }
    if (_r.lines.isEmpty) {
      showError(context, l.invAddAtLeastOneLine);
      return;
    }
    if (open && _r.lines.any((x) => x.productId == null)) {
      showError(context, l.invReviewUnmatchedLeft('${_r.lines.where((x) => x.productId == null).length}'));
      return;
    }
    await _checkDuplicates();
    if (!mounted) return;
    final override =
        await resolveInvoiceDuplicates(context, ref, _dups, posting: false, initialReason: _draft?.overrideReason);
    if (override == null || !mounted) return;
    setState(() => _busy = true);
    final svc = ref.read(invoiceImportServiceProvider);
    final drafts = ref.read(receiptDraftServiceProvider);
    final uid = ref.read(sessionProvider)?.user.id;
    ReceiptDraft? saved;
    final ok = await runGuarded(context, () async {
      final d = svc.toDraft(
        _r,
        base: _draft,
        imageHash: widget.imageHash,
        ocrText: widget.ocrText,
        ocrMode: widget.ocrMode,
        overrideReason: override.isEmpty ? null : override,
      );
      saved = await drafts.save(d, userId: uid);
      await drafts.learnAliases(_r.supplierId, svc.aliasesToLearn(_r), userId: uid);
    }, success: open ? null : l.invDraftSaved);
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok || saved == null) return;
    _draft = saved;
    _syncSoon();
    if (open) openDraftInReceiptForm(context, ref, saved!);
  }

  /// G21: send the draft to the till now when sync is configured.
  void _syncSoon() {
    try {
      final sync = ref.read(syncServiceProvider);
      if (sync.status.configured) unawaited(sync.syncNow().then((_) {}, onError: (Object _) {}));
    } catch (_) {
      // Sync not available (tests, no cloud): the periodic sync sends it.
    }
  }

  void _showSource() {
    final l = context.l10n;
    final path = widget.imagePath;
    final text = widget.ocrText ?? _draft?.ocrText ?? '';
    Navigator.of(context, rootNavigator: true).push<void>(MaterialPageRoute(
      builder: (_) => DefaultTabController(
        length: path == null ? 1 : 2,
        child: PageScaffold(
          title: l.invReviewSource,
          bottom: TabBar(tabs: [
            if (path != null) Tab(text: l.invReviewPhoto),
            Tab(text: l.invReviewOcrText),
          ]),
          body: TabBarView(children: [
            if (path != null)
              InteractiveViewer(
                maxScale: 6,
                child: Image(image: invoiceImage(path), errorBuilder: (_, _, _) => const SizedBox.shrink()),
              ),
            SingleChildScrollView(child: SelectableText(text.isEmpty ? '—' : text)),
          ]),
        ),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    final session = ref.watch(sessionProvider);
    final canCost = session?.can(Perm.viewCost) ?? false;
    final canPrices = session?.can(Perm.editPrices) ?? false;
    final suppliers = ref.watch(invSuppliersProvider).value ?? const <Supplier>[];
    final creator = ref.watch(productCreatorProvider);
    final parsed = _r.parsed;
    final diff = _r.totalDiff;

    final header = DdCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (widget.imagePath != null)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: DdSpace.s12),
                  child: InkWell(
                    onTap: _showSource,
                    borderRadius: DdRadius.borderMd,
                    child: ClipRRect(
                      borderRadius: DdRadius.borderMd,
                      child: SizedBox.square(
                        dimension: 64,
                        child: Image(image: invoiceImage(widget.imagePath!),
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => DdIcon(DdIcons.image, color: c.textTertiary)),
                      ),
                    ),
                  ),
                ),
              Expanded(
                child: DdField(
                  label: l.commonSupplier,
                  helper: _r.supplierId == null && _r.supplierPrinted != null
                      ? l.invReviewSupplierPrinted(_r.supplierPrinted!)
                      : null,
                  helperMaxLines: 2,
                  child: DropdownButtonFormField<String?>(
                    key: ValueKey('rev-sup-${_r.supplierId}-${suppliers.length}'),
                    initialValue: suppliers.any((s) => s.id == _r.supplierId) ? _r.supplierId : null,
                    isExpanded: true,
                    items: [
                      DropdownMenuItem(value: null, child: Text(l.invNoSupplier)),
                      for (final s in suppliers)
                        DropdownMenuItem(value: s.id, child: Text(s.name, overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged: (v) {
                      setState(() => _r.supplierId = v);
                      _checkDuplicates();
                    },
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: DdSpace.s12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: DdTextField(
                  key: const ValueKey('rev-no'),
                  label: l.invInvoiceNoShort,
                  controller: _no,
                  mono: true,
                  onChanged: (_) => _headerChanged(),
                ),
              ),
              const SizedBox(width: DdSpace.s8),
              Expanded(
                child: DdTextField(
                  key: const ValueKey('rev-date'),
                  label: l.invReviewDate,
                  hint: l.invReviewDateHint,
                  controller: _date,
                  keyboardType: TextInputType.datetime,
                  onChanged: (_) => _headerChanged(),
                  validator: (v) => (v ?? '').trim().isEmpty || _parseDate(v!) != null ? null : l.invReviewDateInvalid,
                ),
              ),
            ],
          ),
          const SizedBox(height: DdSpace.s12),
          DdTextField(
            key: const ValueKey('rev-total'),
            label: l.invReviewInvoiceTotal,
            controller: _total,
            numeric: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            suffixText: Money.currency.symbol,
            onChanged: (_) => _headerChanged(),
          ),
        ],
      ),
    );

    final banners = <Widget>[
      if (parsed != null && parsed.unreadable)
        DdBanner(variant: DdBannerVariant.danger, title: l.invReviewUnreadable, message: l.invReviewUnreadableHint),
      if (_dups.isNotEmpty)
        DdBanner(
          key: const ValueKey('rev-dup-banner'),
          variant: _dups.any((d) => d.blocking) ? DdBannerVariant.danger : DdBannerVariant.warning,
          title: _dups.any((d) => d.blocking) ? l.invDupTitle : l.invDupWarnTitle,
          message: _dups.map((d) => duplicateText(l, d)).join('\n'),
        ),
      if (_r.merged > 0)
        DdBanner(
          key: const ValueKey('rev-merge-banner'),
          variant: DdBannerVariant.info,
          message: l.invReviewMerged('${_r.merged}'),
          actions: [DdBannerAction(label: l.invReviewUndoMerge, onPressed: _undoMerge)],
        ),
    ];

    final lines = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < _r.lines.length; i++)
          _ReviewLineTile(
            key: ObjectKey(_r.lines[i]),
            index: i + 1,
            line: _r.lines[i],
            canCost: canCost,
            canPrices: canPrices,
            onPick: () => _pickProduct(_r.lines[i]),
            onCandidate: (m) => setState(() => _r.lines[i].choose(m.entry.id, m.entry.name, m.entry.unit)),
            onCreate: creator == null ? null : () => _create(creator, _r.lines[i]),
            onRemove: () => setState(() => _r.lines = [..._r.lines]..removeAt(i)),
            onChanged: () {
              setState(() {});
            },
          ),
      ],
    );

    final footer = Container(
      padding: const EdgeInsets.only(top: DdSpace.s12),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: c.borderDefault))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  l.invTotalLine(Money.format(_r.linesTotal)),
                  style: t.heading3.copyWith(color: c.textPrimary),
                ),
              ),
              Text(l.invPositionsLower('${_r.lines.length}'), style: t.bodySm.copyWith(color: c.textSecondary)),
            ],
          ),
          if (diff != null)
            Padding(
              padding: const EdgeInsets.only(top: DdSpace.s4),
              child: Text(
                diff.abs() <= Money.currency.factor
                    ? l.invReviewTotalOk(Money.format(_r.total!))
                    : l.invReviewTotalDiff(Money.format(_r.total!), Money.format(diff)),
                key: const ValueKey('rev-total-check'),
                style: t.bodySm.copyWith(
                    color: diff.abs() <= Money.currency.factor ? c.successText : c.dangerText),
              ),
            ),
          const SizedBox(height: DdSpace.s4),
          Text(l.invReviewCheckAll, style: t.bodySm.copyWith(color: c.textTertiary)),
          const SizedBox(height: DdSpace.s8),
          Row(
            children: [
              Expanded(
                flex: 2,
                child: OutlinedButton(
                  key: const ValueKey('rev-save'),
                  onPressed: _busy ? null : () => _save(open: false),
                  child: Text(l.invReviewSaveDraft, textAlign: TextAlign.center),
                ),
              ),
              const SizedBox(width: DdSpace.s8),
              Expanded(
                flex: 3,
                child: FilledButton(
                  key: const ValueKey('rev-create'),
                  onPressed: _busy ? null : () => _save(open: true),
                  child: Text(l.invReviewCreateDraft, textAlign: TextAlign.center),
                ),
              ),
            ],
          ),
        ],
      ),
    );

    return PageScaffold(
      title: l.invReviewTitle,
      actions: [
        if (widget.imagePath != null || (widget.ocrText ?? _draft?.ocrText) != null)
          IconButton(
            tooltip: l.invReviewSource,
            onPressed: _showSource,
            icon: DdIcon(DdIcons.fileText, color: c.textPrimary),
          ),
      ],
      body: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ListView(
                children: [
                  header,
                  for (final b in banners) ...[const SizedBox(height: DdSpace.s12), b],
                  const SizedBox(height: DdSpace.s16),
                  Text('${l.invPositionsTitle} · ${_r.lines.length}', style: t.heading3.copyWith(color: c.textPrimary)),
                  const SizedBox(height: DdSpace.s8),
                  lines,
                  if (ref.watch(cameraScanSupportProvider))
                    Padding(
                      padding: const EdgeInsets.only(top: DdSpace.s8),
                      child: OutlinedButton.icon(
                        key: const ValueKey('rev-scan-lines'),
                        onPressed: _scanLines,
                        icon: const DdIcon(DdIcons.scan, size: DdSizesTokens.iconSm),
                        label: Text(l.invReviewAddByScanner),
                      ),
                    ),
                  const SizedBox(height: DdSpace.s16),
                ],
              ),
            ),
            footer,
          ],
        ),
      ),
    );
  }
}

class _ReviewLineTile extends StatefulWidget {
  const _ReviewLineTile({
    super.key,
    required this.index,
    required this.line,
    required this.canCost,
    required this.canPrices,
    required this.onPick,
    required this.onCandidate,
    required this.onCreate,
    required this.onRemove,
    required this.onChanged,
  });
  final int index;
  final ReviewLine line;
  final bool canCost;
  final bool canPrices;
  final VoidCallback onPick;
  final ValueChanged<ProductMatch> onCandidate;
  final VoidCallback? onCreate;
  final VoidCallback onRemove;
  final VoidCallback onChanged;

  @override
  State<_ReviewLineTile> createState() => _ReviewLineTileState();
}

class _ReviewLineTileState extends State<_ReviewLineTile> {
  late final _qty = TextEditingController(text: Qty.format(widget.line.qty));
  late final _cost = TextEditingController(text: Money.toInput(widget.line.unitCost));
  late final _price =
      TextEditingController(text: widget.line.newPrice == null ? '' : Money.toInput(widget.line.newPrice!));

  @override
  void didUpdateWidget(_ReviewLineTile old) {
    super.didUpdateWidget(old);
    // A scan (+1) changed the quantity outside the field.
    if (QtyField.parse(_qty.text) != widget.line.qty) _qty.text = Qty.format(widget.line.qty);
  }

  @override
  void dispose() {
    _qty.dispose();
    _cost.dispose();
    _price.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    final line = widget.line;
    final (edge, bandText) = switch (line.band) {
      MatchBand.auto => (c.success, l.invReviewBandAuto),
      MatchBand.suggested => (c.warning, l.invReviewBandSuggested),
      MatchBand.unmatched => (c.danger, l.invReviewBandUnmatched),
    };
    final flags = <String>[
      if (line.sumMismatch) l.invReviewFlagSum(Money.format(line.printedSum!)),
      if (line.flags.contains(LineFlag.unitMismatch)) l.invReviewFlagUnit(line.unitRaw ?? line.unit ?? ''),
      if (line.flags.contains(LineFlag.lowConfidence)) l.invReviewFlagLowConf,
      if (line.flags.contains(LineFlag.samePrice)) l.invReviewFlagSamePrice,
      if (line.flags.contains(LineFlag.merged)) l.invReviewFlagMerged('${line.mergedFrom.length}'),
    ];
    final others = line.candidates.where((m) => m.entry.id != line.productId && m.band != MatchBand.unmatched).toList();
    return Container(
      margin: const EdgeInsets.only(bottom: DdSpace.s8),
      // A coloured left edge needs a non-uniform border, which Flutter
      // draws only without a radius.
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(
          left: BorderSide(color: edge, width: 4),
          top: BorderSide(color: c.borderSubtle),
          right: BorderSide(color: c.borderSubtle),
          bottom: BorderSide(color: c.borderSubtle),
        ),
      ),
      padding: const EdgeInsets.fromLTRB(DdSpace.s12, DdSpace.s8, DdSpace.s4, DdSpace.s12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${widget.index}. ${line.rawName}',
                        maxLines: 3, overflow: TextOverflow.ellipsis, style: t.bodySm.copyWith(color: c.textSecondary)),
                    const SizedBox(height: DdSpace.s4),
                    InkWell(
                      key: ValueKey('rev-pick-${widget.index}'),
                      onTap: widget.onPick,
                      child: Row(
                        children: [
                          DdIcon(DdIcons.package, size: DdSizesTokens.iconSm, color: edge),
                          const SizedBox(width: DdSpace.s4),
                          Flexible(
                            child: Text(
                              line.productName ?? l.invReviewPickProduct,
                              style: t.bodyStrong.copyWith(color: line.productId == null ? c.dangerText : c.textPrimary),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Text(bandText, style: t.caption.copyWith(color: c.textTertiary)),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                key: ValueKey('rev-menu-${widget.index}'),
                tooltip: l.commonMore,
                icon: DdIcon(DdIcons.moreHorizontal, size: DdSizesTokens.iconSm, color: c.textSecondary),
                onSelected: (v) {
                  switch (v) {
                    case 'pick':
                      widget.onPick();
                    case 'create':
                      widget.onCreate?.call();
                    case 'remove':
                      widget.onRemove();
                    default:
                      final m = others.where((x) => x.entry.id == v).firstOrNull;
                      if (m != null) widget.onCandidate(m);
                  }
                },
                itemBuilder: (_) => [
                  for (final m in others) PopupMenuItem(value: m.entry.id, child: Text(m.entry.name)),
                  PopupMenuItem(value: 'pick', child: Text(l.invReviewPickProduct)),
                  if (widget.onCreate != null) PopupMenuItem(value: 'create', child: Text(l.coreScanCreateProduct)),
                  PopupMenuItem(value: 'remove', child: Text(l.invReviewRemoveLine)),
                ],
              ),
            ],
          ),
          const SizedBox(height: DdSpace.s8),
          Padding(
            padding: const EdgeInsetsDirectional.only(end: DdSpace.s8),
            // Phone widths: quantity narrower than the money fields and no
            // currency suffix on the cost (the line sum shows it), so a
            // 7-digit cost is not clipped.
            child: LayoutBuilder(
              builder: (context, box) {
                final narrow = box.maxWidth < 480;
                return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 2,
                  child: DdTextField(
                    key: ValueKey('rev-qty-${widget.index}'),
                    label: l.invQtyShort,
                    controller: _qty,
                    numeric: true,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    suffixText: line.productUnit == null ? null : Qty.unitLabel(line.productUnit!, l),
                    validator: (v) {
                      final q = QtyField.parse(v ?? '');
                      if (q == null || q <= 0) return l.errQtyMustBePositive;
                      return line.productUnit == null ? null : validateQty(q, line.productUnit!);
                    },
                    onChanged: (v) {
                      final q = QtyField.parse(v);
                      if (q != null) line.qty = q;
                      widget.onChanged();
                    },
                  ),
                ),
                if (widget.canCost) ...[
                  const SizedBox(width: DdSpace.s8),
                  Expanded(
                    flex: 3,
                    child: DdTextField(
                      key: ValueKey('rev-cost-${widget.index}'),
                      label: l.invPurchasePrice,
                      controller: _cost,
                      numeric: true,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      suffixText: narrow ? null : Money.currency.symbol,
                      validator: (v) {
                        final m = Money.parse(v ?? '');
                        if (m == null) return l.commonInvalidAmount;
                        if (m < 0) return l.commonCannotBeNegative;
                        return null;
                      },
                      onChanged: (v) {
                        final m = Money.parse(v);
                        if (m != null) line.unitCost = m;
                        widget.onChanged();
                      },
                    ),
                  ),
                ],
                if (widget.canPrices) ...[
                  const SizedBox(width: DdSpace.s8),
                  Expanded(
                    flex: 3,
                    child: DdTextField(
                      key: ValueKey('rev-price-${widget.index}'),
                      label: l.invNewPrice,
                      controller: _price,
                      numeric: true,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      validator: (v) {
                        if ((v ?? '').trim().isEmpty) return null;
                        final m = Money.parse(v!);
                        return m == null || m <= 0 ? l.invInvalidPrice : null;
                      },
                      onChanged: (v) {
                        line.newPrice = v.trim().isEmpty ? null : Money.parse(v);
                        widget.onChanged();
                      },
                    ),
                  ),
                ],
              ],
                );
              },
            ),
          ),
          if (widget.canCost)
            Padding(
              padding: const EdgeInsets.only(top: DdSpace.s4),
              child: Text(l.invReviewLineSum(Money.format(line.total)),
                  style: t.numericStrong.copyWith(color: c.textPrimary)),
            ),
          for (final f in flags)
            Padding(
              padding: const EdgeInsets.only(top: DdSpace.s4),
              child: Text(f, style: t.bodySm.copyWith(color: c.warningText)),
            ),
        ],
      ),
    );
  }
}
