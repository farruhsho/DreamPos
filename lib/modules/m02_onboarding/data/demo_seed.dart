import 'package:drift/drift.dart';

import '../../../core/permissions.dart';
import '../../m03_access/domain/auth_service.dart';
import '../../../core/money.dart';
import '../../../core/db/catalog_store.dart';
import '../../../core/db/database.dart';
import '../../../core/db/stock_store.dart';
import '../../../core/ids/effect_key.dart' show normKey;
import '../../../core/registries/effect_kinds.g.dart' show DocTypes;
import '../../m01_tenancy/data/org_factory.dart';

/// Demo data, only on explicit opt-in during setup (setting demo_mode=1).
/// Prices are given in major units and converted with [currency] (the
/// store's currency, [Money.currency] when not given).
///
/// Everything, the demo staff included, is written in one transaction (the
/// catalog part is a savepoint of it). The demo cashier and manager get the
/// first PINs of [staffPins] that no active employee uses: the owner may have
/// picked 1357 or 2468 in the wizard.
///
/// Seeding again finishes what is missing instead of duplicating it
/// (release/1.0 bc33cf9, ported to v8). A setup by an older build (1.0 before
/// the atomic setup, or main before this port) committed the demo catalog,
/// then failed on the demo staff (owner PIN 1357 / 2468) and left
/// `setup_done` unset. A second copy of the catalog would break the unique
/// live barcode and card indexes. So a present catalog is kept as it is,
/// missing demo staff are added, and a demo card number already taken is
/// skipped.
class DemoSeeder {
  DemoSeeder(this.db, {CurrencyConfig? currency}) : _currency = currency;
  final AppDatabase db;
  final CurrencyConfig? _currency;

  /// PINs offered to the demo staff, in order.
  static const staffPins = ['1357', '2468', '1470', '3691', '8520', '9630', '1593', '7539', '6284', '5173'];

  int _m(num major) => (major * (_currency ?? Money.currency).factor).round();

  /// The first of [staffPins] that no active employee uses.
  Future<String> _freePin(AuthService auth) async {
    for (final pin in staffPins) {
      if (!await auth.isPinInUse(pin)) return pin;
    }
    throw StateError('no free demo PIN');
  }

  static const _cashier = 'Кассир Нигора';
  static const _manager = 'Менеджер Тимур';

  /// The demo barcodes ([_ean13] of the codes of [_products]).
  static Iterable<String> get barcodes => _products.map((p) => _ean13(p[6] as String));

  /// Whether a live barcode of the demo catalog exists: the catalog is
  /// already there.
  Future<bool> _catalogPresent() async {
    final codes = barcodes.toList();
    final r = await db.customSelect(
        'SELECT 1 FROM barcodes WHERE deleted_at IS NULL AND code IN (${List.filled(codes.length, '?').join(', ')}) '
        'LIMIT 1',
        variables: [for (final c in codes) Variable.withString(c)]).get();
    return r.isNotEmpty;
  }

  /// Whether an active employee [name] with [role] exists (v8: the role is
  /// in the access tables, E5 G2a).
  Future<bool> _hasStaff(AuthService auth, String name, Role role) async {
    final users = await (db.select(db.users)
          ..where((u) => u.name.equals(name) & u.deletedAt.isNull() & u.isActive.equals(true)))
        .get();
    for (final u in users) {
      if ((await auth.records.of(u.id))?.role == role) return true;
    }
    return false;
  }

