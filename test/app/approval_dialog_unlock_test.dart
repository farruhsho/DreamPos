// POS-13 (ROADMAP §7.1 row 14): an approver whose PIN lock runs out while
// the dialog is open turns tappable again without any other rebuild (Э0
// review: the tile stayed locked until something else rebuilt the dialog).
import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:dreampos/app/approval_dialog.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/core/registries/effect_kinds.g.dart' show DocTypes;
import 'package:dreampos/core/registries/permission_catalog.g.dart';
import 'package:dreampos/modules/m01_tenancy/domain/settings_logic.dart' show SettingKeys;
import 'package:dreampos/modules/m03_access/domain/access_rules.dart';
import 'package:dreampos/modules/m03_access/domain/auth_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers.dart';
import '../support/approval_pin.dart';

class _Session extends SessionNotifier {
  _Session(this.first);
  final User first;
  @override
  Session? build() => Session(first);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('a lock that runs out while POS-13 is open: the approver tile becomes tappable', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = memoryDb();
    // 8 s of real time: long enough that a loaded machine still shows the
    // lock after the dialog settles (2 s was flaky under load)
    final lockUntil = DateTime.now().add(const Duration(seconds: 8));
    final (cashier, manager) = (await tester.runAsync(() async {
      final auth = AuthService(db);
      final c = await auth.createUser(name: 'Кассир', role: Role.cashier, pin: '1357');
      final m = await auth.createUser(name: 'Менеджер', role: Role.manager, pin: '2468');
      await (db.update(db.users)..where((u) => u.id.equals(m.id)))
          .write(UsersCompanion(lockedUntil: Value(lockUntil)));
      await db.setSetting(SettingKeys.loginPinOnly, '0');
      return (c, m);
    }))!;
    final container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      sessionProvider.overrideWith(() => _Session(cashier)),
    ]);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: container, child: const MaterialApp(home: Scaffold(body: SizedBox.expand()))));
    unawaited(showApprovalDialog(tester.element(find.byType(Scaffold)), bases: const [
      ApprovalBasis(PermKeys.posDiscountManual, docType: DocTypes.sales, values: {'max_pct': 8, 'manual_amount': 800}),
    ]));
    await settleAsync(tester);

    final tile = find.byKey(Key('approver-${manager.id}'));
    expect(tile, findsOneWidget);
    expect(find.descendant(of: tile, matching: find.textContaining('Заблокирован до')), findsOneWidget);
    expect(find.text('PIN — Менеджер'), findsNothing);

    // the lock runs out (real time), then only the dialog's own timer fires
    final left = lockUntil.difference(DateTime.now()) + const Duration(milliseconds: 200);
    if (!left.isNegative) await tester.runAsync(() => Future<void>.delayed(left));
    await tester.pump(const Duration(seconds: 9)); // the dialog timer: lock length + slack
    expect(find.descendant(of: tile, matching: find.textContaining('Заблокирован до')), findsNothing);
    await tester.tap(tile);
    await tester.pump();
    expect(find.text('PIN — Менеджер'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(() => db.close().timeout(const Duration(seconds: 5), onTimeout: () {}));
  });
}
