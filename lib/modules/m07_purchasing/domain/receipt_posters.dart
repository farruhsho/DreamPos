// Goods receipt and its reversal («сторно») through the posting engine
// (plan_engine §12.8, §12.9; doc type `goods_receipts`). Part of
// receipt_service.dart: the service keeps the checks before the transaction;
// the posters keep the checks inside it in today's order and the writes in
// today's order ([PlanOrder.asWritten]).
//
// Stock is the M06 journal (a receipt line is `StockService.receive`: the
// weighted average cost at apply time, then the movement), the supplier debt
// the M07 supplier journal. The retail price, the cost of a reversal and the
// purchase order caches are rows the receipt writes itself
// ([_writeReceiptRow]); where a later line depends on what an earlier line
// changed (one product on two order lines), the poster follows the product
// row line by line exactly as the service read it.
//
// The receipt id is the command id when the caller passes one (a repeat
// returns the posted receipt, plan_engine §7). The reversal keeps its status
// refusal on a repeat (OQ-E4-10); since E5 G5 it is the receipt's antipode
// with the effect keys of the antipode (DB §1.8 п. 3); the reversals made by
// v3–v7 stay in place with their legacy ids (DB §1.8 п. 4).
part of 'receipt_service.dart';

/// A receipt command (validated by [ReceiptService.post]).
final class ReceiptCommand {
  const ReceiptCommand({
    required this.lines,
    this.supplierId,
    this.orderId,
    this.supplierInvoice,
    this.note,
    this.userId,
    this.canEditPrices = true,
  });
  final List<ReceiptLineInput> lines;
  final String? supplierId;
  final String? orderId;
  final String? supplierInvoice;
  final String? note;
  final String? userId;
  final bool canEditPrices;
}

/// What [ReceiptPoster.load] read and checked.
final class ReceiptState {
  const ReceiptState(this.id, this.products, this.supplier, this.order, this.applyPrices, this.deviceCode,
      this.itemIds, this.at, this.doc);
  final String id;
  final Map<String, Product> products;
  final Supplier? supplier;
  final PurchaseOrder? order;
  final bool applyPrices;
  final String? deviceCode;
  final List<String> itemIds;
  final DateTime at;

  /// Branch, warehouse, register and currency of the document (set H).
  final DocContext doc;
}

final class ReceiptPoster extends DocumentPoster<ReceiptCommand, ReceiptState, PostedReceipt> {
  ReceiptPoster(this.svc);
  final ReceiptService svc;

  PermissionGuard get guard => svc.guard;

  @override
  String get docType => DocTypes.goodsReceipts;

  /// A repeat (same command id = receipt id) returns the posted receipt;
  /// the id of another author's receipt is `already_posted`.
  @override
  Future<PostedReceipt?> findExisting(ReceiptCommand cmd, PostingRun run) async {
    final id = run.ctx.commandId;
    if (id == null) return null;
    final r = await _receipt(run.db, id);
    if (r == null) return null;
    if (r.userId != cmd.userId) throw alreadyPostedByOther();
    return PostedReceipt(id: r.id, number: r.number, total: r.total);
  }

  @override
  Future<GuardRequirement> requirement(ReceiptCommand cmd, PostingRun run) async =>
      const GuardRequirement(docType: DocTypes.goodsReceipts, permissions: [PermissionNeed(PermKeys.stockReceive)]);

