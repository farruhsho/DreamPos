// Write-off, stock adjustment and inventory count completion through the
// posting engine (plan_engine §12.11, §12.12; doc types `write_offs`,
// `inventory_counts`). Part of stock_service.dart.
//
// v7 has no write-off/adjustment header: the document is its single
// `stock_movements` row, whose id is the command id when the caller passes
// one (a repeat finds it, plan_engine §7), or the legacy `effectId` a caller
// passes as `id` (warranty replacement). A count keeps its status refusal on
// a repeat and the legacy `inventory_count` effect ids. The plans write in
// today's order ([PlanOrder.asWritten]): movement, then its audit row.
part of 'stock_service.dart';

/// A write-off command (`qty` > 0 checked by [StockService.writeOff]).
final class WriteOffCommand {
  const WriteOffCommand(
      {required this.productId,
      required this.qty,
      required this.reason,
      this.userId,
      this.refType,
      this.refId,
      this.id,
      this.imeiUnitId});
  final String productId;
  final double qty;
  final String reason;
  final String? userId;
  final String? refType;
  final String? refId;

  /// Movement id given by the caller (a legacy `effectId`, D-025).
  final String? id;

  /// The phone written off (an IMEI unit of [productId] in stock; [qty] 1):
  /// its `writeoff` event (doc type `legacy_manual`, doc id = the movement
  /// id) is written with the movement.
  final String? imeiUnitId;
}

/// A repeat of a header-less stock command (movement id = command id)
/// returns `true` when the movement found is this command's; another
/// command's movement is `already_posted`.
Future<bool?> _findMovement(PostingRun run, {required String productId, required String? userId, required String type}) async {
  final id = run.ctx.commandId;
  if (id == null) return null;
  final db = run.db;
  final m = await (db.select(db.stockMovements)..where((t) => t.id.equals(id))).getSingleOrNull();
  if (m == null) return null;
  if (m.productId != productId || m.userId != userId || m.type != type) throw alreadyPostedByOther();
  return true;
}

/// Id policy of the single movement of a header-less stock command.
RowIdPolicy _movementIdPolicy(PostingRun run) =>
    run.ctx.commandId == null ? const RandomRowId() : const CommandRowId();

final class WriteOffPoster extends DocumentPoster<WriteOffCommand, bool, bool> {
  const WriteOffPoster();

  @override
  String get docType => DocTypes.writeOffs;

  @override
  Future<bool?> findExisting(WriteOffCommand cmd, PostingRun run) =>
      _findMovement(run, productId: cmd.productId, userId: cmd.userId, type: 'writeoff');

  /// `stock.writeoff` with the value at today's cost (the product may be
  /// missing here: the movement refuses it later, as before).
  @override
  Future<GuardRequirement> requirement(WriteOffCommand cmd, PostingRun run) async {
    final db = run.db;
    final p = await (db.select(db.products)..where((t) => t.id.equals(cmd.productId))).getSingleOrNull();
    return GuardRequirement(docType: DocTypes.writeOffs, docId: cmd.id, permissions: [
      PermissionNeed(PermKeys.stockWriteoff, values: {'max_value': ((p?.costPrice ?? 0) * cmd.qty).round()}),
    ]);
  }

  /// An IMEI write-off: one phone of the product, in stock.
  @override
  Future<bool> load(WriteOffCommand cmd, PostingRun run) async {
    final unitId = cmd.imeiUnitId;
    if (unitId == null) return true;
    final u = await ImeiLedger(run.db).unitById(unitId);
    if (u == null || u.deletedAt != null) {
      throw BusinessException(L.current.errImeiUnitNotFound, code: ErrorCodes.serialNotInStock);
    }
    if (u.productId != cmd.productId) {
      final owner = await (run.db.select(run.db.products)..where((p) => p.id.equals(u.productId))).getSingleOrNull();
      throw BusinessException(L.current.errImeiOtherProduct(u.serialNo, owner?.name ?? u.productId),
          code: ErrorCodes.serialMismatch);
    }
    if ((cmd.qty - 1).abs() > 1e-9) {
      throw BusinessException(L.current.errImeiOneUnitPerLine, code: ErrorCodes.unitsCountMismatch);
    }
    if (u.status != ImeiStatus.inStock) {
      throw BusinessException(L.current.errImeiNotInStock(u.serialNo), code: ErrorCodes.serialNotInStock);
    }
    if (cmd.id == null && run.ctx.commandId == null) throw StateError('an IMEI write-off needs its movement id');
    return true;
  }

