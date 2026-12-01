// Seed and helpers of the golden comparison (was the Э4 shadow comparison)
// of the "pos" documents (sale, return, void, debt payment, gift card sale
// and void). Every seeded row has an explicit id: the recorded facts name
// entities by these ids (test/support/golden_harness.dart).
import 'package:drift/drift.dart' hide isNull;
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/db/sync_tables.dart' show deviceCodeSettingKey;
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/modules/m08_pos/domain/sale_service.dart';
import 'package:dreampos/modules/m11_marketing/domain/gift_card_service.dart';

const ownerId = '00000000-0000-4000-8000-00000000a001';
const cashierId = '00000000-0000-4000-8000-00000000a002';
const managerId = '00000000-0000-4000-8000-00000000a003';
const storekeeperId = '00000000-0000-4000-8000-00000000a004';

const milk = '00000000-0000-4000-8000-00000000b001';
const bread = '00000000-0000-4000-8000-00000000b002';
const phone = '00000000-0000-4000-8000-00000000b003';
const sugar = '00000000-0000-4000-8000-00000000b004'; // kg, fractional
const service = '00000000-0000-4000-8000-00000000b005'; // not tracked
const deleted = '00000000-0000-4000-8000-00000000b006';
const minusOk = '00000000-0000-4000-8000-00000000b007'; // negative stock allowed
const breadCategory = '00000000-0000-4000-8000-00000000b100';

const ali = '00000000-0000-4000-8000-00000000c001'; // credit 100 000, bonus 5 000
const debtor = '00000000-0000-4000-8000-00000000c002'; // debt 3 000 of 10 000
const noCredit = '00000000-0000-4000-8000-00000000c003'; // debt limit 0
const vip = '00000000-0000-4000-8000-00000000c004'; // 5 % discount

const giftActive = '00000000-0000-4000-8000-00000000d001'; // GIFT0001, 5 000
const giftBlocked = '00000000-0000-4000-8000-00000000d002'; // BLOCK0001
const giftExpired = '00000000-0000-4000-8000-00000000d003'; // EXPIRE001

const shiftOpen = '00000000-0000-4000-8000-00000000e001';
const shiftClosed = '00000000-0000-4000-8000-00000000e002';
const shiftOther = '00000000-0000-4000-8000-00000000e003'; // open, another register

/// The moment of the scenario commands.
final now = DateTime(2026, 6, 1, 12);

/// Columns the scenarios fix through `now` (compared exactly).
const exactTimestamps = {
  'sales.created_at',
  'sale_items.warranty_until',
  'customer_ledger.due_date',
  'returns.created_at',
  'return_items.created_at',
  'gift_cards.expires_at',
  'gift_card_sales.created_at',
  'gift_card_sales.voided_at',
};

/// Seeds the shared catalog. [deviceCode] turns sync numbering on.
Future<void> seedPos(AppDatabase db, {String? deviceCode}) async {
  for (final (id, role, maxPct) in [
    (ownerId, Role.owner, 100.0),
    (cashierId, Role.cashier, 5.0),
    (managerId, Role.manager, 30.0),
    (storekeeperId, Role.storekeeper, 0.0),
  ]) {
    await db.into(db.users).insert(UsersCompanion.insert(
        id: id, name: role.name, role: role.name, pinHash: 'h', pinSalt: 's', maxDiscountPercent: Value(maxPct)));
  }
  await db.into(db.categories).insert(CategoriesCompanion.insert(id: breadCategory, name: 'Bakery'));
  Future<void> product(String id, String name, int price, int cost,
          {double stock = 0,
          String unit = 'pcs',
          bool track = true,
          bool minus = false,
          int warranty = 0,
          double vat = 0,
          String? category,
          DateTime? deletedAt}) =>
      db.into(db.products).insert(ProductsCompanion.insert(
            id: id,
            name: name,
            price: price,
            costPrice: Value(cost),
            stockQty: Value(stock),
            unit: Value(unit),
            trackStock: Value(track),
            allowNegativeStock: Value(minus),
            warrantyMonths: Value(warranty),
            vatPercent: Value(vat),
            categoryId: Value(category),
            deletedAt: Value(deletedAt),
          ));
  await product(milk, 'Milk', 1000, 600, stock: 10, vat: 12);
  await product(bread, 'Bread', 400, 250, stock: 5, category: breadCategory);
  await product(phone, 'Phone', 50000, 30000, stock: 2, warranty: 12);
  await product(sugar, 'Sugar', 800, 533, stock: 2.5, unit: 'kg');
  await product(service, 'Service', 2000, 0, track: false);
  await product(deleted, 'Old', 100, 50, stock: 1, deletedAt: DateTime(2026, 1, 1));
  await product(minusOk, 'Preorder', 3000, 1000, minus: true);

  Future<void> customer(String id, String name,
          {int debt = 0, int limit = 0, int bonus = 0, double pct = 0, int spent = 0, int visits = 0}) =>
      db.into(db.customers).insert(CustomersCompanion.insert(
            id: id,
            name: name,
            debtBalance: Value(debt),
            debtLimit: Value(limit),
            bonusBalance: Value(bonus),
            discountPercent: Value(pct),
            totalSpent: Value(spent),
            visits: Value(visits),
          ));
  await customer(ali, 'Ali', limit: 100000, bonus: 5000, spent: 20000, visits: 3);
  await customer(debtor, 'Debtor', debt: 3000, limit: 10000);
  await customer(noCredit, 'NoCredit');
  await customer(vip, 'Vip', pct: 5, bonus: 100);

  Future<void> card(String id, String code, int balance, {String status = 'active', DateTime? expires}) =>
      db.into(db.giftCards).insert(GiftCardsCompanion.insert(
          id: id,
          code: code,
          initialAmount: balance,
          balance: balance,
          status: Value(status),
          expiresAt: Value(expires)));
  await card(giftActive, 'GIFT0001', 5000);
  await card(giftBlocked, 'BLOCK0001', 5000, status: 'blocked');
  await card(giftExpired, 'EXPIRE001', 5000, expires: DateTime(2026, 1, 1));

  await db.into(db.shifts).insert(
      ShiftsCompanion.insert(id: shiftOpen, number: 1, openedBy: ownerId, openedAt: DateTime(2026, 6, 1, 8)));
  await db.into(db.shifts).insert(ShiftsCompanion.insert(
      id: shiftClosed,
      number: 2,
      openedBy: ownerId,
      openedAt: DateTime(2026, 5, 31, 8),
      closedAt: Value(DateTime(2026, 5, 31, 20)),
      status: const Value('closed')));
  await db.into(db.shifts).insert(ShiftsCompanion.insert(
      id: shiftOther, number: 3, openedBy: ownerId, openedAt: DateTime(2026, 6, 1, 8), registerId: const Value('r2')));

  for (final (k, v) in [
    ('loyalty_enabled', '1'),
    ('loyalty_earn_percent', '2'),
    ('loyalty_max_redeem_percent', '50'),
    ('cash_rounding', '100'),
    if (deviceCode != null) (deviceCodeSettingKey, deviceCode),
  ]) {
    await db.setSetting(k, v);
  }
  await db.into(db.promotions).insert(PromotionsCompanion.insert(
      id: '00000000-0000-4000-8000-00000000f001',
      name: 'Bread -10%',
      type: 'percent_product',
      value: 10,
      targetId: const Value(bread)));
  await db.into(db.promotions).insert(PromotionsCompanion.insert(
      id: '00000000-0000-4000-8000-00000000f002', name: 'Code', type: 'promo_code', value: 5, code: const Value('SALE5')));
}