  /// New retail prices count only when the caller allows them (its UI flag,
  /// as before E4) and the actor holds `catalog.price.edit`; then the
  /// validation, before any write.
  @override
  Future<ReceiptState> load(ReceiptCommand cmd, PostingRun run) async {
    final db = run.db;
    final lines = cmd.lines;
    final applyPrices = cmd.canEditPrices &&
        lines.any((l) => l.newPrice != null) &&
        await guard.allows(run.ctx, PermKeys.catalogPriceEdit);
    final products = <String, Product>{};
    final seen = <String>{};
    for (final l in lines) {
      final p = products[l.productId] ??=
          (await CatalogReads(db).byId(l.productId))
              ?? (throw BusinessException(L.current.errProductNotFound));
      if (p.deletedAt != null) throw BusinessException(L.current.errProductDeleted(p.name));
      final err = _qtyError(l.qty, p.unit);
      if (err != null) throw BusinessException('${p.name}: $err');
      if (l.unitCost < 0) throw BusinessException(L.current.errLinePurchasePriceNegative(p.name));
      if (!seen.add('${l.productId}|${l.orderItemId ?? ''}')) {
        throw BusinessException(L.current.errProductRepeated(p.name));
      }
    }
    Supplier? sup;
    final supplierId = cmd.supplierId;
    if (supplierId != null) {
      sup = await (db.select(db.suppliers)..where((s) => s.id.equals(supplierId))).getSingleOrNull();
      if (sup == null || sup.deletedAt != null) throw BusinessException(L.current.errSupplierNotFound);
    }
    PurchaseOrder? order;
    final orderId = cmd.orderId;
    if (orderId != null) {
      order = await (db.select(db.purchaseOrders)..where((t) => t.id.equals(orderId))).getSingleOrNull();
      if (order == null || order.deletedAt != null) throw BusinessException(L.current.errOrderNotFound);
      if (sup == null) {
        sup = await (db.select(db.suppliers)..where((s) => s.id.equals(order!.supplierId))).getSingleOrNull();
        if (sup == null || sup.deletedAt != null) throw BusinessException(L.current.errSupplierNotFound);
      } else if (order.supplierId != sup.id) {
        throw BusinessException(L.current.errOrderOtherSupplier);
      }
      if (order.status != 'ordered' && order.status != 'draft') {
        throw BusinessException(L.current.errOrderClosed(docNo(order.number, order.deviceCode)));
      }
      final itemIds = {
        for (final i in await (db.select(db.purchaseOrderItems)
              ..where((i) => i.orderId.equals(orderId) & i.deletedAt.isNull()))
            .get())
          i.id: i,
      };
      for (final l in lines) {
        if (l.orderItemId == null) continue;
        final it = itemIds[l.orderItemId];
        if (it == null || it.productId != l.productId) throw BusinessException(L.current.errOrderLineNotFound);
      }
    } else if (lines.any((l) => l.orderItemId != null)) {
      throw BusinessException(L.current.errOrderLineWithoutOrder);
    }
    return ReceiptState(run.ctx.commandId ?? newId(), products, sup, order, applyPrices, await db.deviceCode(),
        [for (final _ in lines) newId()], _wholeSeconds(DateTime.now()), await docContextOf(DriftLegacySql(db), userId: cmd.userId));
  }

  @override
  Future<Map<String, int>> allocateNumbers(ReceiptCommand cmd, ReceiptState state, PostingRun run) async =>
      {'receipt': await run.db.nextNumber('receipt')};

