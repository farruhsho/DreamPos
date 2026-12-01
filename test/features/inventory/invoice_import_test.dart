// Invoice photo → review → draft receipt (plan_final §4–§5) with a fake
// image source and a fake OCR: the tiles exist only where OCR works, the
// review shows matched lines and the totals check, a posted duplicate
// invoice blocks until a reason is given, «Создать черновик прихода» saves a
// DRAFT (nothing posted) and opens it in the receipt form; proposed prices
// stay off for the till user until ticked; posting marks the draft posted
// under the receipt id derived from the draft and this device.
import 'package:drift/drift.dart' show Value;
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/hardware/ocr/invoice_ocr.dart';
import 'package:dreampos/core/ocr/ocr_page.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/features/stock/inventory_screen.dart';
import 'package:dreampos/modules/m03_access/domain/auth_service.dart';
import 'package:dreampos/modules/m07_purchasing/domain/invoice/receipt_draft.dart';
import 'package:dreampos/modules/m07_purchasing/domain/invoice/receipt_draft_service.dart';
import 'package:dreampos/modules/m07_purchasing/domain/receipt_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';
import '../../support/dd_finders.dart';
import '../../modules/m07_purchasing/fixtures/invoice_texts.dart';

class _LoggedIn extends SessionNotifier {
  _LoggedIn(this.u);
  final User u;
  @override
  Session? build() => Session(u);
}

/// A dd.MM.yyyy date ten days before now.
String _recentDate() {
  final d = DateTime.now().subtract(const Duration(days: 10));
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(d.day)}.${two(d.month)}.${d.year}';
}

class _FakeSource extends InvoiceImageSource {
  _FakeSource(this.hash);
  final String hash;
  int picked = 0;
  @override
  bool get canTakePhoto => true;
  @override
  Future<InvoiceImage?> takePhoto() async => InvoiceImage('missing/photo.jpg', hash);
  @override
  Future<InvoiceImage?> pickImage(String label) async {
    picked++;
    return InvoiceImage('missing/photo.jpg', hash);
  }

  @override
  Future<InvoiceImage?> pending() async => null;
  @override
  Future<void> clearPending() async {}
}

class _FakeOcr extends InvoiceOcr {
  _FakeOcr(this.text);
  final String text;
  final langs = <String>[];
  final rotations = <int>[];
  @override
  Future<String> prepare(String imagePath, {int rotate = 0}) async {
    rotations.add(rotate);
    return imagePath;
  }

  @override
  Future<OcrResult> recognize(String imagePath, {required String langs}) async {
    this.langs.add(langs);
    return OcrResult(OcrPage.fromText(text), 'text');
  }
}

Future<void> _settle(WidgetTester tester, [int n = 12]) async {
  for (var i = 0; i < n; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

class _Data {
  _Data(this.f, this.supplierId, this.cola, this.oil);
  final Fixture f;
  final String supplierId;
  final Product cola;
  final Product oil;
  AppDatabase get db => f.db;
}

Future<_Data> _seed() async {
  final f = await Fixture.create();
  final sid = newId();
  await f.db
      .into(f.db.suppliers)
      .insert(SuppliersCompanion.insert(id: sid, name: 'Барака Савдо', taxId: const Value('305123456')));
  final cola = await f.product('Coca-Cola 1.5 L', price: 15000, cost: 11000, stock: 0);
  final oil = await f.product('Масло подсолнечное Олейна 1л', price: 32000, cost: 27000, stock: 0);
  return _Data(f, sid, cola, oil);
}

Future<void> _pump(WidgetTester tester, _Data d, {Size size = const Size(390, 844), User? user, List<Override> overrides = const []}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      databaseProvider.overrideWithValue(d.db),
      sessionProvider.overrideWith(() => _LoggedIn(user ?? d.f.owner)),
      ...overrides,
    ],
    child: const MaterialApp(home: InventoryScreen()),
  ));
  await _settle(tester);
}

Future<void> _dispose(WidgetTester tester, _Data d) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(milliseconds: 100));
  await d.db.close();
}

