import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart' show XTypeGroup, openFile;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../core/platform/downloads.dart';
import '../../core/providers.dart';
import '../../core/design/design.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../../modules/m04_catalog/domain/product_logic.dart';
import 'product_ui.dart';
import 'similar_products.dart';
import '../../modules/m04_catalog/data/products_repo.dart';

// ------------------------------------------------------------------ decoding

const _cp1251High = <int>[
  0x0402, 0x0403, 0x201A, 0x0453, 0x201E, 0x2026, 0x2020, 0x2021, 0x20AC, 0x2030, 0x0409, 0x2039, 0x040A, 0x040C, 0x040B, 0x040F, //
  0x0452, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014, 0xFFFD, 0x2122, 0x0459, 0x203A, 0x045A, 0x045C, 0x045B, 0x045F, //
  0x00A0, 0x040E, 0x045E, 0x0408, 0x00A4, 0x0490, 0x00A6, 0x00A7, 0x0401, 0x00A9, 0x0404, 0x00AB, 0x00AC, 0x00AD, 0x00AE, 0x0407, //
  0x00B0, 0x00B1, 0x0406, 0x0456, 0x0491, 0x00B5, 0x00B6, 0x00B7, 0x0451, 0x2116, 0x0454, 0x00BB, 0x0458, 0x0405, 0x0455, 0x0457,
];

/// Decodes Windows-1251 (Excel "CSV" on Russian Windows).
String decodeCp1251(List<int> bytes) {
  final sb = StringBuffer();
  for (final b in bytes) {
    if (b < 0x80) {
      sb.writeCharCode(b);
    } else if (b >= 0xC0) {
      sb.writeCharCode(0x0410 + b - 0xC0);
    } else {
      sb.writeCharCode(_cp1251High[b - 0x80]);
    }
  }
  return sb.toString();
}

/// UTF-8 (with/without BOM) first, Windows-1251 as fallback.
String decodeCsvBytes(List<int> bytes) {
  try {
    return utf8.decode(bytes).replaceFirst('\uFEFF', '');
  } on FormatException {
    return decodeCp1251(bytes);
  }
}

// -------------------------------------------------------------------- import

Future<void> showImportDialog(BuildContext context) =>
    showFormDialog<void>(context, title: context.l10n.prodImportTitle, width: 980, child: const _ImportDialog());

// Example data for the «Пример» button (demo content, not translated).
const _sample = 'name;barcode;sku;category;price;cost;unit;stock\n'
    'Молоко 3,2% 1 л;4870001234561;M-001;Молочные;12000;9500;шт;24\n' // l10n-ignore
    'Сахар;;S-010;Бакалея;"14 500";11000;кг;12,5'; // l10n-ignore

class _ImportDialog extends ConsumerStatefulWidget {
  const _ImportDialog();
  @override
  ConsumerState<_ImportDialog> createState() => _ImportDialogState();
}

class _ImportDialogState extends ConsumerState<_ImportDialog> {
  final _text = TextEditingController();
  final _path = TextEditingController();
  bool _update = true;
  bool _busy = false;
  ImportParseResult? _parsed;
  List<PlannedImport>? _plan;

  /// Plan index → the existing product a new row strongly resembles
  /// («Похож на «…»», owner 2026-12-05; OP-M04-14: only a warning).
  Map<int, String> _similar = const {};

  @override
  void dispose() {
    _text.dispose();
    _path.dispose();
    super.dispose();
  }