  /// Header → per line: stock in (average cost), retail price (+ audit),
  /// line row → supplier debt → audit, as before.
  @override
  PostingPlan plan(ReceiptCommand cmd, ReceiptState s, Map<String, int> numbers, PostingRun run) {
    final id = s.id;
    final number = numbers['receipt']!;
    final lines = cmd.lines;
    final sup = s.supplier;
    final order = s.order;
    // Stored notes show the register code like every other display (D-025;
    // identical to before while sync is off).
    final no = docNo(number, s.deviceCode);
    final total = lines.fold<int>(0, (t, l) => t + l.total);
    final cleanNote = _clean(cmd.note);
    final reason = [
      'Приход №$no',
      if (sup != null) 'Поставщик: ${sup.name}',
      if (order != null) 'Заказ поставщику №${docNo(order.number, order.deviceCode)}',
      ?cleanNote,
    ].join('; ');
    // Retail prices as each line finds them (a receipt changes no price
    // but its own).
    final prices = {for (final p in s.products.values) p.id: p.price};
    final steps = <Object>[
      RowWrite('goods_receipts', id,
          values: GoodsReceiptsCompanion.insert(
            id: id,
            number: number,
            deviceCode: Value(s.deviceCode),
            registerId: Value(s.doc.registerId),
            branchId: Value(s.doc.branchId),
            docDate: s.at,
            businessDate: s.doc.businessDate(s.at),
            status: const Value(ReceiptStatus.posted),
            postedAt: Value(s.at),
            postedBy: Value(s.doc.user),
            sourceDocType: Value(order == null ? null : DocTypes.purchaseOrders),
            sourceDocId: Value(cmd.orderId),
            currencyCode: sup?.currencyCode ?? s.doc.currency,
            rateE9: const Value(kBaseRateE9),
            supplierId: Value(sup?.id),
            orderId: Value(cmd.orderId),
            supplierInvoice: Value(_clean(cmd.supplierInvoice)),
            total: Value(total),
            totalBase: Value(total),
            userId: Value(cmd.userId),
            note: Value(cleanNote),
            warehouseId: s.doc.warehouseId,
            createdAt: Value(s.at),
            updatedAt: Value(s.at),
          )),
      for (var i = 0; i < lines.length; i++) ...() {
        final l = lines[i];
        final qty = Qty.round(l.qty);
        int? oldPrice, newPrice;
        final out = <Object>[
          StockEffects.receive(
            docType: DocTypes.goodsReceipts,
            docId: id,
            lineRef: i + 1,
            productId: l.productId,
            qty: qty,
            unitCost: l.unitCost,
            userId: cmd.userId,
            reason: reason,
          ),
        ];
        if (s.applyPrices && l.newPrice != null) {
          final cur = prices[l.productId]!;
          if (cur != l.newPrice) {
            oldPrice = cur;
            newPrice = l.newPrice;
            prices[l.productId] = l.newPrice!;
            out.addAll([
              RowWrite('products', l.productId,
                  op: RowOp.update,
                  phase: PlanPhase.lines,
                  values: ReceiptProductWrite(
                      at: s.at, receiptId: id, lineId: s.itemIds[i], lineNo: i + 1, retailPrice: l.newPrice, userId: cmd.userId)),
              AuditRecord(AuditCodes.productPrice,
                  userId: cmd.userId,
                  entity: 'product',
                  entityId: l.productId,
                  details: '$cur → ${l.newPrice}; приход №$number'),
            ]);
          }
        }
        out.add(RowWrite('goods_receipt_items', s.itemIds[i],
            phase: PlanPhase.lines,
            values: GoodsReceiptItemsCompanion.insert(
              id: s.itemIds[i],
              receiptId: id,
              productId: l.productId,
              orderItemId: Value(l.orderItemId),
              qty: qty,
              unitCost: l.unitCost,
              oldPrice: Value(oldPrice),
              newPrice: Value(newPrice),
              lineNo: i + 1,
              variantId: l.productId,
              unitCostDoc: l.unitCost,
              total: l.total,
              totalBase: Value(l.total),
              createdAt: Value(s.at),
              updatedAt: Value(s.at),
            )));
        return out;
      }(),
      if (sup != null && total != 0)
        SupplierEffects.post(
          docType: DocTypes.goodsReceipts,
          docId: id,
          supplierId: sup.id,
          v7Kind: SupplierLedgerKind.receipt,
          amount: total,
          userId: cmd.userId,
          note: 'Приход №$no',
        ),
      AuditRecord(AuditCodes.receiptPost,
          userId: cmd.userId,
          entity: 'goods_receipt',
          entityId: id,
          details: '№$number; позиций ${lines.length}; сумма $total'
              '${sup != null ? '; поставщик ${sup.name}' : ''}'
              '${order != null ? '; заказ №${order.number}' : ''}'),
    ];
    return PostingPlan(order: PlanOrder.asWritten, steps: steps.map(planStep).toList(), events: [
      DomainEvent(EventNames.receiptPosted, docType: DocTypes.goodsReceipts, docId: id, payload: {'total': total}),
      DomainEvent(EventNames.stockMoved, docType: DocTypes.goodsReceipts, docId: id),
    ]);
  }

  @override
  Future<void> writeRow(RowWrite row, PostingRun run) => _writeReceiptRow(run.db, row);

  @override
  Future<PostedReceipt> result(ReceiptCommand cmd, ReceiptState s, PostingPlan plan, PostingRun run) async {
    final r = (await _receipt(run.db, s.id))!;
    return PostedReceipt(id: r.id, number: r.number, total: r.total);
  }
}

