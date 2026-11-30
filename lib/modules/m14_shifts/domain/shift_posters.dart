// Shift open, cash operations and shift close through the posting engine
// (plan_engine §12.14; doc types `shifts`, `cash_movements`). Part of
// shift_service.dart: the service keeps the checks that run before the
// transaction (amounts, the kind of a cash operation); the posters keep the
// checks inside it in today's order and the writes in today's order
// ([PlanOrder.asWritten]).
//
// v7 has no money journal: a cash operation is its `cash_movements` row (the
// drawer is derived from document rows in [ShiftService.report]), so the
// posters write document rows only.
// TODO(E5): v8 `MoneyEffect`s `cash.<kind>` (legs 1/2), `shift.close_diff`
//   and `shift.open_diff` behind build.posting_ek (MM §6.17–6.20).
//
// Idempotency (plan_engine §7): the shift id and the cash movement id are
// the command id when the caller passes one, so a repeat finds the posted
// document; the close keeps its status refusal on a repeat (OQ-E4-10).
part of 'shift_service.dart';

/// A shift open command (`openingCash` ≥ 0 checked by [ShiftService.open]).
final class ShiftOpenCommand {
  const ShiftOpenCommand({required this.userId, required this.openingCash, this.registerId});
  final String userId;
  final int openingCash;
  final String? registerId;
}

/// What [ShiftOpenPoster.load] read.
final class ShiftOpenState {
  const ShiftOpenState(this.shiftId, this.deviceCode, this.at);
  final String shiftId;
  final String? deviceCode;
  final DateTime at;
}

final class ShiftOpenPoster extends DocumentPoster<ShiftOpenCommand, ShiftOpenState, Shift> {
  const ShiftOpenPoster(this.svc);
  final ShiftService svc;

  @override
  String get docType => DocTypes.shifts;

  /// A repeat (same command id = shift id) returns the stored shift, before
  /// the «already open» check that would refuse it; the id of another
  /// user's or another amount's shift is `already_posted`.
  @override
  Future<Shift?> findExisting(ShiftOpenCommand cmd, PostingRun run) async {
    final id = run.ctx.commandId;
    if (id == null) return null;
    final db = run.db;
    final s = await (db.select(db.shifts)..where((t) => t.id.equals(id))).getSingleOrNull();
    if (s == null) return null;
    if (s.openedBy != cmd.userId || s.openingCash != cmd.openingCash || s.registerId != cmd.registerId) {
      throw alreadyPostedByOther();
    }
    return s;
  }

  @override
  Future<GuardRequirement> requirement(ShiftOpenCommand cmd, PostingRun run) async =>
      const GuardRequirement(docType: DocTypes.shifts, permissions: [PermissionNeed(PermKeys.shiftOpen)]);

  /// One open shift per register, as before.
  @override
  Future<ShiftOpenState> load(ShiftOpenCommand cmd, PostingRun run) async {
    final existing = await svc.currentShift(registerId: cmd.registerId);
    if (existing != null) {
      throw BusinessException(L.current.errShiftAlreadyOpen(docNo(existing.number, existing.deviceCode)));
    }
    return ShiftOpenState(run.ctx.commandId ?? newId(), await run.db.deviceCode(), DateTime.now());
  }

  @override
  Future<Map<String, int>> allocateNumbers(ShiftOpenCommand cmd, ShiftOpenState state, PostingRun run) async => {
    'shift': await run.db.nextNumber('shift'),
  };

  /// Shift row → audit `shift.open`, as before.
  @override
  PostingPlan plan(ShiftOpenCommand cmd, ShiftOpenState s, Map<String, int> numbers, PostingRun run) => PostingPlan(
    order: PlanOrder.asWritten,
    steps: [
      RowWrite(
        'shifts',
        s.shiftId,
        values: ShiftsCompanion.insert(
          id: s.shiftId,
          number: numbers['shift']!,
          deviceCode: Value(s.deviceCode),
          registerId: Value(cmd.registerId),
          openedBy: cmd.userId,
          openedAt: s.at,
          openingCash: Value(cmd.openingCash),
        ),
      ),
      AuditRecord(
        AuditCodes.shiftOpen,
        userId: cmd.userId,
        entity: 'shift',
        entityId: s.shiftId,
        details: 'opening=${cmd.openingCash}',
      ),
    ].map(planStep).toList(),
    events: [
      DomainEvent(
        EventNames.shiftOpened,
        docType: DocTypes.shifts,
        docId: s.shiftId,
        payload: {'shift_id': s.shiftId, 'register_id': cmd.registerId},
      ),
    ],
  );

  @override
  Future<void> writeRow(RowWrite row, PostingRun run) => _writeShiftRow(run.db, row);

  @override
  Future<Shift> result(ShiftOpenCommand cmd, ShiftOpenState s, PostingPlan plan, PostingRun run) =>
      (run.db.select(run.db.shifts)..where((t) => t.id.equals(s.shiftId))).getSingle();
}