  Future<void> seed({required String ownerId}) => db.transaction(() async {
    // The demo register belongs to the main branch and sells from its sales
    // floor (DB §3.1.5); the organization exists after the setup wizard.
    final org = await OrgFactory(db).ensure(ownerUserId: ownerId);
    final sql = DriftLegacySql(db);
    final retail = await defaultPriceListId(sql);
    final at = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    await db.transaction(() async {
      // the demo catalog of an interrupted older setup is kept as it is
      if (await _catalogPresent()) return;
      final cats = <String, String>{};
      final catDefs = {
        'Напитки': 0xFF0EA5E9,
        'Молочные продукты': 0xFF22C55E,
        'Бакалея': 0xFFF59E0B,
        'Сладости': 0xFFEC4899,
        'Бытовая химия': 0xFF8B5CF6,
        'Электроника': 0xFF64748B,
      };
      var order = 0;
      for (final e in catDefs.entries) {
        final id = newId();
        cats[e.key] = id;
        await db.into(db.categories).insert(CategoriesCompanion.insert(
            id: id, name: e.key, color: Value(e.value), sortOrder: Value(order++)));
      }
      final supplierId = newId();
      const supplierName = 'ООО «Оптовик»';
      await db.into(db.suppliers).insert(SuppliersCompanion.insert(
          id: supplierId, name: supplierName, phone: const Value('+998 90 000 00 00'),
          contactPerson: const Value('Рустам'),
          nameKey: Value(normKey(supplierName)),
          currencyCode: Value(await baseCurrencyOf(sql))));

      final ids = <String>[];
      for (final p in _products) {
        final id = newId();
        ids.add(id);
        await db.into(db.products).insert(ProductsCompanion.insert(
              id: id,
              name: p[0] as String,
              categoryId: Value(cats[p[1]]),
              unit: Value(p[4] as String),
              warrantyMonths: Value(p[7] as int),
              isFavorite: Value(ids.length <= 6),
              isWeighted: Value(p[4] == 'kg'),
            ));
        // the v8 rows of the product (DB §3.3, §3.4; E5 G3, G4): variant,
        // barcode, retail price, supplier, opening stock at its cost
        await ensureDefaultVariant(sql, id, minStock: 5, lastCost: _m(p[3] as int), atS: at);
        await setPrimaryBarcode(sql, id, _ean13(p[6] as String), atS: at);
        await addPrice(sql,
            listId: retail!,
            variantId: id,
            productId: id,
            price: _m(p[2] as int),
            docType: PriceDocTypes.products,
            docId: id,
            userId: ownerId,
            atS: at);
        await setDefaultSupplier(sql, id, supplierId, atS: at);
        final qty = (p[5] as num).toDouble();
        final atDate = DateTime.fromMillisecondsSinceEpoch(at * 1000);
        await db.into(db.stockMovements).insert(StockMovementsCompanion.insert(
              id: newId(),
              docType: DocTypes.legacyManual,
              effectDate: atDate,
              businessDate: businessDateOf(at, await tzOffsetOf(sql)),
              warehouseId: org.warehouseId,
              branchId: Value(org.branchId),
              variantId: id,
              productId: id,
              type: 'receipt',
              qty: qty,
              qtyAfter: qty,
              unitCost: Value(_m(p[3] as int)),
              costAmount: Value((qty * _m(p[3] as int)).round()),
              reason: const Value('Начальные остатки (демо)'),
              userId: Value(ownerId),
            ));
      }

      final customers = [
        ['Алишер Каримов', '+998 90 123 45 67', 5.0, 0],
        ['Дилноза Юсупова', '+998 91 234 56 78', 0.0, _m(500000)],
        ['Фарход Рахимов', '+998 93 345 67 89', 3.0, _m(1000000)],
        ['Мадина Азизова', '+998 94 456 78 90', 0.0, 0],
      ];
      var card = 1000;
      for (final c in customers) {
        final number = 'DP${card++}';
        // a card number the store already uses (unique among live cards)
        final taken = await (db.select(db.customers)
              ..where((x) => x.cardNumber.equals(number) & x.deletedAt.isNull())
              ..limit(1))
            .getSingleOrNull();
        if (taken != null) continue;
        await db.into(db.customers).insert(CustomersCompanion.insert(
              id: newId(),
              name: c[0] as String,
              phone: Value(c[1] as String),
              discountPercent: Value(c[2] as double),
              debtLimit: Value(c[3] as int),
              cardNumber: Value(number),
            ));
      }

      await db.into(db.promotions).insert(PromotionsCompanion.insert(
          id: newId(), name: 'Сладкая неделя −10%', type: 'percent_category', value: 10,
          targetId: Value(cats['Сладости'])));
      await db.into(db.promotions).insert(PromotionsCompanion.insert(
          id: newId(), name: 'Вода 2+1', type: 'buy_x_get_y', value: 0,
          targetId: Value(ids[0]), buyQty: const Value(2), getQty: const Value(1)));
      await db.into(db.promotions).insert(PromotionsCompanion.insert(
          id: newId(), name: 'Промокод WELCOME −5%', type: 'promo_code', value: 5,
          code: const Value('WELCOME')));

      await db.into(db.registers).insert(RegistersCompanion.insert(
          id: newId(),
          name: 'Касса 1',
          branchId: Value(org.branchId),
          warehouseId: Value(org.warehouseId),
          priceListId: Value(retail)));
      await recomputeStockBalances(sql, nowS: at);
      await refreshCatalogFts(sql);
    });
    final auth = AuthService(db);
    if (!await _hasStaff(auth, _cashier, Role.cashier)) {
      await auth.createUser(name: _cashier, role: Role.cashier, pin: await _freePin(auth), maxDiscountPercent: 5);
    }
    if (!await _hasStaff(auth, _manager, Role.manager)) {
      await auth.createUser(name: _manager, role: Role.manager, pin: await _freePin(auth), maxDiscountPercent: 20);
    }
    await db.setSetting('loyalty_enabled', '1');
  });
}

