// Platform-plus R3 fix: a tariff without «Клиенты, бонусы и акции» never
// hides existing customers. The screen stays open with a strip, a debtor's
// debt can still be collected (also through the permission guard with the
// store's subscription gate installed), only a NEW customer is refused.
// A feature the platform owner switched off for one store although its
// tariff has it says so, not «доступно в тарифе …».
import 'package:drift/drift.dart' show Value;
import 'package:dreampos/app/subscription_ui.dart' show FeatureGate;
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/core/theme.dart';
import 'package:dreampos/features/customers/customers_screen.dart';
import 'package:dreampos/features/customers/customer_editor.dart';
import 'package:dreampos/modules/m22_data/application/subscription_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';

class _LoggedIn extends SessionNotifier {
  _LoggedIn(this.user);
  final User user;
  @override
  Session? build() => Session(user);
}

final _now = DateTime.now();

CachedSubscription _cache(StoreSubscription s) => CachedSubscription(storeId: 'st', subscription: s, fetchedAt: _now);

void main() {
  late Fixture f;

  setUp(() async {
    f = await Fixture.create();
    await f.customer('Борис Должников', debtLimit: 100000);
    await (f.db.update(f.db.customers)..where((c) => c.name.equals('Борис Должников')))
        .write(const CustomersCompanion(debtBalance: Value(25000)));
  });

  Future<void> pump(WidgetTester tester, StoreSubscription sub, {Size size = const Size(420, 900)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // The data layer enforces the same subscription (permission guard).
    SubscriptionGate.install(f.db, SubscriptionGate(_cache(sub), storeId: 'st'));
    addTearDown(() => SubscriptionGate.install(f.db, null));
    await tester.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(f.db),
        sessionProvider.overrideWith(() => _LoggedIn(f.owner)),
        subscriptionProvider.overrideWithValue(SubscriptionState.of(_cache(sub), storeId: 'st', now: _now)),
      ],
      child: MaterialApp(
        theme: buildTheme(Brightness.light),
        home: const Scaffold(body: FeatureGate(feature: SubFeature.crmLoyalty, child: CustomersScreen())),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> dispose(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 100));
    await f.db.close();
  }

  final start = StoreSubscription(tariff: Tariff.start, paidUntil: _now.add(const Duration(days: 30)));

  testWidgets('«Старт»: the debtor stays visible and the debt can be collected', (tester) async {
    await pump(tester, start);
    expect(find.byKey(const ValueKey('feature-limited-crm_loyalty')), findsOneWidget);
    expect(find.textContaining('доступно в тарифе «Бизнес»'), findsOneWidget);
    expect(find.textContaining('Новые записи недоступны'), findsOneWidget);
    await tester.tap(find.text('Борис Должников'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Принять оплату долга'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Вся сумма'));
    await tester.tap(find.text('Распечатать квитанцию'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Принять оплату'));
    await tester.pumpAndSettle();
    final c = await (f.db.select(f.db.customers)..where((t) => t.name.equals('Борис Должников'))).getSingle();
    expect(c.debtBalance, 0, reason: 'the debt is collected on «Старт»');
    await dispose(tester);
  });

  testWidgets('«Старт»: a NEW customer is refused with the tariff message', (tester) async {
    await pump(tester, start);
    await tester.tap(find.byTooltip('Новый клиент (Ctrl+N)'));
    await tester.pumpAndSettle();
    expect(find.byType(CustomerEditor), findsNothing);
    expect(find.textContaining('доступно в тарифе «Бизнес»'), findsWidgets);
    await tester.pump(const Duration(seconds: 6));
    await dispose(tester);
  });

  testWidgets('switched off for this store on «Сеть»: says so, no «доступно в тарифе»', (tester) async {
    final off = StoreSubscription(
        tariff: Tariff.network,
        paidUntil: _now.add(const Duration(days: 30)),
        features: const {SubFeature.crmLoyalty: false});
    await pump(tester, off);
    expect(find.textContaining('администратор платформы отключил'), findsOneWidget);
    expect(find.textContaining('доступно в тарифе'), findsNothing);
    await dispose(tester);
  });
}
