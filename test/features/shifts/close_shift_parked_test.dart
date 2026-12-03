// W26 / POS-42 «Проверки» (CANON §22 #11): closing a shift while the till
// has parked receipts warns first — «Отложено чеков: N» with «Открыть
// отложенные» (to the till's list) and «Закрыть смену всё равно».
import 'package:dreampos/app/routes.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/features/shifts/shifts_view.dart';
import 'package:dreampos/modules/m08_pos/application/cart_controller.dart';
import 'package:dreampos/modules/m08_pos/application/parked_carts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../helpers.dart';

class _FixedSession extends SessionNotifier {
  _FixedSession(this.user);
  final User user;
  @override
  Session? build() => Session(user);
}

Product _p(String id) => Product(
      id: id,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
      name: 'Товар $id',
      unit: 'pcs',
      price: 245000,
      costPrice: 0,
      vatPercent: 0,
      trackStock: true,
      allowNegativeStock: false,
      stockQty: 10,
      minStock: 0,
      warrantyMonths: 0,
      isActive: true,
      isFavorite: false,
      type: 'goods',
      vatMode: 'standard',
      tracking: 'none',
      marking: 'none',
      isWeighted: false,
      ageRestricted: false,
    );

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  late Fixture f;
  late ProviderContainer c;

  Future<void> start(WidgetTester tester, {int parked = 0}) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    f = (await tester.runAsync(Fixture.create))!;
    addTearDown(f.db.close);
    c = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(f.db),
      sessionProvider.overrideWith(() => _FixedSession(f.owner)),
      // the parked list in memory (no file in a widget test)
      parkedCartsFileProvider.overrideWithValue(() async => null),
    ]);
    addTearDown(c.dispose);
    for (var i = 0; i < parked; i++) {
      c.read(cartProvider.notifier).addProduct(_p('p$i'));
      await c.read(parkedCartsProvider.notifier).park(c.read(cartProvider), cashierName: 'Дилноза');
      c.read(cartProvider.notifier).clear();
    }
    final router = GoRouter(initialLocation: AppRoutes.salesShifts, routes: [
      GoRoute(path: AppRoutes.salesShifts, builder: (_, _) => const Scaffold(body: ShiftsView())),
      GoRoute(
          path: AppRoutes.pos,
          builder: (_, s) => Text('till parked=${s.uri.queryParameters['parked']}', textDirection: TextDirection.ltr)),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(container: c, child: MaterialApp.router(routerConfig: router)));
    await _settle(tester);
  }

  testWidgets('W26: parked receipts → warning; «Открыть отложенные» goes to the till list', (tester) async {
    await start(tester, parked: 2);
    await tester.tap(find.byKey(const ValueKey('close_shift')));
    await _settle(tester);
    expect(find.byKey(const ValueKey('close_parked_check')), findsOneWidget);
    expect(find.textContaining('Отложено чеков: 2'), findsOneWidget);
    expect(find.text('Открыть отложенные'), findsOneWidget);
    expect(find.text('Закрыть смену всё равно'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('close_open_parked')));
    await _settle(tester);
    expect(find.text('till parked=1'), findsOneWidget);
    expect(find.byKey(const ValueKey('close_submit')), findsNothing);
  });

  testWidgets('W26: «Закрыть смену всё равно» goes on to the count; Отмена closes nothing', (tester) async {
    await start(tester, parked: 1);
    await tester.tap(find.byKey(const ValueKey('close_shift')));
    await _settle(tester);
    await tester.tap(find.text('Отмена'));
    await _settle(tester);
    expect(find.byKey(const ValueKey('close_parked_check')), findsNothing);
    expect(find.byKey(const ValueKey('close_submit')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('close_shift')));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('close_anyway')));
    await _settle(tester);
    expect(find.byKey(const ValueKey('close_parked_check')), findsNothing);
    expect(find.byKey(const ValueKey('close_submit')), findsOneWidget);
    // the parked receipts stay
    expect(c.read(parkedCartsProvider).value, hasLength(1));
  });

  testWidgets('no parked receipts: the count opens straight away', (tester) async {
    await start(tester);
    await tester.tap(find.byKey(const ValueKey('close_shift')));
    await _settle(tester);
    expect(find.byKey(const ValueKey('close_parked_check')), findsNothing);
    expect(find.byKey(const ValueKey('close_submit')), findsOneWidget);
  });
}
