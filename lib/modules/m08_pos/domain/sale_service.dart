import 'dart:math';

import 'package:drift/drift.dart';

import '../../../core/db/database.dart';
import '../../../core/doc_number.dart';
import '../../../core/events/event_names.dart';
import '../../../core/money.dart';
import '../../../l10n/l10n.dart';
import '../../../domain/errors.dart';
import '../../m11_marketing/domain/gift_card_writer.dart';
import '../../m11_marketing/domain/pricing.dart';
import '../../m06_stock/domain/imei/imei_ledger.dart';
import '../../m06_stock/domain/imei/imei_postings.dart';
import '../../m06_stock/domain/imei/imei_rules.dart';
import '../../m06_stock/domain/stock_ledger_writer.dart';
import '../../m06_stock/domain/stock_service.dart';
import '../../../core/db/imei_state.dart';
import '../../m12_credit/domain/customer_ledger_writer.dart';
import '../../../core/registries/audit_codes.g.dart';
import '../../../core/registries/effect_kinds.g.dart';
import '../../../core/registries/error_codes.g.dart';
import '../../../core/registries/permission_catalog.g.dart';
import '../../../core/ids/effect_key.dart' show mirrorOf;
import '../../../domain/posting/audit_writer.dart';
import '../../../domain/posting/command_context.dart';
import '../../../domain/posting/document_poster.dart';
import '../../../domain/posting/drawer_port.dart';
import '../../../domain/posting/effects.dart';
import '../../../domain/posting/event_outbox.dart';
import '../../../domain/posting/posting_guard.dart';
import '../../../domain/posting/posting_plan.dart';
import '../../../domain/posting/posting_registry.dart';
import '../../../domain/posting/reversal.dart';
import '../../../domain/posting/session_snapshots.dart';
import '../../m03_access/domain/access_rules.dart' show exceeds;
import '../../m03_access/domain/approval_service.dart' show ApprovalGrant, ApprovalService, approvedByDetails;
import '../../m03_access/domain/permission_guard.dart';

part 'sale_poster.dart';
part 'void_poster.dart';

const paymentMethods = ['cash', 'card', 'transfer', 'bonus', 'debt', 'gift_card'];

/// Payment method name in [l] (default: UI language; pass the receipt
/// language on printed documents).
String paymentMethodLabel(String m, [AppLocalizations? l]) {
  final t = l ?? L.current;
  return switch (m) {
    'cash' => t.payCash,
    'card' => t.payCard,
    'transfer' => t.payTransfer,
    'bonus' => t.payBonus,
    'debt' => t.payDebt,
    'gift_card' => t.payGiftCard,
    _ => m,
  };
}

/// Gift card codes are stored uppercase without separators.
String normalizeGiftCode(String raw) =>
    raw.toUpperCase().replaceAll(RegExp(r'[\s\-_]'), '');

class CheckoutLine {
  CheckoutLine({
    required this.productId,
    required this.qty,
    required this.unitPrice,
    this.manualDiscount = 0,
    this.basePrice,
    this.priceEditedBy,
    this.imei,
    this.imeiSkipped = false,
  });
  final String productId;
  final double qty;

  /// IMEI of the phone sold on this line (one phone per line: [qty] 1). The
  /// unit must be in stock; a phone in stock from before IMEIs were
  /// recorded is registered with the sale (`imei_postings.dart`). A product
  /// with IMEI units in a phone shop cannot be sold without it.
  final String? imei;

  /// The cashier chose «Без IMEI» when the till offered «Сканируйте IMEI»
  /// (`ImeiRules.atSale` = offer): audited with the sale.
  final bool imeiSkipped;
  /// Price used at the till (may be edited by users with editPrices).
  final int unitPrice;
  final int manualDiscount;

  /// Catalogue price when the line was added (the cart's `basePrice`); null
  /// for callers that do not track it. Together with [priceEditedBy] it lets
  /// the service check `pos.price.override` of the user who edited the price
  /// (OQ-P6: compared with the cart's own base price, not with today's
  /// catalogue price, which sync may have changed meanwhile).
  final int? basePrice;

  /// User who edited [unitPrice] away from [basePrice] (null: not edited, or
  /// a cart saved before E4).
  final String? priceEditedBy;
}

