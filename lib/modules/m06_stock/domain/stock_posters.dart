// Write-off, stock adjustment and inventory count completion through the
// posting engine (plan_engine §12.11, §12.12; doc types `write_offs`,
// `inventory_counts`). Part of stock_service.dart.
//
// E5 G5 (DB §3.4.11, §3.4.12; E5_SCHEMA_FREEZE Р-16, Р-36):
//  * a write-off of its own is a posted `write_offs` document (number of the
//    series `writeoff`, one line) whose movement has the effect key of the
//    document; its id is the command id when the caller passes one (a
//    repeat finds it, plan_engine §7). The write-off of a warranty
//    replacement stays the movement of its claim (legacy id given by the
//    caller, DB §3.4.1);
//  * a manual correction of the stock (`setStock`, OQ-E4-27) is a one-line
//    `inventory_counts` document of kind `spot`, posted at once: the line's
//    entry and the difference to the stock as before (same movement type,
//    screen and right `stock.adjust`);
//  * a count posts counted − book at the moment of counting (as Э0) with the
//    effect keys of v8; a draft of v7 first checks its legacy key
//    `effectId('inventory_count', item)` (INVENTORY ПР-ИЛ-28, Р-36). The
//    lines get their difference, book quantity and value; the count its
//    surplus / shortage totals and `posted_by`.
// The plans write in today's order ([PlanOrder.asWritten]).
part of 'stock_service.dart';

/// Status values of `inventory_counts` (DB §3.4.11; `completed` = posted).
abstract final class CountStatus {
  static const draft = 'draft';
  static const completed = 'completed';
  static const cancelled = 'cancelled';
}

/// Counter of the spot counts (their numbers are negated in the table).
const spotCountSeries = 'inventory_spot';

/// `inventory_counts.kind` (DB §3.4.11).
abstract final class CountKinds {
  static const count = 'count';
  static const spot = 'spot';
  static const fix = 'fix';
}

/// A write-off command (`qty` > 0 checked by [StockService.writeOff]).
final class WriteOffCommand {
  const WriteOffCommand(
      {required this.productId,
      required this.qty,
      required this.reason,
      this.userId,
      this.sourceDocType,
      this.sourceDocId,
      this.reasonCode,
      this.id});
  final String productId;
  final double qty;
  final String reason;
  final String? userId;

  /// The document the write-off belongs to (a warranty replacement:
  /// `warranty_claims` + the claim id, DB §3.4.1); null: a write-off of its
  /// own (a `write_offs` document, E5 G5).
  final String? sourceDocType;
  final String? sourceDocId;

  /// Reason code (DB §3.4.12); null: from the reason text
  /// ([writeoffReasonCode], the texts of all four languages).
  final String? reasonCode;

  /// Movement id given by the caller (a legacy `effectId`, D-025).
  final String? id;

  bool get ownDocument => sourceDocType == null;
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

/// What [WriteOffPoster.load] read: the document id and tenancy.
final class WriteOffState {
  const WriteOffState(this.id, this.doc, this.deviceCode, this.unitCost, this.at);
  final String id;
  final DocContext doc;
  final String? deviceCode;

  /// The average cost now (the document's value estimate; the movement
  /// carries the exact value).
  final int unitCost;
  final DateTime at;
}

final class WriteOffPoster extends DocumentPoster<WriteOffCommand, WriteOffState, bool> {
  const WriteOffPoster();

  @override
  String get docType => DocTypes.writeOffs;

  /// A write-off of its own: the document of the command id; the warranty
  /// replacement: its movement.
  @override
  Future<bool?> findExisting(WriteOffCommand cmd, PostingRun run) async {
    if (!cmd.ownDocument) return _findMovement(run, productId: cmd.productId, userId: cmd.userId, type: 'writeoff');
    final id = run.ctx.commandId;
    if (id == null) return null;
    final db = run.db;
    final w = await (db.select(db.writeOffs)..where((t) => t.id.equals(id))).getSingleOrNull();
    if (w == null) {
      // the command id of another document (a correction: a spot count)
      if (await (db.select(db.inventoryCounts)..where((t) => t.id.equals(id))).getSingleOrNull() != null) {
        throw alreadyPostedByOther();
      }
      return null;
    }
    final line = await (db.select(db.writeOffItems)..where((t) => t.writeOffId.equals(id))).get();
    if ((w.createdBy != null && w.createdBy != cmd.userId) || line.length != 1 || line.single.productId != cmd.productId) {
      throw alreadyPostedByOther();
    }
    return true;
  }

