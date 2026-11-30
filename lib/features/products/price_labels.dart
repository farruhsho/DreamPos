import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../core/db/database.dart';
import '../../core/money.dart';
import '../../core/printing/pdf_fonts.dart';
import '../../core/providers.dart';
import '../../core/design/design.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import 'product_logic.dart';
import 'product_ui.dart';
import 'products_repo.dart';

/// A4 label grid presets.
enum LabelLayout {
  small(4, 10),
  medium(3, 8),
  large(2, 5);

  const LabelLayout(this.cols, this.rows);
  final int cols;
  final int rows;
  int get perPage => cols * rows;

  String labelIn(AppLocalizations l) => switch (this) {
        LabelLayout.small => l.prodLabelSmall,
        LabelLayout.medium => l.prodLabelMedium,
        LabelLayout.large => l.prodLabelLarge,
      };
  String get label => labelIn(L.current);
}

/// Picks a symbology the scanner will read back as the same code.
pw.Barcode? labelBarcode(String? code) {
  if (code == null || code.isEmpty) return null;
  if (Ean13.isValid(code)) return pw.Barcode.ean13();
  if (Ean13.isValidEan8(code)) return pw.Barcode.ean8();
  if (code.codeUnits.every((c) => c >= 32 && c < 127)) return pw.Barcode.code128();
  return null; // non-ASCII: cannot be encoded
}

/// Builds the price label PDF. [fonts] can be injected in tests.
Future<Uint8List> buildPriceLabelsPdf(
  List<Product> products, {
  LabelLayout layout = LabelLayout.medium,
  int copies = 1,
  bool showBarcode = true,
  String? storeName,
  DateTime? date,
  CurrencyConfig? currency,
  pw.ThemeData? theme,
}) async {
  final th = theme ?? await PdfFonts.theme();
  // Printed labels are read by customers: store receipt language.
  final pl = L.receipt;
  final doc = pw.Document(theme: th, title: L.printable(pl.prodPriceLabels), author: 'DreamPOS');
  final labels = [for (final p in products) for (var i = 0; i < copies; i++) p];
  final d = date ?? DateTime.now();
  final dateStr = formatDate(d);
  const margin = 6 * PdfPageFormat.mm;
  final pageW = PdfPageFormat.a4.width - 2 * margin;
  final pageH = PdfPageFormat.a4.height - 2 * margin;
  final w = pageW / layout.cols;
  final h = pageH / layout.rows;
  final big = layout == LabelLayout.large;
  final small = layout == LabelLayout.small;

  pw.Widget label(Product p) {
    final bc = showBarcode ? labelBarcode(p.barcode) : null;
    final perUnit = p.unit == 'pcs' ? '' : ' / ${L.printable(Qty.unitLabel(p.unit, pl))}';
    return pw.Container(
      width: w,
      height: h,
      padding: pw.EdgeInsets.all(small ? 3 : 5),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: PdfColors.grey500, width: 0.4, style: pw.BorderStyle.dashed),
      ),
      child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
        if (storeName != null && storeName.isNotEmpty && !small)
          pw.Text(storeName,
              maxLines: 1, style: const pw.TextStyle(fontSize: 6, color: PdfColors.grey700)),
        pw.Text(p.name,
            maxLines: small ? 2 : 3,
            style: pw.TextStyle(fontSize: big ? 12 : (small ? 7 : 9), fontWeight: pw.FontWeight.bold)),
        pw.Spacer(),
        pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
          pw.Expanded(
            child: pw.FittedBox(
              fit: pw.BoxFit.scaleDown,
              alignment: pw.Alignment.centerLeft,
              child: pw.Text('${Money.format(p.price, c: currency)}$perUnit',
                  style: pw.TextStyle(fontSize: big ? 30 : (small ? 14 : 20), fontWeight: pw.FontWeight.bold)),
            ),
          ),
        ]),
        pw.SizedBox(height: 2),
        pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
          if (bc != null)
            pw.Expanded(
              child: pw.BarcodeWidget(
                barcode: bc,
                data: p.barcode!,
                height: big ? 34 : (small ? 18 : 24),
                drawText: true,
                textStyle: pw.TextStyle(font: th.defaultTextStyle.font, fontSize: small ? 5 : 6),
              ),
            )
          else
            pw.Expanded(
              child: pw.Text(p.sku == null ? '' : L.printable(pl.prodSkuShort(p.sku!)), style: const pw.TextStyle(fontSize: 6)),
            ),
          pw.SizedBox(width: 4),
          pw.Text(dateStr, style: const pw.TextStyle(fontSize: 5.5, color: PdfColors.grey700)),
        ]),
      ]),
    );
  }

  for (var start = 0; start < labels.length; start += layout.perPage) {
    final chunk = labels.sublist(start, (start + layout.perPage).clamp(0, labels.length));
    doc.addPage(pw.Page(
      pageFormat: PdfPageFormat.a4,
      theme: th,
      margin: const pw.EdgeInsets.all(margin),
      build: (_) => pw.Wrap(children: [for (final p in chunk) label(p)]),
    ));
  }
  return doc.save();
}

