// Frozen copies of the pre-engine composite operations around the stock
// documents (plan_engine §13.1): the legacy side of the Э4 shadow comparison.
// Sources at commit 9c71707 (= 39bd065 for these files):
//   PurchasingRepo.receiveOrderDoc  lib/modules/m07_purchasing/application/purchasing_logic.dart
//     sha256 47f1446980f9fcd3c6e9b2e67d56b8418762cd4bc77ff36a8ffb0fc0bf7c9adb
//   InventoryRepo.completeCount     lib/modules/m06_stock/application/inventory_logic.dart
//     sha256 3f8e7a1ed810dd404eea09b448061a269af2b7f5f9a46737a38bad9187b8dfb9
//   WarrantyRepository.changeStatus lib/modules/m23_service/data/warranty_repository.dart
//     sha256 c02aa1a96f8dfc7fcde5d4c6d6073711c898944708131a014f36e796995f3536
// Each method is copied into a Legacy* class on the legacy services (the
// receipt through LegacyReceiptService, the count through LegacyStockService,
// the replacement write-off through LegacyStockService); `_order` is inlined
// and InventoryRepo.saveCounted (unchanged by Э4) is called from lib. Bodies
// are otherwise byte-identical.
// TODO(E5): delete with the shadow mode (last Э4 commit records golden dumps).
import 'package:drift/drift.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/doc_number.dart';
import 'package:dreampos/core/money.dart';
import 'package:dreampos/core/registries/audit_codes.g.dart';
import 'package:dreampos/core/registries/effect_kinds.g.dart';
import 'package:dreampos/domain/errors.dart';
import 'package:dreampos/l10n/l10n.dart';
import 'package:dreampos/modules/m06_stock/application/inventory_logic.dart' show InventoryRepo;
import 'package:dreampos/modules/m06_stock/domain/stock_service.dart';
import 'package:dreampos/modules/m07_purchasing/application/purchasing_logic.dart'
    show ReceiveLineInput, ReceiveResult, poStatusLabels, remainingQty;
import 'package:dreampos/modules/m07_purchasing/domain/receipt_service.dart' show PostedReceipt, ReceiptLineInput;
import 'package:dreampos/modules/m23_service/domain/warranty_logic.dart';

import 'legacy_receipt_service.dart';
import 'legacy_stock_service.dart';

class LegacyPurchasingReceive {
  LegacyPurchasingReceive(this.db);
  final AppDatabase db;

  Future<({ReceiveResult result, PostedReceipt receipt})> receiveOrderDoc(
    String orderId,
    List<ReceiveLineInput> lines, {
    String? userId,
    String? supplierInvoice,
    String? note,
  }) async {
    final active = lines.where((l) => l.qty > 0).toList();
    if (active.isEmpty) throw BusinessException(L.current.purErrEnterQtyOneLine);
    return db.transaction(() async {
      final o = await (db.select(db.purchaseOrders)..where((t) => t.id.equals(orderId))).getSingle();
      if (o.status != 'ordered' && o.status != 'draft') {
        throw BusinessException(
          L.current.purErrOrderAlreadyStatus(docNo(o.number, o.deviceCode), poStatusLabels[o.status]?.toLowerCase() ?? o.status),
        );
      }
      final items = {
        for (final i in await (db.select(db.purchaseOrderItems)..where((i) => i.orderId.equals(orderId) & i.deletedAt.isNull())).get())
          i.id: i,
      };
      final inputs = <ReceiptLineInput>[];
      final seen = <String>{};
      for (final l in active) {
        final it = items[l.itemId];
        if (it == null) throw BusinessException(L.current.purErrLineNotFound);
        if (!seen.add(it.id)) throw BusinessException(L.current.purErrLineTwice);
        final p = await (db.select(db.products)..where((t) => t.id.equals(it.productId))).getSingle();
        final rest = remainingQty(it);
        if (Qty.round(l.qty) > rest + 1e-9) {
          throw BusinessException(L.current.purErrReceiveAtMost(p.name, Qty.format(rest, p.unit)));
        }
        if (!Qty.isFractional(p.unit) && l.qty != l.qty.roundToDouble()) {
          throw BusinessException(L.current.purErrWholeQty(p.name));
        }
        final cost = l.unitCost ?? it.unitCost;
        if (cost < 0) throw BusinessException(L.current.purErrLinePriceNegative(p.name));
        inputs.add(
          ReceiptLineInput(productId: it.productId, qty: Qty.round(l.qty), unitCost: cost, orderItemId: it.id),
        );
      }
      final doc = await LegacyReceiptService(db).post(
        lines: inputs,
        supplierId: o.supplierId,
        orderId: orderId,
        supplierInvoice: supplierInvoice,
        note: note,
        userId: userId,
      );
      final now = DateTime.now();
      for (final l in inputs) {
        final it = items[l.orderItemId]!;
        final newReceived = Qty.round(it.receivedQty + l.qty);
        await (db.update(db.purchaseOrderItems)..where((t) => t.id.equals(it.id))).write(
          PurchaseOrderItemsCompanion(receivedQty: Value(newReceived), updatedAt: Value(now)),
        );
        items[it.id] = it.copyWith(receivedQty: newReceived);
      }
      final full = items.values.where((i) => i.deletedAt == null).every((i) => remainingQty(i) <= 0);
      await (db.update(db.purchaseOrders)..where((t) => t.id.equals(orderId))).write(
        PurchaseOrdersCompanion(
          status: Value(full ? 'received' : 'ordered'),
          receivedAt: full ? Value(now) : const Value.absent(),
          updatedAt: Value(now),
        ),
      );
      await db.markDirty('purchase_orders', orderId);
      await db.audit(
        AuditCodes.poReceive,
        userId: userId,
        entity: 'purchase_order',
        entityId: orderId,
        details:
            '№${docNo(o.number, o.deviceCode)}; приход №${docNo(doc.number, await db.deviceCode())}; поз. ${active.length}; сумма ${doc.total}; ' // l10n-ignore: audit
            '${full ? 'полностью' : 'частично'}', // l10n-ignore: audit details (stored)
      );
      return (result: ReceiveResult(value: doc.total, fullyReceived: full, lines: active.length), receipt: doc);
    });
  }
}

