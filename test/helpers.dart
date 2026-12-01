import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/db/migration/legacy_v7/legacy_sql.dart';
import 'package:dreampos/core/db/sql_functions.dart';
import 'package:dreampos/modules/m01_tenancy/data/org_factory.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/modules/m03_access/domain/auth_service.dart';
import 'package:dreampos/modules/m14_shifts/domain/shift_service.dart';
import 'support/catalog_builders.dart';

/// Organization of the test databases: a fixed id and time stamp, so every
/// [memoryDb] (registers A and B of the sync tests) holds identical rows.
const testOrgId = '018f0000-0000-7000-8000-000000000001';

/// Seeds the default organization of a test database (OrgFactory, E5 G1b).
Future<void> seedTestOrganization(LegacySql db) async {
  await OrgFactory.raw(db).ensure(orgId: testOrgId, at: kV8SeedTs);
}

/// An in-memory v8 database with the default organization.
AppDatabase memoryDb() => AppDatabase(
    NativeDatabase.memory(setup: registerSqlFunctions), const V8MigrationInputs(onCreate: seedTestOrganization));

class Fixture {
  Fixture(this.db);
  final AppDatabase db;
  late User owner;
  late Shift shift;

  static Future<Fixture> create() async {
    final f = Fixture(memoryDb());
    f.owner = await AuthService(f.db).createUser(name: 'Owner', role: Role.owner, pin: '2580');
    f.shift = await ShiftService(f.db).open(userId: f.owner.id, openingCash: 10000);
    return f;
  }

  Future<Product> product(String name,
      {int price = 1000, int cost = 600, double stock = 10, String? categoryId, double vat = 0}) async {
    final id = newId();
    return insertProduct(db, id: id, name: name, price: price, cost: cost, stock: stock, categoryId: categoryId, vat: vat);
  }

  Future<Customer> customer(String name, {double discount = 0, int debtLimit = 0, int bonus = 0}) async {
    final id = newId();
    await db.into(db.customers).insert(CustomersCompanion.insert(
          id: id,
          name: name,
          discountPercent: Value(discount),
          debtLimit: Value(debtLimit),
          bonusBalance: Value(bonus),
        ));
    return (db.select(db.customers)..where((c) => c.id.equals(id))).getSingle();
  }

  /// The product as the app reads it (v8 catalog values, E5 G3).
  Future<Product> reload(Product p) => reloadProduct(db, p.id);
  Future<Customer> reloadC(Customer c) =>
      (db.select(db.customers)..where((t) => t.id.equals(c.id))).getSingle();
}
