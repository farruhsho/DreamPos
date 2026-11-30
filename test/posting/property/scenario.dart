// Random document scenarios of the Э4 property tests (plan_invariants §3):
// a seeded generator over the v7 command alphabet, an executor that runs the
// commands through the real domain services (every document command posts
// through DocumentPoster), the step checks (I-3 repeat, atomicity of a
// refusal, deliberate refusals refused) and the full invariant registry at
// the end, a printable trace and a remove-one-step shrinker.
//
// Commands are data: they point at objects by index into the scenario's own
// lists (`sale#3`, `product#1`), resolved modulo the list length when they
// run, so a trace replays with fresh uuids and still runs after the shrinker
// removed steps. Only the services decide outcomes: the generator never
// predicts a success, it only marks commands built to be refused (`forced`).
//
// Model: test/core/sync/sync_random_test.dart (seeded Random, targets from the
// current rows, BusinessException = refusal, anything else = failure).
import 'dart:math';

import 'package:drift/drift.dart' hide isNull;
import 'package:dreampos/app/posting_setup.dart' show registerInvariants;
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/db/invariants.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/registries/error_codes.g.dart';
import 'package:dreampos/domain/errors.dart';
import 'package:dreampos/domain/posting/command_context.dart';
import 'package:dreampos/modules/m06_stock/application/inventory_logic.dart';
import 'package:dreampos/modules/m06_stock/domain/stock_service.dart';
import 'package:dreampos/modules/m07_purchasing/application/purchasing_logic.dart';
import 'package:dreampos/modules/m07_purchasing/domain/receipt_service.dart';
import 'package:dreampos/modules/m07_purchasing/domain/supplier_service.dart';
import 'package:dreampos/modules/m08_pos/domain/sale_service.dart';
import 'package:dreampos/modules/m11_marketing/domain/gift_card_service.dart';
import 'package:dreampos/modules/m12_credit/domain/customer_service.dart';
import 'package:dreampos/modules/m14_shifts/domain/shift_service.dart';

import '../../helpers.dart' show memoryDb;
import '../pos_shadow_fixtures.dart' show rawDump;

/// Seed of scenario [index] of a run with [base] (each scenario reproduces
/// alone from its own seed).
int scenarioSeed(int base, int index) => (base * 1000003 + index * 7919 + 1) & 0x7fffffff;

enum Who { owner, manager, cashier, storekeeper }

// ---------------------------------------------------------------- world

/// Setup of one scenario (random within ranges, from the scenario seed).
final class Setup {
  Setup(Random r)
      : products = [
          for (var i = 0, n = 3 + r.nextInt(5); i < n; i++)
            ProductSpec(
              price: [990, 1000, 1250, 400, 2500, 5000, 777][r.nextInt(7)],
              cost: [0, 300, 533, 600][r.nextInt(4)],
              kg: r.nextInt(5) == 0,
              track: r.nextInt(7) != 0,
              minus: r.nextInt(10) == 0,
              vat: r.nextBool() ? 0 : 12,
              warranty: r.nextInt(6) == 0 ? 12 : 0,
              stock: r.nextInt(25).toDouble(),
            ),
        ],
        customers = [
          for (var i = 0, n = r.nextInt(8) == 0 ? 0 : 1 + r.nextInt(4); i < n; i++)
            (limit: [0, 50000, 300000][r.nextInt(3)], pct: r.nextInt(4) == 0 ? 5.0 : 0.0, bonus: r.nextInt(3) * 1500),
        ],
        suppliers = r.nextInt(8) == 0 ? 0 : 1 + r.nextInt(3),
        loyalty = r.nextBool(),
        earnPct = 1 + r.nextInt(5),
        maxRedeemPct = r.nextBool() ? 50 : 100,
        rounding = [0, 0, 100, 500][r.nextInt(4)],
        negativeStock = r.nextInt(4) == 0,
        promoCode = r.nextBool(),
        productPromo = r.nextInt(3) == 0,
        openingCash = 5000 + r.nextInt(10) * 5000;

  /// A fixed setup (unit tests).
  Setup.of(
      {required this.products,
      required this.customers,
      this.suppliers = 1,
      this.loyalty = true,
      this.earnPct = 2,
      this.maxRedeemPct = 50,
      this.rounding = 0,
      this.negativeStock = false,
      this.promoCode = false,
      this.productPromo = false,
      this.openingCash = 20000});

  final List<ProductSpec> products;
  final List<({int limit, double pct, int bonus})> customers;
  final int suppliers;
  final bool loyalty;
  final int earnPct;
  final int maxRedeemPct;
  final int rounding;
  final bool negativeStock;
  final bool promoCode;
  final bool productPromo;
  final int openingCash;

  @override
  String toString() => 'setup: ${products.length} products $products, ${customers.length} customers $customers, '
      '$suppliers suppliers, loyalty=$loyalty($earnPct%/$maxRedeemPct%), rounding=$rounding, '
      'negativeStock=$negativeStock, promoCode=$promoCode, productPromo=$productPromo, openingCash=$openingCash';
}

final class ProductSpec {
  const ProductSpec(
      {required this.price,
      required this.cost,
      required this.kg,
      required this.track,
      required this.minus,
      required this.vat,
      required this.warranty,
      required this.stock});
  final int price, cost, warranty;
  final bool kg, track, minus;
  final double vat, stock;

  @override
  String toString() => '($price/$cost${kg ? ' kg' : ''}${track ? '' : ' untracked'}${minus ? ' minus' : ''} '
      'vat$vat stock$stock)';
}

/// The database of one scenario and the objects its commands created.
final class World {
  World(this.db, this.seed);
  final AppDatabase db;
  final int seed;
  final users = <Who, String>{};
  late String shiftId;

  /// [shiftId] is open. The screens pass the current open shift, or none
  /// once it is closed (returns, voids: OQ-E4-36).
  var shiftOpen = true;
  String? get openShiftId => shiftOpen ? shiftId : null;
  final products = <String>[];
  final customers = <String>[];
  final suppliers = <String>[];
  final sales = <String>[];
  final receipts = <String>[];
  final supplierPayments = <String>[];
  final giftSales = <String>[];
  final giftCodes = <String>[];
  final orders = <String>[];
  final counts = <String>[];
  var _ids = 0;

