// CRM-07 hints (stage Э0):
// - CANON §22 #5: what a debt limit of 0 means follows debt_requires_limit
//   (no behaviour change; the hint used to say «запрещена» for every shop);
// - CANON §22 #9: the personal discount field shows the editor's limit.
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/core/theme.dart';
import 'package:dreampos/features/customers/customer_editor.dart';
import 'package:dreampos/features/customers/customers_screen.dart';
import 'package:dreampos/modules/m01_tenancy/domain/settings_logic.dart' show SettingKeys;
import 'package:dreampos/modules/m03_access/domain/auth_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';
import '../../support/dd_finders.dart';

class _LoggedIn extends SessionNotifier {
  _LoggedIn(this.user);
  final User user;
  @override
  Session? build() => Session(user);
}

void main() {
  late Fixture f;

  setUp(() async => f = await Fixture.create());

  Future<void> pump(WidgetTester tester, Widget home, User user) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(f.db),
        sessionProvider.overrideWith(() => _LoggedIn(user)),
      ],
      child: MaterialApp(theme: buildTheme(Brightness.light), home: Scaffold(body: home)),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> dispose(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 100));
    await f.db.close();
  }

  testWidgets('debt limit hint: default setting — 0 means no limit', (tester) async {
    await pump(tester, const SingleChildScrollView(child: CustomerEditor()), f.owner);
    expect(find.text('0 — без ограничения суммы долга'), findsOneWidget);
    expect(find.text('0 — продажа в долг запрещена'), findsNothing);
    // The owner has no limit hint, only the promotions note.
    expect(find.text('Не суммируется с акциями: берётся лучшая'), findsOneWidget);
    await dispose(tester);
  });

  testWidgets('debt limit hint: debt_requires_limit=1 — 0 means no credit', (tester) async {
    await tester.runAsync(() => f.db.setSetting(SettingKeys.debtRequiresLimit, '1'));
    await pump(tester, const SingleChildScrollView(child: CustomerEditor()), f.owner);
    expect(find.text('0 — продажа в долг запрещена'), findsOneWidget);
    expect(find.text('0 — без ограничения суммы долга'), findsNothing);
    await dispose(tester);
  });

  testWidgets('customer card: a 0 limit reads «без лимита» or «кредит не открыт»', (tester) async {
    await tester.runAsync(() => f.customer('Анна Петрова'));
    await pump(tester, const CustomersScreen(), f.owner);
    await tester.tap(find.text('Анна Петрова'));
    await tester.pumpAndSettle();
    expect(find.text('без лимита'), findsOneWidget);
    await tester.runAsync(() => f.db.setSetting(SettingKeys.debtRequiresLimit, '1'));
    await tester.pumpAndSettle();
    expect(find.text('кредит не открыт'), findsOneWidget);
    await dispose(tester);
  });

  testWidgets('discount field shows the editor limit and refuses more', (tester) async {
    final manager = (await tester.runAsync(() =>
        AuthService(f.db).createUser(name: 'Manager', role: Role.manager, pin: '2468', maxDiscountPercent: 10)))!;
    await pump(tester, const SingleChildScrollView(child: CustomerEditor()), manager);
    expect(find.text('Не больше 10 %. Не суммируется с акциями: берётся лучшая'), findsOneWidget);
    await tester.enterText(ddField('Имя *'), 'Виктор');
    await tester.enterText(ddField('Персональная скидка'), '15');
    await tester.tap(find.text('Создать'));
    await tester.pumpAndSettle();
    expect(find.text('Скидка больше вашего лимита (10 %)'), findsOneWidget);
    expect(await tester.runAsync(() => f.db.select(f.db.customers).get()), isEmpty);
    await dispose(tester);
  });
}
