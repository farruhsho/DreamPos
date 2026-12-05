// Camera search in the catalog (the owner, 2026-12-05: «в телефоне в
// поисковике чтобы можно было сканировать и видеть инфо»). On phones and
// tablets the search has a camera button: a scanned barcode or SKU (the same
// exact lookup as Enter) opens the product's card — photo, name, the phone's
// memory / RAM / colour, price, stock, barcode, «Ценник», «Печать
// характеристик»; an unknown code says «Товара нет в каталоге» and offers
// «Создать товар» with the code. A scan here never touches a sale. A desktop
// without a camera scanner has no button; its USB scanner keeps Enter.
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/hardware/camera/camera_scan.dart';
import 'package:dreampos/core/money.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/features/catalog/product_detail.dart';
import 'package:dreampos/features/catalog/product_editor.dart';
import 'package:dreampos/features/catalog/products_screen.dart';
import 'package:dreampos/features/catalog/spec_card_dialog.dart';
import 'package:dreampos/l10n/l10n.dart';
import 'package:dreampos/modules/m03_access/domain/auth_service.dart';
import 'package:dreampos/modules/m04_catalog/application/product_photo_store.dart';
import 'package:dreampos/modules/m04_catalog/data/products_repo.dart';
import 'package:dreampos/modules/m04_catalog/domain/product_logic.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';
import '../../support/dd_finders.dart';
import '../reports/pump_helpers.dart' show LoggedInSession;

/// A camera that "sees" [code].
class _FakeScanner extends CameraScanner {
  _FakeScanner();
  String? code;
  int opened = 0;
  String? title;

  @override
  Future<String?> scanOne(BuildContext context, {String? title}) async {
    opened++;
    this.title = title;
    return code;
  }

  @override
  Future<void> scanMany(BuildContext context, {required ScanHandler onCode, String? title}) async =>
      fail('the catalog scans one code at a time');
}

const _phone = 'iPhone 15, 128 ГБ, ОЗУ 6 ГБ, Чёрный';
const _barcode = '4006381333931';

Widget _app(AppDatabase db, User user, _FakeScanner scanner, {bool camera = true}) => ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        sessionProvider.overrideWith(() => LoggedInSession(user)),
        productPhotoDirProvider.overrideWithValue(() async => throw UnsupportedError('no photos')),
        specCardOutputProvider.overrideWithValue(SpecCardOutput(print: (_, _) async {}, preview: (_, _, _) async {})),
        cameraScanSupportProvider.overrideWithValue(camera),
        cameraScannerProvider.overrideWithValue(scanner),
      ],
      child: const MaterialApp(home: ProductsScreen()),
    );

Future<void> _settle(WidgetTester tester, {int rounds = 12}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _dispose(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(milliseconds: 100));
}

