import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/posting/session_snapshots.dart';
import '../l10n/l10n.dart';
import 'db/database.dart';
import 'money.dart';
import 'permissions.dart';
import 'db/sync_tables.dart' show deviceCodeSettingKey;

/// Overridden in main() with the real database (and in tests with memory).
final databaseProvider = Provider<AppDatabase>((ref) => throw UnimplementedError());

// Module service and sync providers live in lib/modules/<m>/application/providers.dart (SA §2.4 RP‑2).

/// All settings as a live map.
final settingsProvider = StreamProvider<Map<String, String>>((ref) {
  return ref.watch(databaseProvider).watchSettings().map((s) {
    Money.currency = CurrencyConfig.fromSettings(s);
    return s;
  });
});

/// Read a single setting with a default, e.g. `ref.watch(settingProvider('store_name'))`.
final settingProvider = Provider.family<String?, String>(
    (ref, key) => ref.watch(settingsProvider).value?[key]);

// ------------------------------------------------------------------ language

/// UI language code (`ru`/`uz`/`ky`/`en`): a device preference stored in
/// SharedPreferences `ui_locale`, default ru. Keeps [L.current] in sync.
/// main() passes the saved value (no flash); otherwise it is loaded async.
class UiLocaleNotifier extends Notifier<String> {
  UiLocaleNotifier([this.initial]);
  final String? initial;
  static const prefsKey = 'ui_locale';

  @override
  String build() {
    final code = L.normalize(initial);
    L.setCurrent(code);
    if (initial == null) _load();
    return code;
  }

  Future<void> _load() async {
    try {
      final saved = (await SharedPreferences.getInstance()).getString(prefsKey);
      if (saved != null && ref.mounted && L.normalize(saved) != state) {
        L.setCurrent(saved);
        state = L.normalize(saved);
      }
    } catch (_) {/* no prefs (tests): keep ru */}
  }

  Future<void> set(String code) async {
    final c = L.normalize(code);
    L.setCurrent(c);
    state = c;
    try {
      await (await SharedPreferences.getInstance()).setString(prefsKey, c);
    } catch (_) {}
  }
}

final uiLocaleProvider = NotifierProvider<UiLocaleNotifier, String>(UiLocaleNotifier.new);

/// Language of printed customer documents: store setting `receipt_locale` (default ru).
/// Keeps [L.receipt] in sync.
final receiptLocaleProvider = Provider<String>((ref) {
  final c = L.normalize(ref.watch(settingProvider('receipt_locale')));
  L.setReceipt(c);
  return c;
});

// ------------------------------------------------------------------ session

/// The signed-in user with the 1.x role and the manual discount limit read
/// at sign-in (E5 G2a: from `user_roles` / `user_permission_overrides`; by
/// default the values AuthService and the staff service noted last,
/// [UserProfiles]).
class Session {
  Session(this.user, {Role? role, double? maxDiscountPercent})
      : role = role ?? UserProfiles.of(user.id)?.role ?? Role.cashier,
        maxDiscountPercent = maxDiscountPercent ?? UserProfiles.of(user.id)?.maxDiscountPercent ?? 0;
  final User user;
  final Role role;

  /// `pos.discount.manual.max_pct` of the user (100 = no limit).
  final double maxDiscountPercent;
  bool can(Perm p) => role.can(p);
}

class SessionNotifier extends Notifier<Session?> {
  @override
  Session? build() => null;

  void login(User u) {
    final prev = state;
    if (prev != null) SessionSnapshots.signOut(prev.user.id);
    final session = Session(u);
    SessionSnapshots.signIn(u.id, session.role.name);
    state = session;
  }

  void logout() {
    final prev = state;
    if (prev != null) SessionSnapshots.signOut(prev.user.id);
    state = null;
  }
}

final sessionProvider = NotifierProvider<SessionNotifier, Session?>(SessionNotifier.new);

/// Bridges session changes to go_router's refreshListenable.
class RouterRefresh extends ChangeNotifier {
  void ping() => notifyListeners();
}

final routerRefreshProvider = Provider((ref) {
  final r = RouterRefresh();
  ref.listen(sessionProvider, (_, _) => r.ping());
  ref.listen(setupDoneProvider, (_, _) => r.ping());
  return r;
});

final setupDoneProvider = FutureProvider<bool>((ref) async {
  final db = ref.watch(databaseProvider);
  final done = await db.getSetting('setup_done');
  return done == '1';
});

/// This register's device code (`A`, `B`…; null while sync is off).
final deviceCodeProvider = StreamProvider<String?>((ref) {
  return ref.watch(databaseProvider).watchSettings().map((s) {
    final v = s[deviceCodeSettingKey]?.trim();
    return v == null || v.isEmpty ? null : v;
  }).distinct();
});

/// Open shifts this database kept as its own after its code changed
/// ([AppDatabase.ownShiftsSettingKey]).
final ownShiftsProvider = StreamProvider<Set<String>>((ref) {
  return ref
      .watch(databaseProvider)
      .watchSettings()
      .map((s) => s[AppDatabase.ownShiftsSettingKey] ?? '')
      .distinct()
      .map(AppDatabase.parseOwnShifts);
});

/// Live current open shift of THIS register: the latest open shift; with
/// sync on, the latest open shift with this register's code (other
/// registers' shifts are synced here too, D-025) or one this database kept
/// as its own when its code changed (same rule as ShiftService.currentShift).
final currentShiftProvider = StreamProvider<Shift?>((ref) async* {
  final db = ref.watch(databaseProvider);
  final code = await ref.watch(deviceCodeProvider.future);
  final own = await ref.watch(ownShiftsProvider.future);
  yield* db.currentShiftQuery(code, own).watchSingleOrNull();
});

// The unread badge counts only notifications the user may see (SYS-06,
// UR §12.6): unreadNotificationsProvider in
// lib/modules/m18_notify/application/notification_access.dart.