  /// `stock.writeoff` with the value at today's cost (the product may be
  /// missing here: the movement refuses it later, as before).
  @override
  Future<GuardRequirement> requirement(WriteOffCommand cmd, PostingRun run) async {
    final db = run.db;
    final p = await CatalogReads(db).byId(cmd.productId);
    return GuardRequirement(docType: DocTypes.writeOffs, docId: cmd.id, permissions: [
      PermissionNeed(PermKeys.stockWriteoff, values: {'max_value': ((p?.costPrice ?? 0) * cmd.qty).round()}),
    ]);
  }

  @override
  Future<WriteOffState> load(WriteOffCommand cmd, PostingRun run) async {
    final db = run.db;
    final p = await CatalogReads(db).byId(cmd.productId);
    // an unknown product is refused as the movement refused it before E5
    if (p == null) throw StateError('No element');
    return WriteOffState(cmd.id ?? run.ctx.commandId ?? newId(), await docContextOf(DriftLegacySql(db), userId: cmd.userId),
        await db.deviceCode(), p.costPrice, _wholeSecondsOf(DateTime.now()));
  }

  @override
  Future<Map<String, int>> allocateNumbers(WriteOffCommand cmd, WriteOffState state, PostingRun run) async =>
      cmd.ownDocument ? {'writeoff': await run.db.nextNumber('writeoff')} : const {};

  @override
  PostingPlan plan(WriteOffCommand cmd, WriteOffState s, Map<String, int> numbers, PostingRun run) {
    final docId = s.id;
    final reasonCode = cmd.reasonCode ?? writeoffReasonCode(cmd.reason);
    final qty = Qty.round(cmd.qty);
    final lineId = cmd.ownDocument ? naturalId('write_off_item', [docId, 1]) : null;
    return PostingPlan(order: PlanOrder.asWritten, steps: [
      if (cmd.ownDocument) ...[
        RowWrite('write_offs', docId,
            values: WriteOffsCompanion.insert(
              id: docId,
              number: numbers['writeoff']!,
              deviceCode: Value(s.deviceCode),
              registerId: Value(s.doc.registerId),
              branchId: Value(s.doc.branchId),
              docDate: s.at,
              businessDate: s.doc.businessDate(s.at),
              status: const Value('posted'),
              postedAt: Value(s.at),
              postedBy: Value(s.doc.user),
              createdBy: Value(s.doc.user),
              currencyCode: s.doc.currency,
              note: Value(cmd.reason),
              warehouseId: s.doc.warehouseId,
              reasonCode: reasonCode,
              totalCost: Value((s.unitCost * qty).round()),
              createdAt: Value(s.at),
              updatedAt: Value(s.at),
            )),
        RowWrite('write_off_items', lineId!,
            phase: PlanPhase.lines,
            values: WriteOffItemsCompanion.insert(
              id: lineId,
              writeOffId: docId,
              lineNo: 1,
              variantId: cmd.productId,
              productId: cmd.productId,
              qty: qty,
              unitCost: Value(s.unitCost),
              costAmount: Value((s.unitCost * qty).round()),
              createdAt: Value(s.at),
              updatedAt: Value(s.at),
            )),
      ],
      StockEffects.move(
        docType: cmd.sourceDocType ?? DocTypes.writeOffs,
        docId: cmd.sourceDocId ?? docId,
        kind: cmd.sourceDocType == DocTypes.warrantyClaims ? StockEffectKinds.replacement : StockEffectKinds.stock,
        lineRef: 1,
        productId: cmd.productId,
        delta: -cmd.qty,
        type: 'writeoff',
        reasonCode: reasonCode,
        userId: cmd.userId,
        reason: cmd.reason,
        enforce: true,
        id: cmd.id,
        idPolicy: cmd.ownDocument ? const EffectKeyRowId() : _movementIdPolicy(run),
      ),
      AuditRecord(AuditCodes.stockWriteoff,
          userId: cmd.userId, entity: 'product', entityId: cmd.productId, details: '${cmd.qty}; ${cmd.reason}'),
    ].map(planStep).toList(), events: [
      DomainEvent(EventNames.writeoffPosted, docType: DocTypes.writeOffs, docId: docId, payload: {'qty': cmd.qty}),
      DomainEvent(EventNames.stockMoved, docType: DocTypes.writeOffs, docId: docId),
    ]);
  }

