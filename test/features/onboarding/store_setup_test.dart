// First-run setup is atomic (owner, settings, demo data, setup_done in one
// transaction) and the demo staff never collide with the owner's PIN: the
// wizard with «Заполнить демо-данными» and owner PIN 1357 / 2468 used to
// create an owner, fail on the demo cashier, and add another owner on every
// retry.
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/money.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/domain/errors.dart';
import 'package:dreampos/modules/m02_onboarding/data/demo_seed.dart';
import 'package:dreampos/modules/m02_onboarding/application/store_setup.dart';
import 'package:dreampos/modules/m03_access/domain/auth_service.dart';
import 'package:dreampos/modules/m03_access/domain/pin.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';

class _FailingSeeder extends DemoSeeder {
  _FailingSeeder(super.db);
  @override
  Future<void> seed({required String ownerId}) async {
    await super.seed(ownerId: ownerId); // everything written, then a failure
    throw StateError('disk full');
  }
}

const _uzs = CurrencyConfig();
const _usd = CurrencyConfig(code: 'USD', symbol: r'$', decimals: 2, symbolBefore: true);

void main() {
  late AppDatabase db;
  setUp(() => db = memoryDb());
  tearDown(() => db.close());

  Future<User> setup({String pin = '1357', bool demo = true, DemoSeeder? seeder, CurrencyConfig currency = _uzs}) =>
      createLocalStore(db,
          ownerName: ' Эстер ',
          pin: pin,
          settings: const {'store_name': 'Магазин', 'currency_code': 'UZS'},
          currency: currency,
          demo: demo,
          seeder: seeder);

  Future<List<User>> users() => db.select(db.users).get();
  Future<String?> setting(String key) async =>
      (await (db.select(db.settings)..where((s) => s.key.equals(key))).getSingleOrNull())?.value;

  for (final pin in ['1357', '2468']) {
    test('demo data with owner PIN $pin: one owner, demo staff get other PINs, setup done', () async {
      final owner = await setup(pin: pin);
      final all = await users();
      expect(all.where((u) => u.role == Role.owner.name).map((u) => u.id), [owner.id]);
      expect(owner.name, 'Эстер');
      final staff = all.where((u) => u.role != Role.owner.name).toList();
      expect(staff.map((u) => u.role).toSet(), {Role.cashier.name, Role.manager.name});
      for (final u in staff) {
        expect(PinHasher.verify(pin, u.pinSalt, u.pinHash), isFalse, reason: '${u.name} has the owner PIN');
      }
      // every active employee has a distinct PIN
      final pins = [
        for (final u in all) DemoSeeder.staffPins.followedBy([pin]).firstWhere((p) => PinHasher.verify(p, u.pinSalt, u.pinHash)),
      ];
      expect(pins.toSet(), hasLength(3));
      expect(await setting('setup_done'), '1');
      expect(await setting('store_name'), 'Магазин');
      expect(await db.select(db.categories).get(), hasLength(6));
    });
  }

  test('with another owner PIN the demo staff keep 1357 and 2468', () async {
    await setup(pin: '2580');
    final staff = (await users()).where((u) => u.role != Role.owner.name).toList();
    final cashier = staff.singleWhere((u) => u.role == Role.cashier.name);
    final manager = staff.singleWhere((u) => u.role == Role.manager.name);
    expect(PinHasher.verify('1357', cashier.pinSalt, cashier.pinHash), isTrue);
    expect(PinHasher.verify('2468', manager.pinSalt, manager.pinHash), isTrue);
  });

  test('a failure mid-way leaves nothing behind; the retry gives one owner and one catalog', () async {
    final before = Money.currency;
    await expectLater(setup(seeder: _FailingSeeder(db)), throwsStateError);
    expect(await users(), isEmpty);
    expect(await db.select(db.categories).get(), isEmpty);
    expect(await db.select(db.products).get(), isEmpty);
    expect(await setting('setup_done'), isNull);
    expect(await setting('store_name'), isNull);
    expect(Money.currency, same(before), reason: 'the currency is set by the wizard after the commit');

    await setup();
    expect((await users()).where((u) => u.role == Role.owner.name), hasLength(1));
    expect(await db.select(db.categories).get(), hasLength(6));
    expect(await setting('setup_done'), '1');
  });

  test('a taken PIN fails without writing anything', () async {
    // e.g. an employee restored from a backup already has this PIN
    await AuthService(db).createUser(name: 'Кассир', role: Role.cashier, pin: '4826');
    await expectLater(setup(pin: '4826'), throwsA(isA<BusinessException>()));
    expect(await users(), hasLength(1));
    expect(await setting('setup_done'), isNull);
  });

  test('an owner left by an interrupted setup of an older version is reused, not duplicated', () async {
    final old = await AuthService(db).createUser(name: 'Эстер', role: Role.owner, pin: '1357');
    final owner = await setup(pin: '1357', demo: false);
    expect(owner.id, old.id);
    expect(await users(), hasLength(1));
    expect(await setting('setup_done'), '1');
  });

  test('demo prices use the currency chosen in the wizard, not the global one', () async {
    final before = Money.currency;
    await setup(currency: _usd, pin: '2580');
    final water = (await db.select(db.products).get()).firstWhere((p) => p.name.startsWith('Вода'));
    expect(water.price, 5000 * _usd.factor);
    expect(Money.currency, same(before));
  });
}