/// A cash operation command (amount > 0 and a known kind checked by
/// [ShiftService.cashMovement]).
final class CashMovementCommand {
  const CashMovementCommand({
    required this.shiftId,
    required this.kind,
    required this.amount,
    required this.userId,
    this.reason,
    this.expenseCategory,
  });
  final String shiftId;

  /// `pay_in`, `pay_out`, `expense` or `collection`.
  final String kind;
  final int amount;
  final String userId;
  final String? reason;
  final String? expenseCategory;
}

final class CashMovementPoster extends DocumentPoster<CashMovementCommand, String, bool> {
  const CashMovementPoster(this.svc);
  final ShiftService svc;

  @override
  String get docType => DocTypes.cashMovements;

  /// A repeat (same command id = movement id) changes nothing; the id of
  /// another operation (shift, kind, amount or author) is `already_posted`.
  @override
  Future<bool?> findExisting(CashMovementCommand cmd, PostingRun run) async {
    final id = run.ctx.commandId;
    if (id == null) return null;
    final db = run.db;
    final m = await (db.select(db.cashMovements)..where((t) => t.id.equals(id))).getSingleOrNull();
    if (m == null) return null;
    if (m.shiftId != cmd.shiftId || m.kind != cmd.kind || m.amount != cmd.amount || m.userId != cmd.userId) {
      throw alreadyPostedByOther();
    }
    return true;
  }

  /// The key of the kind, first in the transaction, as before: `cash.in_out`
  /// (a pay-out with `max_payout` and the cumulative `max_payout_per_shift`
  /// of this user's pay-outs in the shift, UR §2.5 p.6), `cash.expense`
  /// (`max_amount`) or `cash.collection`.
  @override
  Future<GuardRequirement> requirement(CashMovementCommand cmd, PostingRun run) async {
    final PermissionNeed need;
    switch (cmd.kind) {
      case 'pay_out':
        final db = run.db;
        final paid =
            await (db.selectOnly(db.cashMovements)
                  ..addColumns([db.cashMovements.amount.sum()])
                  ..where(
                    db.cashMovements.shiftId.equals(cmd.shiftId) &
                        db.cashMovements.kind.equals('pay_out') &
                        db.cashMovements.userId.equals(cmd.userId) &
                        db.cashMovements.deletedAt.isNull(),
                  ))
                .getSingle();
        need = PermissionNeed(
          PermKeys.cashInOut,
          values: {
            'max_payout': cmd.amount,
            'max_payout_per_shift': (paid.read(db.cashMovements.amount.sum()) ?? 0) + cmd.amount,
          },
        );
      case 'expense':
        need = PermissionNeed(PermKeys.cashExpense, values: {'max_amount': cmd.amount});
      case 'collection':
        need = const PermissionNeed(PermKeys.cashCollection);
      default: // pay_in
        need = const PermissionNeed(PermKeys.cashInOut);
    }
    return GuardRequirement(docType: DocTypes.cashMovements, docId: cmd.shiftId, permissions: [need]);
  }

  /// The shift must be open; money going out must be in the drawer.
  @override
  Future<String> load(CashMovementCommand cmd, PostingRun run) async {
    final db = run.db;
    final shift = await (db.select(db.shifts)..where((s) => s.id.equals(cmd.shiftId))).getSingle();
    if (shift.status != 'open') throw BusinessException(L.current.errShiftClosed);
    if (cmd.kind != 'pay_in') {
      final rep = await svc.report(cmd.shiftId);
      if (cmd.amount > rep.expectedCash) {
        throw BusinessException(L.current.errNotEnoughCash);
      }
    }
    return run.ctx.commandId ?? newId();
  }

  /// Movement row → audit `cash.<kind>`, as before.
  @override
  PostingPlan plan(CashMovementCommand cmd, String id, Map<String, int> numbers, PostingRun run) => PostingPlan(
    order: PlanOrder.asWritten,
    steps: [
      RowWrite(
        'cash_movements',
        id,
        values: CashMovementsCompanion.insert(
          id: id,
          shiftId: cmd.shiftId,
          kind: cmd.kind,
          amount: cmd.amount,
          reason: Value(cmd.reason),
          expenseCategory: Value(cmd.expenseCategory),
          userId: Value(cmd.userId),
        ),
      ),
      AuditRecord(
        _cashAuditCodes[cmd.kind]!,
        userId: cmd.userId,
        entity: 'shift',
        entityId: cmd.shiftId,
        details: '${cmd.amount}; ${cmd.reason ?? ''}',
      ),
    ].map(planStep).toList(),
    events: [
      DomainEvent(
        switch (cmd.kind) {
          'pay_in' => EventNames.cashPaidIn,
          'collection' => EventNames.cashCollected,
          _ => EventNames.cashPaidOut, // pay_out, expense: cash leaves the drawer
        },
        docType: DocTypes.cashMovements,
        docId: id,
        payload: {'shift_id': cmd.shiftId, 'amount': cmd.amount},
      ),
    ],
  );

