import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../core/db/database.dart';
import '../../core/money.dart';
import '../../core/hardware/pdf_fonts.dart';
import '../../core/providers.dart';
import '../../core/design/design.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../../modules/m04_catalog/domain/phone_specs.dart';
import '../../modules/m04_catalog/domain/product_logic.dart';
import 'phone_specs_ui.dart' show phoneSpecLabelSets;
import 'product_ui.dart';
import '../../modules/m04_catalog/data/products_repo.dart';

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

/// The phone specs of [name] as printed on a label («Память: 128 ГБ»,
/// «ОЗУ: 6 ГБ», «Цвет: Чёрный», headings in [pl]) and the model without
/// them; null when the name was not written by the phone chips (1.1.6,
/// [readPhoneName] in any UI language of [sets]).
({String model, List<String> lines})? labelPhoneSpecs(
    String name, List<PhoneSpecLabels> sets, AppLocalizations pl) {
  final r = readPhoneName(name, sets);
  if (r == null) return null;
  final s = r.specs;
  final color = s.color != null ? r.labels.color(s.color!) : s.otherColor?.trim();
  return (
    model: r.model,
    lines: [
      if (s.storageGb != null) '${pl.prodPhoneStorage}: ${r.labels.size(s.storageGb!)}',
      if (s.ramGb != null) '${pl.prodPhoneRam}: ${r.labels.size(s.ramGb!)}',
      if (color != null && color.isNotEmpty) '${pl.prodPhoneColor}: $color',
    ],
  );
}

/// Builds the price label PDF. [fonts] can be injected in tests.
/// [showSpecs]: a phone named by the chips (1.1.6) prints its model and,
/// under it, memory, RAM and colour ([labelPhoneSpecs]); other products
/// print as before. [specLabels]: the UI languages to read names in
/// (default all, the current first).
Future<Uint8List> buildPriceLabelsPdf(
  List<Product> products, {
  LabelLayout layout = LabelLayout.medium,
  int copies = 1,
  bool showBarcode = true,
  bool showSpecs = true,
  List<PhoneSpecLabels>? specLabels,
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
  final sets = showSpecs ? (specLabels ?? phoneSpecLabelSets(L.current)) : const <PhoneSpecLabels>[];

  pw.Widget label(Product p) {
    final bc = showBarcode ? labelBarcode(p.barcode) : null;
    final phone = showSpecs ? labelPhoneSpecs(p.name, sets, pl) : null;
    final specs = phone?.lines ?? const <String>[];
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
        pw.Text(phone?.model ?? p.name,
            maxLines: small ? 2 : 3,
            style: pw.TextStyle(fontSize: big ? 12 : (small ? 7 : 9), fontWeight: pw.FontWeight.bold)),
        // Phone specs: one per line on a large label, in one line otherwise.
        if (specs.isNotEmpty && big)
          for (final s in specs) pw.Text(L.printable(s), maxLines: 1, style: const pw.TextStyle(fontSize: 9))
        else if (specs.isNotEmpty)
          pw.Text(L.printable(specs.join(' · ')),
              maxLines: 2, style: pw.TextStyle(fontSize: small ? 5.5 : 7)),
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
  bool _specs = true;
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
          layout: _layout, copies: copies, showBarcode: _barcode, showSpecs: _specs, storeName: store);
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
            child: DdTextField(
              label: l.prodCopiesEach,
              controller: _copies,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              numeric: true,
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
        const SizedBox(height: DdSpace.s8),
        Row(children: [
          DdSwitch(
            key: const ValueKey('labels-specs'),
            value: _specs,
            onChanged: (v) => setState(() => _specs = v),
          ),
          const SizedBox(width: DdSpace.s8),
          Expanded(child: Text(l.prodPrintSpecs, style: dd.type.body.copyWith(color: c.textPrimary))),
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