void main() {
  testWidgets('tiles: «Накладная по фото» only where OCR works; drafts tile counts open drafts', (tester) async {
    final d = (await tester.runAsync(_seed))!;
    await _pump(tester, d);
    expect(find.byKey(const ValueKey('hub-invoice')), findsNothing);
    expect(find.byKey(const ValueKey('hub-drafts')), findsOneWidget);
    expect(find.text('Черновики приходов · 0'), findsOneWidget);
    await tester.runAsync(() => ReceiptDraftService(d.db).save(
        const ReceiptDraft(id: 'x', lines: [DraftLine(rawName: 'a', qty: 1, unitCost: 1)]),
        userId: d.f.owner.id));
    await _settle(tester);
    expect(find.text('Черновики приходов · 1'), findsOneWidget);
    await _dispose(tester, d);

    final d2 = (await tester.runAsync(_seed))!;
    await _pump(tester, d2, overrides: [invoiceOcrSupportProvider.overrideWithValue(true)]);
    expect(find.byKey(const ValueKey('hub-invoice')), findsOneWidget);
    await _dispose(tester, d2);
  });

  testWidgets('photo → review → duplicate blocks → reason → draft saved, nothing posted, form opens', (tester) async {
    final d = (await tester.runAsync(_seed))!;
    // Invoice №0451 of this supplier is already received.
    await tester.runAsync(() => ReceiptService(d.db).post(
          lines: [ReceiptLineInput(productId: d.cola.id, qty: 1, unitCost: 100)],
          supplierId: d.supplierId,
          supplierInvoice: '451',
          userId: d.f.owner.id,
        ));
    // The receipt above is stamped with the real clock; the invoice date
    // follows it so the duplicate stays «posted» (≤ 180 days) on any day.
    final ocr = _FakeOcr(ruTorg12.replaceFirst('14.11.2026', _recentDate()));
    final source = _FakeSource('hash-1');
    await _pump(tester, d, overrides: [
      invoiceOcrSupportProvider.overrideWithValue(true),
      invoiceOcrProvider.overrideWithValue(ocr),
      invoiceImageSourceProvider.overrideWithValue(source),
    ]);
    await tester.tap(find.byKey(const ValueKey('hub-invoice')));
    await _settle(tester);
    expect(find.byKey(const ValueKey('cap-take')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('cap-pick')));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('cap-rotate-right')));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('cap-recognize')));
    await _settle(tester, 30);

    expect(ocr.langs, ['rus+uzb']);
    expect(ocr.rotations, [90]);
    expect(find.text('Проверка накладной'), findsOneWidget);
    // Supplier matched by INN, lines matched to the catalog.
    expect(find.text('Барака Савдо'), findsOneWidget);
    expect(find.text('Coca-Cola 1.5 L'), findsOneWidget);
    expect(find.text('Масло подсолнечное Олейна 1л'), findsOneWidget);
    expect(find.byKey(const ValueKey('rev-total-check')), findsOneWidget);
    expect(find.textContaining('Сходится с итогом накладной'), findsOneWidget);
    expect(find.byKey(const ValueKey('rev-dup-banner')), findsOneWidget);

    final before = (await tester.runAsync(() => d.db.select(d.db.goodsReceipts).get()))!.length;
    await tester.ensureVisible(find.byKey(const ValueKey('rev-create')));
    await tester.tap(find.byKey(const ValueKey('rev-create')));
    await _settle(tester, 20);
    expect(find.text('Накладная уже оприходована'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('dup-continue')));
    await _settle(tester);
    await tester.enterText(find.byType(TextField).last, 'вторая машина по той же накладной');
    await tester.tap(find.text('OK'));
    await _settle(tester, 30);

    final drafts = (await tester.runAsync(() => ReceiptDraftService(d.db).all()))!;
    expect(drafts, hasLength(1));
    final dr = drafts.single;
    expect(dr.status, DraftStatus.open);
    expect(dr.supplierId, d.supplierId);
    expect(dr.invoiceNo, '0451');
    expect(dr.imageHash, 'hash-1');
    expect(dr.overrideReason, 'вторая машина по той же накладной');
    expect(dr.lines.map((l) => l.productId), [d.cola.id, d.oil.id]);
    expect(dr.lines.first.qty, 24);
    expect(dr.lines.first.unitCost, 12500);
    expect(dr.ocrText, contains('ТОВАРНАЯ НАКЛАДНАЯ'));
    expect((await tester.runAsync(() => d.db.select(d.db.goodsReceipts).get()))!.length, before,
        reason: 'nothing is posted from the review');
    // The receipt form shows the draft.
    expect(find.byKey(const ValueKey('receipt-draft-banner')), findsOneWidget);
    expect(find.textContaining('Coca-Cola 1.5 L'), findsWidgets);

    // The same photo again: D2 warning before OCR.
    await tester.tap(find.byKey(const ValueKey('stock-hub-back')));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('hub-invoice')));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('cap-pick')));
    await _settle(tester);
    expect(find.textContaining('Это фото уже импортировано'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('dup-cancel')));
    await _settle(tester);
    expect(find.byKey(const ValueKey('cap-recognize')), findsNothing);
    await _dispose(tester, d);
  });

  testWidgets('till: proposed prices stay off until ticked; posting marks the draft posted (derived id)', (tester) async {
    final d = (await tester.runAsync(_seed))!;
    await tester.runAsync(() => ReceiptDraftService(d.db).save(
          ReceiptDraft(
            id: 'draft-1',
            supplierId: d.supplierId,
            invoiceNo: 'НК-9',
            source: DraftSource.invoicePhoto,
            lines: [DraftLine(productId: d.cola.id, rawName: 'Кока-Кола', qty: 6, unitCost: 12000, newPrice: 16000)],
          ),
          userId: d.f.owner.id,
        ));
    final manager = (await tester.runAsync(
      () => AuthService(d.db).createUser(name: 'Менеджер', role: Role.manager, pin: '2468'),
    ))!;
    await _pump(tester, d, size: const Size(1440, 900), user: manager);
    await tester.tap(find.text('Приход').first);
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('receipt-drafts-segment')));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('draft-draft-1')));
    await _settle(tester, 20);

    expect(find.byKey(const ValueKey('receipt-draft-banner')), findsOneWidget);
    expect(find.text('НК-9'), findsOneWidget);
    expect(find.textContaining('Предложено новых розничных цен: 1'), findsOneWidget);
    expect(find.text('16000'), findsNothing, reason: 'not applied before the tick');
    await tester.tap(find.text('Применить цены'));
    await _settle(tester);
    expect(find.text('16000'), findsOneWidget);

    await tester.tap(find.text('Провести приход'));
    await _settle(tester, 20);
    await tester.tap(find.text('Провести'));
    await _settle(tester, 30);

    final r = (await tester.runAsync(() => d.db.select(d.db.goodsReceipts).getSingle()))!;
    expect(r.id, derivedReceiptId('draft-1', null));
    expect(r.supplierInvoice, 'НК-9');
    expect((await tester.runAsync(() => d.f.reload(d.cola)))!.price, 16000);
    final draft = (await tester.runAsync(() => ReceiptDraftService(d.db).get('draft-1')))!;
    expect(draft.status, DraftStatus.posted);
    expect(draft.postedReceiptId, r.id);
    expect(find.byKey(const ValueKey('receipt-draft-banner')), findsNothing);
    await _dispose(tester, d);
  });

  testWidgets('draft with one product at two prices opens as one line at the weighted cost, with a notice', (tester) async {
    final d = (await tester.runAsync(_seed))!;
    await tester.runAsync(() => ReceiptDraftService(d.db).save(
          ReceiptDraft(
            id: 'draft-2',
            supplierId: d.supplierId,
            invoiceNo: 'НК-10',
            source: DraftSource.invoicePhoto,
            lines: [
              DraftLine(productId: d.cola.id, rawName: 'Кола 1.5л', qty: 10, unitCost: 12000),
              DraftLine(productId: d.cola.id, rawName: 'Кола 1.5л (акция)', qty: 5, unitCost: 10000),
            ],
          ),
          userId: d.f.owner.id,
        ));
    await _pump(tester, d, size: const Size(1440, 900));
    await tester.tap(find.text('Приход').first);
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('receipt-drafts-segment')));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('draft-draft-2')));
    await _settle(tester, 20);
    expect(find.textContaining('цена — средняя: Coca-Cola 1.5 L'), findsOneWidget);

    await tester.tap(find.text('Провести приход'));
    await _settle(tester, 20);
    await tester.tap(find.text('Провести'));
    await _settle(tester, 30);
    final r = (await tester.runAsync(() => d.db.select(d.db.goodsReceipts).getSingle()))!;
    final items = (await tester.runAsync(() => d.db.select(d.db.goodsReceiptItems).get()))!;
    expect(items.single.qty, 15);
    expect(items.single.unitCost, 11333);
    // 10 × 12 000 + 5 × 10 000 = 170 000 (not 15 × 12 000 = 180 000).
    expect((r.total - 170000).abs() <= 15, isTrue, reason: 'total ${r.total}');
    await _dispose(tester, d);
  });

  testWidgets('manual form: a posted duplicate invoice blocks; cancel posts nothing', (tester) async {
    final d = (await tester.runAsync(_seed))!;
    await tester.runAsync(() => ReceiptService(d.db).post(
          lines: [ReceiptLineInput(productId: d.cola.id, qty: 1, unitCost: 100)],
          supplierId: d.supplierId,
          supplierInvoice: 'НК-778',
          userId: d.f.owner.id,
        ));
    await tester.runAsync(() => d.db.customStatement(
        "UPDATE products SET barcode = '4780001' WHERE id = '${d.oil.id}'"));
    await _pump(tester, d, size: const Size(1440, 900));
    await tester.tap(find.text('Приход').first);
    await _settle(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Сканируйте штрихкод или введите артикул'), '4780001');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await _settle(tester);
    await tester.tap(find.text('Без поставщика').first);
    await _settle(tester);
    await tester.tap(find.text('Барака Савдо').last);
    await _settle(tester);
    await tester.enterText(ddField('№ накладной поставщика'), 'нк 778');
    await tester.tap(find.text('Провести приход'));
    await _settle(tester, 20);
    expect(find.text('Накладная уже оприходована'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('dup-cancel')));
    await _settle(tester);
    expect((await tester.runAsync(() => d.db.select(d.db.goodsReceipts).get()))!, hasLength(1));
    await _dispose(tester, d);
  });
}
