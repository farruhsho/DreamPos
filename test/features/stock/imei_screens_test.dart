// The IMEI screens of phone shops (store feature `phone_shop`), step 2:
//  * the goods receipt asks the IMEI of every phone of a tracked product
//    (Luhn, IMEISV, twice, already in stock), a USB scan into the form's
//    field goes to the phone line, the receipt cannot be posted without
//    them unless «Без IMEI» (audited);
//  * the till: an IMEI scanned into the search adds that phone on a line of
//    its own (quantity locked), a sold phone is explained, the barcode of a
//    tracked phone asks «Сканируйте IMEI» (required: no «Без IMEI»), a phone
//    named by the chips offers it with «Без IMEI»; the printed receipt shows
//    the IMEI;
//  * «Узнать по IMEI»: the card (received, sold, history; cost only with
//    the right), «IMEI не найден», the catalog search opening the card;
//  * «Добавить IMEI» for phones already in stock;
//  * a store without «Магазин телефонов» sees none of it.
// Scanners are fakes: the camera returns a set code; a USB scanner is text
// + Enter in the focused field.
import 'dart:async';

import 'package:drift/drift.dart' show Value, Variable;
import 'package:dreampos/app/app_hooks.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/db/imei_state.dart';
import 'package:dreampos/core/hardware/camera/camera_scan.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/features/catalog/product_detail.dart';
import 'package:dreampos/features/catalog/products_screen.dart';
import 'package:dreampos/features/pos/pos_screen.dart';
import 'package:dreampos/features/purchasing/orders_tab.dart' show showReceiveDialog;
import 'package:dreampos/features/stock/imei_add.dart';
import 'package:dreampos/features/stock/imei_card.dart';
import 'package:dreampos/features/stock/receipt_document.dart';
import 'package:dreampos/features/stock/receipt_tab.dart';
import 'package:dreampos/features/stock/stock_dialogs.dart' show showAdjustDialog, showWriteOffDialog;
import 'package:dreampos/core/widgets/widgets.dart' show QtyField;
import 'package:dreampos/l10n/l10n.dart';
import 'package:dreampos/modules/m03_access/domain/auth_service.dart';
import 'package:dreampos/modules/m04_catalog/application/product_photo_store.dart';
import 'package:dreampos/modules/m06_stock/domain/imei/imei_number.dart';
import 'package:dreampos/modules/m07_purchasing/application/purchasing_logic.dart';
import 'package:dreampos/modules/m07_purchasing/domain/receipt_service.dart';
import 'package:dreampos/modules/m08_pos/application/cart_controller.dart';
import 'package:dreampos/modules/m08_pos/application/parked_carts.dart' show parkedCartsFileProvider;
import 'package:dreampos/modules/m08_pos/application/receipt.dart';
import 'package:dreampos/modules/m08_pos/data/sales_queries.dart';
import 'package:dreampos/modules/m08_pos/domain/sale_service.dart';
import 'package:dreampos/modules/m09_returns/domain/sales_logic.dart';
import 'package:dreampos/modules/m22_data/application/subscription_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers.dart';
import '../../support/imei_fixture.dart';

const _phoneName = 'iPhone 15, 128 ГБ, ОЗУ 6 ГБ, Чёрный';
const _phoneCode = '4006381333931';
const _offerName = 'Galaxy A55, 256 ГБ, ОЗУ 8 ГБ, Голубой';
const _offerCode = '4006381333948';

final _l = L.of('ru');
final _now = DateTime.utc(2026, 12, 6, 9);

class _Session extends SessionNotifier {
  _Session(this.user);
  final User user;
  @override
  Session? build() => Session(user);
}

/// A camera that "sees" [code]; [feedback]: what the scanner page showed;
/// [beforeClose]: runs while it is still open, after the code.
class _Camera extends CameraScanner {
  String? code;
  final feedback = <ScanFeedback>[];
  void Function()? beforeClose;
  @override
  Future<String?> scanOne(BuildContext context, {String? title}) async => code;
  @override
  Future<void> scanMany(BuildContext context, {required ScanHandler onCode, String? title}) async {
    if (code != null) feedback.add(await onCode(code!));
    beforeClose?.call();
  }
}

SubscriptionState _sub(bool phoneShop) => SubscriptionState.of(
    CachedSubscription(
        storeId: 'st',
        subscription: StoreSubscription(tariff: Tariff.pilot, features: {if (phoneShop) SubFeature.phoneShop: true}),
        fetchedAt: _now),
    storeId: 'st',
    now: _now);

Future<void> _settle(WidgetTester tester, [int rounds = 12]) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// A store with a tracked phone (IMEI 1 in stock, IMEI 2 sold), a phone
/// named by the chips without IMEIs (stock 2) and a case.
class _Store {
  _Store(this.f, this.phone, this.offer, this.cover, this.cashier);
  final Fixture f;
  final Product phone;
  final Product offer;
  final Product cover;
  final User cashier;
  AppDatabase get db => f.db;

