// «Похожий товар» (owner, 2026-12-05): before a new product is created, the
// product editor and the import preview show the existing products that
// look like it, so the catalogue gets no duplicates. Matching is
// ProductMatcher.similar: a code in any scan spelling, the same name in
// Cyrillic or Latin, and the fuzzy neighbours; another size, memory, RAM or
// colour is another product. Nothing is ever blocked: the user picks the
// existing product («Это он») or creates anyway.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/design/design.dart';
import '../../core/money.dart';
import '../../l10n/l10n.dart';
import '../../modules/m04_catalog/domain/product_logic.dart' show ProductBrief;
import '../../modules/m07_purchasing/domain/invoice/product_matcher.dart';
import 'product_ui.dart';

/// From this score (or a shared code) a match is «такой товар уже есть»:
/// the editor asks before saving. Below it, down to 0.60, the match is only
/// listed.
const double similarStrongScore = 0.85;

/// Above this many products the matcher is built off the UI thread (as the
/// invoice import does).
const int _isolateAbove = 3000;

/// One existing product that looks like the new one.
class SimilarHit {
  const SimilarHit(this.brief, this.score, {this.byCode = false});
  final ProductBrief brief;
  final double score;

  /// Found by the barcode or SKU (in some scan spelling).
  final bool byCode;

  bool get strong => byCode || score >= similarStrongScore;
}

List<CatalogEntry> _entries(List<ProductBrief> briefs) => [
      for (final b in briefs)
        CatalogEntry(id: b.id, name: b.name, sku: b.sku, barcode: b.barcode, unit: b.unit, active: b.active),
    ];

List<String> _codes(List<String> codes) => [for (final x in codes) if (x.trim().isNotEmpty) x.trim()];

/// The catalogue, indexed once per editor.
class SimilarCatalog {
  SimilarCatalog._(this._matcher, this._briefs);
  final ProductMatcher _matcher;
  final Map<String, ProductBrief> _briefs;

  /// [loadBriefs]: `ProductsRepo.productBriefs` (screens reach the
  /// repository only through their one allowed import).
  static Future<SimilarCatalog> load(Future<List<ProductBrief>> Function() loadBriefs) async {
    final briefs = await loadBriefs();
    final entries = _entries(briefs);
    final matcher = entries.length > _isolateAbove ? await compute(_buildMatcher, entries) : ProductMatcher(entries);
    return SimilarCatalog._(matcher, {for (final b in briefs) b.id: b});
  }

  /// Products that look like [name] / [codes], best first.
  List<SimilarHit> find(String name,
      {List<String> codes = const [], int top = 3, double minScore = 0.60, Set<String> exclude = const {}}) {
    return [
      for (final m in _matcher.similar(name, codes: _codes(codes), top: top, minScore: minScore, exclude: exclude))
        if (_briefs[m.entry.id] case final b?) SimilarHit(b, m.score, byCode: m.kind == MatchKind.code),
    ];
  }
}

ProductMatcher _buildMatcher(List<CatalogEntry> entries) => ProductMatcher(entries);

/// One row of a batch check: its index, name and codes.
typedef SimilarQuery = (int index, String name, List<String> codes);

/// The import preview's «Похож на «…»»: for each query the name of the
/// existing product it strongly resembles (a shared code or a score of at
/// least [similarStrongScore]); queries without one are left out. Large
/// files are checked off the UI thread.
Future<Map<int, String>> findSimilarBatch(
    Future<List<ProductBrief>> Function() loadBriefs, List<SimilarQuery> queries) async {
  if (queries.isEmpty) return const {};
  final briefs = await loadBriefs();
  if (briefs.isEmpty) return const {};
  final job = (_entries(briefs), queries);
  return briefs.length > _isolateAbove || queries.length > 500 ? compute(_batch, job) : _batch(job);
}

Map<int, String> _batch((List<CatalogEntry>, List<SimilarQuery>) job) {
  final (entries, queries) = job;
  final m = ProductMatcher(entries);
  final out = <int, String>{};
  for (final (i, name, codes) in queries) {
    final hit = m.similar(name, codes: _codes(codes), top: 1, minScore: similarStrongScore).firstOrNull;
    if (hit != null) out[i] = hit.entry.name;
  }
  return out;
}

/// «Это он» may also give the existing product the barcode typed for the new
/// one: when it has none and was not found by that very code. The button
/// names it for an active product; an archived one is restored and gets it
/// too ([evenArchived]).
bool canLinkBarcode(SimilarHit h, String? barcode, {bool evenArchived = false}) =>
    (h.brief.active || evenArchived) &&
    !h.byCode &&
    (barcode ?? '').trim().isNotEmpty &&
    (h.brief.barcode ?? '').trim().isEmpty;

String similarUseLabel(AppLocalizations l, SimilarHit h, String? barcode) => !h.brief.active
    ? l.prodSimilarUseRestore
    : (canLinkBarcode(h, barcode) ? l.prodSimilarUseLink : l.prodSimilarUse);

/// The warning under the name field of a new product: the similar products,
/// each with «Это он».
class SimilarProductsPanel extends StatelessWidget {
  const SimilarProductsPanel({super.key, required this.hits, required this.onUse, this.barcode, this.enabled = true});
  final List<SimilarHit> hits;
  final ValueChanged<SimilarHit> onUse;