  @override
  Future<void> writeRow(RowWrite row, PostingRun run) async {
    final db = run.db;
    switch (row.table) {
      case 'write_offs':
        await db.into(db.writeOffs).insert(row.values! as WriteOffsCompanion);
      case 'write_off_items':
        await db.into(db.writeOffItems).insert(row.values! as WriteOffItemsCompanion);
      default:
        throw StateError('$row: not a row of a write-off');
    }
  }

  @override
  Future<bool> result(WriteOffCommand cmd, WriteOffState state, PostingPlan plan, PostingRun run) async => true;
}

/// A manual stock correction to an absolute quantity.
final class SetStockCommand {
  const SetStockCommand(
      {required this.productId, required this.newQty, required this.reason, this.userId, this.type = 'adjustment', this.id});
  final String productId;
  final double newQty;
  final String reason;
  final String? userId;
  final String type;
  final String? id;
}

/// What [SetStockPoster.load] read: the product, the spot count id and the
/// tenancy.
final class SetStockState {
  const SetStockState(this.product, this.countId, this.doc, this.deviceCode, this.at);
  final Product product;
  final String countId;
  final DocContext doc;
  final String? deviceCode;
  final DateTime at;

  String get itemId => countItemId(countId, product.id);
}

/// The manual correction as a one-line spot count posted at once (Р-16,
/// OQ-E5-15): `inventory_counts` kind `spot` (number of the `inventory`
/// series), its line and entry, the movement of the difference.
final class SetStockPoster extends DocumentPoster<SetStockCommand, SetStockState, bool> {
  const SetStockPoster();

  // v7 checks `stock.adjust` under the write-off document type; the right
  // and its check stay (E5_SCHEMA_FREEZE Р-16: screen and rights unchanged).
  @override
  String get docType => DocTypes.writeOffs;

  /// A repeat finds the spot count of the command id.
  @override
  Future<bool?> findExisting(SetStockCommand cmd, PostingRun run) async {
    final id = run.ctx.commandId;
    if (id == null) return null;
    final db = run.db;
    final c = await (db.select(db.inventoryCounts)..where((t) => t.id.equals(id))).getSingleOrNull();
    if (c == null) {
      // the command id of another document (a write-off)
      if (await (db.select(db.writeOffs)..where((t) => t.id.equals(id))).getSingleOrNull() != null) {
        throw alreadyPostedByOther();
      }
      return null;
    }
    final items = await (db.select(db.inventoryCountItems)..where((t) => t.countId.equals(id))).get();
    if (c.kind != CountKinds.spot || c.userId != cmd.userId || items.any((i) => i.productId != cmd.productId)) {
      throw alreadyPostedByOther();
    }
    return true;
  }

  @override
  Future<GuardRequirement> requirement(SetStockCommand cmd, PostingRun run) async {
    final p = await _product(run, cmd.productId);
    final delta = Qty.round(cmd.newQty - p.stockQty);
    return GuardRequirement(docType: DocTypes.writeOffs, docId: cmd.id, permissions: [
      PermissionNeed(PermKeys.stockAdjust, values: {'max_value': (p.costPrice * delta.abs()).round()}),
    ]);
  }

  @override
  Future<SetStockState> load(SetStockCommand cmd, PostingRun run) async {
    final db = run.db;
    return SetStockState(await _product(run, cmd.productId), cmd.id ?? run.ctx.commandId ?? newId(),
        await docContextOf(DriftLegacySql(db), userId: cmd.userId), await db.deviceCode(), _wholeSecondsOf(DateTime.now()));
  }