  late final saleSvc = SaleService(db);
  late final stock = StockService(db);
  late final ledger = SupplierLedgerService(db);
  late final receiptSvc = ReceiptService(db, stock, ledger);
  late final gifts = GiftCardService(db);
  late final customerSvc = CustomerService(db);
  late final shifts = ShiftService(db);
  late final inventory = InventoryRepo(db, stock, receiptSvc);
  late final purchasing = PurchasingRepo(db, stock, receiptSvc, ledger);

  String user(Who w) => users[w]!;

  /// A fresh deterministic id (scenario-local).
  String newSetupId() {
    final n = ++_ids;
    return '${seed.toRadixString(16).padLeft(8, '0')}-0000-4000-8000-${n.toRadixString(16).padLeft(12, '0')}';
  }

  static T at<T>(List<T> xs, int i) => xs[i % xs.length];

  void addOnce(List<String> xs, String id) {
    if (!xs.contains(id)) xs.add(id);
  }

  Future<Product> product(int i) =>
      (db.select(db.products)..where((p) => p.id.equals(at(products, i)))).getSingle();
}

Future<World> buildWorld(int seed, Setup s, {AppDatabase? db}) async {
  final w = World(db ?? memoryDb(), seed);
  final d = w.db;
  for (final (who, maxPct) in [(Who.owner, 100.0), (Who.manager, 30.0), (Who.cashier, 5.0), (Who.storekeeper, 0.0)]) {
    final id = w.newSetupId();
    w.users[who] = id;
    await d.into(d.users).insert(UsersCompanion.insert(
        id: id, name: who.name, role: Role.values.byName(who.name).name, pinHash: 'h', pinSalt: 's',
        maxDiscountPercent: Value(maxPct)));
  }
  final owner = w.user(Who.owner);
  for (final (k, v) in [
    ('loyalty_enabled', s.loyalty ? '1' : '0'),
    ('loyalty_earn_percent', '${s.earnPct}'),
    ('loyalty_max_redeem_percent', '${s.maxRedeemPct}'),
    ('cash_rounding', '${s.rounding}'),
    ('allow_negative_stock', s.negativeStock ? '1' : '0'),
  ]) {
    await d.setSetting(k, v);
  }
  for (final (i, p) in s.products.indexed) {
    final id = w.newSetupId();
    w.products.add(id);
    await d.into(d.products).insert(ProductsCompanion.insert(
          id: id,
          name: 'P$i',
          price: p.price,
          costPrice: Value(p.cost),
          unit: Value(p.kg ? 'kg' : 'pcs'),
          trackStock: Value(p.track),
          allowNegativeStock: Value(p.minus),
          vatPercent: Value(p.vat),
          warrantyMonths: Value(p.warranty),
        ));
    if (p.track && p.stock > 0) {
      await w.stock.setStock(productId: id, newQty: p.kg ? p.stock / 2 : p.stock, reason: 'setup', userId: owner);
    }
  }
  for (final (i, c) in s.customers.indexed) {
    final id = w.newSetupId();
    w.customers.add(id);
    await d.into(d.customers).insert(CustomersCompanion.insert(
        id: id, name: 'C$i', debtLimit: Value(c.limit), discountPercent: Value(c.pct)));
    if (c.bonus > 0) await w.customerSvc.adjustBonus(customerId: id, delta: c.bonus, userId: owner, reason: 'setup');
  }
  for (var i = 0; i < s.suppliers; i++) {
    final id = w.newSetupId();
    w.suppliers.add(id);
    await d.into(d.suppliers).insert(SuppliersCompanion.insert(id: id, name: 'S$i'));
  }
  if (s.promoCode) {
    await d.into(d.promotions).insert(PromotionsCompanion.insert(
        id: w.newSetupId(), name: 'code', type: 'promo_code', value: 5, code: const Value('SALE5')));
  }
  if (s.productPromo) {
    await d.into(d.promotions).insert(PromotionsCompanion.insert(
        id: w.newSetupId(), name: 'p0', type: 'percent_product', value: 10, targetId: Value(w.products.first)));
  }
  w.shiftId = (await w.shifts.open(userId: owner, openingCash: s.openingCash)).id;
  return w;
}

// ---------------------------------------------------------------- commands

/// One command of a scenario.
sealed class Cmd {
  Cmd(this.who, {this.forced = false, this.probe = false});

  /// The acting user.
  final Who who;

  /// Built to be refused (bad input the service validates): a success fails
  /// the scenario.
  final bool forced;

  /// Hash the database before the command: a refusal must leave it equal.
  final bool probe;

  /// Command id (= document id) for commands that take one (I-3, roadmap
  /// §7.1 row 3); set by the generator.
  String? commandId;

  /// Kind for the statistics.
  String get kind;

  /// A repeat of this command must not change the database (it carries a
  /// command id, or the document's status refuses a second run).
  bool get repeatable => true;

  /// The command carries its command id, so its repeat finds the posted
  /// document (findExisting) instead of being validated again.
  bool get carriesCommandId => commandId != null;

  /// Set by [run] when the resolved targets make the command one that must
  /// be refused although the generator did not know it.
  bool get expectRefusal => forced;

  final _pins = <String, String>{};

  /// Forgets the targets of an earlier run (a new scenario run).
  void reset() => _pins.clear();

  /// The object of [xs] at [i] — resolved on the first run and kept, so a
  /// repeat acts on the same document.
  String pin(String key, List<String> xs, int i) => _pins.putIfAbsent(key, () => World.at(xs, i));

  CommandContext ctx(World w) => CommandContext(Actor.user(w.user(who)), commandId: commandId);

  /// Runs the command; returns a short outcome text.
  Future<String> run(World w);

  String get args;

  @override
  String toString() => '$kind(${who.name}${forced ? ', forced' : ''}${args.isEmpty ? '' : ', $args'})';
}

final class Checkout extends Cmd {
  Checkout(super.who,
      {required this.lines,
      required this.pay,
      this.customer,
      this.orderPct = 0,
      this.approver = false,
      this.rounding = false,
      this.promo = false,
      this.tenderExtra = 0,
      this.gift = 0,
      super.forced,
      super.probe});

  /// (product index, units): pcs → units, kg → units × 0.25.
  final List<(int, int)> lines;

  /// cash | card | transfer | mixed | debt | debt_all | bonus | gift | underpay
  final String pay;
  final int? customer;
  final double orderPct;
  final bool approver;
  final bool rounding;
  final bool promo;
  final int tenderExtra;
  final int gift;

  @override
  String get kind => 'checkout';

