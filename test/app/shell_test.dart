// Till menu (POS-37): the «Меню» button and Ctrl+K on /pos, Esc, the
// permission-filtered navigation entries and the lock.
import 'package:dreampos/app/nav.dart';
import 'package:dreampos/app/routes.dart';
import 'package:dreampos/core/hardware/camera/camera_scan.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/modules/m03_access/domain/auth_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../ux/harness.dart';

Future<void> _ctrlK(WidgetTester tester) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
}

final _menu = find.byKey(const Key('pos-menu-search'));

void main() {
  testWidgets('Ctrl+K opens the till menu on /pos only; Esc closes it', (tester) async {
    final h = await UxHarness.start(tester);
    await h.go('/pos');
    expect(find.byKey(const Key('pos-menu')), findsOneWidget);

    await _ctrlK(tester);
    await h.settle();
    expect(_menu, findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await h.settle();
    expect(_menu, findsNothing);

    await h.go('/sales');
    expect(find.byKey(const Key('pos-menu')), findsNothing);
    await _ctrlK(tester);
    await h.settle();
    expect(_menu, findsNothing, reason: 'Ctrl+K is bound on /pos only');
    await h.finish();
  });

  testWidgets('the Menu button shows at desktop and tablet widths', (tester) async {
    final h = await UxHarness.start(tester);
    await h.go('/pos');
    expect(find.byKey(const Key('pos-menu')), findsOneWidget);
    h.setSize('tablet');
    await h.settle();
    expect(find.byKey(const Key('pos-menu')), findsOneWidget);
    await tester.tap(find.byKey(const Key('pos-menu')));
    await h.settle();
    expect(_menu, findsOneWidget);
    await h.finish();
  });

  for (final role in [Role.owner, Role.cashier]) {
    testWidgets('navigation entries follow the permissions (${role.name})', (tester) async {
      final h = await UxHarness.start(tester);
      if (role != Role.owner) {
        final user = (await tester.runAsync(
          () => AuthService(h.db).createUser(name: 'Test ${role.name}', role: role, pin: '9713'),
        ))!;
        h.container.read(sessionProvider.notifier).login(user);
        await h.settle();
      }
      await h.go('/pos');
      await tester.tap(find.byKey(const Key('pos-menu')));
      await h.settle();
      final session = h.container.read(sessionProvider)!;
      for (final n in navItems) {
        if (n.id == 'pos') continue;
        final entry = find.byKey(Key('pos-menu-nav-${n.id}'), skipOffstage: false);
        expect(entry, n.allows(session) ? findsOneWidget : findsNothing, reason: n.path);
      }
      // Perm.sell is required for /pos itself, so the gift card entry is
      // always enabled here (its disabled state cannot be reached on /pos).
      final gift = find.descendant(
        of: find.byKey(const Key('pos-menu-gift'), skipOffstage: false),
        matching: find.byType(InkWell),
        skipOffstage: false,
      );
      expect(tester.widget<InkWell>(gift).onTap, isNotNull);
      await h.finish();
    });
  }

  testWidgets('the lock entry logs out', (tester) async {
    final h = await UxHarness.start(tester);
    await h.go('/pos');
    await tester.tap(find.byKey(const Key('pos-menu')));
    await h.settle();
    final lock = find.byKey(const Key('pos-menu-lock'), skipOffstage: false);
    await tester.ensureVisible(lock);
    await h.settle();
    await tester.tap(lock);
    await h.settle();
    expect(h.container.read(sessionProvider), isNull);
    await h.finish();
  });

  testWidgets('phone back office: «Сканировать товар» only with a camera, opens the lookup', (tester) async {
    final h = await UxHarness.start(tester, size: 'phone');
    await h.go(AppRoutes.stockBalances);
    expect(find.byKey(const ValueKey('phone-scan')), findsNothing, reason: 'no camera on this platform');
    expect(find.byKey(const ValueKey('hub-receipt')), findsOneWidget, reason: 'phone: stock tiles');
    await h.finish();

    final h2 = await UxHarness.start(tester, size: 'phone', overrides: [
      cameraScanSupportProvider.overrideWithValue(true),
      cameraScannerProvider.overrideWithValue(const _NoCodeScanner()),
    ]);
    await h2.go(AppRoutes.stockBalances);
    expect(find.byKey(const ValueKey('phone-scan')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(const ValueKey('phone-scan')));
    await h2.settle();
    expect(find.text('Поиск товара'), findsWidgets);
    expect(tester.takeException(), isNull);
    await h2.finish();
  });
}

/// Camera scanner that is closed without a code.
class _NoCodeScanner extends CameraScanner {
  const _NoCodeScanner();
  @override
  Future<String?> scanOne(BuildContext context, {String? title}) async => null;
  @override
  Future<void> scanMany(BuildContext context, {required ScanHandler onCode, String? title}) async {}
}