void _size(WidgetTester tester, Size s) {
  tester.view.physicalSize = s;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// Owner, cashier, the phone named by the chips (barcode, SKU, stock 3) and
/// a hand-typed one.
Future<(AppDatabase, User, User)> _seed() async {
  final db = memoryDb();
  final owner = await AuthService(db).createUser(name: 'Owner', role: Role.owner, pin: '2580');
  final cashier = await AuthService(db).createUser(name: 'Cashier', role: Role.cashier, pin: '1357');
  final repo = ProductsRepo(db);
  await repo.saveProduct(
      ProductDraft(name: _phone, price: 12990000, costPrice: 11000000, barcode: _barcode, sku: 'IP15-128', initialStock: 3),
      userId: owner.id);
  await repo.saveProduct(ProductDraft(name: 'Galaxy A15 128Gb', price: 1500000), userId: owner.id);
  return (db, owner, cashier);
}

Future<void> _scan(WidgetTester tester, _FakeScanner scanner, String code) async {
  scanner.code = code;
  final button = find.byKey(const ValueKey('camera-scan'));
  await tester.ensureVisible(button);
  await tester.pump();
  await tester.tap(button);
  await _settle(tester);
}

/// The card shows the phone's specs, price, stock, barcode and both prints.
void _expectCard(WidgetTester tester) {
  final card = find.byType(ProductDetailView);
  expect(card, findsOneWidget);
  Finder inCard(String text) => find.descendant(of: card, matching: find.text(text));
  expect(inCard(_phone), findsOneWidget);
  for (final (k, v) in [('Память', '128 ГБ'), ('ОЗУ', '6 ГБ'), ('Цвет', 'Чёрный')]) {
    expect(inCard(k), findsOneWidget, reason: k);
    expect(inCard(v), findsOneWidget, reason: v);
  }
  expect(inCard(Money.format(12990000)), findsWidgets);
  expect(inCard(Qty.format(3, 'pcs', L.of('ru'))), findsWidgets);
  expect(inCard(_barcode), findsOneWidget);
  expect(find.descendant(of: card, matching: find.byTooltip('Ценник')).evaluate().isNotEmpty ||
      inCard('Ценник').evaluate().isNotEmpty, isTrue, reason: '«Ценник»');
  expect(find.descendant(of: card, matching: find.byKey(const ValueKey('product-spec-card'))), findsOneWidget);
}

Future<int> _sales(AppDatabase db, WidgetTester tester) async =>
    (await tester.runAsync(() => db.select(db.sales).get()))!.length;

void main() {
  testWidgets('390: a scanned barcode or SKU opens the card; an unknown code offers «Создать товар» with it',
      (tester) async {
    _size(tester, const Size(390, 844));
    final (db, owner, _) = (await tester.runAsync(_seed))!;
    addTearDown(db.close);
    final scanner = _FakeScanner();
    await tester.pumpWidget(_app(db, owner, scanner));
    await _settle(tester);
    expect(find.byKey(const ValueKey('camera-scan')), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'the search row fits');

    await _scan(tester, scanner, _barcode);
    expect(scanner.title, 'Найти товар по коду');
    expect(find.byType(ProductDetailPage), findsOneWidget);
    _expectCard(tester);
    expect(tester.takeException(), isNull, reason: 'the card fits at 390');
    await tester.pageBack();
    await _settle(tester);

    await _scan(tester, scanner, ' IP15-128 ');
    expect(find.byType(ProductDetailPage), findsOneWidget, reason: 'by the SKU');
    await tester.pageBack();
    await _settle(tester);

    await _scan(tester, scanner, '4600000000017');
    expect(find.byType(ProductDetailPage), findsNothing);
    expect(find.text('Товара нет в каталоге'), findsOneWidget);
    expect(find.text('Код 4600000000017 не найден ни у одного товара.'), findsOneWidget);
    await tester.tap(find.text('Создать товар'));
    await _settle(tester, rounds: 20);
    expect(find.byType(ProductEditor), findsOneWidget);
    expect(tester.widget<TextField>(ddField('Штрихкод')).controller!.text, '4600000000017');
    expect(tester.takeException(), isNull);

    expect(scanner.opened, 3);
    expect(await _sales(db, tester), 0, reason: 'a scan here never sells');
    await _dispose(tester);
  });

  testWidgets('1024: the card opens beside the list; «Закрыть» on an unknown code creates nothing', (tester) async {
    _size(tester, const Size(1024, 768));
    final (db, owner, _) = (await tester.runAsync(_seed))!;
    addTearDown(db.close);
    final scanner = _FakeScanner();
    await tester.pumpWidget(_app(db, owner, scanner));
    await _settle(tester);
    expect(find.byKey(const ValueKey('camera-scan')), findsOneWidget);

    await _scan(tester, scanner, _barcode);
    expect(find.byType(ProductDetailPage), findsNothing, reason: 'no page on a wide screen');
    _expectCard(tester);
    expect(tester.takeException(), isNull, reason: 'the card pane fits at 1024');

    await _scan(tester, scanner, '4600000000017');
    expect(find.text('Товара нет в каталоге'), findsOneWidget);
    await tester.tap(find.text('Закрыть'));
    await _settle(tester);
    expect(find.text('Товара нет в каталоге'), findsNothing);
    final all = (await tester.runAsync(() => ProductsRepo(db).listProducts(const ProductQuery(limit: 0))))!;
    expect(all, hasLength(2));

    // Closing the camera without a code does nothing.
    await _scan(tester, scanner, '');
    expect(find.byType(Dialog), findsNothing);
    expect(await _sales(db, tester), 0);
    await _dispose(tester);
  });

  testWidgets('a cashier scanning an unknown code: told so, nothing to create', (tester) async {
    _size(tester, const Size(390, 844));
    final (db, _, cashier) = (await tester.runAsync(_seed))!;
    addTearDown(db.close);
    final scanner = _FakeScanner();
    await tester.pumpWidget(_app(db, cashier, scanner));
    await _settle(tester);
    await _scan(tester, scanner, '4600000000017');
    expect(find.text('Товар со штрихкодом 4600000000017 не найден'), findsOneWidget);
    expect(find.text('Создать товар'), findsNothing);
    await _scan(tester, scanner, _barcode);
    _expectCard(tester);
    await _dispose(tester);
  });

  testWidgets('a desktop without a camera scanner: no camera button; the USB scanner keeps Enter', (tester) async {
    _size(tester, const Size(1440, 900));
    final (db, owner, _) = (await tester.runAsync(_seed))!;
    addTearDown(db.close);
    final scanner = _FakeScanner();
    await tester.pumpWidget(_app(db, owner, scanner, camera: false));
    await _settle(tester);
    expect(find.byKey(const ValueKey('camera-scan')), findsNothing);
    await tester.enterText(find.byType(TextField).first, _barcode);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await _settle(tester);
    _expectCard(tester);
    expect(scanner.opened, 0);
    await _dispose(tester);
  });
}
