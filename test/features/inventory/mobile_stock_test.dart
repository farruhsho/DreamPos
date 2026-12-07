// Phone «Склад» and the camera scanner (docs/MOBILE.md, plan_final §3):
// camera buttons only where a camera scanner exists, continuous scans add
// +1 to the receipt line, unknown codes offer «Создать товар» only with the
// editor hook, counts collect products that are not in the sheet, the hub
// tiles follow the rights, the editor's camera fills the barcode, and the
// phone locks after 5 minutes in the background.
import 'package:drift/drift.dart' show Value;
import 'package:dreampos/app/app_hooks.dart';
import 'package:dreampos/app/idle_lock.dart';
import 'package:dreampos/app/routes.dart' show AppRoutes;
import 'package:dreampos/app/shell.dart' show SessionScope;
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/hardware/camera/camera_scan.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/core/registries/audit_codes.g.dart';
import 'package:dreampos/core/widgets/pickers.dart';
import 'package:dreampos/core/widgets/product_hooks.dart';
import 'package:dreampos/features/catalog/product_editor.dart';
import 'package:dreampos/features/stock/counts_tab.dart';
import 'package:dreampos/features/stock/inventory_screen.dart';
import 'package:dreampos/features/stock/stock_phone.dart';
import 'package:dreampos/modules/m03_access/domain/auth_service.dart';
import 'package:dreampos/modules/m06_stock/application/inventory_logic.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:dreampos/features/catalog/price_labels.dart' show showPriceLabelsDialog;
import 'package:dreampos/features/catalog/spec_card_dialog.dart' show showSpecCardDialog;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../helpers.dart';

class _LoggedIn extends SessionNotifier {
  _LoggedIn(this.u);
  final User u;
  @override
  Session? build() => Session(u);
}

/// Camera scanner without a camera: [one] for single mode, [codes] are fed
/// one by one in continuous mode; [feedback] keeps what the screen answered.
class _FakeScanner extends CameraScanner {
  _FakeScanner({this.one, this.codes = const []});
  String? one;
  List<String> codes;
  final feedback = <ScanFeedback>[];
  int opened = 0;

  @override
  Future<String?> scanOne(BuildContext context, {String? title}) async {
    opened++;
    return one;
  }

  @override
  Future<void> scanMany(BuildContext context, {required ScanHandler onCode, String? title}) async {
    opened++;
    for (final c in codes) {
      feedback.add(await onCode(c));
    }
  }
}

/// Quantities are formatted with a no-break space before the unit.
String _plain(String s) => s.replaceAll(' ', ' ');

Future<void> _settle(WidgetTester tester, [int n = 10]) async {
  for (var i = 0; i < n; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<Fixture> _seed() async {
  final f = await Fixture.create();
  final p = await f.product('Молоко 1л', price: 12000, cost: 9000, stock: 2);
  await (f.db.update(f.db.products)..where((t) => t.id.equals(p.id)))
      .write(const ProductsCompanion(barcode: Value('4780001')));
  final upc = await f.product('Сок UPC', price: 8000, cost: 5000, stock: 5);
  await (f.db.update(f.db.products)..where((t) => t.id.equals(upc.id)))
      .write(const ProductsCompanion(barcode: Value('0012345678905')));
  await f.product('Хлеб', price: 4000, cost: 2500, stock: 30);
  return f;
}

Future<void> _pump(
  WidgetTester tester,
  Fixture f,
  Widget home, {
  Size size = const Size(390, 844),
  User? user,
  List<Override> overrides = const [],
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      databaseProvider.overrideWithValue(f.db),
      sessionProvider.overrideWith(() => _LoggedIn(user ?? f.owner)),
      ...overrides,
    ],
    child: MaterialApp(home: home),
  ));
  await _settle(tester);
}

Future<void> _dispose(WidgetTester tester, Fixture f) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(milliseconds: 100));
  await f.db.close();
}

Future<void> _openReceipt(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('hub-receipt')));
  await _settle(tester);
}

