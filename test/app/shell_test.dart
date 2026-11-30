// Till menu (POS-37): the «Меню» button and Ctrl+K on /pos, Esc, the
// permission-filtered navigation entries and the lock.
import 'package:dreampos/app/nav.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/domain/services/auth_service.dart';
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
        if (n.path == '/pos') continue;
        final entry = find.byKey(Key('pos-menu-nav${n.path.replaceAll('/', '-')}'), skipOffstage: false);
        expect(entry, session.can(n.perm) ? findsOneWidget : findsNothing, reason: n.path);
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
}
