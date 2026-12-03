// First-run setup is atomic (owner, settings, organization rows, demo data,
// setup_done in one transaction) and the demo staff never collide with the
// owner's PIN. Before the fix, the wizard with «Заполнить демо-данными» and
// owner PIN 1357 / 2468 created an owner, failed on the demo cashier, and added
// another owner on every retry.
// Ported from release/1.0 (5fcfba1) to schema v8: the role and the PIN verifier
// live in the access tables (E5 G2a), the price in the price register (E5 G3).
import 'package:drift/drift.dart' show Value;
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/money.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/domain/errors.dart';
import 'package:dreampos/modules/m02_onboarding/data/demo_seed.dart';
import 'package:dreampos/modules/m02_onboarding/application/store_setup.dart';
import 'package:dreampos/modules/m03_access/domain/auth_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';
import '../../support/catalog_builders.dart';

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
  late AuthService auth;
  late int categoriesBefore;
  late String? storeNameBefore;
  setUp(() async {
    db = memoryDb();
    auth = AuthService(db);
    categoriesBefore = (await db.select(db.categories).get()).length;
    storeNameBefore = await db.getSetting('store_name');
  });
  tearDown(() => db.close());

  Future<User> setup({String pin = '1357', bool demo = true, DemoSeeder? seeder, CurrencyConfig currency = _uzs}) =>
      createLocalStore(db,
          ownerName: ' Эстер ',
          pin: pin,
          settings: const {'store_name': 'Магазин Эстер', 'currency_code': 'UZS'},
          currency: currency,
          demo: demo,
          seeder: seeder);

  Future<List<User>> users() => db.select(db.users).get();
  Future<Role?> roleOf(User u) async => (await auth.records.of(u.id))?.role;
  Future<List<User>> withRole(Role r) async => [
        for (final u in await users())
          if (await roleOf(u) == r) u,
      ];
  Future<bool> hasPin(User u, String pin) async => (await auth.usersWithPin(pin)).any((x) => x.id == u.id);
  // v8: `setup_done` is a device setting, the store name a requisite of the
  // organization (E5 G6); getSetting reads each from its place.
  Future<String?> setting(String key) => db.getSetting(key);
  Future<int> demoCategories() async => (await db.select(db.categories).get()).length - categoriesBefore;

  for (final pin in ['1357', '2468']) {
    test('demo data with owner PIN $pin: one owner, demo staff get other PINs, setup done', () async {
      final owner = await setup(pin: pin);
      expect((await withRole(Role.owner)).map((u) => u.id), [owner.id]);
      expect(owner.name, 'Эстер');
      final staff = [...await withRole(Role.cashier), ...await withRole(Role.manager)];
      expect({for (final u in staff) await roleOf(u)}, {Role.cashier, Role.manager});
      for (final u in staff) {
        expect(await hasPin(u, pin), isFalse, reason: '${u.name} has the owner PIN');
      }
      // every active employee has a distinct PIN
      final pins = <String>[];
      for (final u in await users()) {
        for (final p in DemoSeeder.staffPins.followedBy([pin])) {
          if (await hasPin(u, p)) {
            pins.add(p);
            break;
          }
        }
      }
      expect(pins, hasLength(3));
      expect(pins.toSet(), hasLength(3));
      expect(await setting('setup_done'), '1');
      expect(await setting('store_name'), 'Магазин Эстер');
      expect(await demoCategories(), 6);
    });
  }

  test('with another owner PIN the demo staff keep 1357 and 2468', () async {
    await setup(pin: '2580');
    final cashier = (await withRole(Role.cashier)).single;
    final manager = (await withRole(Role.manager)).single;
    expect(await hasPin(cashier, '1357'), isTrue);
    expect(await hasPin(manager, '2468'), isTrue);
  });

  test('a failure mid-way leaves nothing behind; the retry gives one owner and one catalog', () async {
    final before = Money.currency;
    await expectLater(setup(seeder: _FailingSeeder(db)), throwsStateError);
    expect(await users(), isEmpty);
    expect(await demoCategories(), 0);
    expect(await db.select(db.products).get(), isEmpty);
    expect(await setting('setup_done'), isNull);
    expect(await setting('store_name'), storeNameBefore);
    expect(Money.currency, same(before), reason: 'the currency is set by the wizard after the commit');

    await setup();
    expect(await withRole(Role.owner), hasLength(1));
    expect(await demoCategories(), 6);
    expect(await setting('setup_done'), '1');
  });

  test('a taken PIN fails without writing anything', () async {
    // e.g. an employee restored from a backup already has this PIN
    await auth.createUser(name: 'Кассир', role: Role.cashier, pin: '4826');
    await expectLater(setup(pin: '4826'), throwsA(isA<BusinessException>()));
    expect(await users(), hasLength(1));
    expect(await setting('setup_done'), isNull);
  });

  test('an owner left by an interrupted setup of an older version is reused, not duplicated', () async {
    final old = await auth.createUser(name: 'Эстер', role: Role.owner, pin: '1357');
    final owner = await setup(pin: '1357', demo: false);
    expect(owner.id, old.id);
    expect(await users(), hasLength(1));
    expect(await setting('setup_done'), '1');
  });

  test('a reused owner signs in as the owner (the in-memory profile is noted, review 2026-12-03)', () async {
    final old = await auth.createUser(name: 'Эстер', role: Role.owner, pin: '1357');
    UserProfiles.reset(); // a fresh start of the app: nothing noted yet
    final owner = await setup(pin: '1357', demo: false);
    expect(owner.id, old.id);
    expect(UserProfiles.of(owner.id)?.role, Role.owner);
    expect(UserProfiles.of(owner.id)?.maxDiscountPercent, 100);
  });

  test('after a finished setup the same name and PIN are refused, not reused', () async {
    await setup(pin: '1357', demo: false);
    await expectLater(setup(pin: '1357', demo: false), throwsA(isA<BusinessException>()));
    expect(await withRole(Role.owner), hasLength(1));
  });

  // An older build committed the demo catalog, then failed on the demo staff
  // (owner PIN 1357 / 2468): owner + catalog (+ maybe the cashier), no
  // setup_done. Retrying with demo data must finish it, not hit the unique
  // barcode / card indexes (release/1.0 bc33cf9, ported to v8).
  for (final leftCashier in [false, true]) {
    test('retry over a half-seeded store of an older version${leftCashier ? ' (cashier left too)' : ''}: '
        'no duplicate catalog, staff completed, setup done', () async {
      final old = await auth.createUser(name: 'Эстер', role: Role.owner, pin: '1357');
      await DemoSeeder(db, currency: _uzs).seed(ownerId: old.id);
      // back to the old partial state: the demo staff missing (soft-deleted)
      for (final u in [...await withRole(Role.manager), if (!leftCashier) ...await withRole(Role.cashier)]) {
        await (db.update(db.users)..where((x) => x.id.equals(u.id)))
            .write(UsersCompanion(isActive: const Value(false), deletedAt: Value(DateTime.now())));
      }
      final products = await db.select(db.products).get();
      final customers = await db.select(db.customers).get();
      expect(products, hasLength(DemoSeeder.barcodes.length));
      expect(await setting('setup_done'), isNull);

      final owner = await setup(pin: '1357');
      expect(owner.id, old.id);
      expect((await db.select(db.products).get()).map((p) => p.id).toSet(), products.map((p) => p.id).toSet());
      expect(await db.select(db.customers).get(), hasLength(customers.length));
      expect(await demoCategories(), 6);
      final active = [
        for (final u in await users())
          if (u.isActive && u.deletedAt == null) u,
      ];
      expect([for (final u in active) if (await roleOf(u) == Role.owner) u], hasLength(1));
      expect([for (final u in active) if (await roleOf(u) == Role.cashier) u], hasLength(1));
      expect([for (final u in active) if (await roleOf(u) == Role.manager) u], hasLength(1));
      for (final u in active.where((u) => u.id != owner.id)) {
        expect(await hasPin(u, '1357'), isFalse, reason: '${u.name} has the owner PIN');
      }
      expect(await setting('setup_done'), '1');
    });
  }

  test('a demo customer card already taken is skipped, the rest is seeded', () async {
    await db.into(db.customers).insert(CustomersCompanion.insert(id: newId(), name: 'Свой', cardNumber: const Value('DP1001')));
    await setup(pin: '2580');
    final cards = (await db.select(db.customers).get()).map((c) => c.cardNumber).toList();
    expect(cards.where((c) => c == 'DP1001'), hasLength(1));
    expect(cards, containsAll(['DP1000', 'DP1002', 'DP1003']));
  });

  test('demo prices use the currency chosen in the wizard, not the global one', () async {
    final before = Money.currency;
    await setup(currency: _usd, pin: '2580');
    final water = (await db.select(db.products).get()).firstWhere((p) => p.name.startsWith('Вода'));
    expect(await priceOf(db, water.id), 5000 * _usd.factor);
    expect(Money.currency, same(before));
  });
}