Future<GoodsReceipt?> _receipt(AppDatabase db, String id) =>
    (db.select(db.goodsReceipts)..where((t) => t.id.equals(id))).getSingleOrNull();

/// A reversal command (reason trimmed and non-empty).
final class ReceiptReverseCommand {
  const ReceiptReverseCommand({required this.receiptId, required this.reason, this.userId});
  final String receiptId;
  final String reason;
  final String? userId;
}

/// One line of a reversal: the product as the line finds it and what the
/// reversal writes back to it.
typedef ReverseLine = ({GoodsReceiptItem item, Product before, int price});

/// What [ReceiptReversePoster.load] read and checked.
final class ReceiptReverseState {
  const ReceiptReverseState(this.receipt, this.lines, this.order, this.orderItems, this.reopenOrder, this.at,
      this.antipodeId, this.doc, this.deviceCode);
  final GoodsReceipt receipt;
  final List<ReverseLine> lines;
  final PurchaseOrder? order;

  /// Purchase order lines of the receipt items (item id → order line as
  /// read before the reversal).
  final Map<String, PurchaseOrderItem> orderItems;

  /// A `received` order gets `ordered` back when something remains.
  final bool reopenOrder;
  final DateTime at;

  /// `reversalId('goods_receipts', receipt.id)`: two registers reversing one
  /// receipt offline write one antipode (DB §1.8 п. 3).
  final String antipodeId;
  final DocContext doc;
  final String? deviceCode;
}

/// The reversal («сторно») of a receipt: its antipode (DB §1.8 п. 3,
/// §3.5.5; E5 G5) — a posted `goods_receipts` row without lines with
/// `reversal_of` = the receipt, its own number of the `receipt` series, and
/// effects that mirror the receipt's: `void.stock` per line, the old retail
/// price back when the receipt's price still holds, `void.supplier`; the
/// receipt gets the sticky status `reversed`. The reversals made by v3–v7
/// stay in place (DB §1.8 п. 4); a reversal is never reversed
/// (`reverse_blocked`).
final class ReceiptReversePoster extends DocumentPoster<ReceiptReverseCommand, ReceiptReverseState, bool> {
  const ReceiptReversePoster();

  @override
  String get docType => DocTypes.goodsReceipts;

  @override
  Future<GuardRequirement> requirement(ReceiptReverseCommand cmd, PostingRun run) async => GuardRequirement(
      docType: DocTypes.goodsReceipts,
      docId: cmd.receiptId,
      permissions: const [PermissionNeed(PermKeys.stockReceiveReverse)]);

