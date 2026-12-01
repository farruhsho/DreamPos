// InvoiceImportService on real OCR-like texts: the D3 merge wiring, which
// names are learned as supplier aliases, and the pack-vs-piece warning.
import 'package:dreampos/core/ocr/ocr_page.dart';
import 'package:dreampos/modules/m07_purchasing/application/invoice_import.dart';
import 'package:dreampos/modules/m07_purchasing/domain/invoice/invoice_model.dart';
import 'package:dreampos/modules/m07_purchasing/domain/invoice/product_matcher.dart';
import 'package:dreampos/modules/m07_purchasing/domain/invoice/receipt_draft.dart';
import 'package:dreampos/modules/m07_purchasing/domain/invoice/receipt_draft_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';
import 'fixtures/invoice_texts.dart';

void main() {
  late Fixture f;
  late InvoiceImportService svc;
  final now = DateTime(2026, 11, 26, 10);

  setUp(() async {
    f = await Fixture.create();
    svc = InvoiceImportService(f.db, ReceiptDraftService(f.db, null, () => now), clock: () => now);
  });
  tearDown(() => f.db.close());

  test('D3: the same product on two lines is merged after matching, the other product stays', () async {
    final cola = await f.product('Кока-Кола 1,5 л');
    final fanta = await f.product('Фанта 1,5 л');
    final r = await svc.analyze(OcrPage.fromText(ruDuplicateLines));
    expect(r.merged, 1);
    expect(r.lines, hasLength(2));
    final c = r.lines.singleWhere((l) => l.productId == cola.id);
    expect(c.qty, 24);
    expect(c.flags, contains(LineFlag.merged));
    expect(c.mergedFrom, hasLength(2));
    final fa = r.lines.singleWhere((l) => l.productId == fanta.id);
    expect(fa.qty, 6);
    expect(fa.flags, isNot(contains(LineFlag.merged)));
    expect(r.linesTotal, r.total, reason: 'merging keeps Σ lines = printed total');
    expect(r.unmerged, hasLength(3));
  });

  test('D3: the same product at another price is not merged but flagged', () async {
    final cola = await f.product('Кока-Кола 1,5 л');
    final r = await svc.analyze(OcrPage.fromText(
        ruDuplicateLines.replaceFirst('Кока-Кола 1,5 л 12 12 500 150 000\nИтого', 'Кока-Кола 1,5 л 12 10 000 120 000\nИтого')));
    final lines = r.lines.where((l) => l.productId == cola.id).toList();
    expect(lines, hasLength(2));
    expect(lines.every((l) => l.flags.contains(LineFlag.samePrice)), isTrue);
    expect(r.merged, 0);
  });

  test('D3: unmatched lines merge by normalized name only', () async {
    final r = await svc.analyze(OcrPage.fromText(ruDuplicateLines));
    expect(r.lines.every((l) => l.productId == null), isTrue);
    expect(r.lines, hasLength(2));
    expect(r.lines.firstWhere((l) => normalizeName(l.rawName) == normalizeName('Кока-Кола 1,5 л')).qty, 24);
  });

  group('aliasesToLearn', () {
    ReviewLine line(String name, {String? id, double score = 0, MatchKind? kind}) =>
        ReviewLine(rawName: name, productId: id, productName: id, productUnit: 'pcs', score: score, kind: kind, qty: 1, unitCost: 100);

    test('only lines the user picked or confirmed here; not amber guesses, auto hits or barcodes', () {
      final amber = line('Сок Rich 1л апельсин', id: 'apple', score: 0.7, kind: MatchKind.fuzzy);
      final auto = line('Сок Rich 1л яблоко', id: 'apple', score: 0.9, kind: MatchKind.fuzzy);
      final code = line('Кола', id: 'cola', score: 1, kind: MatchKind.code);
      final picked = line('Тортилья ассорти', id: 'x', score: 0.4, kind: MatchKind.fuzzy)..choose('tort', 'Тортилья', 'pcs');
      final reCode = line('Бонаква', id: 'cola', score: 1, kind: MatchKind.code)..choose('bonaqua', 'Bonaqua', 'pcs');
      final learned = svc.aliasesToLearn(InvoiceReview(lines: [amber, auto, code, picked, reCode]));
      expect(learned, {normalizeName('Тортилья ассорти'): 'tort', normalizeName('Бонаква'): 'bonaqua'});
      expect(amber.band, MatchBand.suggested, reason: 'still amber: not learned');
    });

    test('a reopened draft saved again learns nothing by itself', () async {
      final p = await f.product('Кола');
      final d = ReceiptDraft(id: 'd', source: DraftSource.invoicePhoto, lines: [
        DraftLine(productId: p.id, rawName: 'Кола', code: '4870001', qty: 1, unitCost: 100, conf: 1),
        DraftLine(productId: p.id, rawName: 'Кола ж/б', qty: 1, unitCost: 100, conf: 0.9),
      ]);
      final lines = [for (final l in d.lines) ReviewLine.fromDraft(l, p)];
      expect(lines.every((l) => l.confirmed), isTrue);
      expect(svc.aliasesToLearn(InvoiceReview(lines: lines)), isEmpty);
    });
  });

  test('pack / блок against a piece product is flagged', () async {
    await f.product('Marlboro Gold');
    final r = await svc.analyze(OcrPage.fromText('''
Накладная № 9 от 20.11.2026
Наименование Ед. Кол-во Цена Сумма
Marlboro Gold блок 5 150 000 750 000
Итого 750 000
'''));
    final l = r.lines.single;
    expect(l.productUnit, 'pcs');
    expect(l.unit, 'pack');
    expect(l.flags, contains(LineFlag.unitMismatch));
  });
}
