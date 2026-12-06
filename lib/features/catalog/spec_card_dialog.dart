// «Печать характеристик»: the options dialog (format, wholesale price), the
// in-app preview and printing of the spec cards (spec_card_pdf.dart). Opened
// from the product card and from the catalog's multi-select actions.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';

import '../../core/db/database.dart';
import '../../core/design/design.dart';
import '../../core/providers.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../../modules/m04_catalog/application/product_photo_store.dart';
import '../../modules/m04_catalog/domain/spec_card.dart';
import 'price_labels.dart' show showPriceLabelsDialog;
import 'product_ui.dart';
import 'spec_card_pdf.dart';

/// Where a finished PDF goes: `print` sends it to the system print dialog
/// (as the price labels), `preview` opens the in-app preview. Tests replace
/// them.
class SpecCardOutput {
  const SpecCardOutput({required this.print, required this.preview});
  final Future<void> Function(Uint8List bytes, String name) print;
  final Future<void> Function(BuildContext context, Uint8List bytes, String name) preview;
}

final specCardOutputProvider = Provider<SpecCardOutput>((ref) => SpecCardOutput(
      print: (bytes, name) => Printing.layoutPdf(onLayout: (_) async => bytes, name: name),
      preview: (context, bytes, name) => Navigator.of(context).push(MaterialPageRoute<void>(
          fullscreenDialog: true, builder: (_) => SpecCardPreviewPage(bytes: bytes, name: name))),
    ));

/// Photo bytes of [ids] that have one (the file natively, the browser
/// store on the web).
Future<Map<String, Uint8List>> specCardPhotos(ProductPhotos photos, Iterable<String> ids) async {
  final out = <String, Uint8List>{};
  for (final id in ids) {
    final blob = photos.blobs[id];
    if (blob != null) {
      out[id] = blob;
      continue;
    }
    if (kIsWeb) continue;
    final File? f = photos.fileOf(id);
    if (f == null) continue;
    try {
      out[id] = await f.readAsBytes();
    } catch (_) {/* a photo that cannot be read: the card goes without it */}
  }
  return out;
}

/// Options and printing of the spec cards of [products].
Future<void> showSpecCardDialog(BuildContext context, List<Product> products) => showFormDialog<void>(context,
    title: context.l10n.prodSpecCardPrint, width: 560, child: _SpecCardDialog(products: products));

class _SpecCardDialog extends ConsumerStatefulWidget {
  const _SpecCardDialog({required this.products});
  final List<Product> products;

  @override
  ConsumerState<_SpecCardDialog> createState() => _SpecCardDialogState();
}

class _SpecCardDialogState extends ConsumerState<_SpecCardDialog> {
  // One product: a card of its own (A5); several: a showcase sheet (A6).
  late SpecCardFormat _format = widget.products.length > 1 ? SpecCardFormat.a6 : SpecCardFormat.a5;
  bool _wholesale = false;
  bool _busy = false;

  bool get _hasWholesale => widget.products.any((p) => (p.wholesalePrice ?? 0) > 0);

  Future<Uint8List> _pdf() async {
    final photos = await specCardPhotos(ref.read(productPhotosProvider), widget.products.map((p) => p.id));
    return buildSpecCardsPdf(
      widget.products,
      format: _format,
      showWholesale: _wholesale && _hasWholesale,
      storeName: ref.read(settingProvider('store_name')),
      photos: photos,
    );
  }