  @override
  Future<ReceiptReverseState> load(ReceiptReverseCommand cmd, PostingRun run) async {
    final db = run.db;
    final r = await _receipt(db, cmd.receiptId);
    if (r == null || r.deletedAt != null) throw BusinessException(L.current.errReceiptNotFound);
    final rNo = docNo(r.number, r.deviceCode);
    final antipode = antipodeId(DocTypes.goodsReceipts, r.id, originalReversalOf: r.reversalOf);
    if (r.status != ReceiptStatus.posted) throw BusinessException(L.current.errReceiptAlreadyReversed(rNo));
    if ((r.receiptKind == ReceiptKinds.opening || r.note == syncOpeningNote) && r.total == 0) {
      throw BusinessException(L.current.errReceiptOpeningNoReversal(rNo));
    }
    // Reversed on another register: its antipode is here before the status.
    if (await _receipt(db, antipode) != null) throw BusinessException(L.current.errReceiptAlreadyReversed(rNo));
    if (r.supplierId != null && r.total != 0) {
      final sup = await (db.select(db.suppliers)..where((t) => t.id.equals(r.supplierId!))).getSingleOrNull();
      if (sup != null && sup.deletedAt != null) {
        throw BusinessException(L.current.errSupplierDeletedNoReversal(sup.name, rNo));
      }
    }
    final items = await (db.select(db.goodsReceiptItems)
          ..where((i) => i.receiptId.equals(cmd.receiptId) & i.deletedAt.isNull())
          ..orderBy([(i) => OrderingTerm.asc(i.lineNo), (i) => OrderingTerm.asc(i.createdAt)]))
        .get();
    // Each line sees the product as the previous lines left it: the
    // movement (stock of a tracked product), then the price. The value of
    // the stock follows the exact sums of the journal (E5 G4).
    final now = <String, Product>{};
    final lines = <ReverseLine>[];
    for (final it in items) {
      final p = now[it.productId] ??= (await CatalogReads(db).byId(it.productId))!;
      final s = p.stockQty;
      var price = p.price;
      if (it.newPrice != null && it.oldPrice != null && p.price == it.newPrice) price = it.oldPrice!;
      lines.add((item: it, before: p, price: price));
      now[p.id] = p.copyWith(stockQty: p.trackStock ? Qty.round(s + -it.qty) : s, price: price);
    }
    PurchaseOrder? order;
    final orderItems = <String, PurchaseOrderItem>{};
    var reopen = false;
    if (r.orderId != null) {
      order = await (db.select(db.purchaseOrders)..where((t) => t.id.equals(r.orderId!))).getSingleOrNull();
      if (order != null) {
        for (final it in items.where((i) => i.orderItemId != null)) {
          final poi =
              await (db.select(db.purchaseOrderItems)..where((t) => t.id.equals(it.orderItemId!))).getSingleOrNull();
          if (poi != null) orderItems[it.id] = poi;
        }
        if (order.status == 'received') {
          final back = {for (final e in orderItems.entries) e.value.id: e.key};
          final byId = {for (final it in items) it.id: it};
          final all = await (db.select(db.purchaseOrderItems)
                ..where((i) => i.orderId.equals(order!.id) & i.deletedAt.isNull()))
              .get();
          reopen = all.any((i) {
            final itemId = back[i.id];
            final received =
                itemId == null ? i.receivedQty : math.max(0.0, Qty.round(i.receivedQty - byId[itemId]!.qty));
            return Qty.round(i.qty - received) > 0;
          });
        }
      }
    }
    return ReceiptReverseState(r, lines, order, orderItems, reopen, _wholeSeconds(DateTime.now()), antipode,
        await docContextOf(DriftLegacySql(db), userId: cmd.userId), await db.deviceCode());
  }

