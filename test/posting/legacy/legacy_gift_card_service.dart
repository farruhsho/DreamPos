// Frozen copy of the pre-engine GiftCardService (sell, voidSale) (plan_engine §13.1): the legacy side
// of the Э4 shadow comparison. Source: lib/modules/m11_marketing/domain/gift_card_service.dart at commit 39bd065,
// sha256 bd278d63d4f3d9ed921520a7832a1018d0bae61d143a48c43b2c52e3409ebc4a. Only the class is copied (renamed LegacyGiftCardService); the shared
// request/result types come from lib. Bodies are byte-identical.
// TODO(E5): delete with the shadow mode (last Э4 commit records golden dumps).
import 'package:drift/drift.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/doc_number.dart';
import 'package:dreampos/core/registries/audit_codes.g.dart';
import 'package:dreampos/core/registries/effect_kinds.g.dart' show DocTypes;
import 'package:dreampos/core/registries/permission_catalog.g.dart';
import 'package:dreampos/domain/errors.dart';
import 'package:dreampos/domain/posting/command_context.dart';
import 'package:dreampos/l10n/l10n.dart';
import 'package:dreampos/modules/m03_access/domain/permission_guard.dart';
import 'package:dreampos/modules/m08_pos/domain/sale_service.dart' show normalizeGiftCode;
import 'package:dreampos/modules/m11_marketing/domain/gift_card_service.dart';

Future<Map<String, int>> _byMethod(AppDatabase db, Iterable<String> saleIds) async {
  final ids = saleIds.toList();
  final out = <String, int>{};
  if (ids.isEmpty) return out;
  final pays = await (db.select(db.giftCardSalePayments)
        ..where((p) => p.saleId.isIn(ids) & p.deletedAt.isNull()))
      .get();
  for (final p in pays) {
    out[p.method] = (out[p.method] ?? 0) + p.amount;
  }
  return out;
}

class LegacyGiftCardService {
  LegacyGiftCardService(this.db, {PermissionGuard? guard}) : guard = guard ?? PermissionGuard.forDb(db);
  final AppDatabase db;
  final PermissionGuard guard;

  /// Validates and normalises a certificate code; throws on a bad one.
  static String validateCode(String raw) {
    final c = normalizeGiftCode(raw);
    if (c.length < 6) throw BusinessException(L.current.errGiftCodeTooShort);
    if (c.length > 32) throw BusinessException(L.current.errGiftCodeTooLong);
    if (!RegExp(r'^[A-Z0-9]+$').hasMatch(c)) {
      throw BusinessException(L.current.errGiftCodeChars);
    }
    return c;
  }

  /// Sells a certificate: card + numbered document + payments, one transaction.
  Future<GiftSaleResult> sell(GiftCardSaleRequest r, {CommandContext? ctx}) async {
    final now = r.now ?? DateTime.now();
    final code = validateCode(r.code);
    if (r.amount <= 0) throw BusinessException(L.current.errFaceValuePositive);
    if (r.expiresAt != null && r.expiresAt!.isBefore(now)) {
      throw BusinessException(L.current.errExpiryPassed);
    }
    if (r.shiftId == null) throw BusinessException(L.current.errOpenShiftToSellGift);
    if (r.payments.isEmpty) throw BusinessException(L.current.errChoosePaymentMethod);
    for (final p in r.payments) {
      if (!giftSaleMethods.contains(p.method)) {
        throw BusinessException(L.current.errGiftPaymentMethods);
      }
      if (p.amount <= 0) throw BusinessException(L.current.errPaymentMustBePositive);
    }
    final paid = r.payments.fold<int>(0, (s, p) => s + p.amount);
    if (paid != r.amount) {
      throw BusinessException(L.current.errGiftPaymentsMismatch);
    }
    final cashPart = r.payments.where((p) => p.method == 'cash').fold<int>(0, (s, p) => s + p.amount);
    var change = 0;
    if (r.cashTendered != null) {
      if (cashPart == 0) {
        if (r.cashTendered! > 0) throw BusinessException(L.current.errCashNotInPayment);
      } else {
        if (r.cashTendered! < cashPart) throw BusinessException(L.current.errCashTenderedLess);
        change = r.cashTendered! - cashPart;
      }
    }
    final note = (r.note ?? '').trim().isEmpty ? null : r.note!.trim();
    final c = commandContext(ctx, r.cashierId, registerId: r.registerId, now: r.now);

    return guard.transaction(() async {
      await guard.require(c, PermKeys.giftCardsSell,
          values: {'max_nominal': r.amount}, docType: DocTypes.giftCardSales);
      final shift = await (db.select(db.shifts)..where((s) => s.id.equals(r.shiftId!))).getSingleOrNull();
      if (shift == null || shift.status != 'open') {
        throw BusinessException(L.current.errOpenShiftToSellGift);
      }
      final taken = await (db.select(db.giftCards)..where((g) => g.code.equals(code))).get();
      if (taken.isNotEmpty) throw BusinessException(L.current.errGiftCodeExists(code));
      if (r.customerId != null) {
        final c = await (db.select(db.customers)..where((c) => c.id.equals(r.customerId!))).getSingleOrNull();
        if (c == null || c.deletedAt != null) throw BusinessException(L.current.commonCustomerNotFound);
      }

      final cardId = newId();
      final saleId = newId();
      final number = await db.nextNumber('gift_sale');
      await db.into(db.giftCards).insert(GiftCardsCompanion.insert(
            id: cardId,
            code: code,
            initialAmount: r.amount,
            balance: r.amount,
            expiresAt: Value(r.expiresAt),
            customerId: Value(r.customerId),
            soldSaleId: Value(saleId),
            createdAt: Value(now),
            updatedAt: Value(now),
          ));
      await db.markDirty('gift_cards', cardId);
      await db.into(db.giftCardSales).insert(GiftCardSalesCompanion.insert(
            id: saleId,
            number: number,
            deviceCode: Value(await db.deviceCode()),
            giftCardId: cardId,
            amount: r.amount,
            shiftId: Value(shift.id),
            registerId: Value(r.registerId ?? shift.registerId),
            cashierId: Value(r.cashierId),
            customerId: Value(r.customerId),
            changeDue: Value(change),
            note: Value(note),
            createdAt: Value(now),
            updatedAt: Value(now),
          ));
      await db.markDirty('gift_card_sales', saleId);
      for (final p in r.payments) {
        final pid = newId();
        final ref = (p.reference ?? '').trim();
        await db.into(db.giftCardSalePayments).insert(GiftCardSalePaymentsCompanion.insert(
              id: pid,
              saleId: saleId,
              method: p.method,
              amount: p.amount,
              reference: Value(ref.isEmpty ? null : ref),
              createdAt: Value(now),
              updatedAt: Value(now),
            ));
        await db.markDirty('gift_card_sale_payments', pid);
      }
      await db.audit(AuditCodes.giftCardSell,
          userId: r.cashierId,
          entity: 'gift_card_sale',
          entityId: saleId,
          details: '№$number; $code; ${r.amount}; '
              '${r.payments.map((p) => '${p.method}=${p.amount}').join(',')}'
              '${change > 0 ? '; change=$change' : ''}');
      final card = await (db.select(db.giftCards)..where((g) => g.id.equals(cardId))).getSingle();
      return GiftSaleResult(saleId: saleId, number: number, giftCard: card, changeDue: change);
    });
  }