  /// A spot count is numbered in a series of its own, negated (OQ-E5-87):
  /// the numbers of the counts of the counts screen go on as in 1.x.
  @override
  Future<Map<String, int>> allocateNumbers(SetStockCommand cmd, SetStockState state, PostingRun run) async =>
      Qty.round(cmd.newQty - state.product.stockQty) == 0
          ? const {}
          : {spotCountSeries: await run.db.nextNumber(spotCountSeries)};

  /// Nothing to write when the stock already is [SetStockCommand.newQty].
  @override
  PostingPlan plan(SetStockCommand cmd, SetStockState s, Map<String, int> numbers, PostingRun run) {
    final p = s.product;
    final delta = Qty.round(cmd.newQty - p.stockQty);
    if (delta == 0) return PostingPlan(order: PlanOrder.asWritten);
    final countId = s.countId;
    final itemId = s.itemId;
    final counted = Qty.round(cmd.newQty);
    return PostingPlan(order: PlanOrder.asWritten, steps: [
      RowWrite('inventory_counts', countId,
          values: InventoryCountsCompanion.insert(
            id: countId,
            number: -numbers[spotCountSeries]!,
            deviceCode: Value(s.deviceCode),
            status: const Value(CountStatus.completed),
            userId: Value(cmd.userId),
            note: Value(cmd.reason),
            completedAt: Value(s.at),
            branchId: Value(s.doc.branchId),
            warehouseId: Value(s.doc.warehouseId),
            docDate: Value(s.at),
            businessDate: Value(s.doc.businessDate(s.at)),
            postedBy: Value(s.doc.user),
            scope: const Value('selected'),
            startedAt: Value(s.at),
            kind: const Value(CountKinds.spot),
            surplusAmount: Value(delta > 0 ? (delta * p.costPrice).round() : 0),
            shortageAmount: Value(delta < 0 ? (-delta * p.costPrice).round() : 0),
            createdAt: Value(s.at),
            updatedAt: Value(s.at),
          )),
      RowWrite('inventory_count_items', itemId,
          phase: PlanPhase.lines,
          values: InventoryCountItemsCompanion.insert(
            id: itemId,
            countId: countId,
            productId: p.id,
            expectedQty: p.stockQty,
            countedQty: Value(counted),
            unitCost: Value(p.costPrice),
            lineNo: const Value(1),
            variantId: Value(p.id),
            bookQtyAtCount: Value(p.stockQty),
            countedAt: Value(s.at),
            diffQty: Value(delta),
            diffAmount: Value((delta * p.costPrice).round()),
            postedCountedQty: Value(counted),
            createdAt: Value(s.at),
            updatedAt: Value(s.at),
          )),
      RowWrite('inventory_count_entries', naturalId('count_entry', [itemId, 1]),
          phase: PlanPhase.lines,
          values: InventoryCountEntriesCompanion.insert(
            id: naturalId('count_entry', [itemId, 1]),
            countId: countId,
            itemId: itemId,
            qty: counted,
            deviceCode: Value(s.deviceCode),
            userId: Value(cmd.userId),
            bookQtyAtEntry: p.stockQty,
            createdAt: Value(s.at),
            updatedAt: Value(s.at),
          )),
      StockEffects.move(
        docType: DocTypes.inventoryCounts,
        docId: countId,
        kind: StockEffectKinds.count,
        lineRef: itemId,
        productId: p.id,
        delta: delta,
        type: cmd.type,
        userId: cmd.userId,
        reason: cmd.reason,
        id: cmd.id,
      ),
      AuditRecord(AuditCodes.stockAdjust,
          userId: cmd.userId,
          entity: 'product',
          entityId: p.id,
          details: '${p.stockQty} → ${cmd.newQty}; ${cmd.reason}'),
    ].map(planStep).toList(), events: [
      DomainEvent(EventNames.stockMoved, docType: DocTypes.inventoryCounts, docId: countId),
    ]);
  }

  @override
  Future<void> writeRow(RowWrite row, PostingRun run) => _writeCountRow(run.db, row);