CheckoutLine line(String productId, double qty, int price,
        {int discount = 0, int? basePrice, String? editedBy}) =>
    CheckoutLine(
        productId: productId,
        qty: qty,
        unitPrice: price,
        manualDiscount: discount,
        basePrice: basePrice,
        priceEditedBy: editedBy);

CheckoutRequest sale(
  List<CheckoutLine> lines,
  List<PaymentInput> payments, {
  String cashier = cashierId,
  String? shift = shiftOpen,
  String? customer,
  String? promoCode,
  double orderPct = 0,
  String? approvedBy,
  bool rounding = false,
  DateTime? due,
  String? note,
}) =>
    CheckoutRequest(
      lines: lines,
      payments: payments,
      cashierId: cashier,
      shiftId: shift,
      customerId: customer,
      promoCode: promoCode,
      manualOrderDiscountPercent: orderPct,
      discountApprovedBy: approvedBy,
      applyCashRounding: rounding,
      debtDueDate: due,
      note: note,
      now: now,
    );

GiftCardSaleRequest giftSale(String code, int amount, List<GiftSalePaymentInput> payments,
        {String? shift = shiftOpen, String? customer, int? tendered, DateTime? expires, String cashier = cashierId}) =>
    GiftCardSaleRequest(
      code: code,
      amount: amount,
      payments: payments,
      cashierId: cashier,
      shiftId: shift,
      customerId: customer,
      cashTendered: tendered,
      expiresAt: expires,
      note: ' gift ',
      now: now,
    );

/// The sale with document [number].
Future<Sale> saleNo(AppDatabase db, int number) =>
    (db.select(db.sales)..where((s) => s.number.equals(number))).getSingle();

/// Items of sale [number] of [productId], in insertion order.
Future<List<SaleItem>> itemsOf(AppDatabase db, int number, String productId) async {
  final s = await saleNo(db, number);
  return (db.select(db.saleItems)
        ..where((i) => i.saleId.equals(s.id) & i.productId.equals(productId))
        ..orderBy([(i) => OrderingTerm.asc(i.rowId)]))
      .get();
}

Future<GiftCardSale> giftSaleNo(AppDatabase db, int number) =>
    (db.select(db.giftCardSales)..where((s) => s.number.equals(number))).getSingle();

String describeCheckout(Object? v) {
  final r = v! as CheckoutResult;
  final s = r.sale;
  return 'sale #${s.number} ${s.status} subtotal=${s.subtotal} discount=${s.discountTotal} total=${s.total} '
      'cost=${s.costTotal} vat=${s.vatTotal} change=${r.changeDue} bonus=${s.bonusEarned}';
}

String describeReturn(Object? v) {
  final r = v! as Return;
  return 'return #${r.number} total=${r.total} method=${r.refundMethod} restock=${r.restock}';
}

String describeGiftSale(Object? v) {
  final r = v! as GiftSaleResult;
  return 'gift sale #${r.number} card ${r.giftCard.code} ${r.giftCard.balance} ${r.giftCard.status} '
      'change=${r.changeDue}';
}

/// Every row of every table, every column, in storage order: the "DB hash"
/// of the idempotency tests (I-3) — ids and timestamps included.
Future<String> rawDump(AppDatabase db) async {
  final out = StringBuffer();
  for (final t in db.allTables) {
    final name = t.actualTableName;
    // a WITHOUT ROWID table (v8_legacy_rows) is ordered by its key
    final order = t.withoutRowId ? '1, 2' : 'rowid';
    final rows = await db.customSelect('SELECT * FROM "$name" ORDER BY $order').get();
    out.writeln('## $name ${rows.length}');
    for (final r in rows) {
      out.writeln(r.data.toString());
    }
  }
  return out.toString();
}