// name, category, price, cost, unit, stock, barcode, warrantyMonths
const _products = [
    ['Вода минеральная 1.5л', 'Напитки', 5000, 3200, 'pcs', 120, '4780000000011', 0],
    ['Кола 1л', 'Напитки', 11000, 8000, 'pcs', 60, '4780000000028', 0],
    ['Сок яблочный 1л', 'Напитки', 14000, 10000, 'pcs', 40, '4780000000035', 0],
    ['Чай чёрный 100г', 'Напитки', 18000, 12500, 'pcs', 35, '4780000000042', 0],
    ['Кофе растворимый 95г', 'Напитки', 42000, 31000, 'pcs', 18, '4780000000059', 0],
    ['Молоко 2.5% 1л', 'Молочные продукты', 12000, 9000, 'pcs', 50, '4780000000066', 0],
    ['Кефир 1л', 'Молочные продукты', 11000, 8200, 'pcs', 30, '4780000000073', 0],
    ['Сыр российский', 'Молочные продукты', 95000, 72000, 'kg', 8.5, '2000000000015', 0],
    ['Масло сливочное 200г', 'Молочные продукты', 28000, 21000, 'pcs', 4, '4780000000080', 0],
    ['Рис девзира', 'Бакалея', 26000, 19000, 'kg', 75, '2000000000022', 0],
    ['Сахар', 'Бакалея', 13000, 10500, 'kg', 100, '2000000000039', 0],
    ['Мука в/с 2кг', 'Бакалея', 17000, 13000, 'pcs', 25, '4780000000097', 0],
    ['Масло подсолнечное 1л', 'Бакалея', 21000, 16500, 'pcs', 3, '4780000000103', 0],
    ['Макароны 400г', 'Бакалея', 8000, 5600, 'pcs', 45, '4780000000110', 0],
    ['Шоколад молочный 90г', 'Сладости', 15000, 10000, 'pcs', 60, '4780000000127', 0],
    ['Печенье овсяное 300г', 'Сладости', 12000, 8000, 'pcs', 22, '4780000000134', 0],
    ['Конфеты ассорти', 'Сладости', 68000, 48000, 'kg', 6, '2000000000046', 0],
    ['Стиральный порошок 3кг', 'Бытовая химия', 65000, 49000, 'pcs', 12, '4780000000141', 0],
    ['Средство для посуды 500мл', 'Бытовая химия', 16000, 11000, 'pcs', 2, '4780000000158', 0],
    ['Наушники беспроводные', 'Электроника', 250000, 170000, 'pcs', 7, '4780000000165', 12],
    ['Зарядное устройство USB-C', 'Электроника', 85000, 52000, 'pcs', 15, '4780000000172', 6],
    ['Power bank 10000 mAh', 'Электроника', 190000, 130000, 'pcs', 5, '4780000000189', 12],
];

/// Replaces the 13th digit with the correct EAN-13 check digit.
String _ean13(String code) {
  final d = code.substring(0, 12);
  var sum = 0;
  for (var i = 0; i < 12; i++) {
    sum += int.parse(d[i]) * (i.isEven ? 1 : 3);
  }
  return '$d${(10 - sum % 10) % 10}';
}
