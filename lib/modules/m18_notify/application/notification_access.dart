// SYS-06 /notifications by rights (UR §12.6, CANON §22 #14): v7 notifications
// have no recipient column, so the list, its filter chips and the bell badge
// show only the kinds whose receiver permission the signed-in user holds.
// The route itself stays open to everyone (`self.notifications`).
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/database.dart';
import '../../../core/providers.dart';
import '../../../core/registries/permission_catalog.g.dart';
import '../../m03_access/domain/permission_guard.dart';
import 'notification_engine.dart' show NotificationKind;

/// Receiver permission of a notification [kind] (UR §12.6); null = every
/// signed-in user (system, task and unknown kinds).
///
/// Stock and debt notices go to those who act on them: `stock.movements.view`
/// (the UR §12.6 receiver of stock notices, held with v7 `stockOps`, which
/// the target screen /app/stock/balances requires) and `debts.manage` (v7
/// `manageDebts`). `stock.view` / `debts.view` would not filter anything on
/// v7: every cashier holds them through `viewProducts` / `viewCustomers`
/// (UR §10.2 adapter). Owner question OQ-E0-21.
String? notificationPermission(String kind) => switch (kind) {
      NotificationKind.lowStock || NotificationKind.outOfStock => PermKeys.stockMovementsView,
      NotificationKind.debtDue => PermKeys.debtsManage,
      NotificationKind.birthday => PermKeys.customersView,
      NotificationKind.shift => PermKeys.shiftViewAll,
      // «N товаров без себестоимости»: those who see the cost and fix the
      // cards (owner, admin, manager, storekeeper; not the cashier).
      NotificationKind.catalogGap => PermKeys.catalogCostView,
      _ => null,
    };

/// Whether a user holding [keys] receives notifications of [kind].
bool canSeeNotification(String kind, Set<String> keys) {
  final key = notificationPermission(kind);
  return key == null || keys.contains(key);
}

/// Permission keys of [session]'s role (the session snapshot the UI gates
/// with); empty when nobody is signed in.
Set<String> sessionPermissionKeys(Session? session, AppDatabase db) => session == null
    ? const {}
    : PermissionGuard.forDb(db).resolver.keysOfRole(session.user.role);

/// Unread notifications by kind. Not tied to the session: the visible count
/// is [visibleUnreadCount] in the widget (a provider that depended on the
/// session was rebuilt mid-frame on sign-in/out).
final unreadNotificationsByKindProvider = StreamProvider<Map<String, int>>((ref) {
  final db = ref.watch(databaseProvider);
  final kind = db.notifications.kind;
  final c = db.notifications.id.count();
  final q = db.selectOnly(db.notifications)
    ..addColumns([kind, c])
    ..where(db.notifications.isRead.equals(false) & db.notifications.deletedAt.isNull())
    ..groupBy([kind]);
  return q.watch().map((rows) => {for (final r in rows) r.read(kind) ?? '': r.read(c) ?? 0});
});

/// Unread notifications a user holding [keys] may see (bell badge, POS menu).
int visibleUnreadCount(Map<String, int>? byKind, Set<String> keys) =>
    (byKind ?? const {}).entries.fold(0, (s, e) => canSeeNotification(e.key, keys) ? s + e.value : s);