  @override
  String get args => 'lines=${lines.map((l) => 'product#${l.$1}x${l.$2}').join('+')}, pay=$pay'
      '${customer == null ? '' : ', customer#$customer'}${orderPct > 0 ? ', discount=$orderPct%' : ''}'
      '${approver ? ', approver=manager' : ''}${rounding ? ', rounding' : ''}${promo ? ', promo' : ''}'
      '${tenderExtra > 0 ? ', tender+$tenderExtra' : ''}${pay == 'gift' ? ', gift#$gift' : ''}';

  bool _refuse = false;
  @override
  bool get expectRefusal => _refuse;

  @override
  Future<String> run(World w) async {
    _refuse = false;
    final cart = <CheckoutLine>[];
    for (final (pi, units) in lines) {
      final p = await w.product(pi);
      cart.add(CheckoutLine(
          productId: p.id, qty: p.unit == 'kg' ? units * 0.25 : units.toDouble(), unitPrice: p.price, basePrice: p.price));
    }
    final customerId = customer == null || w.customers.isEmpty ? null : World.at(w.customers, customer!);
    final cashOnly = const {'cash', 'underpay'}.contains(pay);
    CheckoutRequest req(List<PaymentInput> payments) => CheckoutRequest(
          lines: cart,
          payments: payments,
          cashierId: w.user(who),
          shiftId: w.shiftId,
          customerId: customerId,
          promoCode: promo ? 'SALE5' : null,
          manualOrderDiscountPercent: orderPct,
          discountApprovedBy: approver ? w.user(Who.manager) : null,
          applyCashRounding: rounding && cashOnly,
        );
    final total = (await w.saleSvc.quote(req(const []))).total;
    final payments = <PaymentInput>[];
    void cash(int amount) {
      if (amount > 0 || payments.isEmpty) payments.add(PaymentInput('cash', amount + tenderExtra));
    }

    switch (pay) {
      case 'card' || 'transfer':
        payments.add(PaymentInput(pay, total));
      case 'mixed':
        payments.add(PaymentInput('card', total ~/ 2));
        cash(total - total ~/ 2);
      case 'debt' || 'debt_all':
        final debt = pay == 'debt_all' ? total : total ~/ 2;
        payments.add(PaymentInput('debt', debt));
        cash(total - debt);
      case 'bonus':
        final c = customerId == null
            ? null
            : await (w.db.select(w.db.customers)..where((t) => t.id.equals(customerId))).getSingle();
        final b = c == null ? 0 : min(c.bonusBalance, total ~/ 2);
        if (b > 0) payments.add(PaymentInput('bonus', b));
        cash(total - b);
      case 'gift':
        if (w.giftCodes.isEmpty) {
          cash(total);
        } else {
          final code = pin('giftCodes', w.giftCodes, gift);
          final card = await (w.db.select(w.db.giftCards)..where((g) => g.code.equals(code))).getSingle();
          final g = min(max(card.balance, 0), total);
          if (g > 0) payments.add(PaymentInput('gift_card', g, reference: code));
          cash(total - g);
        }
      case 'underpay':
        _refuse = total > 0;
        payments.add(PaymentInput('cash', max(0, total - 1)));
      default:
        cash(total);
    }
    final r = await w.saleSvc.checkout(req(payments), ctx: ctx(w));
    w.addOnce(w.sales, r.sale.id);
    return 'sale#${w.sales.indexOf(r.sale.id)} total=${r.sale.total} change=${r.changeDue}';
  }
}

final class ReturnCmd extends Cmd {
  ReturnCmd(super.who,
      {required this.sale, required this.mask, required this.quarters, required this.method, this.restock = true,
      super.forced, super.probe});
  final int sale;
  final int mask;

  /// Part of the remaining quantity, in quarters (1..4).
  final int quarters;
  final String method;
  final bool restock;

  @override
  String get kind => 'return';
  @override
  String get args => 'sale#$sale, lines=$mask, $quarters/4, refund=$method${restock ? '' : ', no restock'}';

  @override
  Future<String> run(World w) async {
    if (w.sales.isEmpty) return 'noop';
    final saleId = pin('sales', w.sales, sale);
    final items = await (w.db.select(w.db.saleItems)
          ..where((i) => i.saleId.equals(saleId))
          ..orderBy([(i) => OrderingTerm.asc(i.rowId)]))
        .get();
    final lines = <ReturnLineInput>[];
    for (final (i, it) in items.indexed) {
      if ((mask >> (i % 8)) & 1 == 0 && lines.isNotEmpty) continue;
      final rest = it.qty - it.returnedQty;
      if (forced) {
        lines.add(ReturnLineInput(it.id, rest + 1));
        break;
      }
      if (rest <= 1e-9) continue;
      final whole = rest == rest.roundToDouble();
      final q = whole ? max(1, (rest * quarters / 4).floor()).toDouble() : (rest * quarters / 4 * 1000).roundToDouble() / 1000;
      lines.add(ReturnLineInput(it.id, q <= 0 ? rest : q));
    }
    if (lines.isEmpty) lines.add(ReturnLineInput(items.first.id, 1));
    final refundMethod = forced ? method : await _method(w, saleId, items, lines);
    final r = await w.saleSvc.returnItems(
        saleId: saleId,
        lines: lines,
        refundMethod: refundMethod,
        userId: w.user(who),
        shiftId: w.openShiftId,
        reason: 'r',
        restock: restock,
        ctx: ctx(w));
    return 'return total=${r.total}${refundMethod == method ? '' : ' by $refundMethod'}';
  }