class PaymentInput {
  PaymentInput(this.method, this.amount, {this.reference});
  final String method;
  /// For cash this is the TENDERED amount (change is computed).
  final int amount;
  final String? reference;
}

class CheckoutRequest {
  CheckoutRequest({
    required this.lines,
    required this.payments,
    required this.cashierId,
    this.shiftId,
    this.registerId,
    this.sellerId,
    this.customerId,
    this.promoCode,
    this.manualOrderDiscountPercent = 0,
    this.manualOrderDiscountAmount = 0,
    this.note,
    this.debtDueDate,
    this.now,
    this.discountApprovedBy,
    this.applyCashRounding = false,
  });

  final List<CheckoutLine> lines;
  final List<PaymentInput> payments;
  final String cashierId;
  final String? shiftId;
  final String? registerId;
  final String? sellerId;
  final String? customerId;
  final String? promoCode;
  final double manualOrderDiscountPercent;
  final int manualOrderDiscountAmount;
  final String? note;
  final DateTime? debtDueDate;
  final DateTime? now;
  /// User id of the manager who approved manual discounts above the cashier's
  /// limit: display and audit data only since stage Э0 (§22 #1, OQ-E0-01).
  /// The approval itself is a `pos.discount.manual` grant in the command's
  /// context (PIN verified for this command).
  final String? discountApprovedBy;
  /// Round the total down by setting `cash_rounding` (step in minor units).
  /// Honoured only when every payment is cash (D-015).
  final bool applyCashRounding;
}

class CheckoutResult {
  CheckoutResult(this.sale, this.changeDue);
  final Sale sale;
  final int changeDue;
}

class ReturnLineInput {
  ReturnLineInput(this.saleItemId, this.qty);
  final String saleItemId;
  final double qty;
}

/// A return command (posted by the M09 `ReturnPoster`, registered as
/// `DocTypes.returns`; plan_engine §12.2).
final class ReturnCommand {
  const ReturnCommand({
    required this.saleId,
    required this.lines,
    required this.refundMethod,
    required this.userId,
    required this.at,
    this.shiftId,
    this.reason,
    this.restock = true,
  });
  final String saleId;

  /// The lines to return (qty > 0).
  final List<ReturnLineInput> lines;
  final String refundMethod;
  final String userId;
  final String? shiftId;
  final String? reason;
  final bool restock;

  /// Moment of the return (return period, timestamps).
  final DateTime at;
}

/// Loyalty program settings (settings table):
///  loyalty_enabled=1, loyalty_earn_percent=2, loyalty_max_redeem_percent=50
class LoyaltyConfig {
  LoyaltyConfig({this.enabled = false, this.earnPercent = 0, this.maxRedeemPercent = 0});
  final bool enabled;
  final double earnPercent;
  final double maxRedeemPercent;

  static Future<LoyaltyConfig> load(AppDatabase db) async => LoyaltyConfig(
        enabled: await db.getSetting('loyalty_enabled') == '1',
        earnPercent: double.tryParse(await db.getSetting('loyalty_earn_percent') ?? '') ?? 0,
        maxRedeemPercent:
            double.tryParse(await db.getSetting('loyalty_max_redeem_percent') ?? '') ?? 100,
      );
}

class SaleService {
  SaleService(this.db, {PermissionGuard? guard})
      : stock = StockService(db),
        guard = guard ?? PermissionGuard.forDb(db);
  final AppDatabase db;
  final StockService stock;
  final PermissionGuard guard;

  Future<List<PromoRule>> activePromotions([DateTime? at]) async {
    final now = at ?? DateTime.now();
    final rows = await (db.select(db.promotions)
          ..where((p) => p.isActive.equals(true) & p.deletedAt.isNull()))
        .get();
    return [
      for (final p in rows)
        if ((p.startsAt == null || !now.isBefore(p.startsAt!)) &&
            (p.endsAt == null || now.isBefore(p.endsAt!)))
          PromoRule(
            id: p.id,
            name: p.name,
            type: p.type,
            value: p.value,
            targetId: p.targetId,
            code: p.code,
            minOrderTotal: p.minOrderTotal,
            buyQty: p.buyQty,
            getQty: p.getQty,
          )
    ];
  }