  /// Barcode typed for the new product (offers to link it).
  final String? barcode;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    final strong = hits.any((h) => h.strong);
    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        key: const ValueKey('similar-panel'),
        padding: const EdgeInsets.fromLTRB(DdSpace.s12, DdSpace.s12, DdSpace.s12, DdSpace.s8),
        decoration: BoxDecoration(
          color: c.warningSubtle,
          borderRadius: DdRadius.borderMd,
          border: Border.all(color: c.warningBorder),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.only(top: DdSpace.s2),
              child: DdIcon(DdIcons.alertTriangle, size: DdSizesTokens.iconSm, color: c.warningText),
            ),
            const SizedBox(width: DdSpace.s8),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(strong ? l.prodSimilarStrongTitle : l.prodSimilarTitle,
                    style: dd.type.label.copyWith(color: c.warningText)),
                Text(l.prodSimilarHint, style: dd.type.bodySm.copyWith(color: c.textSecondary)),
              ]),
            ),
          ]),
          const SizedBox(height: DdSpace.s4),
          for (final h in hits)
            SimilarHitRow(
              hit: h,
              stacked: MediaQuery.sizeOf(context).width < 600,
              action: PBtn(
                key: ValueKey('similar-use-${h.brief.id}'),
                variant: DdButtonVariant.secondary,
                small: true,
                onPressed: enabled ? () => onUse(h) : null,
                label: similarUseLabel(l, h, barcode),
              ),
            ),
        ]),
      ),
    );
  }
}

/// One similar product: name, codes, price, «в архиве» / «тот же код»; the
/// [action] beside it, or below it when [stacked] (a narrow screen; no
/// LayoutBuilder, which an AlertDialog's intrinsic sizing cannot measure).
class SimilarHitRow extends StatelessWidget {
  const SimilarHitRow({super.key, required this.hit, required this.action, this.stacked = false});
  final SimilarHit hit;
  final Widget action;
  final bool stacked;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    final b = hit.brief;
    final meta = [
      if ((b.barcode ?? '').isNotEmpty) b.barcode!,
      if ((b.sku ?? '').isNotEmpty) l.prodSkuShort(b.sku!),
      Money.format(b.price),
    ].join(' · ');
    final info = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Text(b.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: dd.type.label.copyWith(color: c.textPrimary)),
      Wrap(spacing: DdSpace.s6, runSpacing: DdSpace.s2, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text(meta, style: dd.type.caption.copyWith(color: c.textTertiary, fontWeight: FontWeight.w400)),
        if (hit.byCode) DdBadge(label: l.prodSimilarSameCode, tone: DdTone.warning),
        if (!b.active) DdBadge(label: l.prodSimilarArchived),
      ]),
    ]);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: DdSpace.s4),
      child: stacked
          ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              info,
              const SizedBox(height: DdSpace.s4),
              Align(alignment: AlignmentDirectional.centerEnd, child: action),
            ])
          : Row(children: [Expanded(child: info), const SizedBox(width: DdSpace.s8), action]),
    );
  }
}

/// What the user chose in [askSimilar].
enum SimilarChoice { cancel, useExisting, createAnyway }

/// «Похоже, такой товар уже есть» on saving a new product: the [strong]
/// matches, each with «Это он»; «Всё равно создать» or «Отмена».
Future<(SimilarChoice, SimilarHit?)> askSimilar(BuildContext context, List<SimilarHit> strong,
    {String? barcode}) async {
  final l = context.l10n;
  final r = await showDialog<(SimilarChoice, SimilarHit?)>(
    context: context,
    builder: (c) {
      final dd = c.dd;
      return AlertDialog(
        key: const ValueKey('similar-dialog'),
        title: Text(l.prodSimilarStrongTitle),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(l.prodSimilarConfirmMessage, style: dd.type.body.copyWith(color: dd.colors.textSecondary)),
              const SizedBox(height: DdSpace.s8),
              for (final h in strong)
                SimilarHitRow(
                  hit: h,
                  stacked: MediaQuery.sizeOf(c).width < 600,
                  action: PBtn(
                    key: ValueKey('similar-dialog-use-${h.brief.id}'),
                    variant: DdButtonVariant.secondary,
                    small: true,
                    onPressed: () => Navigator.of(c).pop((SimilarChoice.useExisting, h)),
                    label: similarUseLabel(l, h, barcode),
                  ),
                ),
            ]),
          ),
        ),
        actions: [
          PBtn(
            key: const ValueKey('similar-dialog-cancel'),
            variant: DdButtonVariant.ghost,
            onPressed: () => Navigator.of(c).pop((SimilarChoice.cancel, null)),
            label: l.commonCancel,
          ),
          PBtn(
            key: const ValueKey('similar-dialog-create'),
            variant: DdButtonVariant.secondary,
            onPressed: () => Navigator.of(c).pop((SimilarChoice.createAnyway, null)),
            label: l.prodSimilarCreateAnyway,
          ),
        ],
      );
    },
  );
  return r ?? (SimilarChoice.cancel, null);
}