/// Options dialog + print preview for price labels of [ids].
Future<void> showPriceLabelsDialog(BuildContext context, Set<String> ids) =>
    showFormDialog<void>(context, title: context.l10n.prodPrintLabelsTitle, width: 520, child: _LabelsDialog(ids: ids));

class _LabelsDialog extends ConsumerStatefulWidget {
  const _LabelsDialog({required this.ids});
  final Set<String> ids;
  @override
  ConsumerState<_LabelsDialog> createState() => _LabelsDialogState();
}

class _LabelsDialogState extends ConsumerState<_LabelsDialog> {
  LabelLayout _layout = LabelLayout.medium;
  final _copies = TextEditingController(text: '1');
  bool _barcode = true;
  bool _busy = false;

  @override
  void dispose() {
    _copies.dispose();
    super.dispose();
  }

  Future<void> _print() async {
    if (_busy) return;
    final copies = int.tryParse(_copies.text.trim()) ?? 0;
    final l = context.l10n;
    if (copies < 1 || copies > 100) {
      showError(context, l.prodCopiesRange);
      return;
    }
    setState(() => _busy = true);
    try {
      final products = await ref.read(productsRepoProvider).byIds(widget.ids);
      final store = ref.read(settingProvider('store_name'));
      final bytes = await buildPriceLabelsPdf(products,
          layout: _layout, copies: copies, showBarcode: _barcode, storeName: store);
      await Printing.layoutPdf(onLayout: (_) async => bytes, name: l.prodPriceLabels);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final copies = int.tryParse(_copies.text.trim()) ?? 0;
    final total = widget.ids.length * (copies < 1 ? 0 : copies);
    final pages = (total / _layout.perPage).ceil();
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;

    Widget tile(LabelLayout lt) {
      final on = lt == _layout;
      return Semantics(
        selected: on,
        button: true,
        child: Material(
          color: on ? c.primarySubtle : c.surface,
          shape: RoundedRectangleBorder(
            borderRadius: DdRadius.borderLg,
            side: BorderSide(color: on ? c.primary : c.borderDefault, width: on ? 2 : 1),
          ),
          child: InkWell(
            customBorder: const RoundedRectangleBorder(borderRadius: DdRadius.borderLg),
            onTap: () => setState(() => _layout = lt),
            child: Padding(
              padding: const EdgeInsets.all(DdSpace.s12),
              child: Row(children: [
                PIconTile(DdIcons.tag, tone: on ? DdTone.primary : DdTone.neutral, size: DdSizesTokens.controlMd),
                const SizedBox(width: DdSpace.s12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(lt.labelIn(l),
                        style: dd.type.bodyStrong.copyWith(color: on ? c.primaryText : c.textPrimary)),
                    Text('${lt.cols} × ${lt.rows} · A4',
                        style: dd.type.caption.copyWith(color: c.textTertiary, fontWeight: FontWeight.w400)),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(DdSpace.s24, DdSpace.s4, DdSpace.s24, DdSpace.s20),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(l.prodLabelsIntro('${widget.ids.length}'), style: dd.type.body.copyWith(color: c.textSecondary)),
        const SizedBox(height: DdSpace.s16),
        Text(l.prodLabelSize, style: dd.type.label.copyWith(color: c.textPrimary)),
        const SizedBox(height: DdSpace.s8),
        LayoutBuilder(builder: (context, box) {
          final cols = box.maxWidth >= 400 ? 2 : 1;
          final w = (box.maxWidth - DdSpace.s8 * (cols - 1)) / cols;
          return Wrap(spacing: DdSpace.s8, runSpacing: DdSpace.s8, children: [
            for (final lt in LabelLayout.values) SizedBox(width: w, child: tile(lt)),
          ]);
        }),
        const SizedBox(height: DdSpace.s16),
        Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          SizedBox(
            width: 160,
            child: TextField(
              controller: _copies,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              style: dd.type.numeric.copyWith(color: c.textPrimary),
              decoration: InputDecoration(labelText: l.prodCopiesEach),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _print(),
            ),
          ),
          const SizedBox(width: DdSpace.s16),
          Expanded(
            child: Text(l.prodLabelsTotal('$total', '$pages'),
                style: dd.type.bodySm.copyWith(
                    color: c.textSecondary, fontFeatures: const [FontFeature.tabularFigures()])),
          ),
        ]),
        const SizedBox(height: DdSpace.s12),
        Row(children: [
          DdSwitch(value: _barcode, onChanged: (v) => setState(() => _barcode = v)),
          const SizedBox(width: DdSpace.s8),
          Expanded(child: Text(l.prodPrintBarcode, style: dd.type.body.copyWith(color: c.textPrimary))),
        ]),
        if (_busy)
          Padding(
            padding: const EdgeInsets.only(top: DdSpace.s8),
            child: Text(l.prodPreparingPdf, style: dd.type.bodySm.copyWith(color: c.infoText)),
          ),
        const SizedBox(height: DdSpace.s20),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          PBtn(variant: DdButtonVariant.ghost, onPressed: () => Navigator.pop(context), label: l.commonCancel),
          const SizedBox(width: DdSpace.s8),
          PBtn(
            autofocus: true,
            onPressed: _busy || total == 0 ? null : _print,
            loading: _busy,
            icon: DdIcons.printer,
            label: l.commonPrint,
          ),
        ]),
      ]),
    );
  }
}