  @override
  Future<bool> result(SetStockCommand cmd, SetStockState state, PostingPlan plan, PostingRun run) async => true;
}

Future<Product> _product(PostingRun run, String id) async =>
    await CatalogReads(run.db).byId(id) ?? (throw StateError('No element'));

/// Completion of an inventory count.
final class CountCommand {
  const CountCommand({required this.countId, this.userId});
  final String countId;
  final String? userId;
}

/// One counted line of a count: the product as it is before this line, the
/// book quantity at the moment the line was counted and the difference
/// counted − book that is posted (INV §8.5, ПР-ИЛ-09; 0: no movement).
typedef CountLineState = ({InventoryCountItem item, Product before, double book, double delta});

final class CountState {
  const CountState(this.count, this.lines, this.at, this.postedBy);
  final InventoryCount count;

  /// The acting user when the file has their row (FK `posted_by`).
  final String? postedBy;

  /// Every counted line, in today's order (the lines with a difference post
  /// a movement).
  final List<CountLineState> lines;
  final DateTime at;
}

/// Every counted line becomes an `inventory` movement equal to the
/// difference counted − book at the moment the line was counted (CANON §22
/// #7, INV §8.5, ПР-ИЛ-09): the book is the stock now minus the movements
/// written after the line's counting moment (STK-19 on v7: `created_at` of
/// every document; a movement in the same second counts as before the
/// count), so sales and receipts made after counting are kept. Each line
/// with a difference has its `stock.adjust` audit row, then the count is
/// completed.
final class CountPoster extends DocumentPoster<CountCommand, CountState, bool> {
  const CountPoster();

  @override
  String get docType => DocTypes.inventoryCounts;