  /// Prices a cart exactly the way checkout will.
  Future<PricingResult> quote(CheckoutRequest r, {Map<String, Product>? productCache}) async {
    final products = productCache ?? await _loadProducts(r.lines.map((l) => l.productId));
    final promos = await activePromotions(r.now);
    final customerPct = await _customerPct(r.customerId);
    return _price(r, products, promos, customerPct, roundingStep: await _roundingStep(r));
  }

  Future<int> _roundingStep(CheckoutRequest r) async {
    if (!r.applyCashRounding) return 0;
    if (r.payments.any((p) => p.amount > 0 && p.method != 'cash')) return 0;
    return int.tryParse(await db.getSetting('cash_rounding') ?? '') ?? 0;
  }

  Future<double> _customerPct(String? customerId) async {
    if (customerId == null) return 0;
    final c = await (db.select(db.customers)..where((t) => t.id.equals(customerId)))
        .getSingleOrNull();
    return c?.discountPercent ?? 0;
  }

  PricingResult _price(CheckoutRequest r, Map<String, Product> products, List<PromoRule> promos,
      double customerPct, {bool includeManual = true, int roundingStep = 0}) {
    return PricingEngine.price(
      lines: [
        for (var i = 0; i < r.lines.length; i++)
          PricingLine(
            key: '$i',
            productId: r.lines[i].productId,
            categoryId: products[r.lines[i].productId]?.categoryId,
            qty: r.lines[i].qty,
            unitPrice: r.lines[i].unitPrice,
            vatPercent: products[r.lines[i].productId]?.vatPercent ?? 0,
            manualDiscount: includeManual ? r.lines[i].manualDiscount : 0,
          ),
      ],
      promotions: promos,
      customerDiscountPercent: customerPct,
      promoCode: r.promoCode,
      manualOrderDiscountPercent: includeManual ? r.manualOrderDiscountPercent : 0,
      manualOrderDiscountAmount: includeManual ? r.manualOrderDiscountAmount : 0,
      cashRoundingStep: roundingStep,
    );
  }

  Future<Map<String, Product>> _loadProducts(Iterable<String> ids) async {
    final list = await (db.select(db.products)..where((p) => p.id.isIn(ids.toSet())))
        .get();
    return {for (final p in list) p.id: p};
  }

  /// The single entry point that records a sale. Everything happens in one
  /// transaction: either the whole sale is stored or nothing is.
  ///
  /// Permissions (E4): `pos.sell`; a debt payment `pos.sell.debt`; an edited
  /// line price `pos.price.override` of its editor; a manual discount over
  /// the cashier's `pos.discount.manual.max_pct` needs an approval grant in
  /// [ctx] (PIN in the same command, §22 #1; `discountApprovedBy` is shown,
  /// not trusted).
  Future<CheckoutResult> checkout(CheckoutRequest r, {CommandContext? ctx}) async {
    if (r.lines.isEmpty) throw BusinessException(L.current.errCartEmpty);
    for (final l in r.lines) {
      if (l.qty <= 0 || l.qty.isNaN) {
        throw BusinessException(L.current.errQtyMustBePositive);
      }
      if (l.unitPrice < 0) throw BusinessException(L.current.errPriceNegative);
    }
    for (final p in r.payments) {
      if (p.amount < 0) throw BusinessException(L.current.errPaymentNegative);
      if (!paymentMethods.contains(p.method)) {
        throw BusinessException(L.current.errUnknownPaymentMethodNamed(p.method));
      }
    }
    final now = r.now ?? DateTime.now();
    final c = commandContext(ctx, r.cashierId, registerId: r.registerId, now: r.now);

    return PostingEngine(db).post(SalePoster(this), CheckoutCommand(r, now), c);
  }