  Future<void> _loadFile() async {
    var path = _path.text.trim();
    if (path.startsWith('"') && path.endsWith('"') && path.length > 1) {
      path = path.substring(1, path.length - 1);
    }
    final l = context.l10n;
    if (path.isEmpty) {
      showError(context, l.prodImpEnterPath);
      return;
    }
    try {
      final f = File(path);
      if (!await f.exists()) throw Exception(l.prodImpFileNotFound(path));
      final len = await f.length();
      if (len > 20 * 1024 * 1024) throw Exception(l.prodImpFileTooBig);
      final text = decodeCsvBytes(await f.readAsBytes());
      if (!mounted) return;
      setState(() => _text.text = text);
      showSuccess(context, l.prodImpFileLoaded(p.basename(path)));
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  /// Browser build: no file paths, the file comes from the file picker.
  Future<void> _pickFile() async {
    final l = context.l10n;
    try {
      final f = await openFile(acceptedTypeGroups: [
        XTypeGroup(label: 'CSV', extensions: const ['csv', 'txt'], mimeTypes: const ['text/csv', 'text/plain']),
      ]);
      if (f == null) return;
      if (await f.length() > 20 * 1024 * 1024) throw Exception(l.prodImpFileTooBig);
      final text = decodeCsvBytes(await f.readAsBytes());
      if (!mounted) return;
      setState(() => _text.text = text);
      showSuccess(context, l.prodImpFileLoaded(f.name));
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _check() async {
    if (_busy) return;
    final l = context.l10n;
    if (_text.text.trim().isEmpty) {
      showError(context, l.prodImpPasteOrLoad);
      return;
    }
    setState(() => _busy = true);
    try {
      final parsed = parseImport(_text.text, currency: Money.currency);
      if (parsed.rows.isEmpty) throw Exception(l.prodImpNoRows);
      if (parsed.rows.length > 20000) throw Exception(l.prodImpTooManyRows('${parsed.rows.length}'));
      final repo = ref.read(productsRepoProvider);
      final plan = await repo.planImport(parsed.rows, updateExisting: _update);
      var similar = const <int, String>{};
      try {
        similar = await findSimilarBatch(repo.productBriefs, [
          for (var i = 0; i < plan.length; i++)
            if (plan[i].action == ImportAction.create) (i, plan[i].row.name, [?plan[i].row.barcode, ?plan[i].row.sku]),
        ]);
      } catch (e) {
        // Only a warning: the preview works without it.
        debugPrint('Import similar check failed: $e');
      }
      if (!mounted) return;
      setState(() {
        _parsed = parsed;
        _plan = plan;
        _similar = similar;
      });
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _apply() async {
    if (_busy) return;
    final plan = _plan!;
    final todo = plan.where((x) => x.action != ImportAction.skip).length;
    final l = context.l10n;
    if (todo == 0) {
      showError(context, l.prodImpNothing);
      return;
    }
    final session = ref.read(sessionProvider)!;
    setState(() => _busy = true);
    try {
      final res = await ref.read(productsRepoProvider).applyImport(plan,
          userId: session.user.id,
          canEditPrices: session.can(Perm.editPrices),
          canSetCost: session.can(Perm.viewCost));
      if (!mounted) return;
      showSuccess(
          context,
          '${l.prodImpDone('${res.created}', '${res.updated}')}'
          '${res.skipped > 0 ? l.prodImpDoneSkipped('${res.skipped}') : ''}'
          '${res.categoriesCreated > 0 ? l.prodImpDoneCategories('${res.categoriesCreated}') : ''}');
      Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        showError(context, e);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final plan = _plan;
    return Padding(
      padding: const EdgeInsets.fromLTRB(DdSpace.s24, DdSpace.s4, DdSpace.s24, DdSpace.s20),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _stepper(plan == null ? 0 : 1),
        const SizedBox(height: DdSpace.s16),
        Flexible(child: plan == null ? _input() : _preview(plan)),
      ]),
    );
  }

  /// `dd-stepper`: «Данные → Проверка».
  Widget _stepper(int current) {
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    Widget step(int i, String label) {
      final done = i < current;
      final on = i == current;
      return Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: DdSizesTokens.avatarSm,
          height: DdSizesTokens.avatarSm,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: done || on ? c.primary : c.surface,
            border: Border.all(color: done || on ? c.primary : c.borderStrong),
          ),
          child: done
              ? DdIcon(DdIcons.check, size: DdSizesTokens.iconXs, color: c.onPrimary, strokeWidth: 2.5)
              : Text('${i + 1}', style: dd.type.caption.copyWith(color: on ? c.onPrimary : c.textSecondary)),
        ),
        const SizedBox(width: DdSpace.s8),
        Text(label, style: dd.type.label.copyWith(color: on ? c.textPrimary : c.textSecondary)),
      ]);
    }

    return Row(children: [
      step(0, l.prodImpStepData),
      Container(
        width: DdSpace.s40,
        height: 1,
        margin: const EdgeInsets.symmetric(horizontal: DdSpace.s12),
        color: current > 0 ? c.primary : c.borderDefault,
      ),
      step(1, l.prodImpStepCheck),
    ]);
  }

  Widget _input() {
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(l.prodImpIntro, style: dd.type.body.copyWith(color: c.textSecondary)),
      const SizedBox(height: DdSpace.s12),
      Flexible(
        child: TextField(
          controller: _text,
          autofocus: true,
          minLines: 8,
          maxLines: 16,
          style: dd.type.mono.copyWith(color: c.textPrimary),
          decoration: InputDecoration(
            hintText: l.prodImpPasteHint,
            alignLabelWithHint: true,
          ),
        ),
      ),
      const SizedBox(height: DdSpace.s12),
      // Dropzone-styled file loader: path field + load button.
      Container(
        padding: const EdgeInsets.all(DdSpace.s12),
        decoration: BoxDecoration(
          color: c.surface2,
          borderRadius: DdRadius.borderLg,
          border: Border.all(color: c.borderStrong),
        ),
        child: LayoutBuilder(builder: (context, box) {
          if (kIsWeb) {
            return Align(
              alignment: AlignmentDirectional.centerStart,
              child: PBtn(
                key: const ValueKey('imp-pick-file'),
                variant: DdButtonVariant.secondary,
                icon: DdIcons.upload,
                onPressed: _pickFile,
                label: l.webChooseFile,
              ),
            );
          }
          final field = DdTextField(
            label: l.prodImpOrPath,
            controller: _path,
            hint: l.prodImpPathHint,
            prefixIcon: Padding(
              padding: const EdgeInsets.all(DdSpace.s12),
              child: DdIcon(DdIcons.fileSpreadsheet, size: DdSizesTokens.iconSm, color: c.textTertiary),
            ),
            onSubmitted: (_) => _loadFile(),
          );
          final load = PBtn(
            variant: DdButtonVariant.secondary,
            icon: DdIcons.upload,
            onPressed: _loadFile,
            label: l.prodImpLoad,
          );
          if (box.maxWidth < 480) {
            // Phone: a path field squeezed next to the button is unreadable.
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              field,
              const SizedBox(height: DdSpace.s8),
              Align(alignment: Alignment.centerRight, child: load),
            ]);
          }
          return Row(crossAxisAlignment: CrossAxisAlignment.end, children: [Expanded(child: field), const SizedBox(width: DdSpace.s8), load]);
        }),
      ),
      const SizedBox(height: DdSpace.s12),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        DdSwitch(value: _update, onChanged: (v) => setState(() => _update = v)),
        const SizedBox(width: DdSpace.s12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(l.prodImpUpdateExisting, style: dd.type.bodyStrong.copyWith(color: c.textPrimary)),
            Text(l.prodImpUpdateExistingHint, style: dd.type.bodySm.copyWith(color: c.textTertiary)),
          ]),
        ),
      ]),
      const SizedBox(height: DdSpace.s16),
      Wrap(alignment: WrapAlignment.end, spacing: DdSpace.s8, runSpacing: DdSpace.s8, children: [
        PBtn(
          variant: DdButtonVariant.ghost,
          icon: DdIcons.fileText,
          onPressed: () => setState(() => _text.text = _sample),
          label: l.prodImpSample,
        ),
        PBtn(variant: DdButtonVariant.ghost, onPressed: () => Navigator.pop(context), label: l.commonCancel),
        PBtn(
          onPressed: _busy ? null : _check,
          loading: _busy,
          icon: DdIcons.clipboardCheck,
          label: l.prodImpCheck,
        ),
      ]),
    ]);
  }

  Widget _preview(List<PlannedImport> plan) {
    final dd = context.dd;
    final c = dd.colors;
    final parsed = _parsed!;
    final create = plan.where((x) => x.action == ImportAction.create).length;
    final update = plan.where((x) => x.action == ImportAction.update).length;
    final skip = plan.length - create - update;
    final newCats = <String>{
      for (final x in plan)
        if (x.action != ImportAction.skip && x.row.category != null) x.row.category!.toLowerCase()
    };
    final known = {
      for (final c in ref.read(productCategoriesProvider).value ?? const []) c.name.toLowerCase()
    };
    newCats.removeAll(known);
    final canPrice = ref.read(sessionProvider)?.can(Perm.editPrices) ?? false;
    final l = context.l10n;

    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: DdSpace.s6, runSpacing: DdSpace.s6, children: [
        DdBadge(label: l.prodImpRows('${plan.length}')),
        DdBadge(label: l.prodImpNew('$create'), tone: DdTone.success),
        DdBadge(label: l.prodImpUpdateCount('$update'), tone: DdTone.info),
        if (skip > 0) DdBadge(label: l.prodImpSkipErrors('$skip'), tone: DdTone.danger),
        if (newCats.isNotEmpty) DdBadge(label: l.prodImpNewCategories('${newCats.length}'), tone: DdTone.warning),
        if (_similar.isNotEmpty)
          DdBadge(
              key: const ValueKey('import-similar-count'),
              label: l.prodImpSimilarCount('${_similar.length}'),
              tone: DdTone.warning),
        DdBadge(
            label: parsed.hasHeader
                ? l.prodImpDelimiterWithHeader(parsed.delimiterLabel)
                : l.prodImpDelimiterNoHeader(parsed.delimiterLabel)),
      ]),
      if (update > 0 && !canPrice) ...[
        const SizedBox(height: DdSpace.s12),
        DdBanner(message: l.prodImpNoPricePerm, variant: DdBannerVariant.warning),
      ],
      const SizedBox(height: DdSpace.s12),
      Flexible(
        child: Container(
          decoration: BoxDecoration(
            borderRadius: DdRadius.borderLg,
            border: Border.all(color: c.borderDefault),
          ),
          clipBehavior: Clip.antiAlias,
          child: PMiniTable.builder(
            maxBodyHeight: 420,
            horizontalPadding: DdSpace.s12,
            rowHeight: DdSizesTokens.rowComfortable,
            columns: [
              PCol(l.prodImpColLine, width: 56, numeric: true),
              PCol(l.commonProduct, flex: 5),
              PCol(l.prodImpColIssue, flex: 4),
              PCol(l.commonStatus, width: 110, numeric: true),
            ],
            itemCount: plan.length,
            rowColor: (i) {
              final x = plan[i];
              if (x.action == ImportAction.skip) return x.row.isValid ? c.warningSubtle : c.dangerSubtle;
              return x.row.warnings.isNotEmpty || x.note != null || _similar.containsKey(i) ? c.warningSubtle : null;
            },
            cellsBuilder: (i) {
              final x = plan[i];
              final r = x.row;
              final (label, tone) = switch (x.action) {
                ImportAction.create => (l.commonNew, DdTone.success),
                ImportAction.update => (l.prodImpUpdate, DdTone.info),
                ImportAction.skip => r.isValid ? (l.prodImpSkip, DdTone.warning) : (l.commonError, DdTone.danger),
              };
              final details = [
                if (r.barcode != null) r.barcode!,
                if (r.sku != null) l.prodSkuShort(r.sku!),
                if (r.category != null) r.category!,
                if (r.price != null) Money.format(r.price!),
                if (r.stock != null) l.prodStockAfterShort(Qty.format(r.stock!, r.unit, l)),
              ].join(' · ');
              final similarTo = _similar[i];
              final notes = [...r.warnings, ?x.note, if (similarTo != null) l.prodImpSimilarNote(similarTo)];
              final error = x.action == ImportAction.skip && !r.isValid;
              final noteColor = error ? c.dangerText : c.warningText;
              return [
                Text('${r.line}', style: dd.type.monoSm.copyWith(color: c.textTertiary)),
                Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(r.name.isEmpty ? l.prodImpNoName : r.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: dd.type.label.copyWith(color: r.name.isEmpty ? c.textTertiary : c.textPrimary)),
                  if (details.isNotEmpty)
                    Text(details,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: dd.type.caption.copyWith(color: c.textTertiary, fontWeight: FontWeight.w400)),
                ]),
                notes.isEmpty
                    ? Text('—', style: TextStyle(color: c.textTertiary))
                    : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Padding(
                          padding: const EdgeInsets.only(top: DdSpace.s2),
                          child: DdIcon(error ? DdIcons.xCircle : DdIcons.alertTriangle,
                              size: DdSizesTokens.iconXs, color: noteColor),
                        ),
                        const SizedBox(width: DdSpace.s6),
                        Expanded(child: Text(notes.join('; '), style: TextStyle(color: noteColor))),
                      ]),
                DdBadge(label: label, tone: tone),
              ];
            },
          ),
        ),
      ),
      const SizedBox(height: DdSpace.s20),
      Wrap(alignment: WrapAlignment.end, spacing: DdSpace.s8, runSpacing: DdSpace.s8, children: [
        PBtn(
          variant: DdButtonVariant.ghost,
          icon: DdIcons.arrowLeft,
          onPressed: _busy
              ? null
              : () => setState(() {
                    _plan = null;
                    _similar = const {};
                  }),
          label: l.prodImpBackToData,
        ),
        PBtn(
          onPressed: _busy || create + update == 0 ? null : _apply,
          loading: _busy,
          icon: DdIcons.download,
          label: l.prodImpImportN('${create + update}'),
        ),
      ]),
    ]);
  }
}