  /// The generated method, kept within the Э0 refund rules (CANON §22 #2)
  /// so that returns keep posting: a refund to debt is capped by the open
  /// debt and a cash refund by the drawer (else a card refund); a transfer
  /// of a receipt paid by one gift card goes back to that card while it
  /// paid enough. Uses no random draw, so the seeds keep their commands.
  Future<String> _method(World w, String saleId, List<SaleItem> items, List<ReturnLineInput> lines) async {
    final byId = {for (final i in items) i.id: i};
    var total = 0;
    for (final l in lines) {
      final it = byId[l.saleItemId]!;
      final available = it.qty - it.returnedQty;
      if (l.qty > available + 1e-9) return method; // refused anyway
      final already = (await w.db
              .customSelect('SELECT COALESCE(SUM(amount), 0) AS s FROM return_items WHERE sale_item_id = ? AND deleted_at IS NULL',
                  variables: [Variable.withString(it.id)])
              .getSingle())
          .read<int>('s');
      final isLast = (available - l.qty).abs() < 1e-9;
      final cumulative = isLast ? it.total : (it.total * (it.returnedQty + l.qty) / it.qty).round();
      total += max(0, min(it.total - already, cumulative - already));
    }
    final sale = await (w.db.select(w.db.sales)..where((s) => s.id.equals(saleId))).getSingle();
    switch (method) {
      case 'debt' when sale.customerId != null:
        final c = await (w.db.select(w.db.customers)..where((t) => t.id.equals(sale.customerId!))).getSingle();
        return total > max(0, c.debtBalance) ? 'card' : method;
      case 'cash' when w.openShiftId != null:
        final cash = (await w.shifts.report(w.openShiftId!)).expectedCash;
        return total > cash ? 'card' : method;
      case 'transfer':
        final pays = await (w.db.select(w.db.salePayments)..where((p) => p.saleId.equals(saleId))).get();
        final gift = pays.where((p) => p.method == 'gift_card').toList();
        if (gift.length != 1) return method;
        final refunded = await (w.db.select(w.db.returns)
              ..where((r) => r.saleId.equals(saleId) & r.refundMethod.equals('gift_card') & r.deletedAt.isNull()))
            .get();
        return total <= gift.single.amount - refunded.fold<int>(0, (a, r) => a + r.total) ? 'gift_card' : method;
      default:
        return method;
    }
  }
}

final class VoidCmd extends Cmd {
  VoidCmd(super.who, {required this.sale, super.forced, super.probe});
  final int sale;
  @override
  String get kind => 'void';
  @override
  String get args => 'sale#$sale';
  @override
  Future<String> run(World w) async {
    if (w.sales.isEmpty) return 'noop';
    await w.saleSvc.voidSale(pin('sales', w.sales, sale), userId: w.user(who), reason: forced ? ' ' : 'v', shiftId: w.openShiftId);
    return 'voided';
  }
}

final class Exchange extends Cmd {
  Exchange(super.who, this.back, this.sell, {super.probe});
  final ReturnCmd back;
  final Checkout sell;
  @override
  String get kind => 'exchange';
  @override
  bool get repeatable => back.commandId != null && sell.commandId != null;
  @override
  bool get carriesCommandId => repeatable;
  @override
  String get args => '$back then $sell';
  @override
  void reset() {
    super.reset();
    back.reset();
    sell.reset();
  }

  @override
  Future<String> run(World w) async => '${await back.run(w)}; ${await sell.run(w)}';
}

final class PayDebt extends Cmd {
  PayDebt(super.who, {required this.customer, required this.quarters, required this.method, super.forced, super.probe});
  final int customer;
  final int quarters;
  final String method;
  @override
  String get kind => 'payDebt';
  @override
  String get args => 'customer#$customer, $quarters/4, $method';
  @override
  Future<String> run(World w) async {
    if (w.customers.isEmpty) return 'noop';
    final id = World.at(w.customers, customer);
    final c = await (w.db.select(w.db.customers)..where((t) => t.id.equals(id))).getSingle();
    final amount = forced ? 0 : max(1, c.debtBalance * quarters ~/ 4);
    await w.customerSvc.payDebt(
        customerId: id, amount: amount, method: method, userId: w.user(who), shiftId: w.openShiftId, ctx: ctx(w));
    return 'paid $amount';
  }
}

final class AdjustBonus extends Cmd {
  AdjustBonus(super.who, {required this.customer, required this.delta, super.probe});
  final int customer;
  final int delta;
  @override
  String get kind => 'adjustBonus';
  @override
  String get args => 'customer#$customer, $delta';
  @override
  Future<String> run(World w) async {
    if (w.customers.isEmpty) return 'noop';
    await w.customerSvc.adjustBonus(
        customerId: World.at(w.customers, customer), delta: delta, userId: w.user(who), reason: 'b', ctx: ctx(w));
    return 'ok';
  }
}

final class Receipt extends Cmd {
  Receipt(super.who, {required this.lines, this.supplier, super.forced, super.probe});

  /// (product index, units, unit cost, new price or 0).
  final List<(int, int, int, int)> lines;
  final int? supplier;
  @override
  String get kind => 'receipt';
  @override
  String get args => 'lines=${lines.map((l) => 'product#${l.$1}x${l.$2}@${l.$3}${l.$4 > 0 ? '->${l.$4}' : ''}').join('+')}'
      '${supplier == null ? '' : ', supplier#$supplier'}';
  @override
  Future<String> run(World w) async {
    final input = <ReceiptLineInput>[];
    for (final (pi, units, cost, price) in lines) {
      final p = await w.product(pi);
      input.add(ReceiptLineInput(
          productId: p.id,
          qty: p.unit == 'kg' ? units * 0.5 : units.toDouble(),
          unitCost: forced ? -1 : cost,
          newPrice: price > 0 ? price : null));
    }
    final r = await w.receiptSvc.post(
        lines: input,
        supplierId: supplier == null || w.suppliers.isEmpty ? null : World.at(w.suppliers, supplier!),
        userId: w.user(who),
        ctx: ctx(w));
    w.addOnce(w.receipts, r.id);
    return 'receipt#${w.receipts.indexOf(r.id)} total=${r.total}';
  }
}

final class ReverseReceipt extends Cmd {
  ReverseReceipt(super.who, {required this.receipt, super.forced, super.probe});
  final int receipt;
  @override
  String get kind => 'reverseReceipt';
  @override
  String get args => 'receipt#$receipt';
  @override
  Future<String> run(World w) async {
    if (w.receipts.isEmpty) return 'noop';
    await w.receiptSvc.reverse(pin('receipts', w.receipts, receipt), reason: forced ? ' ' : 'x', userId: w.user(who));
    return 'reversed';
  }
}

final class OrderDraft extends Cmd {
  OrderDraft(super.who, {required this.supplier, required this.lines, required this.send, super.probe});
  final int supplier;
  final List<(int, int)> lines;
  final bool send;
  @override
  String get kind => 'orderDraft';
  @override
  bool get repeatable => false;
  @override
  String get args => 'supplier#$supplier, ${lines.map((l) => 'product#${l.$1}x${l.$2}').join('+')}${send ? ', send' : ''}';
  @override
  Future<String> run(World w) async {
    if (w.suppliers.isEmpty) return 'noop';
    final input = <PoLineInput>[];
    for (final (pi, units) in lines) {
      final p = await w.product(pi);
      if (input.any((l) => l.productId == p.id)) continue;
      input.add(PoLineInput(productId: p.id, qty: units.toDouble(), unitCost: 200 + 50 * units));
    }
    final id = await w.purchasing
        .saveDraftOrder(supplierId: World.at(w.suppliers, supplier), lines: input, userId: w.user(who));
    w.orders.add(id);
    if (send) await w.purchasing.markOrdered(id, userId: w.user(who));
    return 'order#${w.orders.length - 1}';
  }
}

