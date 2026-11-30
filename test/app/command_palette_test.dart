// Command palette SCR-SYS-04 (Ctrl+K off the till), keyboard help SCR-SYS-13
// (Ctrl+/) and the «Нужно право «…»» reason of ПР‑211.
import 'package:dreampos/app/command_palette.dart';
import 'package:dreampos/app/nav.dart';
import 'package:dreampos/app/router.dart';
import 'package:dreampos/app/routes.dart';
import 'package:dreampos/core/db/database.dart' show User;
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/features/catalog/product_editor.dart';
import 'package:dreampos/features/marketing/promotion_editor.dart';
import 'package:dreampos/l10n/l10n.dart';
import 'package:dreampos/modules/m03_access/domain/auth_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../ux/harness.dart';

Future<void> _ctrl(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
}

final _palette = find.byKey(const Key('cmd-palette-search'));
final _tillMenu = find.byKey(const Key('pos-menu-search'));
final _keyHelp = find.byKey(const Key('key-help'));

String _path(UxHarness h) => h.container.read(routerProvider).routerDelegate.currentConfiguration.uri.path;

Future<void> _loginAs(UxHarness h, WidgetTester tester, Role role) async {
  final user = (await tester.runAsync(
    () => AuthService(h.db).createUser(name: 'Test ${role.name}', role: role, pin: '9713'),
  ))!;
  h.container.read(sessionProvider.notifier).login(user);
  await h.settle();
}