void main() {
  testWidgets('phone hub: tiles by role, a tile opens its tab, back returns to the tiles', (tester) async {
    final f = (await tester.runAsync(_seed))!;
    final keeper = (await tester.runAsync(
      () => AuthService(f.db).createUser(name: 'Кладовщик', role: Role.storekeeper, pin: '1357'),
    ))!;
    await _pump(tester, f, const InventoryScreen(), user: keeper);
    for (final k in ['hub-receipt', 'hub-count', 'hub-lookup', 'hub-balances']) {
      expect(find.byKey(ValueKey(k)), findsOneWidget, reason: k);
    }
    // a storekeeper does not sell: no «Продажа»
    expect(find.byKey(const ValueKey('hub-sell')), findsNothing);
    expect(find.byType(TabBar), findsNothing);
    // No camera on this platform: no camera button anywhere.
    await _openReceipt(tester);
    expect(find.byType(TabBar), findsOneWidget);
    expect(find.text('Документ пуст'), findsOneWidget);
    expect(find.byKey(const ValueKey('camera-scan')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('stock-hub-back')));
    await _settle(tester);
    expect(find.byKey(const ValueKey('hub-receipt')), findsOneWidget);
    await _dispose(tester, f);
  });

  testWidgets('«Продажа»: the first tile for those who may sell, opens the till', (tester) async {
    final f = (await tester.runAsync(_seed))!;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      initialLocation: AppRoutes.stockBalances,
      routes: [
        GoRoute(path: AppRoutes.stockBalances, builder: (_, _) => const InventoryScreen()),
        GoRoute(path: AppRoutes.pos, builder: (_, _) => const Scaffold(body: Text('till'))),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(f.db),
        sessionProvider.overrideWith(() => _LoggedIn(f.owner)),
      ],
      child: MaterialApp.router(routerConfig: router),
    ));
    await _settle(tester);
    final sell = find.byKey(const ValueKey('hub-sell'));
    expect(sell, findsOneWidget);
    expect(find.descendant(of: sell, matching: find.text('Продажа')), findsOneWidget);
    expect(tester.getTopLeft(sell).dy, lessThan(tester.getTopLeft(find.byKey(const ValueKey('hub-receipt'))).dy));
    await tester.tap(sell);
    await _settle(tester);
    expect(find.text('till'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _dispose(tester, f);
  });

  testWidgets('cashier: no stock access on the phone either', (tester) async {
    final f = (await tester.runAsync(_seed))!;
    final cashier = (await tester.runAsync(
      () => AuthService(f.db).createUser(name: 'Кассир', role: Role.cashier, pin: '1357'),
    ))!;
    await _pump(tester, f, const InventoryScreen(), user: cashier);
    expect(find.byKey(const ValueKey('hub-receipt')), findsNothing);
    expect(find.text('Нет доступа'), findsOneWidget);
    await _dispose(tester, f);
  });

  testWidgets('desktop keeps the tabs (no hub)', (tester) async {
    final f = (await tester.runAsync(_seed))!;
    await _pump(tester, f, const InventoryScreen(), size: const Size(1440, 900));
    expect(find.byKey(const ValueKey('hub-receipt')), findsNothing);
    expect(find.byType(TabBar), findsOneWidget);
    await _dispose(tester, f);
  });

  testWidgets('receipt: continuous camera, repeated scans add +1, UPC-A finds the EAN-13 product', (tester) async {
    final f = (await tester.runAsync(_seed))!;
    final scanner = _FakeScanner(codes: ['4780001', '4780001', '4780001', '012345678905', '999']);
    await _pump(tester, f, const InventoryScreen(), overrides: [
      cameraScanSupportProvider.overrideWithValue(true),
      cameraScannerProvider.overrideWithValue(scanner),
    ]);
    await _openReceipt(tester);
    expect(find.byKey(const ValueKey('camera-scan')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('camera-scan')));
    await _settle(tester);
    expect(scanner.opened, 1);
    expect(find.textContaining('1. Молоко 1л'), findsOneWidget);
    expect(find.textContaining('2. Сок UPC'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, '3'), findsOneWidget);
    expect(scanner.feedback.map((e) => e.kind), [
      ScanFeedbackKind.ok,
      ScanFeedbackKind.ok,
      ScanFeedbackKind.ok,
      ScanFeedbackKind.ok,
      ScanFeedbackKind.unknown,
    ]);
    expect(_plain(scanner.feedback[2].message), 'Молоко 1л: 3 шт');
    // No editor hook in this scope: no «Создать товар».
    expect(scanner.feedback.last.onCreate, isNull);

    // «+1» and «Кол-во…» from the scanner page.
    await tester.runAsync(() async => scanner.feedback[2].onPlusOne!());
    await _settle(tester);
    expect(find.widgetWithText(TextFormField, '4'), findsOneWidget);
    final setQty = await tester.runAsync(() async => scanner.feedback[2].onSetQty!(24));
    await _settle(tester);
    expect(_plain(setQty!.message), 'Молоко 1л: 24 шт');
    expect(find.widgetWithText(TextFormField, '24'), findsOneWidget);
    final bad = await tester.runAsync(() async => scanner.feedback[2].onSetQty!(1.5));
    expect(bad!.kind, ScanFeedbackKind.error);

    // Back to the tiles and in again: the half-filled receipt is still there.
    await tester.tap(find.byKey(const ValueKey('stock-hub-back')));
    await _settle(tester);
    expect(find.textContaining('1. Молоко 1л'), findsNothing);
    await _openReceipt(tester);
    expect(find.textContaining('1. Молоко 1л'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, '24'), findsOneWidget);
    await _dispose(tester, f);
  });

  testWidgets('unknown code: «Создать товар» calls the creator with the barcode and adds the new product',
      (tester) async {
    final f = (await tester.runAsync(_seed))!;
    final scanner = _FakeScanner(codes: ['4600000000017']);
    String? asked;
    await _pump(tester, f, const InventoryScreen(), overrides: [
      cameraScanSupportProvider.overrideWithValue(true),
      cameraScannerProvider.overrideWithValue(scanner),
      productCreatorProvider.overrideWithValue((context, {barcode, name}) async {
        asked = barcode;
        final p = await f.product('Новый товар', price: 5000, cost: 3000, stock: 0);
        await (f.db.update(f.db.products)..where((t) => t.id.equals(p.id)))
            .write(ProductsCompanion(barcode: Value(barcode)));
        return p.id;
      }),
    ]);
    await _openReceipt(tester);
    await tester.tap(find.byKey(const ValueKey('camera-scan')));
    await _settle(tester);
    final fb = scanner.feedback.single;
    expect(fb.kind, ScanFeedbackKind.unknown);
    expect(fb.onCreate, isNotNull);
    final ctx = tester.element(find.byType(InventoryScreen));
    final created = await tester.runAsync(() async => fb.onCreate!(ctx));
    await _settle(tester);
    expect(asked, '4600000000017');
    expect(created!.kind, ScanFeedbackKind.ok);
    expect(find.textContaining('1. Новый товар'), findsOneWidget);
    await _dispose(tester, f);
  });

  test('editor hooks exist only for users who may edit products', () async {
    final db = memoryDb();
    addTearDown(db.close);
    final auth = AuthService(db);
    final owner = await auth.createUser(name: 'Owner', role: Role.owner, pin: '2580');
    final cashier = await auth.createUser(name: 'Кассир', role: Role.cashier, pin: '1357');
    for (final (u, can) in [(owner, true), (cashier, false)]) {
      final c = ProviderContainer(overrides: [
        databaseProvider.overrideWithValue(db),
        sessionProvider.overrideWith(() => _LoggedIn(u)),
        ...appHookOverrides,
      ]);
      expect(c.read(productCreatorProvider) != null, can, reason: u.role);
      expect(c.read(productEditorProvider) != null, can, reason: u.role);
      c.dispose();
    }
  });

  testWidgets('counts: camera +1 on sheet lines, products not in the sheet are asked about after closing',
      (tester) async {
    final f = (await tester.runAsync(_seed))!;
    final milk = (await tester.runAsync(
      () => (f.db.select(f.db.products)..where((p) => p.barcode.equals('4780001'))).getSingle(),
    ))!;
    final repo = ProviderContainer(overrides: [databaseProvider.overrideWithValue(f.db)]);
    addTearDown(repo.dispose);
    final countId = (await tester.runAsync(
      () => repo
          .read(inventoryRepoProvider)
          .createCount(scope: CountScope.selected, productIds: [milk.id], userId: f.owner.id),
    ))!;
    final scanner = _FakeScanner(codes: ['4780001', '0012345678905', '0012345678905', '4780001']);
    await _pump(
      tester,
      f,
      Scaffold(body: CountEditor(countId: countId)),
      size: const Size(1200, 900),
      overrides: [
        cameraScanSupportProvider.overrideWithValue(true),
        cameraScannerProvider.overrideWithValue(scanner),
      ],
    );
    await tester.tap(find.byKey(const ValueKey('camera-scan')));
    await _settle(tester);
    expect(scanner.feedback.map((e) => e.kind), [
      ScanFeedbackKind.ok,
      ScanFeedbackKind.info,
      ScanFeedbackKind.info,
      ScanFeedbackKind.ok,
    ]);
    expect(_plain(scanner.feedback[2].message), contains('Сок UPC: 2 шт'));
    // One question for the whole batch.
    expect(find.text('Не из ведомости: 1'), findsOneWidget);
    expect(find.textContaining(RegExp('• Сок UPC: 2.шт')), findsOneWidget);
    await tester.tap(find.text('Добавить'));
    await _settle(tester, 20);
    final items = (await tester.runAsync(
      () => (f.db.select(f.db.inventoryCountItems)..where((i) => i.countId.equals(countId))).get(),
    ))!;
    expect(items, hasLength(2));
    final byProduct = {for (final i in items) i.productId: i.countedQty};
    expect(byProduct[milk.id], 2);
    expect(byProduct.values, contains(2.0));
    await _dispose(tester, f);
  });

  testWidgets('product lookup: camera finds the product (cost only with the right), unknown code offers create',
      (tester) async {
    final f = (await tester.runAsync(_seed))!;
    final scanner = _FakeScanner(one: '4780001');
    await _pump(tester, f, const ProductLookupPage(), overrides: [
      cameraScanSupportProvider.overrideWithValue(true),
      cameraScannerProvider.overrideWithValue(scanner),
      priceLabelsProvider.overrideWithValue(showPriceLabelsDialog),
      specCardProvider.overrideWithValue((context, p) => showSpecCardDialog(context, [p])),
    ]);
    await tester.tap(find.byKey(const ValueKey('camera-scan')));
    await _settle(tester);
    expect(find.text('Молоко 1л'), findsOneWidget);
    expect(find.text('Себестоимость'), findsOneWidget);
    expect(find.byKey(const ValueKey('lookup-to-receipt')), findsOneWidget);
    expect(find.byKey(const ValueKey('lookup-edit')), findsNothing, reason: 'no editor hook in this scope');

    // The price tag (and a phone's specs) prints from the phone too.
    await tester.tap(find.byKey(const ValueKey('lookup-print')));
    await _settle(tester);
    expect(find.text('Печать ценников'), findsOneWidget);
    expect(find.byKey(const ValueKey('labels-specs')), findsOneWidget);
    expect(find.text('Характеристики телефона (память, ОЗУ, цвет)'), findsOneWidget);
    await tester.tap(find.text('Отмена'));
    await _settle(tester);

    // …and the spec card next to it («Характеристики», 390 px: the four
    // buttons wrap, nothing overflows).
    expect(find.text('Характеристики'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(const ValueKey('lookup-spec-card')));
    await _settle(tester);
    expect(find.text('Печать характеристик'), findsOneWidget);
    expect(find.byKey(const ValueKey('spec-card-format-a5')), findsOneWidget);
    expect(find.text('Товаров: 1 · листов: 1'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Отмена'));
    await _settle(tester);

    scanner.one = '111222333';
    await tester.tap(find.byKey(const ValueKey('camera-scan')));
    await _settle(tester);
    expect(find.text('Товар со штрихкодом 111222333 не найден'), findsOneWidget);
    expect(find.text('Создать товар'), findsNothing, reason: 'no creator hook');
    await _dispose(tester, f);
  });

  testWidgets('findByCode: exact match first, other spellings only as a fallback', (tester) async {
    final f = (await tester.runAsync(_seed))!;
    final r = (await tester.runAsync(() async => [
          (await findByCode(f.db, '0012345678905'))?.name,
          (await findByCode(f.db, '012345678905'))?.name,
          (await findByCode(f.db, '01000123456789052112345'))?.name,
          (await findByCode(f.db, '4780001'))?.name,
          (await findByCode(f.db, '0478000'))?.name,
        ]))!;
    expect(r, ['Сок UPC', 'Сок UPC', 'Сок UPC', 'Молоко 1л', null]);
    await tester.runAsync(f.db.close);
  });

  testWidgets('product editor: the camera fills the barcode (marking code -> GTIN) and checks duplicates',
      (tester) async {
    final f = (await tester.runAsync(_seed))!;
    final scanner = _FakeScanner(one: '0104780069000130215Z8!fG3kL1p\u001d93dGVz');
    await _pump(tester, f, const Scaffold(body: ProductEditor()), size: const Size(390, 844), overrides: [
      cameraScanSupportProvider.overrideWithValue(true),
      cameraScannerProvider.overrideWithValue(scanner),
    ]);
    await tester.ensureVisible(find.byKey(const ValueKey('camera-scan')));
    await tester.tap(find.byKey(const ValueKey('camera-scan')));
    await _settle(tester);
    expect(find.widgetWithText(TextFormField, '4780069000130'), findsOneWidget);

    scanner.one = '4780001';
    await tester.tap(find.byKey(const ValueKey('camera-scan')));
    await _settle(tester);
    expect(find.textContaining('Молоко 1л'), findsWidgets, reason: 'the barcode belongs to another product');
    await _dispose(tester, f);
  });

  testWidgets('idle lock: back after 5 min in the background -> PIN screen, audited; 1 min keeps the session',
      (tester) async {
    final f = (await tester.runAsync(_seed))!;
    var now = DateTime(2026, 12, 1, 10);
    final container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(f.db),
      idleLockEnabledProvider.overrideWithValue(true),
      idleLockClockProvider.overrideWithValue(() => now),
    ]);
    container.read(sessionProvider.notifier).login(f.owner);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: SessionScope(child: SizedBox())),
    ));
    await _settle(tester);

    void life(AppLifecycleState s) => tester.binding.handleAppLifecycleStateChanged(s);
    Future<void> away(Duration d) async {
      life(AppLifecycleState.inactive);
      life(AppLifecycleState.hidden);
      life(AppLifecycleState.paused);
      now = now.add(d);
      life(AppLifecycleState.hidden);
      life(AppLifecycleState.inactive);
      life(AppLifecycleState.resumed);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await _settle(tester);
    }

    await away(const Duration(minutes: 1));
    expect(container.read(sessionProvider), isNotNull);
    await away(const Duration(minutes: 5));
    expect(container.read(sessionProvider), isNull);
    final audit = (await tester.runAsync(
      () => (f.db.select(f.db.auditLog)..where((a) => a.action.equals(AuditCodes.authIdleLock))).get(),
    ))!;
    expect(audit.single.userId, f.owner.id);

    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.runAsync(f.db.close);
  });
}
