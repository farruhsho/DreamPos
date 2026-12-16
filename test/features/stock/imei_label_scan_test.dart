// A phone box label (product EAN, IMEI 1, IMEI 2, S/N side by side) at the
// phone shop, on a phone (390) and a till (1280):
//  * the camera: the whole box fills the phone at once (IMEI 1 + IMEI 2 as a
//    pair, any order on the label), a barcode of another product refuses
//    it, the till sells that very phone, the box of a phone not known yet
//    carries its IMEI into «Сканируйте IMEI»;
//  * a USB scanner: the product's barcode in the IMEI field is no error, an
//    S/N or a foreign barcode is explained, IMEI 2 joins its phone (offered
//    when it may be one box too many), the goods receipt pairs the box's
//    numbers in any order;
//  * «Выберите код»: the list under the scan window.
// The camera is a fake that shows the scanner page's decisions
// (ScanSession) the frames of codes the test gives it.
import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:dreampos/app/app_hooks.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/hardware/camera/camera_scan.dart';
import 'package:dreampos/core/hardware/camera/scan_session.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/core/widgets/product_hooks.dart' show ImeiAtSale, ImeiScanned;
import 'package:dreampos/features/pos/pos_screen.dart';
import 'package:dreampos/features/stock/counts_tab.dart' show CountEditor;
import 'package:dreampos/features/stock/imei_capture.dart';
import 'package:dreampos/features/stock/stock_dialogs.dart' show showWriteOffDialog;
import 'package:dreampos/core/widgets/widgets.dart' show QtyField;
import 'package:dreampos/modules/m06_stock/application/inventory_logic.dart';
import 'package:dreampos/features/stock/receipt_tab.dart';
import 'package:dreampos/l10n/l10n.dart';
import 'package:dreampos/modules/m04_catalog/application/product_photo_store.dart';
import 'package:dreampos/modules/m08_pos/application/cart_controller.dart';
import 'package:dreampos/modules/m08_pos/application/parked_carts.dart' show parkedCartsFileProvider;
import 'package:dreampos/modules/m22_data/application/subscription_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers.dart';
import '../../support/imei_fixture.dart';

final _l = L.of('ru');
final _now = DateTime.utc(2026, 12, 13, 9);

const _phoneName = 'Galaxy S24, 256 ГБ, ОЗУ 8 ГБ, Чёрный';
const _phoneCode = '4006381333931';
const _offerName = 'Redmi Note 13, 128 ГБ, ОЗУ 6 ГБ, Синий';
const _offerCode = '4600000000015';
const _coverName = 'Чехол-книжка';
const _coverCode = '4820000000012';
const _sn = 'R58W12ABCDE';

class _Session extends SessionNotifier {
  _Session(this.user);
  final User user;
  @override
  Session? build() => Session(user);
}

/// A camera without a camera: each scan shows the scanner page's decision
/// logic ([ScanSession]) the next of [frames] (the codes in the window at
/// once); [feedback]: what the scanner page showed; [expects]: what the
/// screens asked for.
class _LabelCamera extends CameraScanner {
  final frames = <List<String>>[];
  final feedback = <ScanFeedback>[];
  final expects = <ScanExpect>[];

  List<SeenCode> _seen(List<String> codes) => [for (final c in codes) SeenCode(c)];

  @override
  Future<String?> scanOne(BuildContext context, {String? title}) async => null;

  @override
  Future<void> scanMany(BuildContext context, {required ScanHandler onCode, String? title}) async {}

  @override
  Future<ScanLabel?> scanLabel(BuildContext context, {String? title, ScanExpect expect = ScanExpect.any}) async {
    expects.add(expect);
    final s = ScanSession(expect: expect);
    while (frames.isNotEmpty) {
      final label = s.onFrame(_seen(frames.removeAt(0)));
      if (label != null) return label;
    }
    return null;
  }

  @override
  Future<void> scanLabels(BuildContext context,
      {required LabelScanHandler onLabel, String? title, ScanExpect expect = ScanExpect.any}) async {
    expects.add(expect);
    final s = ScanSession(expect: expect);
    while (frames.isNotEmpty) {
      final label = s.onFrame(_seen(frames.removeAt(0)));
      if (label != null) feedback.add(await onLabel(label));
    }
  }
}

SubscriptionState _sub() => SubscriptionState.of(
    CachedSubscription(
        storeId: 'st',
        subscription: StoreSubscription(tariff: Tariff.pilot, features: {SubFeature.phoneShop: true}),
        fetchedAt: _now),
    storeId: 'st',
    now: _now);

Future<void> _settle(WidgetTester tester, [int rounds = 12]) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// A phone shop: a tracked phone (one in stock with IMEI 1 / IMEI 2 = 10 /
/// 11, received as IMEI 11 first), a phone named by the chips without IMEIs
/// (stock 2) and a case.
class _Store {
  _Store(this.f, this.phone, this.offer, this.cover);
  final Fixture f;
  final Product phone;
  final Product offer;
  final Product cover;
  AppDatabase get db => f.db;