class LegacyInventoryComplete {
  LegacyInventoryComplete(this.db);
  final AppDatabase db;

  /// Saves pending values and posts the count through StockService.
  Future<void> completeCount(String countId, {String? userId, Map<String, double?> pending = const {}}) async {
    await db.transaction(() async {
      await InventoryRepo(db, StockService(db)).saveCounted(countId, pending);
      final counted = await (db.select(
        db.inventoryCountItems,
      )..where((i) => i.countId.equals(countId) & i.countedQty.isNotNull())).get();
      if (counted.isEmpty) throw BusinessException(L.current.invNoCountedQty);
      await LegacyStockService(db).completeCount(countId, userId: userId);
    });
  }
}

class LegacyWarrantyChangeStatus {
  LegacyWarrantyChangeStatus(this.db);
  final AppDatabase db;

  /// Moves a claim along the workflow. When [writeOff] is set (replacement),
  /// one unit of the product is written off via [stock] in the same
  /// transaction — if that fails (no stock), the status is not changed.
  Future<void> changeStatus({
    required String claimId,
    required String to,
    required String userId,
    String? note,
    bool writeOff = false,
    LegacyStockService? stock,
  }) async {
    final c = await (db.select(db.warrantyClaims)..where((w) => w.id.equals(claimId))).getSingleOrNull();
    final l = L.current;
    if (c == null) throw BusinessException(l.warrantyClaimNotFound);
    if (!canTransition(c.status, to)) {
      throw BusinessException(l.warrantyCannotTransition(warrantyStatusLabel(c.status, l), warrantyStatusLabel(to, l)));
    }
    final text = note?.trim() ?? '';
    if (resolutionRequired(to) && text.isEmpty) throw BusinessException(l.warrantyEnterClaimResolution);
    if (writeOff) {
      if (to != WStatus.replaced) throw BusinessException(l.warrantyWriteOffOnlyReplace);
      if (c.productId == null) throw BusinessException(l.warrantyNoProductInClaim);
      if (stock == null) throw BusinessException(l.warrantyStockUnavailable);
    }
    await db.transaction(() async {
      // re-check inside the transaction (another terminal may have moved it)
      final fresh = await (db.select(db.warrantyClaims)..where((w) => w.id.equals(claimId))).getSingle();
      if (fresh.status != c.status) throw BusinessException(l.warrantyChangedByOther);
      // One replacement unit per claim: the movement id is the same on every
      // register (D-025), so a replacement done on two registers offline
      // writes the unit off once; when the write-off of this claim is
      // already here (pulled from another register) it is not repeated.
      final writeOffId = effectId(LegacyEffectKinds.warrantyReplacement, claimId);
      final alreadyWrittenOff = writeOff &&
          await (db.select(db.stockMovements)..where((m) => m.id.equals(writeOffId))).getSingleOrNull() != null;
      if (writeOff && !alreadyWrittenOff) {
        // nested transaction (savepoint): rolled back together with the status.
        // The movement reason is stored in the DB and stays Russian (spec «Not translated»).
        await stock!.writeOff(
          id: writeOffId,
          productId: c.productId!,
          qty: 1,
          reason: 'Гарантийная замена', // l10n-ignore: stored movement reason
          userId: userId,
        );
      }
      await (db.update(db.warrantyClaims)..where((w) => w.id.equals(claimId))).write(
        WarrantyClaimsCompanion(
          status: Value(to),
          // Only the decision is the "resolution"; notes on other steps
          // (in repair, handed back) live in the audit history and must not
          // overwrite the decision text.
          resolution: resolutionRequired(to) ? Value(text) : const Value.absent(),
          updatedAt: Value(DateTime.now()),
        ),
      );
      await db.markDirty('warranty_claims', claimId);
      await db.audit(
        AuditCodes.warrantyStatus,
        userId: userId,
        entity: 'warranty_claim',
        entityId: claimId,
        // audit details are stored in the DB (not translated)
        details: '${c.status}→$to${writeOff ? '; списана 1 ед.' : ''}${text.isEmpty ? '' : '; $text'}', // l10n-ignore
      );
    });
  }
}
