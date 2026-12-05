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
// refusal on a repeat (OQ-E4-10) and the legacy `receipt_reversal` effect
// ids (DB §1.8 p.4: v3–v7 reversals stay in place, not antipodes).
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
    this.duplicateOverride,
  });
  final List<ReceiptLineInput> lines;
  final String? supplierId;
  final String? orderId;
  final String? supplierInvoice;
  final String? note;
  final String? userId;
  final bool canEditPrices;

  /// Why the user posts although the supplier invoice № is already in a
  /// receipt (D1). Appended to the `receipt.post` audit details only when
  /// set, so existing callers write what they always wrote.
  final String? duplicateOverride;
}

/// What [ReceiptPoster.load] read and checked.
final class ReceiptState {
  const ReceiptState(this.id, this.products, this.supplier, this.order, this.applyPrices, this.deviceCode,
      this.itemIds, this.at, {this.imei = const ImeiReceiptPlan([], [])});
  final String id;
  final Map<String, Product> products;
  final Supplier? supplier;
  final PurchaseOrder? order;
  final bool applyPrices;
  final String? deviceCode;
  final List<String> itemIds;
  final DateTime at;

  /// The phones (IMEI units) of each line, checked ([checkImeiReceipt]).
  final ImeiReceiptPlan imei;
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
          (await (db.select(db.products)..where((t) => t.id.equals(l.productId))).getSingleOrNull())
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
    final id = run.ctx.commandId ?? newId();
    final imei = await checkImeiReceipt(
        db, id, [for (final l in lines) (productId: l.productId, qty: l.qty, unitCost: l.unitCost, imeis: l.imeis)],
        products: products);
    return ReceiptState(id, products, sup, order, applyPrices, await db.deviceCode(), [for (final _ in lines) newId()],
        DateTime.now(),
        imei: imei);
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
            supplierId: Value(sup?.id),
            orderId: Value(cmd.orderId),
            supplierInvoice: Value(_clean(cmd.supplierInvoice)),
            total: Value(total),
            userId: Value(cmd.userId),
            note: Value(cleanNote),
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
            refType: 'receipt',
            refId: id,
            userId: cmd.userId,
            reason: reason,
            id: s.imei.movementIds.length > i ? s.imei.movementIds[i] : null,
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
                  values: ProductsCompanion(price: Value(l.newPrice!), updatedAt: Value(s.at))),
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
            )));
        // «Без IMEI» chosen for the phones of this line (phone shops).
        if (l.imeiSkipped && l.imeis.isEmpty) {
          out.add(AuditRecord(AuditCodes.serialStatusChange,
              userId: cmd.userId, entity: 'product', entityId: l.productId, details: 'imei_skipped; receipt=$id'));
        }
        // The phones of the line: one IMEI unit each, in stock with the
        // line's movement and cost.
        final units = s.imei.units.length > i ? s.imei.units[i] : const <ImeiLineUnit>[];
        for (var j = 0; j < units.length; j++) {
          out.add(ImeiEffects.event(
            docType: DocTypes.goodsReceipts,
            docId: id,
            effectKind: StockEffectKinds.stock,
            lineRef: i + 1,
            sub: j,
            spec: ImeiEventSpec(
              serialUnitId: units[j].unitId,
              kind: ImeiEventKind.receipt,
              qty: 1,
              docType: ImeiDocType.goodsReceipts,
              docId: id,
              docLineId: s.itemIds[i],
              effectAt: s.at,
              sortOrder: j,
              movementId: s.imei.movementIds[i],
              userId: cmd.userId,
              create: units[j].draft,
              refresh: units[j].refresh,
            ),
          ));
        }
        return out;
      }(),
      if (sup != null && total != 0)
        SupplierEffects.post(
          docType: DocTypes.goodsReceipts,
          docId: id,
          supplierId: sup.id,
          v7Kind: SupplierLedgerKind.receipt,
          amount: total,
          refType: 'goods_receipt',
          refId: id,
          userId: cmd.userId,
          note: 'Приход №$no',
        ),
      AuditRecord(AuditCodes.receiptPost,
          userId: cmd.userId,
          entity: 'goods_receipt',
          entityId: id,
          details: '№$number; позиций ${lines.length}; сумма $total'
              '${sup != null ? '; поставщик ${sup.name}' : ''}'
              '${order != null ? '; заказ №${order.number}' : ''}'
              '${_clean(cmd.duplicateOverride) != null ? '; дубль накладной: ${_clean(cmd.duplicateOverride)}' : ''}'),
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
typedef ReverseLine = ({GoodsReceiptItem item, Product before, int newCost, int price});

/// What [ReceiptReversePoster.load] read and checked.
final class ReceiptReverseState {
  const ReceiptReverseState(this.receipt, this.lines, this.order, this.orderItems, this.reopenOrder, this.at,
      {this.imei = const {}});
  final GoodsReceipt receipt;
  final List<ReverseLine> lines;
  final PurchaseOrder? order;

  /// Purchase order lines of the receipt items (item id → order line as
  /// read before the reversal).
  final Map<String, PurchaseOrderItem> orderItems;

  /// A `received` order gets `ordered` back when something remains.
  final bool reopenOrder;
  final DateTime at;