  @override
  PostingPlan plan(WriteOffCommand cmd, bool state, Map<String, int> numbers, PostingRun run) {
    final docId = cmd.id ?? run.ctx.commandId ?? cmd.productId;
    final unitId = cmd.imeiUnitId;
    return PostingPlan(order: PlanOrder.asWritten, steps: [
      StockEffects.move(
        docType: DocTypes.writeOffs,
        docId: docId,
        kind: StockEffectKinds.stock,
        lineRef: 1,
        productId: cmd.productId,
        delta: -cmd.qty,
        type: 'writeoff',
        refType: cmd.refType ?? 'manual',
        refId: cmd.refId,
        userId: cmd.userId,
        reason: cmd.reason,
        enforce: true,
        id: cmd.id,
        idPolicy: _movementIdPolicy(run),
      ),
      if (unitId != null)
        ImeiEffects.event(
          docType: DocTypes.writeOffs,
          docId: docId,
          effectKind: StockEffectKinds.stock,
          lineRef: 1,
          sub: 0,
          spec: ImeiEventSpec(
            serialUnitId: unitId,
            kind: ImeiEventKind.writeoff,
            qty: -1,
            docType: ImeiDocType.legacyManual,
            docId: docId,
            docLineId: docId,
            effectAt: run.stepAt,
            movementId: docId,
            userId: cmd.userId,
          ),
        ),
      AuditRecord(AuditCodes.stockWriteoff,
          userId: cmd.userId, entity: 'product', entityId: cmd.productId, details: '${cmd.qty}; ${cmd.reason}'),
    ].map(planStep).toList(), events: [
      DomainEvent(EventNames.writeoffPosted, docType: DocTypes.writeOffs, docId: docId, payload: {'qty': cmd.qty}),
      DomainEvent(EventNames.stockMoved, docType: DocTypes.writeOffs, docId: docId),
    ]);
  }

  @override
  Future<void> writeRow(RowWrite row, PostingRun run) async =>
      throw StateError('$row: a v7 write-off has no document rows');

  @override
  Future<bool> result(WriteOffCommand cmd, bool state, PostingPlan plan, PostingRun run) async => true;
}

/// A manual stock correction to an absolute quantity.
final class SetStockCommand {
  const SetStockCommand(
      {required this.productId,
      required this.newQty,
      required this.reason,
      this.userId,
      this.type = 'adjustment',
      this.refType,
      this.refId,
      this.id});
  final String productId;
  final double newQty;
  final String reason;
  final String? userId;
  final String type;
  final String? refType;
  final String? refId;
  final String? id;
}

final class SetStockPoster extends DocumentPoster<SetStockCommand, Product, bool> {
  const SetStockPoster();

  // v7 checks `stock.adjust` under the write-off document type (the v8
  // document of a manual correction is still open, OQ-E4-27).
  @override
  String get docType => DocTypes.writeOffs;

  @override
  Future<bool?> findExisting(SetStockCommand cmd, PostingRun run) =>
      _findMovement(run, productId: cmd.productId, userId: cmd.userId, type: cmd.type);

  @override
  Future<GuardRequirement> requirement(SetStockCommand cmd, PostingRun run) async {
    final p = await _product(run, cmd.productId);
    final delta = Qty.round(cmd.newQty - p.stockQty);
    return GuardRequirement(docType: DocTypes.writeOffs, docId: cmd.id, permissions: [
      PermissionNeed(PermKeys.stockAdjust, values: {'max_value': (p.costPrice * delta.abs()).round()}),
    ]);
  }

  @override
  Future<Product> load(SetStockCommand cmd, PostingRun run) => _product(run, cmd.productId);