final class ReceiveOrder extends Cmd {
  ReceiveOrder(super.who, {required this.order, required this.quarters, super.probe});
  final int order;
  final int quarters;
  @override
  String get kind => 'receiveOrder';

  /// No command id (OQ-E4-28): a repeat receives the rest again.
  @override
  bool get repeatable => false;
  @override
  String get args => 'order#$order, $quarters/4';
  @override
  Future<String> run(World w) async {
    if (w.orders.isEmpty) return 'noop';
    final id = pin('orders', w.orders, order);
    final items = await (w.db.select(w.db.purchaseOrderItems)
          ..where((i) => i.orderId.equals(id) & i.deletedAt.isNull())
          ..orderBy([(i) => OrderingTerm.asc(i.rowId)]))
        .get();
    final lines = [
      for (final it in items)
        if (it.qty - it.receivedQty > 1e-9)
          ReceiveLineInput(itemId: it.id, qty: max(1, ((it.qty - it.receivedQty) * quarters / 4).floor()).toDouble()),
    ];
    if (lines.isEmpty && items.isNotEmpty) lines.add(ReceiveLineInput(itemId: items.first.id, qty: 1));
    final r = await w.purchasing.receiveOrderDoc(id, lines, userId: w.user(who));
    w.addOnce(w.receipts, r.receipt.id);
    return 'receipt#${w.receipts.indexOf(r.receipt.id)}';
  }
}

final class SupplierPay extends Cmd {
  SupplierPay(super.who,
      {required this.supplier, required this.amount, required this.method, this.overpay = false, super.forced, super.probe});
  final int supplier;
  final int amount;
  final String method;
  final bool overpay;
  @override
  String get kind => 'supplierPay';
  @override
  String get args => 'supplier#$supplier, $amount $method${overpay ? ', overpay' : ''}';
  @override
  Future<String> run(World w) async {
    if (w.suppliers.isEmpty) return 'noop';
    final id = await w.ledger.pay(
        supplierId: World.at(w.suppliers, supplier),
        amount: forced ? 0 : amount,
        method: method,
        shiftId: w.openShiftId,
        userId: w.user(who),
        allowOverpay: overpay,
        ctx: ctx(w));
    w.addOnce(w.supplierPayments, id);
    return 'payment#${w.supplierPayments.indexOf(id)}';
  }
}

final class CancelSupplierPay extends Cmd {
  CancelSupplierPay(super.who, {required this.payment, super.probe});
  final int payment;
  @override
  String get kind => 'cancelSupplierPay';
  @override
  String get args => 'payment#$payment';
  @override
  Future<String> run(World w) async {
    if (w.supplierPayments.isEmpty) return 'noop';
    await w.ledger.cancelPayment(pin('supplierPayments', w.supplierPayments, payment), reason: 'c', userId: w.user(who));
    return 'cancelled';
  }
}

final class SupplierAdjust extends Cmd {
  SupplierAdjust(super.who, {required this.supplier, required this.amount, super.forced, super.probe});
  final int supplier;
  final int amount;
  @override
  String get kind => 'supplierAdjust';
  @override
  String get args => 'supplier#$supplier, $amount';
  @override
  Future<String> run(World w) async {
    if (w.suppliers.isEmpty) return 'noop';
    final b = await w.ledger
        .adjust(World.at(w.suppliers, supplier), forced ? 0 : amount, reason: 'a', userId: w.user(who), ctx: ctx(w));
    return 'balance=$b';
  }
}

final class WriteOff extends Cmd {
  WriteOff(super.who, {required this.product, required this.units, super.forced, super.probe});
  final int product;
  final int units;
  @override
  String get kind => 'writeOff';
  @override
  String get args => 'product#$product x$units';
  @override
  Future<String> run(World w) async {
    final p = await w.product(product);
    // The stock screens list tracked goods only (OQ-E4-31: a write-off of an
    // untracked product writes only its audit row).
    if (!p.trackStock) return 'noop';
    await w.stock.writeOff(
        productId: p.id,
        qty: forced ? 0 : (p.unit == 'kg' ? units * 0.25 : units.toDouble()),
        reason: 'w',
        userId: w.user(who),
        ctx: ctx(w));
    return 'ok';
  }
}

final class SetStock extends Cmd {
  SetStock(super.who, {required this.product, required this.qty, super.probe});
  final int product;
  final int qty;
  @override
  String get kind => 'setStock';
  @override
  String get args => 'product#$product =$qty';
  @override
  Future<String> run(World w) async {
    final p = await w.product(product);
    if (!p.trackStock) return 'noop';
    final same = p.stockQty == qty.toDouble();
    await w.stock.setStock(productId: p.id, newQty: qty.toDouble(), reason: 's', userId: w.user(who), ctx: ctx(w));
    // Setting the stock it already has writes nothing, so nothing records
    // the command id: a later repeat applies at the stock of then (OQ-E4-37).
    return same ? 'unchanged' : 'ok';
  }
}

final class CountDraft extends Cmd {
  CountDraft(super.who, {required this.products, required this.counted, super.probe});
  final List<int> products;
  final List<int> counted;
  @override
  String get kind => 'countDraft';
  @override
  bool get repeatable => false;
  @override
  String get args => 'products=${products.map((p) => '#$p').join(',')}, counted=$counted';
  @override
  Future<String> run(World w) async {
    final ids = {for (final p in products) World.at(w.products, p)}.toList();
    final id = await w.inventory.createCount(scope: CountScope.selected, productIds: ids, userId: w.user(who));
    w.counts.add(id);
    final items = await (w.db.select(w.db.inventoryCountItems)
          ..where((i) => i.countId.equals(id))
          ..orderBy([(i) => OrderingTerm.asc(i.rowId)]))
        .get();
    await w.inventory.saveCounted(id, {
      for (final (i, it) in items.indexed)
        if (i < counted.length && counted[i] >= 0) it.id: counted[i].toDouble(),
    });
    return 'count#${w.counts.length - 1}';
  }
}

final class CompleteCount extends Cmd {
  CompleteCount(super.who, {required this.count, super.probe});
  final int count;
  @override
  String get kind => 'completeCount';
  @override
  String get args => 'count#$count';
  @override
  Future<String> run(World w) async {
    if (w.counts.isEmpty) return 'noop';
    await w.stock.completeCount(pin('counts', w.counts, count), userId: w.user(who));
    return 'completed';
  }
}