// -------------------------------------------------------------------- export

/// Exports products (current filter or [ids]) to CSV: copies to clipboard and
/// saves to the Documents folder.
Future<void> exportProductsCsv(BuildContext context, WidgetRef ref, ProductQuery q, {Set<String>? ids}) async {
  final session = ref.read(sessionProvider);
  final repo = ref.read(productsRepoProvider);
  final l = context.l10n;
  String csv;
  try {
    csv = await repo.exportCsv(q, ids: ids, includeCost: session?.can(Perm.viewCost) ?? false);
  } catch (e) {
    if (context.mounted) showError(context, e);
    return;
  }
  // Count parsed rows (names may contain quoted line breaks), minus header.
  final count = parseCsvRows(csv, ';').length - 1;
  if (count <= 0) {
    if (context.mounted) showError(context, l.prodExpNothing);
    return;
  }
  await Clipboard.setData(ClipboardData(text: csv));
  String? path;
  Object? saveError;
  try {
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final name = 'dreampos_${l.prodExpFileStem}_${now.year}${two(now.month)}${two(now.day)}_${two(now.hour)}${two(now.minute)}.csv';
    if (kIsWeb) {
      // Browser build: a download (the name is shown instead of a path).
      downloadBytes(name, Uint8List.fromList(utf8.encode('\uFEFF$csv')), mime: 'text/csv');
      path = name;
    } else {
      final dir = await getApplicationDocumentsDirectory();
      path = p.join(dir.path, name);
      // BOM so Excel opens UTF-8 Cyrillic correctly.
      await File(path).writeAsString('\uFEFF$csv', encoding: utf8);
    }
  } catch (e) {
    saveError = e;
    path = null;
  }
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      icon: const PIconTile(DdIcons.checkCircle, tone: DdTone.success),
      title: Text(l.prodExpDoneTitle('$count'), style: c.dd.type.heading2.copyWith(color: c.dd.colors.textPrimary)),
      content: SizedBox(
        width: 460,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(l.prodExpCopied, style: c.dd.type.body.copyWith(color: c.dd.colors.textSecondary)),
          const SizedBox(height: DdSpace.s12),
          if (path != null) ...[
            Text(kIsWeb ? l.webDownloadedAs : l.prodExpSaved, style: c.dd.type.body.copyWith(color: c.dd.colors.textSecondary)),
            const SizedBox(height: DdSpace.s4),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: DdSpace.s12, vertical: DdSpace.s8),
              decoration: BoxDecoration(
                color: c.dd.colors.surface2,
                borderRadius: DdRadius.borderMd,
                border: Border.all(color: c.dd.colors.borderSubtle),
              ),
              child: SelectableText(path, style: c.dd.type.mono.copyWith(color: c.dd.colors.textPrimary)),
            ),
          ] else
            DdBanner(
                message: l.prodExpSaveFailed(errorText(saveError ?? '')), variant: DdBannerVariant.warning),
        ]),
      ),
      actions: [
        if (path != null && !kIsWeb)
          PBtn(
            variant: DdButtonVariant.ghost,
            icon: DdIcons.copy,
            onPressed: () => Clipboard.setData(ClipboardData(text: path!)),
            label: l.prodExpCopyPath,
          ),
        PBtn(onPressed: () => Navigator.pop(c), label: l.commonDone),
      ],
    ),
  );
}