  Future<void> _run({required bool preview}) async {
    if (_busy) return;
    setState(() => _busy = true);
    final out = ref.read(specCardOutputProvider);
    final name = L.printable(L.receipt.prodSpecs);
    try {
      final bytes = await _pdf();
      if (!mounted) return;
      if (preview) {
        await out.preview(context, bytes, name);
      } else {
        await out.print(bytes, name);
        if (mounted) Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    final store = (ref.watch(settingProvider('store_name')) ?? '').trim();
    final sheets = _format.sheetsFor(widget.products.length);

    Widget tile(SpecCardFormat f) {
      final on = f == _format;
      final sub = switch (f) {
        SpecCardFormat.a4 => l.prodSpecCardA4,
        SpecCardFormat.a5 => l.prodSpecCardA5,
        SpecCardFormat.a6 => l.prodSpecCardA6,
      };
      return Semantics(
        selected: on,
        button: true,
        child: Material(
          key: ValueKey('spec-card-format-${f.name}'),
          color: on ? c.primarySubtle : c.surface,
          shape: RoundedRectangleBorder(
            borderRadius: DdRadius.borderLg,
            side: BorderSide(color: on ? c.primary : c.borderDefault, width: on ? 2 : 1),
          ),
          child: InkWell(
            customBorder: const RoundedRectangleBorder(borderRadius: DdRadius.borderLg),
            onTap: () => setState(() => _format = f),
            child: Padding(
              padding: const EdgeInsets.all(DdSpace.s12),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                PIconTile(DdIcons.fileText, tone: on ? DdTone.primary : DdTone.neutral, size: DdSizesTokens.controlMd),
                const SizedBox(width: DdSpace.s12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(f.name.toUpperCase(),
                        style: dd.type.bodyStrong.copyWith(color: on ? c.primaryText : c.textPrimary)),
                    Text(sub, style: dd.type.caption.copyWith(color: c.textTertiary, fontWeight: FontWeight.w400)),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(DdSpace.s24, DdSpace.s4, DdSpace.s24, DdSpace.s20),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(l.prodSpecCardIntro, style: dd.type.body.copyWith(color: c.textSecondary)),
        const SizedBox(height: DdSpace.s16),
        Text(l.prodSpecCardFormat, style: dd.type.label.copyWith(color: c.textPrimary)),
        const SizedBox(height: DdSpace.s8),
        LayoutBuilder(builder: (context, box) {
          // three equal tiles in a row where they fit, a column on phones
          if (box.maxWidth >= 480) {
            return IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (final f in SpecCardFormat.values) ...[
                  if (f != SpecCardFormat.values.first) const SizedBox(width: DdSpace.s8),
                  Expanded(child: tile(f)),
                ],
              ]),
            );
          }
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final f in SpecCardFormat.values) ...[
              if (f != SpecCardFormat.values.first) const SizedBox(height: DdSpace.s8),
              tile(f),
            ],
          ]);
        }),
        const SizedBox(height: DdSpace.s16),
        if (_hasWholesale) ...[
          Row(children: [
            DdSwitch(
                key: const ValueKey('spec-card-wholesale'),
                value: _wholesale,
                onChanged: (v) => setState(() => _wholesale = v)),
            const SizedBox(width: DdSpace.s8),
            Expanded(child: Text(l.prodSpecCardWholesale, style: dd.type.body.copyWith(color: c.textPrimary))),
          ]),
          const SizedBox(height: DdSpace.s12),
        ],
        Text(store.isEmpty ? l.prodSpecCardNoStore : l.prodSpecCardStore(store),
            style: dd.type.bodySm.copyWith(color: c.textTertiary)),
        const SizedBox(height: DdSpace.s4),
        Text(l.prodSpecCardSheets('${widget.products.length}', '$sheets'),
            style: dd.type.bodySm
                .copyWith(color: c.textSecondary, fontFeatures: const [FontFeature.tabularFigures()])),
        if (_busy)
          Padding(
            padding: const EdgeInsets.only(top: DdSpace.s8),
            child: Text(l.prodPreparingPdf, style: dd.type.bodySm.copyWith(color: c.infoText)),
          ),
        const SizedBox(height: DdSpace.s20),
        Wrap(alignment: WrapAlignment.end, spacing: DdSpace.s8, runSpacing: DdSpace.s8, children: [
          PBtn(variant: DdButtonVariant.ghost, onPressed: () => Navigator.pop(context), label: l.commonCancel),
          // The same characteristics on a label printer's sticker (58 × 30 …).
          PBtn(
            key: const ValueKey('spec-card-sticker'),
            variant: DdButtonVariant.secondary,
            onPressed: _busy
                ? null
                : () {
                    final ids = {for (final p in widget.products) p.id};
                    final nav = Navigator.of(context);
                    final host = nav.context;
                    nav.pop();
                    showPriceLabelsDialog(host, ids, specs: true);
                  },
            icon: DdIcons.tag,
            label: l.prodSpecStickerOpen,
          ),
          PBtn(
            key: const ValueKey('spec-card-preview'),
            variant: DdButtonVariant.secondary,
            onPressed: _busy ? null : () => _run(preview: true),
            icon: DdIcons.eye,
            label: l.prodSpecCardPreview,
          ),
          PBtn(
            key: const ValueKey('spec-card-print'),
            autofocus: true,
            onPressed: _busy ? null : () => _run(preview: false),
            loading: _busy,
            icon: DdIcons.printer,
            label: l.commonPrint,
          ),
        ]),
      ]),
    );
  }
}

/// Full-screen preview of the cards with the print and share actions of
/// the printing package.
class SpecCardPreviewPage extends StatelessWidget {
  const SpecCardPreviewPage({super.key, required this.bytes, required this.name});
  final Uint8List bytes;
  final String name;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.prodSpecCardPreview)),
      backgroundColor: c.canvas,
      body: PdfPreview(
        build: (PdfPageFormat _) async => bytes,
        pdfFileName: '$name.pdf',
        canChangePageFormat: false,
        canChangeOrientation: false,
        canDebug: false,
        allowSharing: !kIsWeb,
        previewPageMargin: const EdgeInsets.all(DdSpace.s12),
        scrollViewDecoration: BoxDecoration(color: c.canvas),
        pdfPreviewPageDecoration: BoxDecoration(color: c.surface, boxShadow: ddOverlayShadows(context.dd.shadows.overlay)),
      ),
    );
  }
}