final class GiftSell extends Cmd {
  GiftSell(super.who,
      {required this.code, required this.amount, required this.method, this.tenderExtra = 0, this.duplicateOf, super.probe})
      : super(forced: duplicateOf != null);
  final String code;
  final int amount;

  /// cash | card | transfer | mixed
  final String method;
  final int tenderExtra;

  /// Reuse the code of an existing card (must be refused).
  final int? duplicateOf;

  bool _dup = false;
  @override
  bool get expectRefusal => _dup;
  @override
  String get kind => 'giftSell';
  @override
  String get args => '$code $amount $method${tenderExtra > 0 ? ' tender+$tenderExtra' : ''}'
      '${duplicateOf == null ? '' : ', code of card#$duplicateOf'}';
  @override
  Future<String> run(World w) async {
    _dup = duplicateOf != null && w.giftCodes.isNotEmpty;
    final c = _dup ? pin('giftCodes', w.giftCodes, duplicateOf!) : code;
    final pays = switch (method) {
      'mixed' => [GiftSalePaymentInput('card', amount ~/ 2), GiftSalePaymentInput('cash', amount - amount ~/ 2)],
      _ => [GiftSalePaymentInput(method, amount)],
    };
    final hasCash = pays.any((p) => p.method == 'cash');
    final r = await w.gifts.sell(
        GiftCardSaleRequest(
            code: c,
            amount: amount,
            payments: pays,
            cashierId: w.user(who),
            shiftId: w.shiftId,
            cashTendered: hasCash && tenderExtra > 0
                ? pays.where((p) => p.method == 'cash').first.amount + tenderExtra
                : null),
        ctx: ctx(w));
    w.addOnce(w.giftSales, r.saleId);
    w.addOnce(w.giftCodes, r.giftCard.code);
    return 'giftSale#${w.giftSales.indexOf(r.saleId)}';
  }
}

final class GiftVoid extends Cmd {
  GiftVoid(super.who, {required this.sale, super.probe});
  final int sale;
  @override
  String get kind => 'giftVoid';
  @override
  String get args => 'giftSale#$sale';
  @override
  Future<String> run(World w) async {
    if (w.giftSales.isEmpty) return 'noop';
    await w.gifts.voidSale(pin('giftSales', w.giftSales, sale), reason: 'g', userId: w.user(who), shiftId: w.openShiftId);
    return 'voided';
  }
}

final class CashMove extends Cmd {
  CashMove(super.who, {required this.cashKind, required this.amount, super.forced, super.probe});
  final String cashKind;
  final int amount;
  @override
  String get kind => 'cash.$cashKind';
  @override
  String get args => '$amount';
  @override
  Future<String> run(World w) async {
    await w.shifts.cashMovement(
        shiftId: w.shiftId, kind: cashKind, amount: forced ? 0 : amount, userId: w.user(who), reason: 'm', ctx: ctx(w));
    return 'ok';
  }
}

final class CloseShift extends Cmd {
  CloseShift(super.who, {required this.diff, super.probe});
  final int diff;
  @override
  String get kind => 'closeShift';
  @override
  String get args => 'counted=expected${diff >= 0 ? '+' : ''}$diff';
  @override
  Future<String> run(World w) async {
    final shift = _pins.putIfAbsent('shift', () => w.shiftId);
    final expected = (await w.shifts.report(shift)).expectedCash;
    final r = await w.shifts.close(shiftId: shift, userId: w.user(who), countedCash: max(0, expected + diff));
    if (shift == w.shiftId) w.shiftOpen = false;
    return 'closed expected=${r.expectedCash}';
  }
}

final class OpenShift extends Cmd {
  OpenShift(super.who, {required this.opening, super.probe});
  final int opening;
  @override
  String get kind => 'openShift';
  @override
  String get args => '$opening';
  @override
  Future<String> run(World w) async {
    final s = await w.shifts.open(userId: w.user(who), openingCash: opening, ctx: ctx(w));
    w.shiftId = s.id;
    w.shiftOpen = s.status == 'open';
    return 'shift #${s.number}';
  }
}

/// The same command object again (same data, same command id): I-3.
final class Repeat extends Cmd {
  Repeat(this.of) : super(of.who, probe: true);
  final Cmd of;
  @override
  String get kind => 'repeat';
  @override
  String get args => '$of';
  @override
  Future<String> run(World w) => of.run(w);
}

/// Self-check of the harness (never generated): [inner] runs with its
/// command id the first time and with a fresh id afterwards, as if its
/// poster's findExisting were broken. A repeat of it must fail I-3.
final class LostIdProbe extends Cmd {
  LostIdProbe(this.inner) : super(inner.who) {
    commandId = inner.commandId;
  }
  final Cmd inner;
  var _runs = 0;
  @override
  String get kind => 'lostId';
  @override
  String get args => '$inner';
  @override
  void reset() {
    super.reset();
    inner.reset();
    inner.commandId = commandId;
    _runs = 0;
  }

  @override
  Future<String> run(World w) {
    if (_runs++ > 0) inner.commandId = '00000000-0000-4000-8000-00000000f${_runs.toString().padLeft(3, '0')}';
    return inner.run(w);
  }
}

// ---------------------------------------------------------------- generator