  static Future<_Store> create({bool phoneShop = true}) async {
    final f = await Fixture.create();
    setPhoneShop(f.db, phoneShop);
    final sup = newId();
    await f.db.into(f.db.suppliers).insert(SuppliersCompanion.insert(id: sup, name: 'Mobile Distribution'));
    final phone = await phoneProduct(f.db, _phoneName, price: 12990000, cost: 11000000);
    await (f.db.update(f.db.products)..where((t) => t.id.equals(phone.id)))
        .write(const ProductsCompanion(barcode: Value(_phoneCode), warrantyMonths: Value(12)));
    await ReceiptService(f.db).post(lines: [
      ReceiptLineInput(
          productId: phone.id, qty: 2, unitCost: 11000000, imeis: [ImeiPair(imeiOf(1)), ImeiPair(imeiOf(2), imeiOf(52))]),
    ], supplierId: sup, userId: f.owner.id);
    final buyer = await f.customer('Азиз Каримов');
    await (f.db.update(f.db.customers)..where((t) => t.id.equals(buyer.id)))
        .write(const CustomersCompanion(phone: Value('+998901234567')));
    await sellPhone(f.db, phone.id, imeiOf(2),
        cashierId: f.owner.id, shiftId: f.shift.id, price: 12990000, customerId: buyer.id);
    final offer = await phoneProduct(f.db, _offerName, price: 5490000, cost: 4500000, stock: 2);
    await (f.db.update(f.db.products)..where((t) => t.id.equals(offer.id)))
        .write(const ProductsCompanion(barcode: Value(_offerCode)));
    final cover = await f.product('Чехол силиконовый', price: 90000, stock: 10);
    final cashier = await AuthService(f.db).createUser(name: 'Кассир Лола', role: Role.cashier, pin: '1357');
    return _Store(f, (await f.reload(phone)), (await f.reload(offer)), cover, cashier);
  }

  Future<ImeiUnit?> unit(String productId, String imei) =>
      (db.select(db.imeiUnits)..where((u) => u.id.equals(imeiUnitId(productId, imei)))).getSingleOrNull();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  late ProviderContainer container;
  late _Camera camera;

  Future<_Store> pump(WidgetTester tester, Widget home,
      {Size size = const Size(1440, 900), bool phoneShop = true, User? user, bool hasCamera = false, _Store? store}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final s = store ?? (await tester.runAsync(() => _Store.create(phoneShop: phoneShop)))!;
    camera = _Camera();
    container = ProviderContainer(overrides: [
      ...appHookOverrides,
      databaseProvider.overrideWithValue(s.db),
      sessionProvider.overrideWith(() => _Session(user ?? s.f.owner)),
      subscriptionProvider.overrideWithValue(_sub(phoneShop)),
      productPhotoDirProvider.overrideWithValue(() async => throw UnsupportedError('no photos')),
      parkedCartsFileProvider.overrideWithValue(() async => null),
      cameraScanSupportProvider.overrideWithValue(hasCamera),
      cameraScannerProvider.overrideWithValue(camera),
    ]);
    await tester.pumpWidget(UncontrolledProviderScope(container: container, child: MaterialApp(home: home)));
    await _settle(tester);
    return s;
  }

  Future<void> close(WidgetTester tester, _Store s) async {
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(() => s.db.close().timeout(const Duration(seconds: 5), onTimeout: () {}));
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> submit(WidgetTester tester, Finder field, String text) async {
    await tester.enterText(field, text);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await _settle(tester);
  }

  final imeiField = find.byKey(const ValueKey('imei-field'));

  /// «Два IMEI» starts on for a phone whose units have IMEI 2: [on] is
  /// checked, then the switch is set off (one number per phone).
  Future<void> dualOff(WidgetTester tester, {bool on = true}) async {
    final sw = find.descendant(of: find.byKey(const ValueKey('imei-dual')), matching: find.byType(Switch));
    expect(tester.widget<Switch>(sw).value, on, reason: 'the phone has units with IMEI 2');
    if (tester.widget<Switch>(sw).value) {
      await tester.tap(sw);
      await _settle(tester);
    }
  }

  testWidgets('receipt: every IMEI of a tracked phone (checks), a USB scan goes to the line, «Без IMEI» is audited',
      (tester) async {
    final s = await pump(tester, const Scaffold(body: Padding(padding: EdgeInsets.all(16), child: ReceiptTab())));
    final scan = find.widgetWithText(TextField, _l.invScanLong);

    // the box barcode twice: one line of 2 phones, waiting for 2 IMEIs
    await submit(tester, scan, _phoneCode);
    await submit(tester, scan, _phoneCode);
    expect(find.text(_l.imeiLineProgress('0', '2')), findsOneWidget);

    // a USB scanner: an IMEI into the form's field goes to that line
    await submit(tester, scan, imeiOf(3));
    expect(find.text(_l.imeiLineProgress('1', '2')), findsOneWidget);

    // not every IMEI: the receipt is not posted
    await tester.tap(find.text(_l.invPostReceipt));
    await _settle(tester);
    expect(find.text(_l.imeiPostMissingTitle), findsOneWidget);
    await tester.tap(find.text(_l.imeiLineScan).last);
    await _settle(tester);
    expect(find.text(_l.imeiScanProgress('1', '2')), findsOneWidget);
    await dualOff(tester);

    // live checks: Luhn, IMEISV, twice, already in stock
    final bad = '${imeiOf(4).substring(0, 14)}${(int.parse(imeiOf(4)[14]) + 1) % 10}';
    await submit(tester, imeiField, bad);
    expect(find.text(_l.errImeiInvalid(bad)), findsOneWidget);
    await submit(tester, imeiField, '${imeiOf(4).substring(0, 14)}01');
    expect(find.text(_l.errImeiSv('${imeiOf(4).substring(0, 14)}01')), findsOneWidget);
    await submit(tester, imeiField, imeiOf(3));
    expect(find.text(_l.imeiAlreadyInDoc(imeiOf(3))), findsOneWidget);
    await submit(tester, imeiField, imeiOf(1));
    expect(find.text(_l.errImeiDuplicate(imeiOf(1))), findsOneWidget);
    // a good one, with separators
    await submit(tester, imeiField, '${imeiOf(4).substring(0, 2)}-${imeiOf(4).substring(2)}');
    expect(find.text(_l.imeiScanProgress('2', '2')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('imei-done')));
    await _settle(tester);
    expect(find.text(_l.imeiLineProgress('2', '2')), findsOneWidget);

    await tester.tap(find.text(_l.invPostReceipt));
    await _settle(tester);
    await tester.tap(find.text(_l.invPost));
    await _settle(tester, 20);
    for (final x in [imeiOf(3), imeiOf(4)]) {
      expect((await tester.runAsync(() => s.unit(s.phone.id, x)))!.status, ImeiStatus.inStock, reason: x);
    }
    expect((await tester.runAsync(() => s.f.reload(s.phone)))!.stockQty, 3);

    // «Без IMEI»: posted, with an audit row
    await submit(tester, scan, _phoneCode);
    await tester.tap(find.byKey(const ValueKey('receipt-imei-1')));
    await _settle(tester);
    expect(find.text(_l.imeiReceiptSkipHint), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('imei-skip')));
    await _settle(tester);
    expect(find.text(_l.imeiLineSkipped), findsOneWidget);
    await tester.tap(find.text(_l.invPostReceipt));
    await _settle(tester);
    await tester.tap(find.text(_l.invPost));
    await _settle(tester, 20);
    final audit = (await tester.runAsync(() => s.db
        .customSelect("SELECT COUNT(*) AS n FROM audit_log WHERE action = 'serial.status_change' AND details LIKE ?",
            variables: [Variable.withString('imei_skipped; receipt=%')])
        .getSingle()))!;
    expect(audit.read<int>('n'), 1);
    expect((await tester.runAsync(() => s.f.reload(s.phone)))!.stockQty, 4);
    expect(tester.takeException(), isNull);
    await close(tester, s);
  });

