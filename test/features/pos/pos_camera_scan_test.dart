// Selling from the phone (owner 2026-12-07, docs/MOBILE.md «Продажа с
// телефона»): at 390x844 the camera is the till's main input. A plain
// product goes into the receipt while the camera stays open; a weight, an
// IMEI or a choice between products is asked after it closes (never a dialog
// on top of the camera); no camera without an open shift or while paying;
// the search field does not pop the keyboard up; the receipt can be shared
// as a PDF on a phone only.
import 'dart:async';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/hardware/camera/camera_scan.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/features/pos/pos_actions.dart';
import 'package:dreampos/features/pos/pos_screen.dart';
import 'package:dreampos/features/sales/sale_detail.dart';
import 'package:dreampos/l10n/l10n.dart';
import 'package:dreampos/modules/m03_access/domain/auth_service.dart';
import 'package:dreampos/modules/m08_pos/application/cart_controller.dart';
import 'package:dreampos/modules/m08_pos/application/parked_carts.dart' show parkedCartsFileProvider, parkedCartsProvider;
import 'package:dreampos/modules/m08_pos/application/providers.dart';
import 'package:dreampos/modules/m14_shifts/application/providers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers.dart';

final _l = L.of('ru');

const _bread = '4780000000011';
const _cheese = '2000000000015';

class _Session extends SessionNotifier {
  _Session(this.user);
  final User user;
  @override
  Session? build() => Session(user);
}

/// A camera without a camera: while it is "open" the test feeds codes one by
/// one ([feed], as the scanner page would) and [close] is «Готово».
class _Camera extends CameraScanner {
  ScanHandler? _onCode;
  Completer<void>? _open;
  int opened = 0;
  String? title;

  bool get isOpen => _open != null;

  @override
  Future<String?> scanOne(BuildContext context, {String? title}) async => null;

  @override
  Future<void> scanMany(BuildContext context, {required ScanHandler onCode, String? title}) {
    opened++;
    this.title = title;
    _onCode = onCode;
    return (_open = Completer<void>()).future;
  }

  Future<ScanFeedback> feed(String code) => _onCode!(code);

  void close() {
    final c = _open;
    _open = null;
    _onCode = null;
    c?.complete();
  }
}

/// Quantities are formatted with a no-break space before the unit.
String _plain(String s) => s.replaceAll('\u00a0', ' ').replaceAll('\u202f', ' ');

/// What «Поделиться» was asked to share.
final _shared = <({String saleId, bool copy})>[];

/// Set: «Поделиться» fails with it (no share sheet, a full disk…).
Object? _shareFails;

