// SYS-06 /notifications by rights (CANON §22 #14, UR §12.6): the list, its
// filter chips and the unread badge show only the kinds the user receives.
import 'package:drift/drift.dart' show Value;
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/core/registries/permission_catalog.g.dart';
import 'package:dreampos/features/notifications/notifications_screen.dart';
import 'package:dreampos/modules/m03_access/domain/auth_service.dart';
import 'package:dreampos/modules/m03_access/domain/legacy_role_keys.dart';
import 'package:dreampos/modules/m18_notify/application/notification_access.dart';
import 'package:dreampos/modules/m18_notify/application/notification_engine.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';
import '../reports/pump_helpers.dart';

const _titles = {
  NotificationKind.lowStock: 'Мало товара: Молоко',
  NotificationKind.outOfStock: 'Нет в наличии: Сыр',
  NotificationKind.debtDue: 'Просрочен долг: Анна',
  NotificationKind.birthday: 'День рождения: Борис',
  NotificationKind.shift: 'Смена открыта 17 ч',
  NotificationKind.system: 'Сотрудник заблокирован',
  NotificationKind.task: 'Пересчитать витрину',
};

Future<(Fixture, User, User)> _seed() async {
  final f = await Fixture.create();
  final auth = AuthService(f.db);
  final cashier = await auth.createUser(name: 'Cashier', role: Role.cashier, pin: '1357');
  final manager = await auth.createUser(name: 'Manager', role: Role.manager, pin: '2468');
  for (final e in _titles.entries) {
    await f.db.into(f.db.notifications).insert(
        NotificationsCompanion.insert(id: newId(), kind: e.key, title: e.value, body: const Value(null)));
  }
  return (f, cashier, manager);
}

void main() {
  test('kind → receiver permission (UR §12.6)', () {
    expect(notificationPermission(NotificationKind.lowStock), PermKeys.stockMovementsView);
    expect(notificationPermission(NotificationKind.outOfStock), PermKeys.stockMovementsView);
    expect(notificationPermission(NotificationKind.debtDue), PermKeys.debtsManage);
    expect(notificationPermission(NotificationKind.birthday), PermKeys.customersView);
    expect(notificationPermission(NotificationKind.shift), PermKeys.shiftViewAll);
    expect(notificationPermission(NotificationKind.system), isNull);
    expect(notificationPermission(NotificationKind.task), isNull);
    expect(notificationPermission('something_new'), isNull);
    expect(canSeeNotification(NotificationKind.lowStock, const {}), isFalse);
    expect(canSeeNotification(NotificationKind.system, const {}), isTrue);
  });

  test('a v7 cashier receives no stock and debt notices, a manager receives all', () {
    final cashier = legacyKeysOf(Role.cashier);
    expect(canSeeNotification(NotificationKind.lowStock, cashier), isFalse);
    expect(canSeeNotification(NotificationKind.outOfStock, cashier), isFalse);
    expect(canSeeNotification(NotificationKind.debtDue, cashier), isFalse);
    expect(canSeeNotification(NotificationKind.shift, cashier), isFalse);
    expect(canSeeNotification(NotificationKind.birthday, cashier), isTrue);
    final manager = legacyKeysOf(Role.manager);
    for (final k in _titles.keys) {
      expect(canSeeNotification(k, manager), isTrue, reason: k);
    }
  });

  test('unread badge counts only what the user may see', () async {
    final (f, cashier, manager) = await _seed();
    addTearDown(f.db.close);
    Future<int> badge(User u) async {
      final c = ProviderContainer(overrides: [databaseProvider.overrideWithValue(f.db)]);
      addTearDown(c.dispose);
      final sub = c.listen(unreadNotificationsByKindProvider, (_, _) {});
      addTearDown(sub.close);
      final byKind = await c.read(unreadNotificationsByKindProvider.future);
      return visibleUnreadCount(byKind, sessionPermissionKeys(Session(u), f.db));
    }

    final cashierSees = _titles.keys.where((k) => canSeeNotification(k, legacyKeysOf(Role.cashier))).length;
    expect(await badge(manager), _titles.length);
    expect(await badge(f.owner), _titles.length);
    expect(await badge(cashier), cashierSees);
    expect(cashierSees, lessThan(_titles.length));
  });

  testWidgets('cashier: list and chips without low stock and debts', (tester) async {
    final (f, cashier, _) = (await tester.runAsync(_seed))!;
    await pumpScreen(tester, f.db, cashier, const NotificationsScreen());
    expect(find.text('Мало товара: Молоко'), findsNothing);
    expect(find.text('Нет в наличии: Сыр'), findsNothing);
    expect(find.text('Просрочен долг: Анна'), findsNothing);
    expect(find.text('Сотрудник заблокирован'), findsOneWidget);
    expect(find.text('Пересчитать витрину'), findsOneWidget);
    expect(find.textContaining('Мало товара ('), findsNothing, reason: 'no chip for a hidden kind');
    final seen = _titles.keys.where((k) => canSeeNotification(k, legacyKeysOf(Role.cashier))).length;
    expect(find.text('Непрочитанных: $seen'), findsOneWidget);

    // «Прочитать все» marks only what the cashier sees.
    await tester.tap(find.byTooltip('Прочитать все'));
    await settle(tester);
    final rows = (await tester.runAsync(() => f.db.select(f.db.notifications).get()))!;
    expect(rows.firstWhere((n) => n.kind == NotificationKind.lowStock).isRead, isFalse);
    expect(rows.firstWhere((n) => n.kind == NotificationKind.system).isRead, isTrue);
    await unmount(tester);
    await tester.runAsync(f.db.close);
  });

  testWidgets('manager sees every notification', (tester) async {
    final (f, _, manager) = (await tester.runAsync(_seed))!;
    await pumpScreen(tester, f.db, manager, const NotificationsScreen());
    for (final t in _titles.values) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    expect(find.text('Непрочитанных: ${_titles.length}'), findsOneWidget);
    await unmount(tester);
    await tester.runAsync(f.db.close);
  });
}
