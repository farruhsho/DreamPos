// «Чтобы уведомил»: the owner's notices about catalog gaps («12 товаров без
// себестоимости — прибыль в отчётах неточная»): one per gap, its count
// follows the catalog, never repeated, gone once fixed, and its action
// opens the catalog with that filter.
import 'package:drift/drift.dart' show BooleanExpressionOperators, Value;
import 'package:dreampos/app/routes.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/core/registries/permission_catalog.g.dart';
import 'package:dreampos/core/theme.dart';
import 'package:dreampos/features/catalog/product_widgets.dart';
import 'package:dreampos/features/catalog/products_screen.dart';
import 'package:dreampos/features/notifications/notifications_screen.dart';
import 'package:dreampos/modules/m03_access/domain/legacy_role_keys.dart';
import 'package:dreampos/modules/m04_catalog/domain/product_logic.dart';
import 'package:dreampos/modules/m18_notify/application/notification_access.dart';
import 'package:dreampos/modules/m18_notify/application/notification_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../helpers.dart';
import '../reports/pump_helpers.dart';

void main() {
  late Fixture f;
  final now = DateTime(2026, 12, 5, 10);

  Future<List<AppNotification>> gapNotes() => (f.db.select(f.db.notifications)
        ..where((n) => n.kind.equals(NotificationKind.catalogGap) & n.deletedAt.isNull()))
      .get();
  Future<AppNotification?> note(ProductGap g) async =>
      (await gapNotes()).where((n) => n.refId == g.name).firstOrNull;
  Future<void> setCost(Product p, int cost) => (f.db.update(f.db.products)..where((t) => t.id.equals(p.id)))
      .write(ProductsCompanion(costPrice: Value(cost)));

  group('engine', () {
    late Product a, b, below;
    setUp(() async {
      f = await Fixture.create();
      await f.product('Полный', price: 1000, cost: 600);
      a = await f.product('Redmi 13', price: 2190000, cost: 0);
      b = await f.product('Чехол', price: 99000, cost: 0);
      below = await f.product('Galaxy A15', price: 1500000, cost: 1700000);
      final archived = await f.product('Старый', price: 1000, cost: 0);
      await (f.db.update(f.db.products)..where((t) => t.id.equals(archived.id)))
          .write(const ProductsCompanion(isActive: Value(false)));
    });
    tearDown(() => f.db.close());

    test('one notice per gap with the count of active products', () async {
      await runNotificationChecks(f.db, now: now);
      final list = await gapNotes();
      expect(list.map((n) => n.refId).toSet(), {'noCost', 'belowCost'});
      final cost = (await note(ProductGap.noCost))!;
      expect(cost.title, '2 товара без себестоимости — прибыль в отчётах неточная');
      expect(cost.body, 'Откройте каталог с фильтром «Без себестоимости» и заполните её');
      expect(cost.refType, catalogGapRefType);
      expect(cost.isRead, isFalse);
      expect((await note(ProductGap.belowCost))!.title, '1 товар продаётся ниже себестоимости');
      expect(await countCatalogGaps(f.db),
          {ProductGap.noCost: 2, ProductGap.belowCost: 1, ProductGap.noPrice: 0});
    });

    test('not repeated: the next runs keep the one notice and update its count', () async {
      await runNotificationChecks(f.db, now: now);
      final first = (await note(ProductGap.noCost))!;
      final r2 = await runNotificationChecksDetailed(f.db, now: now.add(const Duration(minutes: 10)));
      expect(r2.created, 0);
      expect((await gapNotes()).length, 2);

      await f.product('Новый без себестоимости', price: 5000, cost: 0);
      final r3 = await runNotificationChecksDetailed(f.db, now: now.add(const Duration(minutes: 20)));
      expect(r3.created, 0, reason: 'the count changes, the notice stays the same');
      final again = (await note(ProductGap.noCost))!;
      expect(again.id, first.id);
      expect(again.title, '3 товара без себестоимости — прибыль в отчётах неточная');
      expect(again.isRead, isFalse);
    });

    test('a fixed gap: its notice goes away, the other stays', () async {
      await runNotificationChecks(f.db, now: now);
      final id = (await note(ProductGap.noCost))!.id;
      await setCost(a, 1800000);
      await setCost(b, 40000);
      final r = await runNotificationChecksDetailed(f.db, now: now.add(const Duration(minutes: 10)));
      expect(r.resolved, 1);
      expect(await note(ProductGap.noCost), isNull);
      expect(await note(ProductGap.belowCost), isNotNull);
      final row = await (f.db.select(f.db.notifications)..where((n) => n.id.equals(id))).getSingle();
      expect(row.deletedAt, isNotNull, reason: 'soft-deleted (synced), not shown');

      await (f.db.update(f.db.products)..where((t) => t.id.equals(below.id)))
          .write(const ProductsCompanion(price: Value(1900000)));
      await runNotificationChecks(f.db, now: now.add(const Duration(minutes: 20)));
      expect(await gapNotes(), isEmpty);
    });

    test('read: no reminder within 24 h, then one new notice replaces the old one', () async {
      await runNotificationChecks(f.db, now: now);
      await f.db.update(f.db.notifications).write(const NotificationsCompanion(isRead: Value(true)));
      final old = {for (final n in await gapNotes()) n.id};
      await runNotificationChecks(f.db, now: now.add(const Duration(hours: 2)));
      expect({for (final n in await gapNotes()) n.id}, old);
      expect((await gapNotes()).every((n) => n.isRead), isTrue);
      await runNotificationChecks(f.db, now: now.add(const Duration(hours: 25)));
      final list = await gapNotes();
      expect(list.length, 2, reason: 'one notice per gap: the read one is removed');
      expect(list.every((n) => !n.isRead && !old.contains(n.id)), isTrue);
    });

    test('a second notice of the same gap (synced from another register) is folded into one', () async {
      await runNotificationChecks(f.db, now: now);
      await f.db.into(f.db.notifications).insert(NotificationsCompanion.insert(
            id: newId(),
            kind: NotificationKind.catalogGap,
            title: 'Старый текст',
            refType: const Value(catalogGapRefType),
            refId: const Value('noCost'),
            createdAt: Value(now.subtract(const Duration(hours: 1))),
          ));
      await runNotificationChecks(f.db, now: now.add(const Duration(minutes: 10)));
      final list = (await gapNotes()).where((n) => n.refId == 'noCost').toList();
      expect(list.length, 1);
      expect(list.single.title, startsWith('2 товара'));
    });

    test('a product without price is a notice too', () async {
      await f.product('Без цены', price: 0, cost: 500);
      await runNotificationChecks(f.db, now: now);
      expect((await note(ProductGap.noPrice))!.title, '1 товар без цены');
    });
  });

  test('received by those who see the cost, not by the cashier', () {
    expect(notificationPermission(NotificationKind.catalogGap), PermKeys.catalogCostView);
    expect(canSeeNotification(NotificationKind.catalogGap, legacyKeysOf(Role.cashier)), isFalse);
    for (final r in [Role.owner, Role.admin, Role.manager, Role.storekeeper]) {
      expect(canSeeNotification(NotificationKind.catalogGap, legacyKeysOf(r)), isTrue, reason: r.name);
    }
  });

  test('its action is the catalog with that filter', () {
    AppNotification n(String kind, String? ref) => AppNotification(
        id: 'n',
        kind: kind,
        title: 't',
        refType: ref == null ? null : 'x',
        refId: ref,
        isRead: false,
        createdAt: now,
        updatedAt: now);
    expect(notificationRoute(n(NotificationKind.catalogGap, 'noCost')), '/app/catalog/products?missing=noCost');
    expect(notificationRoute(n(NotificationKind.catalogGap, 'belowCost')), AppRoutes.catalogMissing('belowCost'));
    expect(notificationRoute(n(NotificationKind.catalogGap, null)), AppRoutes.catalogProducts);
    expect(notificationRoute(n(NotificationKind.lowStock, 'p1')), AppRoutes.stockBalances);
    expect(kindInfo(NotificationKind.catalogGap).label, 'Каталог');
  });

  testWidgets('tapping the notice opens the catalog filtered by that gap', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    f = (await tester.runAsync(() async {
      final f = await Fixture.create();
      await f.product('Полный', price: 1000, cost: 600);
      await f.product('Redmi 13', price: 2190000, cost: 0);
      await f.product('Чехол', price: 99000, cost: 0);
      await runNotificationChecks(f.db);
      return f;
    }))!;
    final router = GoRouter(initialLocation: AppRoutes.notifications, routes: [
      GoRoute(path: AppRoutes.notifications, builder: (_, _) => const NotificationsScreen()),
      GoRoute(path: AppRoutes.catalogProducts, builder: (_, _) => const ProductsScreen()),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(f.db),
        sessionProvider.overrideWith(() => LoggedInSession(f.owner)),
      ],
      child: MaterialApp.router(theme: buildTheme(Brightness.light), routerConfig: router),
    ));
    await settle(tester);
    final title = find.text('2 товара без себестоимости — прибыль в отчётах неточная');
    expect(title, findsOneWidget);
    await tester.tap(title);
    await settle(tester, rounds: 10);

    expect(router.routerDelegate.currentConfiguration.uri.toString(), '/app/catalog/products?missing=noCost');
    expect(find.byType(ProductsScreen), findsOneWidget);
    expect(find.text('Без себестоимости'), findsWidgets, reason: 'the filter chip shows the gap');
    expect(find.text('Redmi 13'), findsOneWidget);
    expect(find.text('Чехол'), findsOneWidget);
    expect(find.text('Полный'), findsNothing);
    // each row tells what is missing
    expect(find.descendant(of: find.byType(ProductRow), matching: find.textContaining('Без себестоимости')),
        findsNWidgets(2));
    final read = (await tester.runAsync(() => gapNotes()))!.firstWhere((n) => n.refId == 'noCost');
    expect(read.isRead, isTrue, reason: 'opening marks it read');

    await unmount(tester);
    await tester.runAsync(f.db.close);
  });
}