Future<void> _settle(WidgetTester tester, [int rounds = 10]) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// A store with bread (pieces), cheese (kg) and two juices; [shift]: an
/// open shift.
Future<Fixture> _store({bool shift = true}) async {
  final Fixture f;
  if (shift) {
    f = await Fixture.create();
  } else {
    f = Fixture(memoryDb());
    f.owner = await AuthService(f.db).createUser(name: 'Owner', role: Role.owner, pin: '2580');
  }
  final bread = await f.product('Хлеб белый', price: 4000, stock: 10);
  await (f.db.update(
    f.db.products,
  )..where((t) => t.id.equals(bread.id))).write(const ProductsCompanion(barcode: Value(_bread)));
  final cheese = await f.product('Сыр весовой', price: 80000, stock: 5);
  await (f.db.update(
    f.db.products,
  )..where((t) => t.id.equals(cheese.id))).write(const ProductsCompanion(barcode: Value(_cheese), unit: Value('kg')));
  await f.product('Сок яблочный', price: 12000);
  await f.product('Сок вишнёвый', price: 13000);
  return f;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    _shared.clear();
    _shareFails = null;
  });

  late ProviderContainer container;
  late _Camera camera;

  Future<void> pump(WidgetTester tester, Fixture f, {Size size = const Size(390, 844), bool hasCamera = true}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    camera = _Camera();
    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(f.db),
        sessionProvider.overrideWith(() => _Session(f.owner)),
        parkedCartsFileProvider.overrideWithValue(() async => null),
        cameraScanSupportProvider.overrideWithValue(hasCamera),
        cameraScannerProvider.overrideWithValue(camera),
        receiptSharerProvider.overrideWithValue((db, saleId, {copy = false}) async {
          if (_shareFails case final e?) throw e;
          _shared.add((saleId: saleId, copy: copy));
        }),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: PosScreen()),
      ),
    );
    await _settle(tester);
  }

  Future<void> close(WidgetTester tester, Fixture f) async {
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(() => f.db.close().timeout(const Duration(seconds: 5), onTimeout: () {}));
    await tester.pump(const Duration(seconds: 1));
  }

  CartState cart() => container.read(cartProvider);

  Future<ScanFeedback> feed(WidgetTester tester, String code) async {
    final fb = (await tester.runAsync(() => camera.feed(code)))!;
    await _settle(tester, 4);
    return fb;
  }

  Future<void> closeCamera(WidgetTester tester) async {
    camera.close();
    await _settle(tester);
  }

  /// Lets the toasts of the till go away.
  Future<void> quiet(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 6));
    await _settle(tester, 4);
  }

  FocusNode searchFocus(WidgetTester tester) =>
      tester.widget<TextField>(find.byKey(const Key('pos-search'))).focusNode!;

  testWidgets('phone sale: no shift → the camera says why; open the shift, scan (bread at once, cheese weighed '
      'after the camera), receipt page, cash, success, share', (tester) async {
    final f = (await tester.runAsync(() => _store(shift: false)))!;
    await pump(tester, f);

    // the camera in the search field and under the cart bar; the field does
    // not take the focus (no keyboard popping up on a phone)
    expect(find.byKey(const Key('pos-camera')), findsOneWidget);
    expect(find.byKey(const Key('pos-camera-bar')), findsOneWidget);
    expect(searchFocus(tester).hasFocus, isFalse);

    // no shift: the camera does not open, the toast says why
    await tester.tap(find.byKey(const Key('pos-camera-bar')));
    await _settle(tester);
    expect(camera.opened, 0);
    expect(find.text(_l.posShiftNotOpenSell), findsOneWidget);
    await quiet(tester);

    await tester.tap(find.byKey(const Key('pos-open-shift')));
    await _settle(tester);
    await tester.tap(find.text(_l.posOpenShift).last);
    await _settle(tester);
    expect(find.byKey(const Key('pos-open-shift')), findsNothing);
    await quiet(tester);

    await tester.tap(find.byKey(const Key('pos-camera-bar')));
    await _settle(tester);
    expect(camera.opened, 1);
    expect(camera.title, _l.posCameraTitle);

    // bread: into the receipt at once
    final first = await feed(tester, _bread);
    expect(first.kind, ScanFeedbackKind.ok);
    expect(first.message, startsWith('+1 Хлеб белый'));
    expect(cart().lines.single.qty, 1);
    // cheese is weighed: asked after the camera closes, nothing on top of it
    final weighed = await feed(tester, _cheese);
    expect(weighed.kind, ScanFeedbackKind.info);
    expect(weighed.message, _l.posCameraLaterWeight('Сыр весовой'));
    expect(cart().lines, hasLength(1));
    expect(find.byType(AlertDialog), findsNothing);
    // bread again, then «+1» and «Кол-во…» from the scanner page
    final again = await feed(tester, _bread);
    expect(again.kind, ScanFeedbackKind.ok);
    expect(cart().lines.single.qty, 2);
    expect(_plain(again.message), contains('2 шт'));
    await tester.runAsync(() => again.onPlusOne!());
    expect(cart().lines.single.qty, 3);
    final set = (await tester.runAsync(() => again.onSetQty!(2)))!;
    expect(set.kind, ScanFeedbackKind.ok);
    expect(cart().lines.single.qty, 2);
    // an unknown code: said on the scanner page, the receipt does not change
    final unknown = await feed(tester, '999');
    expect(unknown.kind, ScanFeedbackKind.unknown);
    expect(unknown.message, _l.posProductNotFound('999'));
    expect(unknown.onCreate, isNull);

    // «Готово»: now the weight of the cheese
    await closeCamera(tester);
    expect(find.text(_l.posQtyWeight), findsWidgets);
    await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), '0,5');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await _settle(tester);
    expect(cart().lines, hasLength(2));
    expect(cart().lines.last.qty, 0.5);
    expect(searchFocus(tester).hasFocus, isFalse, reason: 'no keyboard after the camera');
    expect(tester.takeException(), isNull);

    // the receipt page: «Сканировать» in its bar; pay cash with change
    await tester.tap(find.byKey(const Key('pos-open-cart')));
    await _settle(tester);
    expect(find.byKey(const Key('pos-cart-camera')), findsOneWidget);
    await tester.tap(find.byKey(const Key('pos-pay')));
    await _settle(tester);
    expect(find.byKey(const Key('pay-total')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('pay-cash')), '50000');
    await tester.pump();
    await tester.tap(find.byKey(const Key('pay-confirm')));
    await _settle(tester);
    expect(find.byKey(const Key('success-change')), findsOneWidget);
    expect(tester.takeException(), isNull);

    // «Поделиться чеком»: the receipt of this sale; «Печать» stays
    expect(find.byKey(const Key('success-print')), findsOneWidget);
    await tester.tap(find.byKey(const Key('success-share')));
    await _settle(tester);
    final sale = (await tester.runAsync(() => f.db.select(f.db.sales).getSingle()))!;
    expect(sale.total, 2 * 4000 + 40000);
    expect(_shared, [(saleId: sale.id, copy: false)]);
    expect((await tester.runAsync(() => container.read(shiftServiceProvider).currentShift()))!.id, sale.shiftId);
    // «Новая продажа»: the payment flow ends (the till's flag is static)
    await tester.tap(find.text(_l.posNewSale));
    await _settle(tester);
    expect(find.byKey(const Key('success-change')), findsNothing);
    await close(tester, f);
  });

  testWidgets('a code with several products is chosen in the search after the camera; '
      'the camera from the receipt page; no adds while paying', (tester) async {
    final f = (await tester.runAsync(_store))!;
    await pump(tester, f);

    await tester.tap(find.byKey(const Key('pos-camera')));
    await _settle(tester);
    expect(camera.isOpen, isTrue);
    final juice = await feed(tester, 'Сок');
    expect(juice.kind, ScanFeedbackKind.info);
    expect(juice.message, _l.posCameraLaterChoice('Сок'));
    await closeCamera(tester);
    // the choice: the code stays in the search (unfocused), the picker shows both
    expect(find.text(_l.posMultipleFound), findsOneWidget);
    expect(tester.widget<TextField>(find.byKey(const Key('pos-search'))).controller!.text, 'Сок');
    expect(searchFocus(tester).hasFocus, isFalse);
    expect(find.text('Сок яблочный'), findsOneWidget);
    expect(find.text('Сок вишнёвый'), findsOneWidget);
    expect(cart().isEmpty, isTrue);
    await quiet(tester);

    // the clear button does not focus the field on a phone either
    await tester.tap(find.byTooltip(_l.posClearEsc).first);
    await _settle(tester);
    expect(searchFocus(tester).hasFocus, isFalse);

    // from the receipt page; while the payment is open nothing is added
    await tester.tap(find.byKey(const Key('pos-open-cart')));
    await _settle(tester);
    await tester.tap(find.byKey(const Key('pos-cart-camera')));
    await _settle(tester);
    expect(camera.opened, 2);
    expect((await feed(tester, _bread)).kind, ScanFeedbackKind.ok);
    await tester.tap(find.byKey(const Key('pos-pay')));
    await _settle(tester);
    expect(find.byKey(const Key('pay-total')), findsOneWidget);
    final refused = await feed(tester, _bread);
    expect(refused.kind, ScanFeedbackKind.error);
    expect(refused.message, _l.posScanRefusedIn(_l.commonPayment));
    expect(cart().lines.single.qty, 1);
    await closeCamera(tester);
    // the payment window closes (the till's one-payment flag is static)
    await tester.tap(find.byTooltip(_l.posCloseEsc).last);
    await _settle(tester);
    expect(find.byKey(const Key('pay-total')), findsNothing);
    expect(tester.takeException(), isNull);
    await close(tester, f);
  });

  // Review F2: the choice is made in the till's list, so it runs after the
  // other questions and brings the till forward.
  testWidgets('a choice read before a weight is still offered after it; from the receipt page the choice '
      'brings the till forward, a weight does not', (tester) async {
    final f = (await tester.runAsync(_store))!;
    await pump(tester, f);
    TextEditingController search() =>
        tester.widget<TextField>(find.byKey(const Key('pos-search'), skipOffstage: false)).controller!;

    await tester.tap(find.byKey(const Key('pos-camera')));
    await _settle(tester);
    expect((await feed(tester, 'Сок')).message, _l.posCameraLaterChoice('Сок'));
    expect((await feed(tester, _cheese)).message, _l.posCameraLaterWeight('Сыр весовой'));
    await closeCamera(tester);
    // the weight first (read second), the choice after it
    expect(find.text(_l.posQtyWeight), findsWidgets);
    expect(search().text, isEmpty);
    await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), '0,5');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await _settle(tester);
    expect(cart().lines.single.qty, 0.5);
    expect(search().text, 'Сок');
    expect(find.text('Сок яблочный'), findsOneWidget);
    expect(find.text('Сок вишнёвый'), findsOneWidget);
    expect(searchFocus(tester).hasFocus, isFalse);
    await quiet(tester);
    await tester.tap(find.byTooltip(_l.posClearEsc).first);
    await _settle(tester);

    // from the receipt page: a weight is asked there and the page stays
    await tester.tap(find.byKey(const Key('pos-open-cart')));
    await _settle(tester);
    await tester.tap(find.byKey(const Key('pos-cart-camera')));
    await _settle(tester);
    await feed(tester, _cheese);
    await closeCamera(tester);
    await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), '0,25');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await _settle(tester);
    expect(cart().lines.single.qty, 0.75);
    expect(find.byKey(const Key('pos-cart-camera')), findsOneWidget);
    expect(search().text, isEmpty);

    // a choice: the receipt page closes, the till's list shows both juices
    await tester.tap(find.byKey(const Key('pos-cart-camera')));
    await _settle(tester);
    expect((await feed(tester, _bread)).kind, ScanFeedbackKind.ok);
    await feed(tester, 'Сок');
    await closeCamera(tester);
    await _settle(tester);
    expect(find.byKey(const Key('pos-cart-camera')), findsNothing);
    expect(find.byKey(const Key('pos-camera-bar')), findsOneWidget);
    expect(search().text, 'Сок');
    expect(find.text('Сок яблочный'), findsOneWidget);
    expect(find.text('Сок вишнёвый'), findsOneWidget);
    expect(cart().lines, hasLength(2));
    expect(tester.takeException(), isNull);
    await close(tester, f);
  });

  // Review F4: the refusals the camera page says at once.
  testWidgets('camera: an inactive product is refused at once (even a weighed one); a shift closed while '
      'the camera is open refuses the next code', (tester) async {
    final f = (await tester.runAsync(_store))!;
    await tester.runAsync(
      () => (f.db.update(f.db.products)..where((t) => t.barcode.equals(_cheese)))
          .write(const ProductsCompanion(isActive: Value(false))),
    );
    await pump(tester, f);
    await tester.tap(find.byKey(const Key('pos-camera')));
    await _settle(tester);
    final inactive = await feed(tester, _cheese);
    expect(inactive.kind, ScanFeedbackKind.error);
    expect(inactive.message, _l.posProductInactive('Сыр весовой'));
    expect(cart().isEmpty, isTrue);
    expect((await feed(tester, _bread)).kind, ScanFeedbackKind.ok);

    // the shift is closed meanwhile (the manager, another way in)
    final shifts = container.read(shiftServiceProvider);
    final shift = (await tester.runAsync(shifts.currentShift))!;
    await tester.runAsync(() => shifts.close(shiftId: shift.id, userId: f.owner.id, countedCash: 0));
    await _settle(tester);
    final refused = await feed(tester, _bread);
    expect(refused.kind, ScanFeedbackKind.error);
    expect(refused.message, _l.posShiftNotOpenSell);
    expect(cart().lines.single.qty, 1);
    await closeCamera(tester);
    // nothing was left for after the camera
    expect(find.byType(AlertDialog), findsNothing);
    expect(cart().lines.single.qty, 1);
    expect(tester.takeException(), isNull);
    await close(tester, f);
  });

  testWidgets('«Поделиться чеком» that fails says why; the success window stays', (tester) async {
    final f = (await tester.runAsync(_store))!;
    _shareFails = Exception('no share sheet');
    await pump(tester, f, hasCamera: false);
    await tester.tap(find.text('Сок яблочный'), warnIfMissed: false);
    await _settle(tester);
    await tester.tap(find.byKey(const Key('pos-open-cart')));
    await _settle(tester);
    await tester.tap(find.byKey(const Key('pos-pay')));
    await _settle(tester);
    await tester.tap(find.byKey(const Key('pay-confirm')));
    await _settle(tester);
    await tester.tap(find.byKey(const Key('success-share')));
    await _settle(tester);
    expect(find.text(_l.posShareFailed('no share sheet')), findsOneWidget);
    expect(_shared, isEmpty);
    final share = find.descendant(of: find.byKey(const Key('success-share')), matching: find.byType(OutlinedButton));
    expect(tester.widget<OutlinedButton>(share).enabled, isTrue);
    await quiet(tester);
    // «Новая продажа»: the payment flow ends (the till's flag is static)
    await tester.tap(find.text(_l.posNewSale));
    await _settle(tester);
    expect(find.byKey(const Key('success-share')), findsNothing);
    expect(tester.takeException(), isNull);
    await close(tester, f);
  });

  testWidgets('no camera scanner: no camera buttons, «Чек» stays the main button', (tester) async {
    final f = (await tester.runAsync(_store))!;
    await pump(tester, f, hasCamera: false);
    expect(find.byKey(const Key('pos-camera')), findsNothing);
    expect(find.byKey(const Key('pos-camera-bar')), findsNothing);
    expect(find.byKey(const Key('pos-open-cart')), findsOneWidget);
    await tester.tap(find.byKey(const Key('pos-open-cart')));
    await _settle(tester);
    expect(find.byKey(const Key('pos-cart-camera')), findsNothing);
    await close(tester, f);
  });

  testWidgets('desktop: the search field takes the focus; the success window has no «Поделиться»', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final f = (await tester.runAsync(_store))!;
    await pump(tester, f, size: const Size(1400, 900), hasCamera: false);
    expect(searchFocus(tester).hasFocus, isTrue);
    await tester.tap(find.text('Сок яблочный'), warnIfMissed: false);
    await _settle(tester);
    await tester.tap(find.byKey(const Key('pos-pay')));
    await _settle(tester);
    await tester.tap(find.byKey(const Key('pay-confirm')));
    await _settle(tester);
    expect(find.byKey(const Key('success-change')), findsOneWidget);
    expect(find.byKey(const Key('success-print')), findsOneWidget);
    expect(find.byKey(const Key('success-share')), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _settle(tester);
    await close(tester, f);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('the sale card on a phone shares the receipt copy', (tester) async {
    final f = (await tester.runAsync(_store))!;
    await pump(tester, f, hasCamera: false);
    // sell through the till, then open the card
    await tester.tap(find.text('Сок яблочный'), warnIfMissed: false);
    await _settle(tester);
    await tester.tap(find.byKey(const Key('pos-open-cart')));
    await _settle(tester);
    await tester.tap(find.byKey(const Key('pos-pay')));
    await _settle(tester);
    await tester.tap(find.byKey(const Key('pay-confirm')));
    await _settle(tester);
    await tester.tap(find.text(_l.posNewSale));
    await _settle(tester);
    final sale = (await tester.runAsync(() => f.db.select(f.db.sales).getSingle()))!;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          key: UniqueKey(),
          home: SaleDetailPage(saleId: sale.id),
        ),
      ),
    );
    await _settle(tester);
    await tester.ensureVisible(find.byKey(const Key('sale-share')));
    await tester.tap(find.byKey(const Key('sale-share')));
    await _settle(tester);
    expect(_shared, [(saleId: sale.id, copy: true)]);
    expect(tester.takeException(), isNull);
    await close(tester, f);
  });

  // ------------------------------------------------ audit 2026-12-13 fixes

  group('camera session', () {
    PosCameraScan later(String code, {String? imei, bool choice = false}) =>
        (feedback: const ScanFeedback(ScanFeedbackKind.info, 'later'), later: true, choice: choice, code: code, imei: imei);
    const added = (feedback: ScanFeedback(ScanFeedbackKind.ok, 'added'), later: false, choice: false, code: '', imei: null);
    final imei = '356938035643809';
    const box = (id: 'p1', name: 'Galaxy');

    test('a box barcode waiting is settled by its phone going in by IMEI (either order)', () {
      final s = PosCameraSession();
      s.takeResult(later('4600000000015'), _l, laterImeiProduct: box);
      expect(s.queued, hasLength(1));
      s.takeResult(added, _l, phoneProduct: 'p1');
      expect(s.queued, isEmpty, reason: 'no second phone asked for');
      // the IMEI first, the barcode after it: «already in the receipt»
      s.takeResult(added, _l, phoneProduct: 'p1');
      final again = s.takeResult(later('4600000000015'), _l, laterImeiProduct: box);
      expect(again.kind, ScanFeedbackKind.info);
      expect(again.message, _l.posCameraBoxInCart('Galaxy'));
      expect(s.queued, isEmpty);
      // a second box of that model is a second phone: it waits
      final next = s.takeResult(later('4600000000015'), _l, laterImeiProduct: box);
      expect(next.message, 'later');
      expect(s.queued, hasLength(1));
    });

    test('an IMEI no phone has goes with the barcode waiting; a repeated IMEI or choice waits once', () {
      final s = PosCameraSession();
      s.takeResult(later('4600000000015'), _l, laterImeiProduct: box);
      final fb = s.takeResult(
          (feedback: const ScanFeedback.error('not found'), later: false, choice: false, code: imei, imei: null), _l,
          unknownImei: imei);
      expect(fb.message, _l.posCameraImeiFor(imei, 'Galaxy'));
      expect(s.queued.single, (code: '4600000000015', imei: imei));

      final t = PosCameraSession();
      t.takeResult(later(imei), _l);
      final twice = t.takeResult(later(imei), _l);
      expect(twice.message, _l.posCameraLaterAlready(imei));
      t.takeResult(later('сок', choice: true), _l);
      t.takeResult(later('сок', choice: true), _l);
      expect(t.queued, [(code: imei, imei: null), (code: 'сок', imei: null)]);
      // without a barcode waiting an unknown IMEI keeps its own answer
      final u = PosCameraSession();
      final fb2 = u.takeResult(
          (feedback: const ScanFeedback.error('not found'), later: false, choice: false, code: imei, imei: null), _l,
          unknownImei: imei);
      expect(fb2.kind, ScanFeedbackKind.error);
      expect(u.queued, isEmpty);
    });

    // review 2026-12-16
    test('the box barcode alone, then the same label with its IMEI: one phone asked for, with that IMEI', () {
      final s = PosCameraSession();
      s.takeResult(later('4600000000015'), _l, laterImeiProduct: box);
      final fb = s.takeResult(later('4600000000015', imei: imei), _l, laterImeiProduct: box, repeat: true);
      expect(fb.message, _l.posCameraImeiFor(imei, 'Galaxy'));
      expect(s.queued, [(code: '4600000000015', imei: imei)]);
      // IMEI 2 coming into view: the same box again — still one
      final again = s.takeResult(later('4600000000015', imei: imei), _l, laterImeiProduct: box, repeat: true);
      expect(again.message, _l.posCameraLaterAlready(imei));
      expect(s.queued, hasLength(1));
      // a second box of the model read fresh (not a repeat): a second phone
      final other = '356938035643817';
      s.takeResult(later('4600000000015', imei: other), _l, laterImeiProduct: box);
      expect(s.queued, hasLength(2));
    });

    test('an unknown IMEI goes only with the box barcode read just before it', () {
      final s = PosCameraSession();
      s.takeResult(later('4600000000015'), _l, laterImeiProduct: box);
      // another box's code in between (a plain product)
      s.takeResult(added, _l);
      final fb = s.takeResult(
          (feedback: const ScanFeedback.error('not found'), later: false, choice: false, code: imei, imei: null), _l,
          unknownImei: imei);
      expect(fb.kind, ScanFeedbackKind.error);
      expect(s.queued.single, (code: '4600000000015', imei: null));
    });

    test('a phone sold by IMEI and then read with its box barcode: the next box barcode is a new phone', () {
      final s = PosCameraSession();
      // IMEI alone: the phone goes in (its box barcode not seen)
      s.takeResult(added, _l, phoneProduct: 'p1');
      // the whole label now: the phone is in the receipt, its barcode seen
      s.takeResult((feedback: const ScanFeedback(ScanFeedbackKind.info, 'in cart'), later: false, choice: false, code: imei, imei: null),
          _l,
          boxProduct: 'p1');
      final next = s.takeResult(later('4600000000015'), _l, laterImeiProduct: box);
      expect(next.message, 'later');
      expect(s.queued, hasLength(1));
      // a whole label at once: the phone with its barcode — nothing pending
      final t = PosCameraSession();
      t.takeResult(added, _l, phoneProduct: 'p1', boxProduct: 'p1');
      expect(t.takeResult(later('4600000000015'), _l, laterImeiProduct: box).message, 'later');
    });
  });

  Future<Product> bread(Fixture f) => (f.db.select(f.db.products)..where((t) => t.barcode.equals(_bread))).getSingle();

  testWidgets('F12 while a scan is still looked up waits for it; nothing joins the receipt while paying',
      (tester) async {
    final f = (await tester.runAsync(_store))!;
    await pump(tester, f, size: const Size(1280, 800), hasCamera: false);
    final b = (await tester.runAsync(() => bread(f)))!;
    container.read(cartProvider.notifier).addProduct(b);
    await _settle(tester);
    PosActions.scanQueueStarted();
    final ctx = tester.element(find.byType(PosScreen));
    unawaited(PosActions(ctx, ctx as WidgetRef).pay());
    await _settle(tester);
    expect(find.byKey(const Key('pay-total')), findsNothing, reason: 'the scan goes into this receipt first');
    PosActions.scanQueueEnded();
    await _settle(tester);
    expect(find.byKey(const Key('pay-total')), findsOneWidget);
    // a lookup that ends now (the scan queue, a tap) is refused, not added
    // behind the payment window
    final added = (await tester.runAsync(() => PosActions(ctx, ctx as WidgetRef).addProduct(b)))!;
    expect(added, isFalse);
    expect(cart().lines.single.qty, 1);
    await tester.tap(find.byTooltip(_l.posCloseEsc).last);
    await _settle(tester);
    expect(find.byKey(const Key('pay-total')), findsNothing);
    await quiet(tester);
    expect(tester.takeException(), isNull);
    await close(tester, f);
  });

  testWidgets('a line removed (Delete) is journaled as pos.line_delete', (tester) async {
    final f = (await tester.runAsync(_store))!;
    await pump(tester, f, size: const Size(1280, 800), hasCamera: false);
    final b = (await tester.runAsync(() => bread(f)))!;
    container.read(cartProvider.notifier).addProduct(b, qty: 2);
    await _settle(tester);
    final ctx = tester.element(find.byType(PosScreen));
    PosActions(ctx, ctx as WidgetRef).removeLine(cart().lines.single);
    await _settle(tester);
    expect(cart().lines, isEmpty);
    final rows = (await tester.runAsync(
        () => (f.db.select(f.db.auditLog)..where((t) => t.action.equals('pos.line_delete'))).get()))!;
    expect(rows, hasLength(1));
    expect(rows.single.entityId, b.id);
    expect(rows.single.details, contains('Хлеб белый × 2'));
    expect(tester.takeException(), isNull);
    await close(tester, f);
  });

  testWidgets('phone receipt page without a shift: the reason and «Открыть смену» are on it', (tester) async {
    final f = (await tester.runAsync(() => _store(shift: false)))!;
    await pump(tester, f);
    final b = (await tester.runAsync(() => bread(f)))!;
    container.read(cartProvider.notifier).addProduct(b);
    await _settle(tester);
    await tester.tap(find.byKey(const Key('pos-open-cart')));
    await _settle(tester);
    expect(find.byKey(const Key('pos-open-shift')).hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await close(tester, f);
  });

  testWidgets('Android back on the till with a receipt: asked, then the receipt is parked (never lost)',
      (tester) async {
    final f = (await tester.runAsync(_store))!;
    final calls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      calls.add(call.method);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await pump(tester, f);
    final b = (await tester.runAsync(() => bread(f)))!;
    container.read(cartProvider.notifier).addProduct(b);
    await _settle(tester);
    await tester.binding.handlePopRoute();
    await _settle(tester);
    expect(find.text(_l.appExitPendingTitle), findsOneWidget);
    expect(calls, isNot(contains('SystemNavigator.pop')));
    await tester.tap(find.text(_l.appExitAnyway).last);
    await _settle(tester);
    expect(cart().lines, isEmpty);
    expect(container.read(parkedCartsProvider).value, hasLength(1));
    expect(calls, contains('SystemNavigator.pop'));
    expect(tester.takeException(), isNull);
    await close(tester, f);
  });
}

