import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/hardware/ocr/invoice_ocr.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../../modules/m07_purchasing/application/invoice_import.dart';
import '../../modules/m07_purchasing/domain/invoice/receipt_draft.dart';
import 'invoice_review_page.dart';
import 'receipt_drafts_view.dart';

/// Opens [InvoiceCapturePage] full screen.
Future<void> openInvoiceCapture(BuildContext context) => Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute(builder: (_) => const InvoiceCapturePage()),
    );

/// «Накладная по фото» (plan_final §4): photo (camera app) or gallery →
/// same-photo check (D2) → rotate → recognize (Tesseract, on the phone,
/// offline) → review. Recognition is an assistant: the review is mandatory.
class InvoiceCapturePage extends ConsumerStatefulWidget {
  const InvoiceCapturePage({super.key});

  @override
  ConsumerState<InvoiceCapturePage> createState() => _InvoiceCapturePageState();
}

class _InvoiceCapturePageState extends ConsumerState<InvoiceCapturePage> {
  InvoiceImage? _image;
  int _turns = 0;
  String _langs = OcrLangs.ruUz;
  bool _busy = false;
  InvoiceImage? _pending;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkPending());
  }

  Future<void> _checkPending() async {
    try {
      final p = await ref.read(invoiceImageSourceProvider).pending();
      if (mounted && p != null) setState(() => _pending = p);
    } catch (_) {
      // No pending photo readable: nothing to offer.
    }
  }

  Future<void> _use(InvoiceImage? img) async {
    if (img == null || !mounted) return;
    // D2: the same photo bytes were imported before.
    final hits = await ref.read(invoiceDuplicateCheckerProvider).samePhoto(img.hash);
    if (!mounted) return;
    if (hits.isNotEmpty) {
      final go = await resolveInvoiceDuplicates(context, ref, hits, posting: false);
      if (go == null || !mounted) return;
    }
    setState(() {
      _image = img;
      _turns = 0;
      _pending = null;
    });
  }

  Future<void> _take() async {
    final l = context.l10n;
    try {
      await _use(await ref.read(invoiceImageSourceProvider).takePhoto());
    } on PlatformException catch (e) {
      if (!mounted) return;
      showError(context, e.code == 'CAMERA_DENIED' ? l.invCaptureCameraDenied : l.invCaptureFailed);
    } catch (e) {
      if (mounted) showError(context, l.invCaptureFailed);
    }
  }

  Future<void> _pick() async {
    final l = context.l10n;
    try {
      await _use(await ref.read(invoiceImageSourceProvider).pickImage(l.invCaptureImages));
    } catch (e) {
      if (mounted) showError(context, l.invCaptureFailed);
    }
  }

  Future<void> _recognize() async {
    final img = _image;
    if (img == null || _busy) return;
    final l = context.l10n;
    setState(() => _busy = true);
    try {
      final ocr = ref.read(invoiceOcrProvider);
      final prepared = await ocr.prepare(img.path, rotate: _turns * 90);
      final res = await ocr.recognize(prepared, langs: _langs);
      final review = await ref.read(invoiceImportServiceProvider).analyze(res.page);
      await ref.read(invoiceImageSourceProvider).clearPending();
      if (!mounted) return;
      final text = res.page.text;
      await Navigator.of(context).pushReplacement(MaterialPageRoute<void>(
        builder: (_) => InvoiceReviewPage(
          review: review,
          imagePath: img.path,
          imageHash: img.hash,
          ocrText: text.length > draftMaxOcrText ? text.substring(0, draftMaxOcrText) : text,
          ocrMode: res.mode,
        ),
      ));
    } catch (e) {
      if (mounted) showError(context, l.invCaptureOcrFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _langLabel(AppLocalizations l, String v) => switch (v) {
        OcrLangs.ruUz => l.invCaptureLangRuUz,
        OcrLangs.ruEn => l.invCaptureLangRuEn,
        OcrLangs.uzCyrRu => l.invCaptureLangUzCyr,
        _ => l.invCaptureLangAll,
      };

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    final source = ref.watch(invoiceImageSourceProvider);
    final img = _image;

    final sourceButtons = Wrap(
      spacing: DdSpace.s8,
      runSpacing: DdSpace.s8,
      alignment: WrapAlignment.center,
      children: [
        if (source.canTakePhoto)
          FilledButton.icon(
            key: const ValueKey('cap-take'),
            onPressed: _busy ? null : _take,
            icon: const DdIcon(DdIcons.camera, size: DdSizesTokens.iconSm),
            label: Text(l.invCaptureTake),
          ),
        OutlinedButton.icon(
          key: const ValueKey('cap-pick'),
          onPressed: _busy ? null : _pick,
          icon: const DdIcon(DdIcons.image, size: DdSizesTokens.iconSm),
          label: Text(l.invCapturePick),
        ),
      ],
    );

    Widget body;
    if (img == null) {
      body = ListView(
        children: [
          if (_pending != null)
            Padding(
              padding: const EdgeInsets.only(bottom: DdSpace.s12),
              child: DdBanner(
                key: const ValueKey('cap-pending'),
                variant: DdBannerVariant.info,
                message: l.invCapturePending,
                actions: [DdBannerAction(label: l.invCaptureUsePending, onPressed: () => _use(_pending))],
              ),
            ),
          DdEmptyState(title: l.invCaptureTitle, message: l.invCaptureHint),
          const SizedBox(height: DdSpace.s16),
          sourceButtons,
        ],
      );
    } else {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: DecoratedBox(
              decoration: BoxDecoration(color: c.surface2, borderRadius: DdRadius.borderMd),
              child: ClipRRect(
                borderRadius: DdRadius.borderMd,
                child: RotatedBox(
                  quarterTurns: _turns,
                  child: Image.file(
                    File(img.path),
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => Center(child: DdIcon(DdIcons.image, color: c.textTertiary)),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: DdSpace.s8),
          Text(l.invCaptureRotateHint, textAlign: TextAlign.center, style: t.bodySm.copyWith(color: c.textSecondary)),
          const SizedBox(height: DdSpace.s8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton.outlined(
                key: const ValueKey('cap-rotate-left'),
                tooltip: l.invCaptureRotateLeft,
                onPressed: _busy ? null : () => setState(() => _turns = (_turns + 3) % 4),
                icon: const DdIcon(DdIcons.rotateCcw),
              ),
              const SizedBox(width: DdSpace.s12),
              IconButton.outlined(
                key: const ValueKey('cap-rotate-right'),
                tooltip: l.invCaptureRotateRight,
                onPressed: _busy ? null : () => setState(() => _turns = (_turns + 1) % 4),
                icon: const DdIcon(DdIcons.rotate),
              ),
              const SizedBox(width: DdSpace.s12),
              Flexible(
                child: DropdownButton<String>(
                  key: const ValueKey('cap-langs'),
                  value: _langs,
                  isExpanded: true,
                  onChanged: _busy ? null : (v) => setState(() => _langs = v ?? OcrLangs.ruUz),
                  items: [
                    for (final v in OcrLangs.values) DropdownMenuItem(value: v, child: Text(_langLabel(l, v))),
                  ],
                ),
              ),
            ],
          ),
          if (_langs == OcrLangs.all)
            Text(l.invCaptureLangAllSlow, textAlign: TextAlign.center, style: t.bodySm.copyWith(color: c.warningText)),
          const SizedBox(height: DdSpace.s12),
          if (_busy) ...[
            const LinearProgressIndicator(),
            const SizedBox(height: DdSpace.s8),
            Text(l.invCaptureRunning, textAlign: TextAlign.center, style: t.bodySm.copyWith(color: c.textSecondary)),
            const SizedBox(height: DdSpace.s8),
          ],
          Row(
            children: [
              Expanded(
                flex: 2,
                child: OutlinedButton(
                  key: const ValueKey('cap-again'),
                  onPressed: _busy ? null : () => setState(() => _image = null),
                  child: Text(l.invCaptureAnother, textAlign: TextAlign.center),
                ),
              ),
              const SizedBox(width: DdSpace.s8),
              Expanded(
                flex: 3,
                child: FilledButton.icon(
                  key: const ValueKey('cap-recognize'),
                  onPressed: _busy ? null : _recognize,
                  icon: const DdIcon(DdIcons.scan, size: DdSizesTokens.iconSm),
                  label: Text(l.invCaptureRecognize),
                ),
              ),
            ],
          ),
        ],
      );
    }
    return PageScaffold(title: l.invCaptureTitle, body: body);
  }
}