  @override
  Future<void> writeRow(RowWrite row, PostingRun run) => _writeShiftRow(run.db, row);

  @override
  Future<bool> result(CashMovementCommand cmd, String id, PostingPlan plan, PostingRun run) async => true;
}

/// A shift close command (`countedCash` ≥ 0 checked by [ShiftService.close]).
final class ShiftCloseCommand {
  const ShiftCloseCommand({required this.shiftId, required this.userId, required this.countedCash, this.note});
  final String shiftId;
  final String userId;
  final int countedCash;
  final String? note;
}

final class ShiftClosePoster extends DocumentPoster<ShiftCloseCommand, ShiftReport, ShiftReport> {
  const ShiftClosePoster(this.svc);
  final ShiftService svc;

  PermissionGuard get guard => svc.guard;

  @override
  String get docType => DocTypes.shifts;

  /// `shift.close` only: closing the register's shift opened by another user
  /// stays allowed as before E4 (`shift.close.other`, OQ-P3). The
  /// discrepancy limit is checked in [load], once the report is known.
  @override
  Future<GuardRequirement> requirement(ShiftCloseCommand cmd, PostingRun run) async => GuardRequirement(
    docType: DocTypes.shifts,
    docId: cmd.shiftId,
    permissions: const [PermissionNeed.keyOnly(PermKeys.shiftClose)],
  );

  /// The shift must be open; then `shift.close` with `max_discrepancy`
  /// (counted vs expected cash), as before.
  @override
  Future<ShiftReport> load(ShiftCloseCommand cmd, PostingRun run) async {
    final db = run.db;
    final shift = await (db.select(db.shifts)..where((s) => s.id.equals(cmd.shiftId))).getSingle();
    if (shift.status != 'open') throw BusinessException(L.current.errShiftAlreadyClosed);
    final rep = await svc.report(cmd.shiftId);
    await guard.require(
      run.ctx,
      PermKeys.shiftClose,
      values: {'max_discrepancy': (cmd.countedCash - rep.expectedCash).abs()},
      docType: DocTypes.shifts,
      docId: cmd.shiftId,
    );
    return rep;
  }

  /// Shift row closed → audit `shift.close`, as before.
  @override
  PostingPlan plan(ShiftCloseCommand cmd, ShiftReport rep, Map<String, int> numbers, PostingRun run) => PostingPlan(
    order: PlanOrder.asWritten,
    steps: [
      RowWrite(
        'shifts',
        cmd.shiftId,
        op: RowOp.update,
        phase: PlanPhase.status,
        values: ShiftsCompanion(
          status: const Value('closed'),
          closedBy: Value(cmd.userId),
          closedAt: Value(DateTime.now()),
          expectedCash: Value(rep.expectedCash),
          countedCash: Value(cmd.countedCash),
          note: Value(cmd.note),
          updatedAt: Value(DateTime.now()),
        ),
      ),
      AuditRecord(
        AuditCodes.shiftClose,
        userId: cmd.userId,
        entity: 'shift',
        entityId: cmd.shiftId,
        details: 'expected=${rep.expectedCash}; counted=${cmd.countedCash}',
      ),
    ].map(planStep).toList(),
    events: [
      DomainEvent(
        EventNames.shiftClosed,
        docType: DocTypes.shifts,
        docId: cmd.shiftId,
        payload: {'shift_id': cmd.shiftId, 'register_id': rep.shift.registerId},
      ),
    ],
  );

  @override
  Future<void> writeRow(RowWrite row, PostingRun run) => _writeShiftRow(run.db, row);

  /// The report of the closed shift (read after the update, as before).
  @override
  Future<ShiftReport> result(ShiftCloseCommand cmd, ShiftReport rep, PostingPlan plan, PostingRun run) =>
      svc.report(cmd.shiftId);
}

/// The rows of the shift documents: the shift itself and its cash movements.
Future<void> _writeShiftRow(AppDatabase db, RowWrite row) async {
  switch ((row.table, row.op)) {
    case ('shifts', RowOp.insert):
      await db.into(db.shifts).insert(row.values! as ShiftsCompanion);
    case ('shifts', RowOp.update):
      await (db.update(db.shifts)..where((s) => s.id.equals(row.id))).write(row.values! as ShiftsCompanion);
    case ('cash_movements', RowOp.insert):
      await db.into(db.cashMovements).insert(row.values! as CashMovementsCompanion);
    default:
      throw StateError('$row: not a row of a shift document');
  }
}

/// Audit code of each `cash_movements.kind` (the codes v7 wrote as
/// `'cash.$kind'`, byte-identical).
const _cashAuditCodes = <String, String>{
  'pay_in': AuditCodes.cashPayIn,
  'pay_out': AuditCodes.cashPayOut,
  'expense': AuditCodes.cashExpense,
  'collection': AuditCodes.cashCollection,
};