  /// Manual discount of [pct] % ([amount] minor units) by the actor of [c]
  /// (UR §6.2, CANON §22 #1, ROADMAP §7.1 row 1). Within the actor's own
  /// `max_pct` it passes; above it needs a `pos.discount.manual` grant in
  /// [c]: the approver's PIN verified for this command
  /// (`ApprovalService.verifyOnSite`, POS-13). The cart's
  /// `discountApprovedBy` is display data only since stage Э0 (OQ-E0-01): a
  /// parked or restored cart, a restart or another cashier has no live grant,
  /// so the command refuses with `approval_required` (with the basis) and the
  /// UI asks the PIN again. A stale discount grant of the cart (expired,
  /// consumed, revoked on a cart clear or a sign-out, issued to another
  /// cashier) counts as none. Returns the approver of the grant this command
  /// consumed, null when none was needed.
  /// The approval ids of [c] offered to the `pos.price.override` check of
  /// one edited line with [values] (§22 #14: a cashier's price change is
  /// approved by a manager's PIN in POS-13, one grant per edited line kept
  /// in the cart). Grants of other keys and unknown ids pass unchanged; of
  /// the price grants only the live ones that cover [values] are offered, so
  /// an expired grant or the grant of another line asks POS-13 again
  /// (`approval_required`) instead of refusing the sale. The tightest
  /// covering grant comes first (the guard takes the first unconsumed one),
  /// so a small change never uses up the grant a bigger one needs.
  List<String> _priceGrantIds(CommandContext c, Map<String, Object> values) {
    const key = PermKeys.posPriceOverride;
    final approvals = guard.approvals;
    final other = <String>[];
    final covering = <ApprovalGrant>[];
    for (final id in c.approvalIds) {
      final g = approvals.grant(id);
      if (g == null || g.key != key) {
        other.add(id);
      } else if (approvals.isLive(id, actorId: c.actor.userId, at: c.now) &&
          values.entries.every((e) {
            final approved = g.values[e.key];
            return approved != null && !exceeds(e.key, approved, e.value);
          })) {
        covering.add(g);
      }
    }
    int rank(ApprovalGrant g) => g.values['allow_increase'] == true ? 1 : 0;
    double pct(ApprovalGrant g) => (g.values['max_decrease_pct'] as num?)?.toDouble() ?? 0;
    covering.sort((a, b) => rank(a) != rank(b) ? rank(a) - rank(b) : pct(a).compareTo(pct(b)));
    return [...other, for (final g in covering) g.id];
  }

  Future<String?> _requireManualDiscount(CommandContext c, double pct, int amount) async {
    const key = PermKeys.posDiscountManual;
    final d = await guard.decide(c, key, values: {'max_pct': pct});
    if (d is Allowed) return null;
    final approvals = guard.approvals;
    final live = [
      for (final id in c.approvalIds)
        if (approvals.grant(id)?.key != key || approvals.isLive(id, actorId: c.actor.userId, at: c.now)) id,
    ];
    await guard.require(c.withApprovalIds(live), key,
        values: {'max_pct': pct, 'manual_amount': amount}, docType: DocTypes.sales);
    for (final id in live) {
      final g = approvals.grant(id);
      if (g != null && g.key == key && g.consumed) return g.approverId;
    }
    return null;
  }

  /// Partial or full return. Refund amount per line is proportional to the
  /// line's paid total; the last unit returned takes the rounding remainder.
  Future<Return> returnItems({
    required String saleId,
    required List<ReturnLineInput> lines,
    required String refundMethod,
    required String userId,
    String? shiftId,
    String? reason,
    bool restock = true,
    DateTime? now,
    CommandContext? ctx,
  }) async {
    final at = now ?? DateTime.now();
    final wanted = lines.where((l) => l.qty > 0).toList();
    if (wanted.isEmpty) throw BusinessException(L.current.errSelectReturnItems);
    final c = commandContext(ctx, userId, now: now);
    return PostingEngine(db).post(PostingRegistry.of(db).posterOf<ReturnCommand, Return>(DocTypes.returns),
        ReturnCommand(
          saleId: saleId,
          lines: wanted,
          refundMethod: refundMethod,
          userId: userId,
          shiftId: shiftId,
          reason: reason,
          restock: restock,
          at: at,
        ),
        c);
  }

  /// Cancels a whole sale (e.g. cashier mistake) by returning everything
  /// with the original payment split. Only allowed in the same open shift.
  Future<void> voidSale(String saleId,
      {required String userId, required String reason, String? shiftId, CommandContext? ctx}) async {
    if (reason.trim().isEmpty) throw BusinessException(L.current.errVoidReasonRequired);
    final c = commandContext(ctx, userId);
    await PostingEngine(db)
        .post(const VoidPoster(), VoidCommand(saleId: saleId, userId: userId, reason: reason, shiftId: shiftId), c);
  }
}