  testWidgets('till: an IMEI scan adds that phone (quantity locked), a sold one is explained, '
      'the barcode asks «Сканируйте IMEI», a chips phone offers «Без IMEI»; the receipt prints the IMEI',
      (tester) async {
    final s = await pump(tester, const PosScreen(), size: const Size(1400, 900));
    final search = find.byKey(const Key('pos-search'));
    CartState cart() => container.read(cartProvider);

    // the IMEI of a phone in stock → its own line, qty 1, locked
    await submit(tester, search, imeiOf(1));
    expect(cart().lines.single.imei, imeiOf(1));
    expect(cart().lines.single.productId, s.phone.id);
    expect(container.read(cartProvider.notifier).changeQty(cart().lines.single.key, 1), isFalse);
    expect(container.read(cartProvider.notifier).setQty(cart().lines.single.key, 2), _l.imeiQtyLocked);
    expect(find.text(_l.imeiCartLine(imeiOf(1))), findsOneWidget);

    // a sold phone: the warning says when and with which receipt
    await submit(tester, search, imeiOf(2));
    expect(find.text(_l.imeiSaleWarnTitle), findsOneWidget);
    expect(find.textContaining(imeiOf(2)), findsWidgets);
    final soldAt = _l.imeiSaleSoldAt(imeiOf(2), '#D', '#N');
    expect(find.textContaining(soldAt.substring(0, soldAt.indexOf('#D'))), findsWidgets);
    await tester.tap(find.text(_l.commonClose).last);
    await _settle(tester);
    expect(cart().lines, hasLength(1));

    // the box barcode of a tracked phone: IMEI required (no «Без IMEI»)
    await submit(tester, search, _phoneCode);
    expect(find.text(_l.imeiSaleRequiredHint), findsOneWidget);
    expect(find.byKey(const ValueKey('imei-skip')), findsNothing);
    await submit(tester, imeiField, imeiOf(1));
    expect(find.text(_l.imeiInCart(imeiOf(1))), findsOneWidget);
    await submit(tester, imeiField, imeiOf(2));
    expect(find.byKey(const ValueKey('imei-error-details')), findsOneWidget, reason: '«Подробнее» of the sold phone');
    await tester.tap(find.byTooltip(_l.commonClose).last);
    await _settle(tester);
    expect(cart().lines, hasLength(1));

    // a phone named by the chips, no IMEIs yet: offered, «Без IMEI» allowed
    await submit(tester, search, _offerCode);
    expect(find.text(_l.imeiSaleOfferHint), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('imei-skip')));
    await _settle(tester);
    expect(cart().lines.last.imeiSkipped, isTrue);
    expect(cart().lines.last.imei, isNull);
    // a case: no question
    await tester.runAsync(() => (s.db.update(s.db.products)..where((t) => t.id.equals(s.cover.id)))
        .write(const ProductsCompanion(barcode: Value('4600000000017'))));
    await submit(tester, search, '4600000000017');
    expect(cart().lines.last.productId, s.cover.id);
    expect(find.text(_l.imeiScanTitle), findsNothing);

    // the checkout carries the IMEI; the receipt prints it under the line
    final req = cart().toRequest(cashierId: s.f.owner.id, shiftId: s.f.shift.id);
    expect(req.lines.first.imei, imeiOf(1));
    expect(req.lines[1].imeiSkipped, isTrue);
    final total = (await tester.runAsync(() => SaleService(s.db).quote(req)))!.total;
    final sold = (await tester.runAsync(() => SaleService(s.db).checkout(CheckoutRequest(
        lines: req.lines, payments: [PaymentInput('cash', total)], cashierId: s.f.owner.id, shiftId: s.f.shift.id))))!;
    expect((await tester.runAsync(() => s.unit(s.phone.id, imeiOf(1))))!.status, ImeiStatus.sold);
    final text = (await tester.runAsync(() => ReceiptData.load(s.db, sold.sale.id)))!.toText();
    expect(text, contains(_l.corePrintImei(imeiOf(1))));
    expect(tester.takeException(), isNull);
    await close(tester, s);
  });

  // Selling from the phone: the camera never asks on top of itself; the
  // IMEI of a tracked phone is asked (and scanned) once it has closed.
  testWidgets('phone till: the camera reads the box barcode, the IMEI is asked after it closes; '
      'a sold phone scanned by its IMEI is explained after it closes', (tester) async {
    final s = await pump(tester, const PosScreen(), size: const Size(390, 844), hasCamera: true);
    CartState cart() => container.read(cartProvider);

    camera.code = _phoneCode;
    await tester.tap(find.byKey(const Key('pos-camera-bar')));
    await _settle(tester);
    expect(camera.feedback.single.kind, ScanFeedbackKind.info);
    expect(camera.feedback.single.message, _l.posCameraLaterImei(_phoneName));
    expect(find.text(_l.imeiSaleRequiredHint), findsOneWidget);
    await submit(tester, imeiField, imeiOf(1));
    expect(cart().lines.single.imei, imeiOf(1));
    expect(cart().lines.single.productId, s.phone.id);

    camera.code = imeiOf(2);
    await tester.tap(find.byKey(const Key('pos-camera')));
    await _settle(tester);
    expect(camera.feedback.last.message, _l.posCameraLaterCode(imeiOf(2)));
    expect(find.text(_l.imeiSaleWarnTitle), findsOneWidget);
    await tester.tap(find.text(_l.commonClose).last);
    await _settle(tester);
    expect(cart().lines, hasLength(1));
    expect(tester.takeException(), isNull);
    await close(tester, s);
  });

  // Review F3: the IMEI on the box is how a phone shop rings a phone up;
  // one in stock here needs no question, so it does not wait for the camera.
  testWidgets('phone till: the camera reads the IMEI of a phone in stock: into the receipt while it is open, '
      'its own line; read again: «already in the receipt» at once', (tester) async {
    final s = await pump(tester, const PosScreen(), size: const Size(390, 844), hasCamera: true);
    CartState cart() => container.read(cartProvider);
    var linesWhileOpen = -1;
    camera.code = imeiOf(1);
    camera.beforeClose = () => linesWhileOpen = cart().lines.length;
    await tester.tap(find.byKey(const Key('pos-camera-bar')));
    await _settle(tester);
    final fb = camera.feedback.single;
    expect(fb.kind, ScanFeedbackKind.ok);
    expect(fb.message, startsWith('+1 $_phoneName'));
    // the line's quantity is locked: no «+1» / «Кол-во…»
    expect(fb.onPlusOne, isNull);
    expect(fb.onSetQty, isNull);
    expect(linesWhileOpen, 1);
    expect(cart().lines.single.imei, imeiOf(1));
    expect(cart().lines.single.productId, s.phone.id);
    expect(cart().lines.single.qtyLocked, isTrue);
    expect(find.text(_l.imeiSaleWarnTitle), findsNothing);
    expect(find.text(_l.imeiSaleRequiredHint), findsNothing);

    // the same phone again: said on the camera page, nothing after it
    await tester.tap(find.byKey(const Key('pos-camera')));
    await _settle(tester);
    // the same phone seen again is no error (its label is still in view)
    expect(camera.feedback.last.kind, ScanFeedbackKind.info);
    expect(camera.feedback.last.message, _l.imeiInCart(imeiOf(1)));
    expect(cart().lines, hasLength(1));
    expect(find.text(_l.imeiSaleWarnTitle), findsNothing);
    expect(tester.takeException(), isNull);
    await close(tester, s);
  });

  // Review UI-2: the till's check is the sale's own rule, and counts the
  // phones from before IMEIs already in the receipt.
  testWidgets('till: unknown IMEIs (phones from before IMEIs) no more than the phones without an IMEI',
      (tester) async {
    final s0 = (await tester.runAsync(() async {
      final s = await _Store.create();
      // one more phone, received without an IMEI: stock 2, one with an IMEI
      await ReceiptService(s.db)
          .post(lines: [ReceiptLineInput(productId: s.phone.id, qty: 1, unitCost: 11000000)], userId: s.f.owner.id);
      return s;
    }))!;
    final s = await pump(tester, const PosScreen(), size: const Size(1400, 900), store: s0);
    final search = find.byKey(const Key('pos-search'));
    CartState cart() => container.read(cartProvider);

    await submit(tester, search, _phoneCode);
    await submit(tester, imeiField, imeiOf(31));
    expect(cart().lines.single.imei, imeiOf(31), reason: 'the one phone without an IMEI');
    await submit(tester, search, _phoneCode);
    await submit(tester, imeiField, imeiOf(32));
    expect(find.text(_l.errImeiNoUntracked(_phoneName, imeiOf(32))), findsOneWidget);
    await tester.tap(find.byTooltip(_l.commonClose).last);
    await _settle(tester);
    expect(cart().lines, hasLength(1));
    // the phone with its IMEI still sells
    await submit(tester, search, imeiOf(1));
    expect(cart().lines, hasLength(2));
    final req = cart().toRequest(cashierId: s.f.owner.id, shiftId: s.f.shift.id);
    final total = (await tester.runAsync(() => SaleService(s.db).quote(req)))!.total;
    await tester.runAsync(() => SaleService(s.db).checkout(CheckoutRequest(
        lines: req.lines, payments: [PaymentInput('cash', total)], cashierId: s.f.owner.id, shiftId: s.f.shift.id)));
    expect((await tester.runAsync(() => s.unit(s.phone.id, imeiOf(31))))!.status, ImeiStatus.sold);
    expect(tester.takeException(), isNull);
    await close(tester, s);
  });

  testWidgets('«Узнать по IMEI»: the card (received, sold, history, documents), cost hidden without the right, '
      'not found, last digits', (tester) async {
    final s = await pump(tester, const ImeiLookupPage(initialQuery: ''));
    final field = find.byKey(const ValueKey('imei-lookup-field'));
    expect(find.text(_l.imeiLookupStart), findsOneWidget);

    await tester.enterText(field, imeiOf(2));
    await _settle(tester, 16);
    expect(find.byKey(const ValueKey('imei-card-status')), findsOneWidget);
    expect(find.text(_l.imeiStatusSold), findsOneWidget);
    expect(find.text('Mobile Distribution'), findsOneWidget);
    expect(find.textContaining('Азиз Каримов'), findsWidgets);
    expect(find.textContaining('+998901234567'), findsWidgets);
    expect(find.text(_l.commonCost), findsOneWidget, reason: 'the owner sees the cost');
    expect(find.byKey(const ValueKey('imei-open-sale')), findsOneWidget);
    expect(find.byKey(const ValueKey('imei-open-receipt')), findsOneWidget);
    expect(find.text(_l.imeiKindReceipt), findsWidgets);
    expect(find.text(_l.imeiKindSale), findsWidgets);

    // «Открыть приход»: the receipt document lists the line's IMEIs
    await tester.ensureVisible(find.byKey(const ValueKey('imei-open-receipt')));
    await tester.tap(find.byKey(const ValueKey('imei-open-receipt')));
    await _settle(tester, 16);
    expect(find.byType(ReceiptDocumentView), findsOneWidget);
    final docImeis = tester.widget<Text>(find.byKey(const ValueKey('receipt-doc-imeis'))).data!;
    expect(docImeis, contains(imeiOf(1)));
    expect(docImeis, contains('${imeiOf(2)} / ${imeiOf(52)}'));
    await tester.tap(find.byTooltip(_l.commonClose).last);
    await _settle(tester);

    // not found: what to do
    await tester.enterText(field, imeiOf(99));
    await _settle(tester, 12);
    expect(find.text(_l.imeiNotFoundTitle(imeiOf(99))), findsOneWidget);
    expect(find.text(_l.imeiNotFoundMessage), findsOneWidget);

    // the last digits: the list
    await tester.enterText(field, imeiOf(1).substring(9));
    await _settle(tester, 12);
    expect(find.text(_l.imeiFound('1')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await close(tester, s);

    // a cashier (no «Видеть себестоимость»): no cost
    final s2 = (await tester.runAsync(() => _Store.create()))!;
    final unitId = imeiUnitId(s2.phone.id, imeiOf(2));
    await pump(tester, ImeiCardPage(unitId: unitId), user: s2.cashier, store: s2);
    expect(find.text(_l.imeiStatusSold), findsOneWidget);
    expect(find.text(_l.commonCost), findsNothing);
    expect(find.byKey(const ValueKey('imei-open-receipt')), findsNothing);
    expect(tester.takeException(), isNull);
    await close(tester, s2);
  });

  testWidgets('the catalog search: an IMEI opens the phone card instead of «Товара нет в каталоге»; '
      'the product card lists the IMEIs and «Добавить IMEI»', (tester) async {
    final s = await pump(tester, const ProductsScreen(), hasCamera: true);
    camera.code = imeiOf(1);
    await tester.tap(find.byKey(const ValueKey('camera-scan')));
    await _settle(tester, 16);
    expect(find.byType(ImeiCardPage), findsOneWidget);
    expect(find.text(_l.imeiStatusInStock), findsOneWidget);
    expect(find.text(_l.prodScanNotFoundTitle), findsNothing);
    await tester.pageBack();
    await _settle(tester);
    await close(tester, s);

    final s2 = (await tester.runAsync(() => _Store.create()))!;
    await pump(tester, Scaffold(body: ProductDetailView(productId: s2.phone.id)), store: s2);
    expect(find.text(_l.imeiSection), findsOneWidget);
    expect(find.text(imeiOf(1)), findsOneWidget);
    expect(find.byKey(const ValueKey('product-add-imei')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await close(tester, s2);
  });

  testWidgets('«Добавить IMEI»: phones already in stock get IMEIs (no stock change), '
      'more than the phones without IMEIs asks first', (tester) async {
    late WidgetRef ref;
    final s = await pump(tester, Scaffold(body: Consumer(builder: (_, r, _) {
      ref = r;
      return const SizedBox();
    })));
    final ctx = tester.element(find.byType(Scaffold));
    unawaited(showAddImeiDialog(ctx, ref, s.offer));
    await _settle(tester);
    expect(find.textContaining(_l.imeiAddCounts('2', '0', '2')), findsOneWidget);
    await submit(tester, imeiField, imeiOf(21));
    await submit(tester, imeiField, imeiOf(22));
    expect(find.text(_l.imeiScanProgress('2', '2')), findsOneWidget);
    await submit(tester, imeiField, imeiOf(23));
    expect(find.text(_l.imeiAllScanned('2')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('imei-done')));
    await _settle(tester, 16);
    for (final x in [imeiOf(21), imeiOf(22)]) {
      expect((await tester.runAsync(() => s.unit(s.offer.id, x)))!.status, ImeiStatus.inStock);
    }
    expect((await tester.runAsync(() => s.f.reload(s.offer)))!.stockQty, 2);

    // every phone has its IMEI now: one more asks first
    unawaited(showAddImeiDialog(ctx, ref, s.offer));
    await _settle(tester);
    expect(find.text(_l.imeiAddOverTitle), findsOneWidget);
    await tester.tap(find.text(_l.commonCancel));
    await _settle(tester);
    expect(find.byKey(const ValueKey('imei-field')), findsNothing);
    expect(tester.takeException(), isNull);
    await close(tester, s);
  });

  testWidgets('a store without «Магазин телефонов» sees none of it', (tester) async {
    final s = await pump(tester, const PosScreen(), phoneShop: false, size: const Size(1400, 900));
    final search = find.byKey(const Key('pos-search'));
    await submit(tester, search, _offerCode);
    expect(container.read(cartProvider).lines.single.productId, s.offer.id);
    expect(find.text(_l.imeiScanTitle), findsNothing);
    await submit(tester, search, imeiOf(1));
    expect(container.read(cartProvider).lines, hasLength(1), reason: 'an IMEI is just an unknown code');
    expect(find.text(_l.imeiSaleWarnTitle), findsNothing);
    await close(tester, s);

    final s2 = (await tester.runAsync(() => _Store.create(phoneShop: false)))!;
    await pump(tester, Scaffold(body: ProductDetailView(productId: s2.offer.id)), phoneShop: false, store: s2);
    expect(find.text(_l.imeiSection), findsNothing);
    await close(tester, s2);

    final s3 = (await tester.runAsync(() => _Store.create(phoneShop: false)))!;
    await pump(tester, const Scaffold(body: Padding(padding: EdgeInsets.all(16), child: ReceiptTab())),
        phoneShop: false, store: s3);
    await submit(tester, find.widgetWithText(TextField, _l.invScanLong), _phoneCode);
    expect(find.byKey(const ValueKey('receipt-imei-1')), findsNothing);
    await close(tester, s3);

    final s4 = (await tester.runAsync(() => _Store.create(phoneShop: false)))!;
    await pump(tester, const ProductsScreen(), phoneShop: false, store: s4);
    await tester.tap(find.byKey(const ValueKey('products-more')));
    await _settle(tester);
    expect(find.byKey(const ValueKey('products-imei-lookup')), findsNothing);
    expect(tester.takeException(), isNull);
    await close(tester, s4);
  });

  /// A bare page to open dialogs from: its context and ref.
  Future<(BuildContext, WidgetRef, _Store)> host(WidgetTester tester, {_Store? store}) async {
    late WidgetRef ref;
    final s = await pump(tester, Scaffold(body: Consumer(builder: (_, r, _) {
      ref = r;
      return const SizedBox();
    })), store: store);
    return (tester.element(find.byType(Scaffold)), ref, s);
  }

  // Review UI-3: receiving a purchase order is a goods receipt with IMEIs.
  testWidgets('«Принять» on a purchase order asks the IMEIs of a tracked phone like the goods receipt', (tester) async {
    final (ctx, ref, s) = await host(tester);
    final order = (await tester.runAsync(() async {
      final sup = newId();
      await s.db.into(s.db.suppliers).insert(SuppliersCompanion.insert(id: sup, name: 'Phone Import'));
      final id = await container.read(purchasingRepoProvider).saveDraftOrder(
          supplierId: sup, lines: [PoLineInput(productId: s.phone.id, qty: 2, unitCost: 11000000)], userId: s.f.owner.id);
      return (s.db.select(s.db.purchaseOrders)..where((o) => o.id.equals(id))).getSingle();
    }))!;
    unawaited(showReceiveDialog(ctx, order));
    await _settle(tester);
    expect(find.byKey(const ValueKey('po-receive-imei-0')), findsOneWidget);
    // not without the IMEIs
    await tester.tap(find.text(_l.purReceiveShort).last);
    await _settle(tester);
    expect(find.text(_l.imeiPostMissingTitle), findsOneWidget);
    await tester.tap(find.text(_l.imeiLineScan).last);
    await _settle(tester);
    expect(find.text(_l.imeiScanProgress('0', '2')), findsOneWidget);
    await dualOff(tester);
    await submit(tester, imeiField, imeiOf(1));
    expect(find.text(_l.errImeiDuplicate(imeiOf(1))), findsOneWidget, reason: 'already in stock');
    await submit(tester, imeiField, imeiOf(41));
    await submit(tester, imeiField, imeiOf(42));
    await tester.tap(find.byKey(const ValueKey('imei-done')));
    await _settle(tester);
    expect(find.text(_l.imeiLineProgress('2', '2')), findsOneWidget);
    await tester.tap(find.text(_l.purReceiveShort).last);
    await _settle(tester);
    expect(find.text(_l.purReceiveConfirmTitle), findsOneWidget);
    await tester.tap(find.text(_l.purReceiveShort).last);
    await _settle(tester, 20);
    final r = (await tester.runAsync(() =>
        (s.db.select(s.db.goodsReceipts)..where((g) => g.orderId.equals(order.id))).getSingle()))!;
    for (final x in [imeiOf(41), imeiOf(42)]) {
      final u = (await tester.runAsync(() => s.unit(s.phone.id, x)))!;
      expect((u.status, u.firstReceiptDocId), (ImeiStatus.inStock, r.id), reason: x);
    }
    expect(tester.takeException(), isNull);
    await close(tester, s);
  });

  // Review UI-4: the list and the product card do not claim «На складе»
  // where the phone's card says «Возможно, продан».
  testWidgets('more phones with IMEIs in stock than the stock: the list and the product card say so', (tester) async {
    final s0 = (await tester.runAsync(() async {
      final s = await _Store.create();
      // a phone of the product leaves on a register without IMEIs
      setPhoneShop(s.db, false); // as on a register still on 1.1.8
      await sellPhone(s.db, s.phone.id, null, cashierId: s.f.owner.id, shiftId: s.f.shift.id, price: 1);
      setPhoneShop(s.db, true);
      return s;
    }))!;
    final s = await pump(tester, ImeiLookupPage(initialQuery: imeiOf(1).substring(9)), store: s0);
    expect(find.text(_l.imeiStatusMaybeSold), findsOneWidget);
    expect(find.text(_l.imeiStatusInStock), findsNothing);
    await close(tester, s);
    final s2 = (await tester.runAsync(() async {
      final s = await _Store.create();
      setPhoneShop(s.db, false); // as on a register still on 1.1.8
      await sellPhone(s.db, s.phone.id, null, cashierId: s.f.owner.id, shiftId: s.f.shift.id, price: 1);
      setPhoneShop(s.db, true);
      return s;
    }))!;
    await pump(tester, Scaffold(body: ProductDetailView(productId: s2.phone.id)), store: s2);
    expect(find.byKey(const ValueKey('product-imei-uncertain')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await close(tester, s2);
  });

  // Review F6: the 14 digits printed without the check digit, an IMEISV.
  testWidgets('«Узнать по IMEI»: 14 digits or an IMEISV find the phone', (tester) async {
    final s = await pump(tester, const ImeiLookupPage(initialQuery: ''));
    final field = find.byKey(const ValueKey('imei-lookup-field'));
    for (final q in [imeiOf(2).substring(0, 14), '${imeiOf(2).substring(0, 14)}07']) {
      await tester.enterText(field, q);
      await _settle(tester, 16);
      expect(find.byKey(const ValueKey('imei-card-status')), findsOneWidget, reason: q);
      expect(find.text(_l.imeiLookupAs(imeiOf(2))), findsOneWidget, reason: q);
    }
    expect(tester.takeException(), isNull);
    await close(tester, s);
  });

  // Review UI-6 / F5: one number on phones of two products.
  testWidgets('one IMEI on two products: the till asks which, the receipt asks before recording it', (tester) async {
    final s0 = (await tester.runAsync(() async {
      final s = await _Store.create();
      final other = await phoneProduct(s.db, 'iPhone 15 (витрина)', price: 11990000);
      await receivePhones(s.db, other.id, [imeiOf(1)], userId: s.f.owner.id);
      return s;
    }))!;
    final other = (await tester.runAsync(() =>
        (s0.db.select(s0.db.products)..where((p) => p.name.equals('iPhone 15 (витрина)'))).getSingle()))!;
    final s = await pump(tester, const PosScreen(), size: const Size(1400, 900), store: s0);
    await submit(tester, find.byKey(const Key('pos-search')), imeiOf(1));
    expect(find.text(_l.imeiPickTitle), findsOneWidget);
    // by name: the two units may be listed in either order (created in the
    // same second, then by id, and the ids follow the random product ids)
    await tester.tap(find.ancestor(
        of: find.text('iPhone 15 (витрина)'),
        matching: find.byWidgetPredicate((w) => w is ListTile && '${w.key}'.contains('imei-pick-'))));
    await _settle(tester);
    final line = container.read(cartProvider).lines.single;
    expect((line.productId, line.imei), (other.id, imeiOf(1)));
    expect(tester.takeException(), isNull);
    await close(tester, s);

    final s2 = await pump(tester, const Scaffold(body: Padding(padding: EdgeInsets.all(16), child: ReceiptTab())));
    await submit(tester, find.widgetWithText(TextField, _l.invScanLong), _offerCode);
    await tester.tap(find.byKey(const ValueKey('receipt-imei-1')));
    await _settle(tester);
    await submit(tester, imeiField, imeiOf(1));
    expect(find.text(_l.imeiSameElsewhereTitle), findsOneWidget);
    await tester.tap(find.text(_l.commonCancel).last);
    await _settle(tester);
    expect(find.text(_l.imeiSameElsewhereRefused(imeiOf(1))), findsOneWidget);
    expect(find.text(_l.imeiScanProgress('0', '1')), findsOneWidget);
    await submit(tester, imeiField, imeiOf(1));
    await tester.tap(find.text(_l.imeiSameElsewhereOk).last);
    await _settle(tester);
    expect(find.text(_l.imeiSameElsewhereTitle), findsNothing);
    expect(find.text(_l.imeiScanProgress('1', '1')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('imei-done')));
    await _settle(tester);
    expect(find.text(_l.imeiLineProgress('1', '1')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await close(tester, s2);
  });

  // Review UI-7: the phone written off is named by its IMEI.
  testWidgets('«Списать» a tracked phone asks its IMEI (it becomes «Списан»); lowering its stock warns',
      (tester) async {
    final (ctx, ref, s) = await host(tester);
    unawaited(showWriteOffDialog(ctx, s.phone));
    await _settle(tester);
    await tester.enterText(find.descendant(of: find.byType(QtyField), matching: find.byType(TextField)), '1');
    await tester.tap(find.text(_l.invReasonDefect));
    await _settle(tester);
    await tester.tap(find.text(_l.invWriteoffAction).last);
    await _settle(tester);
    expect(find.text(_l.imeiWriteoffHint), findsOneWidget);
    await submit(tester, imeiField, imeiOf(2));
    expect(find.byKey(const ValueKey('imei-error-details')), findsOneWidget, reason: 'sold: not in stock');
    await submit(tester, imeiField, imeiOf(1));
    await tester.tap(find.byKey(const ValueKey('imei-done')));
    await _settle(tester);
    expect(find.text(_l.invWriteoffConfirmTitle), findsOneWidget);
    await tester.tap(find.text(_l.invWriteoffAction).last);
    await _settle(tester, 20);
    expect((await tester.runAsync(() => s.unit(s.phone.id, imeiOf(1))))!.status, ImeiStatus.writtenOff);
    expect((await tester.runAsync(() => s.f.reload(s.phone)))!.stockQty, 0);

    // the correction of a tracked phone's stock downwards warns first
    await tester.runAsync(() => ReceiptService(s.db).post(
        lines: [ReceiptLineInput(productId: s.phone.id, qty: 1, unitCost: 1, imeis: [ImeiPair(imeiOf(43))])],
        userId: s.f.owner.id));
    final fresh = (await tester.runAsync(() => s.f.reload(s.phone)))!;
    unawaited(showAdjustDialog(ctx, ref, fresh));
    await _settle(tester);
    await tester.enterText(find.descendant(of: find.byType(QtyField), matching: find.byType(TextField)), '0');
    await tester.enterText(find.byType(TextField).last, 'пересчёт'); // the reason
    await tester.tap(find.text(_l.commonSave).last);
    await _settle(tester);
    expect(find.text(_l.imeiAdjustWarnTitle), findsOneWidget);
    await tester.tap(find.text(_l.commonCancel).last);
    await _settle(tester);
    expect((await tester.runAsync(() => s.f.reload(s.phone)))!.stockQty, 1);
    expect(tester.takeException(), isNull);
    await close(tester, s);
  });

  // Review UI-5: Uzbek suffixes are written together with «IMEI».
  test('uz texts attach the suffixes to «IMEI» (IMEIsiz, IMEIni, IMEIli)', () {
    final uz = L.of('uz');
    for (final t in [uz.imeiSkip, uz.imeiLineSkipped, uz.imeiCartSkipped, uz.imeiScanTitle, uz.errImeiRequired('x'),
      uz.errImeiOneUnitPerLine, uz.imeiImplicit, uz.imeiAddHint, uz.imeiSaleSoldAt('1', '2', '3')]) {
      expect(t, isNot(matches(RegExp(r'IMEI (siz|ni|li|sini)\b'))), reason: t);
    }
    expect(uz.imeiSkip, 'IMEIsiz');
    expect(uz.imeiSaleSoldAt('1', '05.12.2026', '7'), contains('05.12.2026 kuni sotilgan'));
  });

  // Audit 2026-12-13: a phone return starts from the phone's IMEI.
  test('«Продажи» search: the IMEI 1 or IMEI 2 of a sold phone finds its sale', () async {
    final s = await _Store.create();
    addTearDown(() => s.db.close());
    Future<int> hits(String q) async => (await watchSales(s.db, SalesFilter(period: Period.all, query: q)).first).length;
    expect(await hits(imeiOf(2)), 1);
    expect(await hits(imeiOf(52)), 1);
    expect(await hits('${imeiOf(2).substring(0, 2)} ${imeiOf(2).substring(2)}'), 1, reason: 'with a space');
    expect(await hits(imeiOf(1)), 0, reason: 'in stock, not sold');
  });
}