  /// Nothing to write when the stock already is [SetStockCommand.newQty].
  @override
  PostingPlan plan(SetStockCommand cmd, Product p, Map<String, int> numbers, PostingRun run) {
    final delta = Qty.round(cmd.newQty - p.stockQty);
    if (delta == 0) return PostingPlan(order: PlanOrder.asWritten);
    final docId = cmd.id ?? run.ctx.commandId ?? cmd.productId;
    return PostingPlan(order: PlanOrder.asWritten, steps: [
      StockEffects.move(
        docType: DocTypes.writeOffs,
        docId: docId,
        kind: StockEffectKinds.count,
        lineRef: 1,
        productId: p.id,
        delta: delta,
        type: cmd.type,
        refType: cmd.refType ?? 'manual',
        refId: cmd.refId,
        userId: cmd.userId,
        reason: cmd.reason,
        id: cmd.id,
        idPolicy: _movementIdPolicy(run),
      ),
      AuditRecord(AuditCodes.stockAdjust,
          userId: cmd.userId,
          entity: 'product',
          entityId: p.id,
          details: '${p.stockQty} → ${cmd.newQty}; ${cmd.reason}'),
    ].map(planStep).toList(), events: [
      DomainEvent(EventNames.stockMoved, docType: DocTypes.writeOffs, docId: docId),
    ]);
  }

  @override
  Future<void> writeRow(RowWrite row, PostingRun run) async =>
      throw StateError('$row: a v7 stock adjustment has no document rows');

  @override
  Future<bool> result(SetStockCommand cmd, Product state, PostingPlan plan, PostingRun run) async => true;
}

Future<Product> _product(PostingRun run, String id) =>
    (run.db.select(run.db.products)..where((t) => t.id.equals(id))).getSingle();

/// Completion of an inventory count.
final class CountCommand {
  const CountCommand({required this.countId, this.userId});
  final String countId;
  final String? userId;
}

/// One correction of a count: the product as it is before this line, the
/// book quantity at the moment the line was counted and the difference
/// counted − book that is posted (INV §8.5, ПР-ИЛ-09).
typedef CountLineState = ({InventoryCountItem item, Product before, double book, double delta});

final class CountState {
  const CountState(this.count, this.lines, this.at);
  final InventoryCount count;

  /// The lines with a difference, in today's order.
  final List<CountLineState> lines;
  final DateTime at;
}

/// Every counted line becomes an `inventory` movement equal to the
/// difference counted − book at the moment the line was counted (CANON §22
/// #7, INV §8.5, ПР-ИЛ-09): the book is the stock now minus the movements
/// written after the line's `updated_at` (STK-19 on v7: `created_at` of every
/// document; a movement in the same second counts as before the count), so
/// sales and receipts made after counting are kept. Each line has its
/// `stock.adjust` audit row, then the count is completed.
final class CountPoster extends DocumentPoster<CountCommand, CountState, bool> {
  const CountPoster();

  @override
  String get docType => DocTypes.inventoryCounts;

  /// The count, its status and the «already here» check come first, as
  /// they did before the permission check; the shortage value is the limit
  /// value of `stock.count.post`.
  @override
  Future<GuardRequirement> requirement(CountCommand cmd, PostingRun run) async {
    final db = run.db;
    final (_, items) = await _countAndItems(run, cmd.countId);
    for (final it in items) {
      // Completed on another register, its header not here yet.
      if (await (db.select(db.stockMovements)
                ..where((m) => m.id.equals(effectId(LegacyEffectKinds.inventoryCount, it.id))))
              .getSingleOrNull() !=
          null) {
        throw BusinessException(L.current.errEffectDoneElsewhere, code: ErrorCodes.effectDone);
      }
    }
    // The shortage is the one the count posts: the lines' differences from
    // the book at the moment of counting, at today's cost.
    var shortage = 0.0;
    for (final (item: _, :before, book: _, :delta) in await _countLines(run, items)) {
      if (delta < 0) shortage += -delta * before.costPrice;
    }
    return GuardRequirement(docType: DocTypes.inventoryCounts, docId: cmd.countId, permissions: [
      PermissionNeed(PermKeys.stockCountPost, values: {'max_shortage_value': shortage.round()}),
    ]);
  }

  @override
  Future<CountState> load(CountCommand cmd, PostingRun run) async {
    final (count, items) = await _countAndItems(run, cmd.countId);
    return CountState(count, await _countLines(run, items), DateTime.now());
  }