  /// Antipode header → per line: stock out at the line's cost
  /// (`void.stock`), price back (+ audit) → purchase order received
  /// quantities and status → supplier debt back (`void.supplier`) → receipt
  /// reversed → audit.
  @override
  PostingPlan plan(ReceiptReverseCommand cmd, ReceiptReverseState s, Map<String, int> numbers, PostingRun run) {
    final r = s.receipt;
    final why = cmd.reason;
    final rNo = docNo(r.number, r.deviceCode);
    final reasonText = 'Сторно прихода №$rNo: $why';
    final order = s.order;
    final a = s.antipodeId;
    final steps = <Object>[
      RowWrite('goods_receipts', a,
          values: GoodsReceiptsCompanion.insert(
            id: a,
            // the receipt's number negated in its series (OQ-E5-86): the
            // receipt numbers of 1.x go on without a gap, and two registers
            // reversing one receipt offline write the same antipode
            number: -r.number,
            deviceCode: Value(r.deviceCode),
            registerId: Value(s.doc.registerId),
            branchId: Value(r.branchId ?? s.doc.branchId),
            docDate: s.at,
            businessDate: s.doc.businessDate(s.at),
            status: const Value(ReceiptStatus.posted),
            postedAt: Value(s.at),
            postedBy: Value(s.doc.user),
            reversalOf: Value(r.id),
            currencyCode: r.currencyCode,
            rateE9: Value(r.rateE9),
            supplierId: Value(r.supplierId),
            receiptKind: Value(r.receiptKind),
            total: Value(r.total),
            totalBase: Value(r.totalBase),
            vatTotal: Value(r.vatTotal),
            inputVatMode: Value(r.inputVatMode),
            userId: Value(cmd.userId),
            reverseReason: Value(why),
            warehouseId: r.warehouseId,
            createdAt: Value(s.at),
            updatedAt: Value(s.at),
          )),
      for (var i = 0; i < s.lines.length; i++) ...() {
        final (:item, :before, :price) = s.lines[i];
        final lineNo = item.lineNo > 0 ? item.lineNo : i + 1;
        return <Object>[
          StockEffects.move(
            docType: DocTypes.goodsReceipts,
            docId: a,
            kind: mirrorOf(StockEffectKinds.stock),
            lineRef: lineNo,
            productId: item.productId,
            delta: -item.qty,
            type: 'receipt_reversal',
            userId: cmd.userId,
            reason: reasonText,
            unitCost: item.unitCost,
            enforce: true,
          ),
          if (item.newPrice != null && item.oldPrice != null && before.price == item.newPrice)
            AuditRecord(AuditCodes.productPrice,
                userId: cmd.userId,
                entity: 'product',
                entityId: before.id,
                details: '${before.price} → $price; сторно прихода №${r.number}'),
          if (price != before.price)
            RowWrite('products', before.id,
                op: RowOp.update,
                phase: PlanPhase.lines,
                values: ReceiptProductWrite(
                    at: s.at, receiptId: a, lineId: item.id, lineNo: lineNo, retailPrice: price, userId: cmd.userId)),
        ];
      }(),
      if (order != null) ...[
        for (final it in s.lines.map((l) => l.item))
          if (s.orderItems[it.id] case final poi?)
            RowWrite('purchase_order_items', poi.id,
                op: RowOp.update,
                phase: PlanPhase.status,
                values: PurchaseOrderItemsCompanion(
                  receivedQty: Value(math.max(0.0, Qty.round(poi.receivedQty - it.qty))),
                  updatedAt: Value(s.at),
                )),
        if (order.status != 'received' || s.reopenOrder)
          RowWrite('purchase_orders', order.id,
              op: RowOp.update,
              phase: PlanPhase.status,
              values: order.status == 'received'
                  ? PurchaseOrdersCompanion(
                      status: const Value('ordered'), receivedAt: const Value(null), updatedAt: Value(s.at))
                  : PurchaseOrdersCompanion(updatedAt: Value(s.at))),
      ],
      if (r.supplierId != null && r.total != 0)
        SupplierEffects.post(
          docType: DocTypes.goodsReceipts,
          docId: a,
          supplierId: r.supplierId!,
          v7Kind: SupplierLedgerKind.receiptReversal,
          amount: -r.total,
          userId: cmd.userId,
          note: reasonText,
          mirror: true,
        ),
      RowWrite('goods_receipts', r.id,
          op: RowOp.update,
          phase: PlanPhase.status,
          values: GoodsReceiptsCompanion(
            status: const Value(ReceiptStatus.reversed),
            reversedAt: Value(s.at),
            reversedBy: Value(cmd.userId),
            reverseReason: Value(why),
            updatedAt: Value(s.at),
          )),
      AuditRecord(AuditCodes.receiptReverse,
          userId: cmd.userId, entity: 'goods_receipt', entityId: r.id, details: '№${r.number}; сумма ${r.total}; $why'),
    ];
    return PostingPlan(order: PlanOrder.asWritten, steps: steps.map(planStep).toList(), events: [
      // The reversal step of the receipt (OQ-E4-42).
      DomainEvent(EventNames.receiptReversed,
          docType: DocTypes.goodsReceipts, docId: r.id, payload: {'total': r.total}, step: DomainEvent.reversalStep),
      DomainEvent(EventNames.stockMoved, docType: DocTypes.goodsReceipts, docId: r.id, step: DomainEvent.reversalStep),
    ]);
  }

  @override
  Future<void> writeRow(RowWrite row, PostingRun run) => _writeReceiptRow(run.db, row);

  @override
  Future<bool> result(ReceiptReverseCommand cmd, ReceiptReverseState state, PostingPlan plan, PostingRun run) async =>
      true;
}

DateTime _wholeSeconds(DateTime t) => DateTime.fromMillisecondsSinceEpoch(t.millisecondsSinceEpoch ~/ 1000 * 1000);