  /// Why [sale] cannot be voided now, or null when it can (shift aside).
  /// Used by the UI to disable the button with a tooltip.
  Future<String?> voidBlockReason(String giftSaleId) async {
    final sale = await (db.select(db.giftCardSales)..where((s) => s.id.equals(giftSaleId))).getSingleOrNull();
    if (sale == null || sale.deletedAt != null) return L.current.errDocumentNotFound;
    if (sale.status != GiftSaleStatus.completed) return L.current.errGiftSaleAlreadyVoided;
    final card = await (db.select(db.giftCards)..where((g) => g.id.equals(sale.giftCardId))).getSingleOrNull();
    if (card == null) return L.current.errGiftNotFound;
    if (await _isUsed(card)) return L.current.errGiftUsedCannotVoid;
    return null;
  }

  Future<bool> _isUsed(GiftCard card) async {
    if (card.balance != card.initialAmount || card.status == 'used') return true;
    final pays = await (db.select(db.salePayments)
          ..where((p) =>
              p.method.equals('gift_card') &
              (p.giftCardId.equals(card.id) | (p.giftCardId.isNull() & p.reference.equals(card.code))))
          ..limit(1))
        .get();
    return pays.isNotEmpty;
  }

  /// Voids a gift card sale: the money goes back by the original methods in
  /// [shiftId]; the card is blocked with balance 0 (kept, not deleted).
  Future<void> voidSale(
    String giftSaleId, {
    required String reason,
    required String userId,
    required String? shiftId,
    DateTime? now,
    CommandContext? ctx,
  }) async {
    final why = reason.trim();
    if (why.isEmpty) throw BusinessException(L.current.errVoidReasonRequired);
    if (shiftId == null) throw BusinessException(L.current.errOpenShiftToVoid);
    final at = now ?? DateTime.now();
    final c = commandContext(ctx, userId, now: now);
    await guard.transaction(() async {
      await guard.require(c, PermKeys.giftCardsVoidSale, docType: DocTypes.giftCardSales, docId: giftSaleId);
      final shift = await (db.select(db.shifts)..where((s) => s.id.equals(shiftId))).getSingleOrNull();
      if (shift == null || shift.status != 'open') {
        throw BusinessException(L.current.errOpenShiftToVoid);
      }
      final sale = await (db.select(db.giftCardSales)..where((s) => s.id.equals(giftSaleId))).getSingleOrNull();
      if (sale == null || sale.deletedAt != null) throw BusinessException(L.current.errDocumentNotFound);
      if (sale.status != GiftSaleStatus.completed) {
        throw BusinessException(L.current.errGiftSaleNumberVoided(docNo(sale.number, sale.deviceCode)));
      }
      final card = await (db.select(db.giftCards)..where((g) => g.id.equals(sale.giftCardId))).getSingle();
      if (await _isUsed(card)) {
        throw BusinessException(L.current.errGiftUsedCannotVoid);
      }
      await (db.update(db.giftCardSales)..where((s) => s.id.equals(sale.id))).write(GiftCardSalesCompanion(
            status: const Value(GiftSaleStatus.voided),
            voidedAt: Value(at),
            voidedBy: Value(userId),
            voidShiftId: Value(shiftId),
            voidReason: Value(why),
            updatedAt: Value(at),
          ));
      await db.markDirty('gift_card_sales', sale.id);
      await (db.update(db.giftCards)..where((g) => g.id.equals(card.id))).write(GiftCardsCompanion(
            status: const Value('blocked'),
            balance: const Value(0),
            updatedAt: Value(at),
          ));
      await db.markDirty('gift_cards', card.id);
      final refunds = await _byMethod(db, [sale.id]);
      await db.audit(AuditCodes.giftCardVoidSale,
          userId: userId,
          entity: 'gift_card_sale',
          entityId: sale.id,
          details: '№${sale.number}; ${card.code}; ${sale.amount}; '
              '${refunds.entries.map((e) => '${e.key}=${e.value}').join(',')}; $why');
    });
  }
}