  static Future<_Store> create() async {
    final f = await Fixture.create();
    setPhoneShop(f.db, true);
    final phone = await phoneProduct(f.db, _phoneName, price: 9990000, cost: 8000000);
    await (f.db.update(f.db.products)..where((t) => t.id.equals(phone.id)))
        .write(const ProductsCompanion(barcode: Value(_phoneCode)));
    await receivePhones(f.db, phone.id, [imeiOf(11)], imei2: [imeiOf(10)], userId: f.owner.id);
    final offer = await phoneProduct(f.db, _offerName, price: 2990000, cost: 2500000, stock: 2);
    await (f.db.update(f.db.products)..where((t) => t.id.equals(offer.id)))
        .write(const ProductsCompanion(barcode: Value(_offerCode)));
    final cover = await f.product(_coverName, price: 90000, stock: 10);
    await (f.db.update(f.db.products)..where((t) => t.id.equals(cover.id)))
        .write(const ProductsCompanion(barcode: Value(_coverCode)));
    return _Store(f, (await f.reload(phone)), (await f.reload(offer)), (await f.reload(cover)));
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  late ProviderContainer container;
  late _LabelCamera camera;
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

  Future<_Store> pump(WidgetTester tester, Widget home, {required Size size, _Store? store}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final s = store ?? (await tester.runAsync(_Store.create))!;
    camera = _LabelCamera();
    container = ProviderContainer(overrides: [
      ...appHookOverrides,
      databaseProvider.overrideWithValue(s.db),
      sessionProvider.overrideWith(() => _Session(s.f.owner)),
      subscriptionProvider.overrideWithValue(_sub()),
      productPhotoDirProvider.overrideWithValue(() async => throw UnsupportedError('no photos')),
      parkedCartsFileProvider.overrideWithValue(() async => null),
      cameraScanSupportProvider.overrideWithValue(true),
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

  /// A page with a [WidgetRef] and a context to open dialogs from.
  Widget host(void Function(BuildContext, WidgetRef) keep) => Scaffold(body: Consumer(builder: (c, r, _) {
        keep(c, r);
        return const SizedBox.expand();
      }));

  for (final size in const [Size(390, 844), Size(1280, 800)]) {
    final w = size.width.toInt();

    testWidgets('$w: «Сканируйте IMEI» of a receipt: a box label fills the phone with both IMEIs, '
        'in any order; another product\'s box is refused', (tester) async {
      late BuildContext ctx;
      late WidgetRef ref;
      final s = await pump(tester, host((c, r) => (ctx, ref) = (c, r)), size: size);
      ImeiScanned? result;
      unawaited(askImeiAtReceipt(ctx, ref, s.phone, total: 2).then((r) => result = r));
      await _settle(tester);

      final a1 = imeiOf(200), a2 = imeiOf(201), b1 = imeiOf(300), b2 = imeiOf(301);
      camera.frames.addAll([
        [_sn, a2, _phoneCode, a1], // the whole label of the first box
        [_offerCode, imeiOf(400), imeiOf(401)], // a box of another product
        [b2, _phoneCode, b1], // the second box, read swapped
      ]);
      await tester.tap(find.byKey(const ValueKey('camera-scan')));
      await _settle(tester);
      expect(camera.expects.single, ScanExpect.imei);
      expect(camera.feedback, hasLength(3));
      expect(camera.feedback[0].kind, ScanFeedbackKind.ok);
      expect(camera.feedback[1].kind, ScanFeedbackKind.error);
      expect(camera.feedback[1].message, _l.imeiScanOtherProduct(_offerName));
      expect(camera.feedback[2].message, startsWith(_l.imeiScanProgress('2', '2')));

      expect(find.text(a1), findsOneWidget);
      expect(find.text(_l.imeiSecondOf(a2)), findsOneWidget);
      expect(find.text(b1), findsOneWidget);
      expect(find.text(_l.imeiSecondOf(b2)), findsOneWidget);
      expect(tester.widget<Switch>(find.descendant(of: find.byKey(const ValueKey('imei-dual')), matching: find.byType(Switch))).value,
          isTrue,
          reason: 'a box with two IMEIs switches «Два IMEI» on');

      await tester.tap(find.byKey(const ValueKey('imei-done')));
      await _settle(tester);
      expect(result!.imeis, [(a1, a2), (b1, b2)]);
      expect(tester.takeException(), isNull);
      await close(tester, s);
    });

    testWidgets('$w: a USB scanner over the label: the product barcode is no error, an S/N and a foreign '
        'barcode are explained; IMEI 2 is offered to its phone', (tester) async {
      late BuildContext ctx;
      late WidgetRef ref;
      final s = await pump(tester, host((c, r) => (ctx, ref) = (c, r)), size: size);
      ImeiScanned? result;
      unawaited(askImeiAtReceipt(ctx, ref, s.phone, total: 2).then((r) => result = r));
      await _settle(tester);
      await dualOff(tester);

      await submit(tester, imeiField, _phoneCode);
      expect(find.text(_l.imeiScanProductOk(_phoneName)), findsOneWidget);
      expect(find.text(_l.imeiScanProgress('0', '2')), findsOneWidget);
      await submit(tester, imeiField, _sn);
      expect(find.text(_l.imeiScanIsSerial(_sn)), findsOneWidget);
      await submit(tester, imeiField, _coverCode);
      expect(find.text(_l.imeiScanOtherProduct(_coverName)), findsOneWidget);
      await submit(tester, imeiField, '4006381333948');
      expect(find.text(_l.imeiScanIsBarcode('4006381333948')), findsOneWidget);

      // two phones, one number each; then the first box's IMEI 2 — offered
      await submit(tester, imeiField, imeiOf(500));
      await submit(tester, imeiField, imeiOf(600));
      expect(find.byKey(const ValueKey('imei-join-last')), findsNothing, reason: 'not consecutive');
      await submit(tester, imeiField, imeiOf(601));
      expect(find.text(_l.imeiAllScanned('2')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('imei-join-last')));
      await _settle(tester);
      expect(find.text(_l.imeiSecondOf(imeiOf(601))), findsOneWidget);
      expect(find.text(_l.imeiPairJoined('2')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('imei-done')));
      await _settle(tester);
      expect(result!.imeis, [(imeiOf(500), null), (imeiOf(600), imeiOf(601))]);
      expect(tester.takeException(), isNull);
      await close(tester, s);
    });

    testWidgets('$w: two consecutive numbers scanned as two phones: «Это IMEI 2» joins them', (tester) async {
      late BuildContext ctx;
      late WidgetRef ref;
      final s = await pump(tester, host((c, r) => (ctx, ref) = (c, r)), size: size);
      ImeiScanned? result;
      unawaited(askImeiAtReceipt(ctx, ref, s.phone, total: 3).then((r) => result = r));
      await _settle(tester);
      await dualOff(tester);
      await submit(tester, imeiField, imeiOf(701));
      await submit(tester, imeiField, imeiOf(700));
      await tester.tap(find.byKey(const ValueKey('imei-join-last')));
      await _settle(tester);
      expect(find.text(_l.imeiScanProgress('1', '3')), findsOneWidget);
      // «Два IMEI» is on now: the next two numbers are one phone
      await submit(tester, imeiField, imeiOf(801));
      await submit(tester, imeiField, imeiOf(800));
      await tester.tap(find.byKey(const ValueKey('imei-done')));
      await _settle(tester);
      expect(result!.imeis, [(imeiOf(700), imeiOf(701)), (imeiOf(801), imeiOf(800))]);
      expect(tester.takeException(), isNull);
      await close(tester, s);
    });

    testWidgets('$w: the till\'s «Сканируйте IMEI»: the label read IMEI 2 first finds the phone in stock; '
        'an IMEI read with the barcode is checked at once', (tester) async {
      late BuildContext ctx;
      late WidgetRef ref;
      final s = await pump(tester, host((c, r) => (ctx, ref) = (c, r)), size: size);
      ImeiAtSale? sold;
      unawaited(askImeiAtSale(ctx, ref, s.phone, mandatory: true).then((r) => sold = r));
      await _settle(tester);
      camera.frames.add([imeiOf(10), _sn, _phoneCode, imeiOf(11)]);
      await tester.tap(find.byKey(const ValueKey('camera-scan')));
      await _settle(tester);
      expect(camera.expects.single, ScanExpect.imei);
      expect(sold?.imei, imeiOf(11), reason: 'the unit as it was received (IMEI 11 first)');

      ImeiAtSale? pre;
      unawaited(askImeiAtSale(ctx, ref, s.offer, mandatory: false, prefill: imeiOf(900)).then((r) => pre = r));
      await _settle(tester);
      expect(pre?.imei, imeiOf(900));
      expect(find.byKey(const ValueKey('imei-field')), findsNothing, reason: 'closed by itself');
      expect(tester.takeException(), isNull);
      await close(tester, s);
    });

    testWidgets('$w: goods receipt: the box label adds the phone with both numbers; a USB scanner joins '
        'IMEI 2 in any order; an S/N is explained', (tester) async {
      final s = await pump(tester, const Scaffold(body: Padding(padding: EdgeInsets.all(8), child: ReceiptTab())),
          size: size);
      final scan = find.widgetWithText(TextField, size.width < 600 ? _l.invScanShort : _l.invScanLong);

      // USB: EAN, IMEI 1, IMEI 2 — one phone with its pair
      await submit(tester, scan, _phoneCode);
      await submit(tester, scan, imeiOf(1001));
      await submit(tester, scan, imeiOf(1000));
      expect(find.text(_l.imeiLineProgress('1', '1')), findsOneWidget);
      // an S/N: what it is
      await submit(tester, scan, _sn);
      expect(find.text(_l.imeiScanIsSerial(_sn)), findsOneWidget);

      // the camera: the next box at once (+1 with both IMEIs), then the same
      // box again is refused
      camera.frames.add([_sn, imeiOf(1101), _phoneCode, imeiOf(1100)]);
      await tester.tap(find.byKey(const ValueKey('camera-scan')).first);
      await _settle(tester);
      expect(camera.expects.single, ScanExpect.product);
      camera.frames.add([imeiOf(1100), _phoneCode]);
      await tester.tap(find.byKey(const ValueKey('camera-scan')).first);
      await _settle(tester);
      expect(camera.feedback.first.kind, ScanFeedbackKind.ok);
      expect(camera.feedback.first.message, contains('${imeiOf(1100)}/${imeiOf(1101)}'));
      expect(camera.feedback.last.kind, ScanFeedbackKind.error);
      expect(camera.feedback.last.message, _l.imeiAlreadyInDoc(imeiOf(1100)));
      expect(find.text(_l.imeiLineProgress('2', '2')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await close(tester, s);
    });
  }

  testWidgets('phone till (390): the camera sees a box label of a phone in stock — that very phone; '
      'the box of a phone without IMEIs asks after the camera with its IMEI filled in', (tester) async {
    final s = await pump(tester, const PosScreen(), size: const Size(390, 844));
    CartState cart() => container.read(cartProvider);
    camera.frames.addAll([
      [_phoneCode, imeiOf(10), _sn, imeiOf(11)],
      [imeiOf(1200), _offerCode, imeiOf(1201)],
    ]);
    await tester.tap(find.byKey(const Key('pos-camera-bar')));
    await _settle(tester, 20);
    expect(camera.expects.single, ScanExpect.product);
    expect(camera.feedback.first.kind, ScanFeedbackKind.ok);
    expect(camera.feedback.last.message, _l.posCameraLaterImei(_offerName));
    expect(cart().lines.first.productId, s.phone.id);
    expect(cart().lines.first.imei, imeiOf(11));
    // after the camera: «Сканируйте IMEI» of the offer, its IMEI from the
    // label already checked — the phone is in the receipt
    expect(cart().lines, hasLength(2));
    expect(cart().lines.last.productId, s.offer.id);
    expect(cart().lines.last.imei, imeiOf(1200));
    expect(tester.takeException(), isNull);
    await close(tester, s);
  });

  testWidgets('till (1280): a USB scan of the S/N says what it is', (tester) async {
    final s = await pump(tester, const PosScreen(), size: const Size(1280, 800));
    await submit(tester, find.byKey(const Key('pos-search')), _sn);
    expect(find.text(_l.posScanIsSerial(_sn)), findsOneWidget);
    expect(container.read(cartProvider).lines, isEmpty);
    expect(tester.takeException(), isNull);
    await close(tester, s);
  });

  for (final size in const [Size(390, 844), Size(1280, 800)]) {
    testWidgets('«Выберите код» at ${size.width.toInt()}: kinds, numbers, a tap picks', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      String? picked;
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('ru'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          backgroundColor: Colors.black,
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: ScanChoicePanel(
                codes: [_phoneCode, imeiOf(10), _sn, 'PH-0042', '12345'],
                known: const {'PH-0042'},
                onPick: (c) => picked = c,
              ),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text(_l.coreScanChooseTitle), findsOneWidget);
      expect(find.text(_l.coreScanKindProduct), findsNWidgets(2));
      expect(find.text(_l.coreScanKindImei), findsOneWidget);
      expect(find.text(_l.coreScanKindSerial), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('scan-choice-1')));
      expect(picked, imeiOf(10));
      // the fifth code scrolls into view
      await tester.dragUntilVisible(
          find.byKey(const ValueKey('scan-choice-4')), find.byType(ListView), const Offset(0, -40));
      await tester.tap(find.byKey(const ValueKey('scan-choice-4')));
      expect(picked, '12345');
      expect(tester.getSize(find.byKey(const ValueKey('scan-choice-0'))).height, greaterThanOrEqualTo(44));
      expect(tester.takeException(), isNull);
    });
  }

  // ------------------------------------------------ audit 2026-12-13 fixes

  group('audit fixes', () {
    const phone = Size(390, 844);

    testWidgets('till camera: the box barcode, then its IMEI (a phone in stock) — one phone, no second IMEI asked',
        (tester) async {
      final s = await pump(tester, const PosScreen(), size: phone);
      CartState cart() => container.read(cartProvider);
      camera.frames.addAll([
        [_phoneCode],
        [imeiOf(11)],
      ]);
      await tester.tap(find.byKey(const Key('pos-camera-bar')));
      await _settle(tester, 20);
      expect(camera.feedback.first.kind, ScanFeedbackKind.info);
      expect(camera.feedback.first.message, _l.posCameraLaterImei(_phoneName));
      expect(camera.feedback.last.kind, ScanFeedbackKind.ok);
      expect(cart().lines, hasLength(1));
      expect(cart().lines.single.imei, imeiOf(11));
      expect(imeiField, findsNothing, reason: 'the barcode waiting was settled by the IMEI');
      expect(tester.takeException(), isNull);
      await close(tester, s);
    });

    testWidgets('till camera: the IMEI first, then the box barcode — «already in the receipt», no dialog',
        (tester) async {
      final s = await pump(tester, const PosScreen(), size: phone);
      CartState cart() => container.read(cartProvider);
      camera.frames.addAll([
        [imeiOf(10)],
        [_phoneCode],
      ]);
      await tester.tap(find.byKey(const Key('pos-camera-bar')));
      await _settle(tester, 20);
      expect(camera.feedback.first.kind, ScanFeedbackKind.ok);
      expect(camera.feedback.last.kind, ScanFeedbackKind.info);
      expect(camera.feedback.last.message, _l.posCameraBoxInCart(_phoneName));
      expect(cart().lines, hasLength(1));
      expect(imeiField, findsNothing);
      expect(tester.takeException(), isNull);
      await close(tester, s);
    });

    testWidgets('till camera: an IMEI no phone has is said at once; after a phone\'s barcode it goes with it',
        (tester) async {
      final s = await pump(tester, const PosScreen(), size: phone);
      CartState cart() => container.read(cartProvider);
      camera.frames.add([imeiOf(1300)]);
      await tester.tap(find.byKey(const Key('pos-camera-bar')));
      await _settle(tester, 20);
      expect(camera.feedback.single.kind, ScanFeedbackKind.error);
      expect(camera.feedback.single.message, _l.imeiSaleNotFound(imeiOf(1300)));
      expect(cart().lines, isEmpty);
      expect(imeiField, findsNothing, reason: 'nothing waits for the camera to close');

      // a phone from before IMEIs: its barcode, then its IMEI
      camera.feedback.clear();
      camera.frames.addAll([
        [_offerCode],
        [imeiOf(1300)],
      ]);
      await tester.tap(find.byKey(const Key('pos-camera')));
      await _settle(tester, 24);
      expect(camera.feedback.last.kind, ScanFeedbackKind.info);
      expect(camera.feedback.last.message, _l.posCameraImeiFor(imeiOf(1300), _offerName));
      expect(cart().lines.single.productId, s.offer.id);
      expect(cart().lines.single.imei, imeiOf(1300));
      expect(tester.takeException(), isNull);
      await close(tester, s);
    });

    testWidgets('till (USB): the IMEI of a phone whose product card was deleted says so', (tester) async {
      final s = await pump(tester, const PosScreen(), size: const Size(1280, 800));
      await tester.runAsync(() => (s.db.update(s.db.products)..where((t) => t.id.equals(s.phone.id)))
          .write(ProductsCompanion(deletedAt: Value(DateTime.utc(2026, 12, 10)))));
      await submit(tester, find.byKey(const Key('pos-search')), imeiOf(11));
      expect(find.textContaining(_l.imeiProductDeleted(imeiOf(11), _phoneName)), findsOneWidget);
      expect(find.textContaining(_l.imeiStatusLine('')), findsNothing, reason: 'no «not in stock · status: in stock»');
      expect(tester.takeException(), isNull);
      await close(tester, s);
    });

    testWidgets('«Два IMEI» starts on for a dual-SIM model; IMEI 2 of another model is asked, never paired silently',
        (tester) async {
      late BuildContext ctx;
      late WidgetRef ref;
      final s = await pump(tester, host((c, r) => (ctx, ref) = (c, r)), size: phone);
      ImeiScanned? result;
      unawaited(askImeiAtReceipt(ctx, ref, s.phone, total: 2).then((r) => result = r));
      await _settle(tester);
      final sw = find.descendant(of: find.byKey(const ValueKey('imei-dual')), matching: find.byType(Switch));
      expect(tester.widget<Switch>(sw).value, isTrue, reason: 'its phones have IMEI 2');

      final other = imeiOf(1401, prefix: '86');
      await submit(tester, imeiField, imeiOf(1400));
      await submit(tester, imeiField, other);
      expect(find.text(_l.imeiOtherModelTitle), findsOneWidget);
      await tester.tap(find.text(_l.commonCancel).last);
      await _settle(tester);
      expect(find.text(_l.imeiOtherModelRefused(other, '1')), findsOneWidget);
      await submit(tester, imeiField, imeiOf(1401));
      expect(find.text(_l.imeiScanProgress('1', '2')), findsOneWidget);
      // a model whose IMEI 2 has another TAC: said yes
      await submit(tester, imeiField, imeiOf(1500));
      await submit(tester, imeiField, other);
      await tester.tap(find.text(_l.imeiOtherModelOk).last);
      await _settle(tester);
      expect(find.text(_l.imeiScanProgress('2', '2')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('imei-done')));
      await _settle(tester);
      expect(result!.imeis, [(imeiOf(1400), imeiOf(1401)), (imeiOf(1500), other)]);
      expect(tester.takeException(), isNull);
      await close(tester, s);
    });

    testWidgets('a USB scanner faster than the check: the second number is queued, not lost', (tester) async {
      late BuildContext ctx;
      late WidgetRef ref;
      final s = await pump(tester, host((c, r) => (ctx, ref) = (c, r)), size: const Size(1280, 800));
      ImeiScanned? result;
      unawaited(askImeiAtReceipt(ctx, ref, s.phone, total: 2).then((r) => result = r));
      await _settle(tester);
      await dualOff(tester);
      await tester.enterText(imeiField, imeiOf(1600));
      await tester.testTextInput.receiveAction(TextInputAction.done);
      // the next scan types and presses Enter before the first is checked
      await tester.enterText(imeiField, imeiOf(1700));
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await _settle(tester);
      expect(find.text(_l.imeiScanProgress('2', '2')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('imei-done')));
      await _settle(tester);
      expect(result!.imeis, [(imeiOf(1600), null), (imeiOf(1700), null)]);
      expect(tester.takeException(), isNull);
      await close(tester, s);
    });

    testWidgets('write-off: IMEI 1 and IMEI 2 of one phone are not two phones', (tester) async {
      late BuildContext ctx;
      final s = await pump(tester, host((c, _) => ctx = c), size: const Size(1280, 800));
      await tester.runAsync(() => receivePhones(s.db, s.phone.id, [imeiOf(20)], imei2: [imeiOf(21)], userId: s.f.owner.id));
      unawaited(showWriteOffDialog(ctx, s.phone));
      await _settle(tester);
      await tester.enterText(find.descendant(of: find.byType(QtyField), matching: find.byType(TextField)), '2');
      await tester.tap(find.text(_l.invReasonDefect));
      await _settle(tester);
      await tester.tap(find.text(_l.invWriteoffAction).last);
      await _settle(tester);
      await dualOff(tester, on: false);
      await submit(tester, imeiField, imeiOf(11));
      await submit(tester, imeiField, imeiOf(10));
      expect(find.text(_l.imeiSamePhoneAs('1')), findsOneWidget);
      expect(find.text(_l.imeiScanProgress('1', '2')), findsOneWidget);
      await submit(tester, imeiField, imeiOf(21));
      expect(find.text(_l.imeiScanProgress('2', '2')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await close(tester, s);
    });

    testWidgets('«Сканируйте IMEI» on a phone with the keyboard up: scrolls, no overflow; the camera is the input',
        (tester) async {
      late BuildContext ctx;
      late WidgetRef ref;
      final s = await pump(tester, host((c, r) => (ctx, ref) = (c, r)), size: const Size(393, 800));
      tester.view.viewInsets = const FakeViewPadding(bottom: 320);
      unawaited(askImeiAtSale(ctx, ref, s.phone, mandatory: false));
      await _settle(tester);
      final editable = find.descendant(of: imeiField, matching: find.byType(EditableText));
      expect(tester.widget<EditableText>(editable).focusNode.hasFocus, isFalse,
          reason: 'no keyboard popping up over the dialog by itself');
      await submit(tester, imeiField, '123456');
      expect(tester.takeException(), isNull, reason: 'no RenderFlex overflow');
      await tester.scrollUntilVisible(find.byKey(const ValueKey('imei-skip')), 100,
          scrollable: find.descendant(of: find.byType(Dialog), matching: find.byType(Scrollable)).first);
      expect(find.byKey(const ValueKey('imei-skip')).hitTestable(), findsOneWidget);
      await close(tester, s);
    });

    testWidgets('goods receipt camera: a box S/N never offers «Создать товар» with it as the barcode', (tester) async {
      final s = await pump(tester, const Scaffold(body: Padding(padding: EdgeInsets.all(8), child: ReceiptTab())),
          size: phone);
      camera.frames.addAll([
        [_sn],
        ['A1'],
      ]);
      await tester.tap(find.byKey(const ValueKey('camera-scan')).first);
      await _settle(tester);
      expect(camera.feedback.first.kind, ScanFeedbackKind.unknown);
      expect(camera.feedback.first.message, _l.imeiScanIsSerial(_sn));
      expect(camera.feedback.first.onCreate, isNull);
      // another unknown code still may be created
      expect(camera.feedback.last.onCreate, isNotNull);
      expect(tester.takeException(), isNull);
      await close(tester, s);
    });

    testWidgets('count: a phone box counted by its IMEI or its label, once per phone; an unknown IMEI is no product',
        (tester) async {
      final s0 = (await tester.runAsync(_Store.create))!;
      final repo = ProviderContainer(overrides: [databaseProvider.overrideWithValue(s0.db)]);
      addTearDown(repo.dispose);
      final countId = (await tester.runAsync(() => repo
          .read(inventoryRepoProvider)
          .createCount(scope: CountScope.selected, productIds: [s0.phone.id], userId: s0.f.owner.id)))!;
      final s = await pump(tester, Scaffold(body: CountEditor(countId: countId)), size: const Size(1280, 800), store: s0);
      camera.frames.addAll([
        [_phoneCode, imeiOf(11), imeiOf(10)],
      ]);
      await tester.tap(find.byKey(const ValueKey('camera-scan')).first);
      await _settle(tester);
      camera.frames.addAll([
        [imeiOf(10)],
      ]);
      await tester.tap(find.byKey(const ValueKey('camera-scan')).first);
      await _settle(tester);
      camera.frames.addAll([
        [imeiOf(1800)],
      ]);
      await tester.tap(find.byKey(const ValueKey('camera-scan')).first);
      await _settle(tester);
      expect(camera.feedback.map((f) => f.kind), [ScanFeedbackKind.ok, ScanFeedbackKind.info, ScanFeedbackKind.error]);
      expect(camera.feedback[1].message, _l.invCountPhoneTwice(_phoneName, imeiOf(10)));
      expect(camera.feedback[2].message, _l.invCountImeiUnknown(imeiOf(1800)));
      final items = (await tester.runAsync(
        () => (s.db.select(s.db.inventoryCountItems)..where((i) => i.countId.equals(countId))).get(),
      ))!;
      expect(items.single.countedQty, 1);
      expect(tester.takeException(), isNull);
      await close(tester, s);
    });
  });

  group('review 2026-12-16', () {
    const phone = Size(390, 844);
    const till = Size(1280, 800);

    Future<(_Store, String)> countOf(WidgetTester tester, {Future<void> Function(_Store)? setup}) async {
      final s0 = (await tester.runAsync(_Store.create))!;
      if (setup != null) await tester.runAsync(() => setup(s0));
      final repo = ProviderContainer(overrides: [databaseProvider.overrideWithValue(s0.db)]);
      addTearDown(repo.dispose);
      final countId = (await tester.runAsync(() => repo
          .read(inventoryRepoProvider)
          .createCount(scope: CountScope.selected, productIds: [s0.phone.id], userId: s0.f.owner.id)))!;
      final s = await pump(tester, Scaffold(body: CountEditor(countId: countId)), size: till, store: s0);
      return (s, countId);
    }

    Future<double?> counted(WidgetTester tester, _Store s, String countId) async => (await tester.runAsync(
          () => (s.db.select(s.db.inventoryCountItems)..where((i) => i.countId.equals(countId))).get(),
        ))!
            .single
            .countedQty;

    testWidgets('count camera: the box barcode alone, then with its IMEIs — one box, +1 once', (tester) async {
      final (s, countId) = await countOf(tester);
      camera.frames.addAll([
        [_phoneCode],
        [_phoneCode, imeiOf(11), imeiOf(10)],
        [_phoneCode, imeiOf(11), imeiOf(10), _sn],
      ]);
      await tester.tap(find.byKey(const ValueKey('camera-scan')).first);
      await _settle(tester);
      expect(camera.feedback, hasLength(2));
      expect(camera.feedback.first.kind, ScanFeedbackKind.ok);
      expect(camera.feedback[1].message, _l.invCountSameBoxImei(_phoneName, imeiOf(10)));
      expect(await counted(tester, s, countId), 1);
      // the phone is tied to that box: read again later, it is counted already
      camera.frames.add([imeiOf(11)]);
      await tester.tap(find.byKey(const ValueKey('camera-scan')).first);
      await _settle(tester);
      expect(camera.feedback.last.message, _l.invCountPhoneTwice(_phoneName, imeiOf(11)));
      expect(await counted(tester, s, countId), 1);
      expect(tester.takeException(), isNull);
      await close(tester, s);
    });

    testWidgets('count USB: barcode then IMEI (or IMEI then barcode) of one box is +1; a sold phone\'s IMEI is refused',
        (tester) async {
      final (s, countId) = await countOf(tester, setup: (s) async {
        await receivePhones(s.db, s.phone.id, [imeiOf(20), imeiOf(30)], imei2: [imeiOf(21), imeiOf(31)], userId: s.f.owner.id);
        // its box kept after the sale
        await (s.db.update(s.db.imeiUnits)..where((t) => t.serialKey.equals(imeiOf(30))))
            .write(const ImeiUnitsCompanion(status: Value('sold')));
      });
      final scan = find.widgetWithText(TextField, _l.invScanPlusOne);
      await submit(tester, scan, _phoneCode);
      await submit(tester, scan, imeiOf(11));
      expect(find.text(_l.invCountSameBoxImei(_phoneName, imeiOf(11))), findsOneWidget);
      expect(await counted(tester, s, countId), 1);
      await tester.pump(const Duration(seconds: 3));
      await submit(tester, scan, imeiOf(20));
      await submit(tester, scan, _phoneCode);
      expect(find.text(_l.invCountSameBoxBarcode(_phoneName)), findsOneWidget);
      expect(await counted(tester, s, countId), 2);
      await tester.pump(const Duration(seconds: 3));
      // two boxes by barcode: two
      await submit(tester, scan, _phoneCode);
      expect(await counted(tester, s, countId), 3);
      await tester.pump(const Duration(seconds: 3));
      // an empty box of a sold phone
      await submit(tester, scan, imeiOf(30));
      expect(find.textContaining(_l.errImeiNotInStock(imeiOf(30))), findsOneWidget);
      expect(await counted(tester, s, countId), 3);
      expect(tester.takeException(), isNull);
      await close(tester, s);
    });

    testWidgets('receipt USB: an IMEI of another box replaces the one kept; the next number joins only a dual model',
        (tester) async {
      final s = await pump(tester, const Scaffold(body: Padding(padding: EdgeInsets.all(8), child: ReceiptTab())),
          size: till);
      final scan = find.widgetWithText(TextField, _l.invScanLong);
      // IMEIs before any barcode: two boxes of the model, not one phone
      await submit(tester, scan, imeiOf(1200));
      expect(find.text(_l.invImeiPending(imeiOf(1200))), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await submit(tester, scan, imeiOf(1300));
      expect(find.text(_l.invImeiPendingReplaced(imeiOf(1300), imeiOf(1200))), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await submit(tester, scan, _phoneCode);
      expect(find.text(_l.imeiLineProgress('1', '1')), findsOneWidget);
      // a model with no IMEI 2 known: the consecutive number is the next box
      // (asked), not joined silently
      await submit(tester, scan, _offerCode);
      await submit(tester, scan, imeiOf(1400, prefix: '86'));
      await submit(tester, scan, imeiOf(1401, prefix: '86'));
      expect(find.text(_l.invImeiJoinAsk(imeiOf(1401, prefix: '86'), _offerName)), findsOneWidget);
      expect(find.text(_l.imeiLineProgress('1', '1')), findsNWidgets(2));
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 7));
      await close(tester, s);
    });

    testWidgets('receipt camera: two numbers of one model not in a row are asked; «Нет» takes the box alone',
        (tester) async {
      final s = await pump(tester, const Scaffold(body: Padding(padding: EdgeInsets.all(8), child: ReceiptTab())),
          size: phone);
      camera.frames.add([_phoneCode, imeiOf(1500), imeiOf(1600)]);
      await tester.tap(find.byKey(const ValueKey('camera-scan')).first);
      await _settle(tester);
      expect(find.text(_l.imeiPairAskTitle), findsOneWidget);
      await tester.tap(find.text(_l.imeiPairAskNo).last);
      await _settle(tester);
      expect(camera.feedback.single.kind, isNot(ScanFeedbackKind.error));
      expect(find.text(_l.imeiLineProgress('0', '1')), findsOneWidget, reason: 'the box, its IMEI still to scan');
      // «Да»: one phone with both numbers
      camera.frames.add([_phoneCode, imeiOf(1700), imeiOf(1800)]);
      await tester.tap(find.byKey(const ValueKey('camera-scan')).first);
      await _settle(tester);
      await tester.tap(find.text(_l.imeiPairAskOk).last);
      await _settle(tester);
      expect(camera.feedback.last.message, contains('${imeiOf(1700)}/${imeiOf(1800)}'));
      expect(tester.takeException(), isNull);
      await close(tester, s);
    });

    testWidgets('IMEI dialog, «Два IMEI» on: the next box\'s IMEI of the same model is asked, never paired silently',
        (tester) async {
      late BuildContext ctx;
      late WidgetRef ref;
      final s = await pump(tester, host((c, r) => (ctx, ref) = (c, r)), size: till);
      ImeiScanned? result;
      unawaited(askImeiAtReceipt(ctx, ref, s.phone, total: 2).then((r) => result = r));
      await _settle(tester);
      await submit(tester, imeiField, imeiOf(1900));
      await submit(tester, imeiField, imeiOf(2000));
      expect(find.text(_l.imeiSecondApartMessage(imeiOf(2000), imeiOf(1900), '1')), findsOneWidget);
      await tester.tap(find.text(_l.commonCancel).last);
      await _settle(tester);
      expect(find.text(_l.imeiOtherModelRefused(imeiOf(2000), '1')), findsOneWidget);
      // the next number joins at once
      await submit(tester, imeiField, imeiOf(1901));
      expect(find.text(_l.imeiScanProgress('1', '2')), findsOneWidget);
      expect(find.text(_l.imeiReceiptSkipHint), findsOneWidget);
      await submit(tester, imeiField, imeiOf(2100));
      await submit(tester, imeiField, imeiOf(2101));
      expect(find.text(_l.imeiScanProgress('2', '2')), findsOneWidget);
      expect(find.text(_l.imeiReceiptSkipHint), findsNothing, reason: 'every phone has its IMEI');
      await tester.tap(find.byKey(const ValueKey('imei-done')));
      await _settle(tester);
      expect(result!.imeis, [(imeiOf(1900), imeiOf(1901)), (imeiOf(2100), imeiOf(2101))]);
      expect(tester.takeException(), isNull);
      await close(tester, s);
    });
  });
}