  /// The phones received on each line (receipt line id → unit ids in scan
  /// order), all still in stock ([checkImeiReceiptReversal]).
  final Map<String, List<String>> imei;
}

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
    if (r.status != ReceiptStatus.posted) throw BusinessException(L.current.errReceiptAlreadyReversed(rNo));
    if (r.note == syncOpeningNote && r.total == 0) throw BusinessException(L.current.errReceiptOpeningNoReversal(rNo));
    if (r.supplierId != null && r.total != 0) {
      final sup = await (db.select(db.suppliers)..where((t) => t.id.equals(r.supplierId!))).getSingleOrNull();
      if (sup != null && sup.deletedAt != null) {
        throw BusinessException(L.current.errSupplierDeletedNoReversal(sup.name, rNo));
      }
    }
    final items = await (db.select(db.goodsReceiptItems)
          ..where((i) => i.receiptId.equals(cmd.receiptId) & i.deletedAt.isNull())
          ..orderBy([(i) => OrderingTerm.asc(i.createdAt)]))
        .get();
    // Each line sees the product as the previous lines left it: the
    // movement (stock of a tracked product), then cost and price.
    final now = <String, Product>{};
    final lines = <ReverseLine>[];
    for (final it in items) {
      final p = now[it.productId] ??=
          await (db.select(db.products)..where((t) => t.id.equals(it.productId))).getSingle();
      final s = p.stockQty;
      final c = p.costPrice;
      final rest = Qty.round(s - it.qty);
      final value = c * s - it.unitCost * it.qty;
      final newCost = rest > 0 && value > 0 ? (value / rest).round() : c;
      var price = p.price;
      if (it.newPrice != null && it.oldPrice != null && p.price == it.newPrice) price = it.oldPrice!;
      lines.add((item: it, before: p, newCost: newCost, price: price));
      now[p.id] = p.copyWith(
          stockQty: p.trackStock ? Qty.round(s + -it.qty) : s, costPrice: newCost, price: price);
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
    return ReceiptReverseState(r, lines, order, orderItems, reopen, DateTime.now(),
        imei: await checkImeiReceiptReversal(db, r.id));
  }

  /// Per item: stock out at the item cost (legacy id), cost and price back
  /// (+ audit) → purchase order received quantities and status → supplier
  /// debt back (legacy id) → header reversed → audit, as before.
  @override
  PostingPlan plan(ReceiptReverseCommand cmd, ReceiptReverseState s, Map<String, int> numbers, PostingRun run) {
    final r = s.receipt;
    final why = cmd.reason;
    final rNo = docNo(r.number, r.deviceCode);
    final reasonText = 'Сторно прихода №$rNo: $why';
    final order = s.order;
    final steps = <Object>[
      for (var i = 0; i < s.lines.length; i++) ...() {
        final (:item, :before, :newCost, :price) = s.lines[i];
        return <Object>[
          StockEffects.move(
            docType: DocTypes.goodsReceipts,
            docId: r.id,
            kind: mirrorOf(StockEffectKinds.stock),
            lineRef: i + 1,
            productId: item.productId,
            delta: -item.qty,
            type: 'receipt_reversal',
            refType: 'receipt',
            refId: r.id,
            userId: cmd.userId,
            reason: reasonText,
            unitCost: item.unitCost,
            enforce: true,
            // Same id on every register (D-025): the same receipt reversed on
            // two registers offline takes the goods off once, not twice.
            idPolicy: LegacyRowId(LegacyEffectKinds.receiptReversal, item.id),
          ),
          // Its phones leave stock with the movement.
          for (final (j, unitId) in (s.imei[item.id] ?? const <String>[]).indexed)
            ImeiEffects.event(
              docType: DocTypes.goodsReceipts,
              docId: r.id,
              effectKind: mirrorOf(StockEffectKinds.stock),
              lineRef: i + 1,
              sub: j,
              spec: ImeiEventSpec(
                serialUnitId: unitId,
                kind: ImeiEventKind.receiptReversal,
                qty: -1,
                docType: ImeiDocType.goodsReceipts,
                docId: r.id,
                docLineId: item.id,
                effectAt: s.at,
                sortOrder: j,
                movementId: before.trackStock ? effectId(LegacyEffectKinds.receiptReversal, item.id) : null,
                userId: cmd.userId,
              ),
            ),
          if (item.newPrice != null && item.oldPrice != null && before.price == item.newPrice)
            AuditRecord(AuditCodes.productPrice,
                userId: cmd.userId,
                entity: 'product',
                entityId: before.id,
                details: '${before.price} → $price; сторно прихода №${r.number}'),
          if (newCost != before.costPrice || price != before.price)
            RowWrite('products', before.id,
                op: RowOp.update,
                phase: PlanPhase.lines,
                values: ProductsCompanion(costPrice: Value(newCost), price: Value(price), updatedAt: Value(s.at))),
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
          docId: r.id,
          supplierId: r.supplierId!,
          v7Kind: SupplierLedgerKind.receiptReversal,
          amount: -r.total,
          refType: 'goods_receipt',
          refId: r.id,
          userId: cmd.userId,
          note: reasonText,
          mirror: true,
          idPolicy: LegacyRowId(LegacyEffectKinds.receiptReversal, r.id),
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