/// Generates [steps] commands from [r].
List<Cmd> generate(Random r, int steps, {required int seed}) {
  final out = <Cmd>[];
  var ids = 0, codes = 0;
  String cid() {
    ids++;
    return '${seed.toRadixString(16).padLeft(8, '0')}-c0de-4000-8000-${ids.toRadixString(16).padLeft(12, '0')}';
  }

  T pick<T>(List<T> xs) => xs[r.nextInt(xs.length)];
  bool chance(int pct) => r.nextInt(100) < pct;
  int idx() => r.nextInt(64);
  Who role(List<Who> natural) => chance(8) ? pick(Who.values) : pick(natural);
  bool probe() => chance(10);
  const pos = [Who.owner, Who.manager, Who.cashier];
  const back = [Who.owner, Who.manager];
  const store = [Who.owner, Who.storekeeper, Who.manager];

  Checkout checkout() {
    final pay = pick(const ['cash', 'cash', 'cash', 'card', 'transfer', 'mixed', 'debt', 'debt_all', 'bonus', 'gift', 'underpay']);
    final pct = chance(25) ? pick(const [3.0, 10.0, 25.0, 40.0]) : 0.0;
    return Checkout(role(pos),
        lines: [for (var i = 0, n = 1 + r.nextInt(3); i < n; i++) (idx(), 1 + r.nextInt(3))],
        pay: pay,
        customer: pay.startsWith('debt') || pay == 'bonus' || chance(40) ? idx() : null,
        orderPct: pct,
        approver: pct > 0 && chance(60),
        rounding: chance(50),
        promo: chance(20),
        tenderExtra: chance(30) ? pick(const [10, 500, 1000]) : 0,
        gift: idx(),
        forced: pay == 'underpay',
        probe: pay == 'underpay' || probe())
      ..commandId = cid();
  }

  ReturnCmd ret() {
    final forced = chance(8);
    return ReturnCmd(role(back),
        sale: idx(),
        mask: r.nextInt(256),
        quarters: 1 + r.nextInt(4),
        method: pick(const ['cash', 'cash', 'card', 'transfer', 'debt', 'bonus']),
        restock: chance(80),
        forced: forced,
        probe: forced || probe())
      ..commandId = cid();
  }

  for (var i = 0; i < steps; i++) {
    // ~15 % repeats of an earlier repeatable command (I-3).
    final earlier = [for (final c in out) if (c.repeatable && c is! Repeat) c];
    if (earlier.isNotEmpty && chance(15)) {
      out.add(Repeat(pick(earlier)));
      continue;
    }
    final roll = r.nextInt(100);
    Cmd c;
    if (roll < 26) {
      c = checkout();
    } else if (roll < 36) {
      c = ret();
    } else if (roll < 39) {
      c = Exchange(Who.owner, ret(), checkout(), probe: probe());
    } else if (roll < 44) {
      final forced = chance(10);
      c = VoidCmd(role(back), sale: idx(), forced: forced, probe: forced || probe());
    } else if (roll < 49) {
      final forced = chance(10);
      c = PayDebt(role(back), customer: idx(), quarters: 1 + r.nextInt(4), method: pick(const ['cash', 'card']),
          forced: forced, probe: forced || probe())
        ..commandId = cid();
    } else if (roll < 51) {
      c = AdjustBonus(role(back), customer: idx(), delta: pick(const [-3000, -500, 200, 1000]), probe: probe())
        ..commandId = cid();
    } else if (roll < 58) {
      final forced = chance(8);
      c = Receipt(role(store),
          lines: [
            for (var j = 0, n = 1 + r.nextInt(3); j < n; j++)
              (idx(), 1 + r.nextInt(10), pick(const [0, 150, 333, 450, 700]), chance(20) ? pick(const [600, 1100, 1999]) : 0)
          ],
          supplier: chance(70) ? idx() : null,
          forced: forced,
          probe: forced || probe())
        ..commandId = cid();
    } else if (roll < 61) {
      final forced = chance(10);
      c = ReverseReceipt(role(store), receipt: idx(), forced: forced, probe: forced || probe());
    } else if (roll < 63) {
      c = OrderDraft(role(store),
          supplier: idx(), lines: [for (var j = 0, n = 1 + r.nextInt(2); j < n; j++) (idx(), 1 + r.nextInt(6))], send: chance(60));
    } else if (roll < 66) {
      c = ReceiveOrder(role(store), order: idx(), quarters: 1 + r.nextInt(4), probe: probe());
    } else if (roll < 70) {
      final forced = chance(8);
      c = SupplierPay(role(back),
          supplier: idx(),
          amount: pick(const [100, 1000, 2500, 10000]),
          method: pick(const ['cash', 'card', 'transfer']),
          overpay: chance(50),
          forced: forced,
          probe: forced || probe())
        ..commandId = cid();
    } else if (roll < 72) {
      c = CancelSupplierPay(role(back), payment: idx(), probe: probe());
    } else if (roll < 73) {
      final forced = chance(15);
      c = SupplierAdjust(Who.owner, supplier: idx(), amount: pick(const [-700, 500, 1200]), forced: forced, probe: forced || probe())
        ..commandId = cid();
    } else if (roll < 77) {
      final forced = chance(10);
      c = WriteOff(role(store), product: idx(), units: 1 + r.nextInt(3), forced: forced, probe: forced || probe())
        ..commandId = cid();
    } else if (roll < 80) {
      c = SetStock(role(store), product: idx(), qty: r.nextInt(20), probe: probe())..commandId = cid();
    } else if (roll < 82) {
      c = CountDraft(role(store),
          products: [for (var j = 0, n = 1 + r.nextInt(3); j < n; j++) idx()],
          counted: [for (var j = 0; j < 3; j++) chance(15) ? -1 : r.nextInt(15)]);
    } else if (roll < 84) {
      c = CompleteCount(role(store), count: idx(), probe: probe());
    } else if (roll < 88) {
      final dup = chance(10) ? idx() : null;
      c = GiftSell(role(pos),
          code: 'PG${seed % 100000}N${codes++}',
          amount: pick(const [1000, 5000, 10000]),
          method: pick(const ['cash', 'card', 'transfer', 'mixed']),
          tenderExtra: chance(30) ? 500 : 0,
          duplicateOf: dup,
          probe: dup != null || probe())
        ..commandId = cid();
    } else if (roll < 90) {
      c = GiftVoid(role(back), sale: idx(), probe: probe());
    } else if (roll < 95) {
      final forced = chance(8);
      c = CashMove(role(pos),
          cashKind: pick(const ['pay_in', 'pay_out', 'expense', 'collection']),
          amount: pick(const [100, 1000, 5000, 50000]),
          forced: forced,
          probe: forced || probe())
        ..commandId = cid();
    } else if (roll < 98) {
      c = CloseShift(role(pos), diff: chance(70) ? 0 : pick(const [-500, 300]), probe: probe());
      // The next shift usually opens right away; sometimes commands run
      // with the shift closed first.
      if (chance(70)) {
        out.add(c);
        c = OpenShift(role(pos), opening: pick(const [0, 10000, 20000]), probe: probe())..commandId = cid();
      }
    } else {
      c = OpenShift(role(pos), opening: pick(const [0, 10000, 20000]), probe: probe())..commandId = cid();
    }
    out.add(c);
  }
  return out;
}

// ---------------------------------------------------------------- executor

/// What failed in a scenario.
final class Failure {
  Failure(this.kind, this.step, this.message);

  /// `crash:<type>`, `atomicity`, `I-3`, `forced-accepted`, `invariant:<ids>`.
  final String kind;

