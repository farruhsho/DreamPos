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
import 'package:dreampos/features/stock/imei_capture.dart';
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

  Future<_Store> pump(WidgetTester tester, Widget home, {required Size size}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final s = (await tester.runAsync(_Store.create))!;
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
}