  @override
  PostingPlan plan(CountCommand cmd, CountState s, Map<String, int> numbers, PostingRun run) {
    final count = s.count;
    final countId = count.id;
    final reason = 'Инвентаризация №${docNo(count.number, count.deviceCode)}';
    final steps = <Object>[
      for (final (:item, :before, :book, :delta) in s.lines) ...[
        StockEffects.move(
          docType: DocTypes.inventoryCounts,
          docId: countId,
          kind: StockEffectKinds.count,
          lineRef: item.id,
          productId: before.id,
          delta: delta,
          type: 'inventory',
          refType: 'count',
          refId: countId,
          userId: cmd.userId,
          reason: reason,
          // Same id on every register (D-025): one count completed on two
          // registers offline corrects the stock once, not twice.
          idPolicy: LegacyRowId(LegacyEffectKinds.inventoryCount, item.id),
        ),
        AuditRecord(AuditCodes.stockAdjust,
            userId: cmd.userId,
            entity: 'product',
            entityId: before.id,
            details: '$book → ${item.countedQty!} (${before.stockQty} → ${Qty.round(before.stockQty + delta)}); $reason'),
      ],
      RowWrite('inventory_counts', countId,
          op: RowOp.update,
          phase: PlanPhase.status,
          values: InventoryCountsCompanion(
              status: const Value('completed'), completedAt: Value(s.at), updatedAt: Value(s.at))),
      AuditRecord(AuditCodes.inventoryComplete, userId: cmd.userId, entity: 'inventory_count', entityId: countId),
    ];
    return PostingPlan(order: PlanOrder.asWritten, steps: steps.map(planStep).toList(), events: [
      DomainEvent(EventNames.countPosted, docType: DocTypes.inventoryCounts, docId: countId,
          payload: {'lines': s.lines.length}),
      if (s.lines.isNotEmpty) DomainEvent(EventNames.stockMoved, docType: DocTypes.inventoryCounts, docId: countId),
    ]);
  }

  @override
  Future<void> writeRow(RowWrite row, PostingRun run) async {
    final db = run.db;
    switch (row.table) {
      case 'inventory_counts':
        await (db.update(db.inventoryCounts)..where((c) => c.id.equals(row.id)))
            .write(row.values! as InventoryCountsCompanion);
      default:
        throw StateError('$row: not a row of an inventory count');
    }
  }

  @override
  Future<bool> result(CountCommand cmd, CountState state, PostingPlan plan, PostingRun run) async => true;
}

/// The lines with a difference, in today's order. For each counted line the
/// book at the moment of counting is the product's stock minus the
/// movements written after the line's `updated_at`; the line posts
/// counted − book. A product counted on two lines is seen with the stock the
/// first line left (a not tracked product keeps its stock: its movement is
/// skipped, its audit row is not). A zero difference posts nothing.
Future<List<CountLineState>> _countLines(PostingRun run, List<InventoryCountItem> items) async {
  final db = run.db;
  final now = <String, Product>{};
  final lines = <CountLineState>[];
  for (final it in items) {
    final p = now[it.productId] ??=
        await (db.select(db.products)..where((t) => t.id.equals(it.productId))).getSingle();
    final moved = await stockMovedSince(db, it.productId, it.updatedAt);
    final book = Qty.round(p.stockQty - moved);
    final delta = Qty.round(it.countedQty! - book);
    if (delta == 0) continue;
    lines.add((item: it, before: p, book: book, delta: delta));
    if (p.trackStock) now[p.id] = p.copyWith(stockQty: Qty.round(p.stockQty + delta));
  }
  return lines;
}

/// Sum of the live movements of [productId] written strictly after [at]
/// (whole seconds, as v7 stores them: a movement in the same second as the
/// count counts as before it).
Future<double> stockMovedSince(AppDatabase db, String productId, DateTime at) async {
  final sum = db.stockMovements.qty.sum();
  final row = await (db.selectOnly(db.stockMovements)
        ..addColumns([sum])
        ..where(db.stockMovements.productId.equals(productId) &
            db.stockMovements.deletedAt.isNull() &
            db.stockMovements.createdAt.isBiggerThanValue(at)))
      .getSingle();
  return Qty.round(row.read(sum) ?? 0);
}

/// The draft count [countId] and its counted lines (refuses a closed count).
Future<(InventoryCount, List<InventoryCountItem>)> _countAndItems(PostingRun run, String countId) async {
  final db = run.db;
  final count = await (db.select(db.inventoryCounts)..where((c) => c.id.equals(countId))).getSingle();
  if (count.status != 'draft') {
    throw BusinessException(L.current.errCountClosed);
  }
  final items = await (db.select(db.inventoryCountItems)
        ..where((i) => i.countId.equals(countId) & i.countedQty.isNotNull()))
      .get();
  return (count, items);
}