  /// Step index (null: the end-of-scenario invariant check).
  final int? step;
  final String message;

  @override
  String toString() => '$kind${step == null ? '' : ' at step $step'}: $message';
}

final class StepLog {
  StepLog(this.index, this.cmd, this.outcome);
  final int index;
  final Cmd cmd;
  final String outcome;
  @override
  String toString() => '${index.toString().padLeft(3, '0')} $cmd -> $outcome';
}

final class ScenarioResult {
  ScenarioResult(this.seed, this.setup, this.log, this.failure, this.stats, this.notes);
  final int seed;
  final Setup setup;
  final List<StepLog> log;
  final Failure? failure;

  /// kind → (ok, refused).
  final Map<String, (int, int)> stats;

  /// Report-only invariant findings.
  final List<InvariantViolation> notes;

  String get trace => [setup.toString(), ...log.map((l) => l.toString())].join('\n');
}

/// Runs the commands of scenario [seed] ([cmds] overrides the generated ones,
/// e.g. a shrunk trace).
Future<ScenarioResult> runScenario(int seed, {int steps = 30, List<Cmd>? cmds, AppDatabase? db, Setup? fixed}) async {
  registerInvariants();
  final r = Random(seed);
  final generated = Setup(r);
  final setup = fixed ?? generated;
  final commands = cmds ?? generate(r, steps, seed: seed);
  for (final c in commands) {
    c.reset();
  }
  final w = await buildWorld(seed, setup, db: db);
  final log = <StepLog>[];
  final stats = <String, (int, int)>{};
  Failure? failure;
  final succeeded = Set<Cmd>.identity();
  void count(String k, bool ok) {
    final (a, b) = stats[k] ?? (0, 0);
    stats[k] = ok ? (a + 1, b) : (a, b + 1);
  }

  try {
    for (var i = 0; i < commands.length && failure == null; i++) {
      final c = commands[i];
      final before = c.probe ? await rawDump(w.db) : null;
      try {
        final out = await c.run(w);
        log.add(StepLog(i, c, out));
        if (out == 'noop' || out.startsWith('noop;')) {
          count('noop', true);
          continue;
        }
        count(c.kind, true);
        // A command that changed nothing left no trace of its id: its
        // repeat is a first run (OQ-E4-37).
        final first = out == 'unchanged' || succeeded.add(c is Repeat ? c.of : c);
        if (c is Repeat && !first && c.of.repeatable && out != 'noop') {
          // Whatever it returned, the repeat must not have changed anything.
          final after = await rawDump(w.db);
          if (after != before) failure = Failure('I-3', i, 'repeat of ${c.of} changed the database\n${_firstDiff(before!, after)}');
        } else if (c.expectRefusal || (c is Repeat && c.of.expectRefusal)) {
          failure = Failure('forced-accepted', i, '$c was built to be refused but succeeded: $out');
        }
      } on BusinessException catch (e) {
        log.add(StepLog(i, c, 'refused: ${e.code ?? ''} ${e.message}'));
        count(c.kind, false);
        // I-3 (SA ПР-104, plan_engine §7): a repeat of a command that carries
        // a command id and already succeeded must return the posted document,
        // not be refused by a validation that its first run passed. Commands
        // without an id keep their status refusal (OQ-E4-10). `already_posted`
        // means the probe found the document: the harness re-resolved a
        // target (e.g. the open shift) that changed since the first run.
        if (c is Repeat && c.of.carriesCommandId && succeeded.contains(c.of) && e.code != ErrorCodes.alreadyPosted) {
          failure = Failure('I-3', i, 'repeat of ${c.of} was refused: ${e.code ?? ''} ${e.message}');
        }
        if (before != null && c is! Exchange && !(c is Repeat && c.of is Exchange)) {
          final after = await rawDump(w.db);
          if (after != before) failure = Failure('atomicity', i, 'refused $c changed the database\n${_firstDiff(before, after)}');
        }
      } catch (e, st) {
        log.add(StepLog(i, c, 'CRASH ${e.runtimeType}: $e'));
        failure = Failure('crash:${e.runtimeType}', i, '$e\n$st');
      }
    }
    final report = await Invariants.verifyAll(w.db);
    if (failure == null && !report.isClean) {
      final ids = {for (final v in report.violations) v.invariant}.toList()..sort();
      failure = Failure('invariant:${ids.join(',')}', null, report.violations.join('\n'));
    }
    return ScenarioResult(seed, setup, log, failure, stats, report.notes);
  } finally {
    if (db == null) await w.db.close();
  }
}

String _firstDiff(String a, String b) {
  Map<String, List<String>> tables(String dump) {
    final out = <String, List<String>>{};
    var t = '';
    for (final l in dump.split('\n')) {
      if (l.startsWith('## ')) {
        t = l.split(' ')[1];
        out[t] = [];
      } else if (l.isNotEmpty) {
        out[t]!.add(l);
      }
    }
    return out;
  }

  final ta = tables(a), tb = tables(b);
  final out = <String>[];
  for (final t in {...ta.keys, ...tb.keys}) {
    final x = ta[t] ?? const <String>[], y = tb[t] ?? const <String>[];
    final gone = [for (final l in x) if (!y.contains(l)) l];
    final added = [for (final l in y) if (!x.contains(l)) l];
    if (gone.isEmpty && added.isEmpty) continue;
    out.add('## $t');
    out.addAll([for (final l in gone.take(4)) '  - $l', for (final l in added.take(4)) '  + $l']);
  }
  return out.join('\n');
}

/// Removes steps while the scenario still fails with the same kind
/// (remove-one-step, from the end, until no step can go). [budget] caps the
/// re-runs.
Future<ScenarioResult> shrink(ScenarioResult failed, List<Cmd> cmds, {int budget = 150}) async {
  var best = cmds;
  var result = failed;
  final kind = failed.failure!.kind;
  var progress = true;
  while (progress && budget > 0) {
    progress = false;
    for (var i = best.length - 1; i >= 0 && budget > 0; i--) {
      final candidate = [...best]..removeAt(i);
      budget--;
      final r = await runScenario(failed.seed, cmds: candidate);
      if (r.failure?.kind == kind) {
        best = candidate;
        result = r;
        progress = true;
      }
    }
  }
  return result;
}

/// The generated commands of [seed] (to shrink).
List<Cmd> commandsOf(int seed, int steps) {
  final r = Random(seed);
  Setup(r);
  return generate(r, steps, seed: seed);
}