  /// The count, its status and the «already here» checks come first, as
  /// they did before the permission check (the legacy key of a v7 draft,
  /// INVENTORY ПР-ИЛ-28, and the v8 key); the shortage value is the limit
  /// value of `stock.count.post`.
  @override
  Future<GuardRequirement> requirement(CountCommand cmd, PostingRun run) async {
    final db = run.db;
    final (_, items) = await _countAndItems(run, cmd.countId);
    for (final it in items) {
      // Completed on another register, its header not here yet.
      for (final id in [
        effectId(LegacyEffectKinds.inventoryCount, it.id),
        effectKey(DocTypes.inventoryCounts, cmd.countId, StockEffectKinds.count, it.id),
      ]) {
        if (await (db.select(db.stockMovements)..where((m) => m.id.equals(id))).getSingleOrNull() != null) {
          throw BusinessException(L.current.errEffectDoneElsewhere, code: ErrorCodes.effectDone);
        }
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
    final doc = await docContextOf(DriftLegacySql(run.db), userId: cmd.userId);
    return CountState(count, await _countLines(run, items), _wholeSecondsOf(DateTime.now()), doc.user);
  }

  @override
  PostingPlan plan(CountCommand cmd, CountState s, Map<String, int> numbers, PostingRun run) {
    final count = s.count;
    final countId = count.id;
    final reason = 'Инвентаризация №${docNo(count.number, count.deviceCode)}';
    var surplus = 0, shortage = 0;
    final steps = <Object>[
      for (final (:item, :before, :book, :delta) in s.lines) ...() {
        final amount = (delta * before.costPrice).round();
        if (amount > 0) surplus += amount;
        if (amount < 0) shortage -= amount;
        return <Object>[
          if (delta != 0) ...[
            StockEffects.move(
              docType: DocTypes.inventoryCounts,
              docId: countId,
              kind: StockEffectKinds.count,
              lineRef: item.id,
              productId: before.id,
              delta: delta,
              type: 'inventory',
              userId: cmd.userId,
              reason: reason,
            ),
            AuditRecord(AuditCodes.stockAdjust,
                userId: cmd.userId,
                entity: 'product',
                entityId: before.id,
                details:
                    '$book → ${item.countedQty!} (${before.stockQty} → ${Qty.round(before.stockQty + delta)}); $reason'),
          ],
          RowWrite('inventory_count_items', item.id,
              op: RowOp.update,
              phase: PlanPhase.status,
              values: InventoryCountItemsCompanion(
                bookQtyAtCount: Value(book),
                diffQty: Value(delta),
                diffAmount: Value(amount),
                postedCountedQty: Value(item.countedQty),
                unitCost: Value(before.costPrice),
              )),
        ];
      }(),
    ];
    steps.addAll([
      RowWrite('inventory_counts', countId,
          op: RowOp.update,
          phase: PlanPhase.status,
          values: InventoryCountsCompanion(
              status: const Value(CountStatus.completed),
              completedAt: Value(s.at),
              postedBy: Value(s.postedBy),
              surplusAmount: Value(surplus),
              shortageAmount: Value(shortage),
              updatedAt: Value(s.at))),
      AuditRecord(AuditCodes.inventoryComplete, userId: cmd.userId, entity: 'inventory_count', entityId: countId),
    ]);
    final moved = s.lines.where((l) => l.delta != 0).length;
    return PostingPlan(order: PlanOrder.asWritten, steps: steps.map(planStep).toList(), events: [
      DomainEvent(EventNames.countPosted, docType: DocTypes.inventoryCounts, docId: countId, payload: {'lines': moved}),
      if (moved > 0) DomainEvent(EventNames.stockMoved, docType: DocTypes.inventoryCounts, docId: countId),
    ]);
  }

  @override
  Future<void> writeRow(RowWrite row, PostingRun run) => _writeCountRow(run.db, row);

  @override
  Future<bool> result(CountCommand cmd, CountState state, PostingPlan plan, PostingRun run) async => true;
}

/// The rows of a count document (header, lines, counting entries).
Future<void> _writeCountRow(AppDatabase db, RowWrite row) async {
  switch ((row.table, row.op)) {
    case ('inventory_counts', RowOp.insert):
      await db.into(db.inventoryCounts).insert(row.values! as InventoryCountsCompanion);
    case ('inventory_counts', RowOp.update):
      await (db.update(db.inventoryCounts)..where((c) => c.id.equals(row.id)))
          .write(row.values! as InventoryCountsCompanion);
    case ('inventory_count_items', RowOp.insert):
      await db.into(db.inventoryCountItems).insert(row.values! as InventoryCountItemsCompanion);
    case ('inventory_count_items', RowOp.update):
      await (db.update(db.inventoryCountItems)..where((c) => c.id.equals(row.id)))
          .write(row.values! as InventoryCountItemsCompanion);
    case ('inventory_count_entries', RowOp.insert):
      await db.into(db.inventoryCountEntries).insert(row.values! as InventoryCountEntriesCompanion);
    default:
      throw StateError('$row: not a row of an inventory count');
  }
}

/// Every counted line in today's order with its difference. For each
/// counted line the book at the moment of counting is the product's stock
/// minus the movements written after the line was counted (its `updated_at`,
/// the counting moment `saveCounted` writes, as Э0; `counted_at` holds the
/// same moment); the line posts counted − book. A
/// product counted on two lines is seen with the stock the first line left
/// (a not tracked product keeps its stock: its movement is skipped, its
/// audit row is not).
Future<List<CountLineState>> _countLines(PostingRun run, List<InventoryCountItem> items) async {
  final db = run.db;
  final now = <String, Product>{};
  final lines = <CountLineState>[];
  for (final it in items) {
    final p = now[it.productId] ??= await _product(run, it.productId);
    final moved = await stockMovedSince(db, it.productId, it.updatedAt);
    final book = Qty.round(p.stockQty - moved);
    final delta = Qty.round(it.countedQty! - book);
    lines.add((item: it, before: p, book: book, delta: delta));
    if (delta != 0 && p.trackStock) now[p.id] = p.copyWith(stockQty: Qty.round(p.stockQty + delta));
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
  if (count.status != CountStatus.draft) {
    throw BusinessException(L.current.errCountClosed);
  }
  final items = await (db.select(db.inventoryCountItems)
        ..where((i) => i.countId.equals(countId) & i.countedQty.isNotNull()))
      .get();
  return (count, items);
}

DateTime _wholeSecondsOf(DateTime t) => DateTime.fromMillisecondsSinceEpoch(t.millisecondsSinceEpoch ~/ 1000 * 1000);
