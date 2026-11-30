// Composition root (lib/app/bootstrap.dart): the steps main() ran before E3,
// in the same order, with the platform pieces injected.
import 'package:dreampos/app/bootstrap.dart';
import 'package:dreampos/core/money.dart';
import 'package:dreampos/core/providers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers.dart';

void main() {
  late CurrencyConfig saved;
  setUp(() => saved = Money.currency);
  tearDown(() => Money.currency = saved);

  test('restore before the database opens, currency and UI language loaded', () async {
    final steps = <String>[];
    final db = memoryDb();
    addTearDown(db.close);
    await db.setSetting('currency_code', 'TJS');
    await db.setSetting('currency_symbol', 'сом.');
    await db.setSetting('currency_decimals', '2');
    SharedPreferences.setMockInitialValues({UiLocaleNotifier.prefsKey: 'uz'});

    final boot = await bootstrap(
      applyRestore: () async {
        steps.add('restore');
        return true;
      },
      openDb: () {
        steps.add('open');
        return db;
      },
    );

    expect(steps, ['restore', 'open']);
    expect(boot.db, same(db));
    expect(boot.restored, isTrue);
    expect(boot.uiLocale, 'uz');
    expect(boot.overrides, hasLength(2));
    expect(Money.currency.code, 'TJS');
    expect(Money.currency.decimals, 2);
    final audit = await db.select(db.auditLog).get();
    expect(audit.map((a) => a.action), contains('backup.restore_applied'));
  });

  test('no restore, no saved language → ru, nothing audited', () async {
    final db = memoryDb();
    addTearDown(db.close);
    SharedPreferences.setMockInitialValues({});
    final boot = await bootstrap(applyRestore: () async => false, openDb: () => db);
    expect(boot.restored, isFalse);
    expect(boot.uiLocale, 'ru');
    expect(Money.currency.code, 'UZS');
    final audit = await db.select(db.auditLog).get();
    expect(audit.map((a) => a.action), isNot(contains('backup.restore_applied')));
  });

  test('a failing preferences store falls back to ru', () async {
    final db = memoryDb();
    addTearDown(db.close);
    final boot = await bootstrap(
      applyRestore: () async => false,
      openDb: () => db,
      prefs: () => Future.error(StateError('no prefs')),
    );
    expect(boot.uiLocale, 'ru');
  });
}