void main() {
  group('paletteScore', () {
    test('prefix beats word start beats substring beats letters in order', () {
      final prefix = paletteScore('тов', 'Товары')!;
      final word = paletteScore('тов', 'Новый товар')!;
      final sub = paletteScore('вар', 'Товары')!;
      final letters = paletteScore('твр', 'Товары')!;
      expect(prefix, greaterThan(word));
      expect(word, greaterThan(sub));
      expect(sub, greaterThan(letters));
      expect(paletteScore('xyz', 'Товары'), isNull);
    });

    test('ignores case, ё/е and the keyboard layout', () {
      expect(paletteScore('ОТЧЁТ', 'Отчёты'), isNotNull);
      expect(paletteScore('отчет', 'Отчёты'), isNotNull);
      expect(paletteScore('njdfhs', 'Товары'), isNotNull, reason: '«товары» typed in the en layout');
      expect(paletteScore('ыуе', 'Settings'), isNotNull, reason: '«set» typed in the ru layout');
    });
  });

  testWidgets('Ctrl+K opens the palette in the back office, not the till menu; Esc closes it', (tester) async {
    final h = await UxHarness.start(tester);
    await h.go('/dashboard');
    await _ctrl(tester, LogicalKeyboardKey.keyK);
    await h.settle();
    expect(_palette, findsOneWidget);
    expect(_tillMenu, findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await h.settle();
    expect(_palette, findsNothing);

    // The till keeps its own menu on Ctrl+K.
    await h.go('/pos');
    await _ctrl(tester, LogicalKeyboardKey.keyK);
    await h.settle();
    expect(_tillMenu, findsOneWidget);
    expect(_palette, findsNothing);
    await h.finish();
  });

  testWidgets('the top bar search opens the palette', (tester) async {
    final h = await UxHarness.start(tester);
    await h.go('/products');
    await tester.tap(find.byKey(const Key('shell-search')));
    await h.settle();
    expect(_palette, findsOneWidget);
    await h.finish();
  });

  for (final role in [Role.owner, Role.cashier, Role.storekeeper]) {
    testWidgets('entries follow the permissions (${role.name})', (tester) async {
      final h = await UxHarness.start(tester);
      if (role != Role.owner) await _loginAs(h, tester, role);
      await h.go('/notifications'); // open to every role
      await _ctrl(tester, LogicalKeyboardKey.keyK);
      await h.settle();
      expect(_palette, findsOneWidget);
      final s = h.container.read(sessionProvider)!;
      Finder entry(String id) => find.byKey(Key('cmd-palette-$id'), skipOffstage: false);
      for (final n in navItems) {
        if (n.id == 'pos') continue;
        expect(entry('nav-${n.id}'), n.allows(s) ? findsOneWidget : findsNothing, reason: n.path);
      }
      expect(entry('open-pos'), s.can(Perm.sell) ? findsOneWidget : findsNothing);
      expect(entry('new-product'), s.can(Perm.editProducts) ? findsOneWidget : findsNothing);
      expect(entry('new-customer'), s.can(Perm.editCustomers) ? findsOneWidget : findsNothing);
      expect(entry('new-promotion'), s.can(Perm.managePromotions) ? findsOneWidget : findsNothing);
      expect(entry('keys'), findsOneWidget);
      expect(entry('lock'), findsOneWidget);
      await h.finish();
    });
  }

  testWidgets('typing filters, Enter navigates; arrows move; recents come first', (tester) async {
    final h = await UxHarness.start(tester);
    final l = L.current;
    await h.go('/dashboard');

    await _ctrl(tester, LogicalKeyboardKey.keyK);
    await h.settle();
    await tester.enterText(_palette, l.navProducts.toLowerCase());
    await h.settle();
    expect(find.byKey(const Key('cmd-palette-nav-products')), findsOneWidget);
    expect(find.byKey(const Key('cmd-palette-nav-staff')), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await h.settle();
    expect(_palette, findsNothing);
    expect(_path(h), AppRoutes.catalogProducts);

    // Nothing matches: the empty state, Enter does nothing.
    await _ctrl(tester, LogicalKeyboardKey.keyK);
    await h.settle();
    await tester.enterText(_palette, 'qqqzzz');
    await h.settle();
    expect(find.byKey(const Key('cmd-palette-empty')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await h.settle();
    expect(_palette, findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await h.settle();

    // Empty query: «Недавние» lists the last choice first; ↓ then Enter
    // opens the second row.
    await _ctrl(tester, LogicalKeyboardKey.keyK);
    await h.settle();
    expect(find.text(l.appPaletteRecent), findsOneWidget);
    final first = tester.getTopLeft(find.byKey(const Key('cmd-palette-nav-products')).first);
    final dash = tester.getTopLeft(find.byKey(const Key('cmd-palette-nav-dashboard')));
    expect(first.dy, lessThan(dash.dy), reason: 'recent «Товары» above the sections');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await h.settle();
    expect(_path(h), AppRoutes.dashboard, reason: 'row 2 = «Обзор», the first section');

    // «>» shows actions only.
    await _ctrl(tester, LogicalKeyboardKey.keyK);
    await h.settle();
    await tester.enterText(_palette, '>');
    await h.settle();
    expect(find.byKey(const Key('cmd-palette-nav-dashboard')), findsNothing);
    expect(find.byKey(const Key('cmd-palette-lock')), findsOneWidget);
    await h.finish();
  });

  testWidgets('«Новый товар» opens the products screen and its editor', (tester) async {
    final h = await UxHarness.start(tester);
    await h.go('/dashboard');
    await _ctrl(tester, LogicalKeyboardKey.keyK);
    await h.settle();
    final item = find.byKey(const Key('cmd-palette-new-product'));
    await tester.ensureVisible(item);
    await h.settle();
    await tester.tap(item);
    await h.settle(10);
    expect(_path(h), AppRoutes.catalogProducts);
    expect(find.byType(ProductEditor), findsOneWidget);
    await h.finish();
  });

  testWidgets('«Новая акция» from another marketing tab switches to promotions and opens the editor', (tester) async {
    final h = await UxHarness.start(tester);
    await h.go(AppRoutes.promotions);
    await tester.tap(find.text(L.current.mktTabGiftCards));
    await h.settle();
    expect(find.byType(PromotionEditor), findsNothing);
    await _ctrl(tester, LogicalKeyboardKey.keyK);
    await h.settle();
    final item = find.byKey(const Key('cmd-palette-new-promotion'));
    await tester.ensureVisible(item);
    await h.settle();
    await tester.tap(item);
    await h.settle(10);
    expect(_path(h), AppRoutes.promotions);
    expect(find.byType(PromotionEditor), findsOneWidget);
    await h.finish();
  });

  testWidgets('Ctrl+/ opens the keyboard help in the back office and on the till', (tester) async {
    final h = await UxHarness.start(tester);
    final l = L.current;
    await h.go('/products');
    await _ctrl(tester, LogicalKeyboardKey.slash);
    await h.settle();
    expect(_keyHelp, findsOneWidget);
    expect(find.text(l.appKeysListSearch), findsOneWidget, reason: 'back office keys first');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await h.settle();
    expect(_keyHelp, findsNothing);

    await h.go('/pos');
    await _ctrl(tester, LogicalKeyboardKey.slash);
    await h.settle();
    expect(_keyHelp, findsOneWidget);
    expect(find.text(l.appKeysSearchScan), findsOneWidget, reason: 'till keys first');
    await tester.tap(find.text(l.appKeysModeBackOffice));
    await h.settle();
    expect(find.text(l.appKeysListSearch), findsOneWidget);
    await tester.tap(find.byKey(const Key('key-help-close')));
    await h.settle();
    expect(_keyHelp, findsNothing);
    await h.finish();
  });

  test('routeDeniedReason names the missing permission (ПР‑211)', () {
    final l = L.current;
    final cashier = Session(_user(Role.cashier));
    expect(routeDeniedReason(l, cashier, AppRoutes.analytics), l.appNeedPermission(l.staffPermViewReports));
    expect(routeDeniedReason(l, cashier, '/reports'), l.appNeedPermission(l.staffPermViewReports), reason: 'pre-E3 path');
    expect(routeDeniedReason(l, cashier, AppRoutes.salesReceipts), isNull);
    expect(routeDeniedReason(l, Session(_user(Role.owner)), AppRoutes.staff), isNull);
  });
}

User _user(Role role) => User(
      id: 'u-${role.name}',
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
      name: role.name,
      role: role.name,
      pinHash: '',
      pinSalt: '',
      isActive: true,
      maxDiscountPercent: 0,
      salesPlan: 0,
      commissionPercent: 0,
      failedPinAttempts: 0,
    );
