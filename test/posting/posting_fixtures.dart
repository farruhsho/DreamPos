// A small document type for the posting engine unit tests: a cash pay-in
// with two effects (listed customer-before-stock, so the canonical order
// shows), one audit row and one event. Effect writers record what they
// applied into `settings` rows (a table without foreign keys), so a rollback
// is visible.
import 'package:drift/drift.dart' hide isNull;
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/events/event_names.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/registries/audit_codes.g.dart';
import 'package:dreampos/core/registries/effect_kinds.g.dart';
import 'package:dreampos/core/registries/permission_catalog.g.dart';
import 'package:dreampos/domain/errors.dart';
import 'package:dreampos/domain/posting/audit_writer.dart';
import 'package:dreampos/domain/posting/command_context.dart';
import 'package:dreampos/domain/posting/document_poster.dart';
import 'package:dreampos/domain/posting/effects.dart';
import 'package:dreampos/domain/posting/event_outbox.dart';
import 'package:dreampos/domain/posting/posting_guard.dart';
import 'package:dreampos/domain/posting/posting_plan.dart';
import 'package:dreampos/domain/posting/posting_registry.dart';

const ownerId = '00000000-0000-4000-8000-0000000000a1';
const cashierId = '00000000-0000-4000-8000-0000000000a2';
const storekeeperId = '00000000-0000-4000-8000-0000000000a3';
const shiftId = '00000000-0000-4000-8000-0000000000b1';

Future<void> seedUsersAndShift(AppDatabase db) async {
  for (final (id, role) in [(ownerId, Role.owner), (cashierId, Role.cashier), (storekeeperId, Role.storekeeper)]) {
    await db.into(db.users).insert(UsersCompanion.insert(id: id, name: role.name, role: role.name, pinHash: 'h', pinSalt: 's'));
  }
  await db.into(db.shifts).insert(
      ShiftsCompanion.insert(id: shiftId, number: 1, openedBy: ownerId, openedAt: DateTime(2026, 1, 1)));
}

/// Pay-in command. [failIn] names the step that throws: 'validate',
/// 'stock' (the stock writer), 'audit' (an unknown audit code).
final class PayIn {
  const PayIn(this.amount, {this.userId = ownerId, this.failIn, this.order = PlanOrder.canonical});
  final int amount;
  final String userId;
  final String? failIn;
  final PlanOrder order;
}

final class PayInPoster extends DocumentPoster<PayIn, Shift, String> {
  PayInPoster({this.log});

  /// Engine calls, in order (to check the step order).
  final List<String>? log;

  @override
  String get docType => DocTypes.cashMovements;

  @override
  Future<String?> findExisting(PayIn cmd, PostingRun run) async {
    log?.add('findExisting');
    final id = run.ctx.commandId;
    if (id == null) return null;
    final row = await (run.db.select(run.db.cashMovements)..where((c) => c.id.equals(id))).getSingleOrNull();
    return row?.id;
  }

  @override
  Future<GuardRequirement> requirement(PayIn cmd, PostingRun run) async {
    log?.add('requirement');
    return GuardRequirement(docType: docType, docId: shiftId, permissions: const [PermissionNeed(PermKeys.cashInOut)]);
  }

  @override
  Future<Shift> load(PayIn cmd, PostingRun run) async {
    log?.add('load');
    return (run.db.select(run.db.shifts)..where((s) => s.id.equals(shiftId))).getSingle();
  }

  @override
  Future<void> validate(PayIn cmd, Shift state, PostingRun run) async {
    log?.add('validate');
    if (cmd.failIn == 'validate') throw BusinessException('invalid', code: 'test_invalid');
    if (state.status != 'open') throw BusinessException('closed', code: 'test_closed');
  }

  @override
  Future<Map<String, int>> allocateNumbers(PayIn cmd, Shift state, PostingRun run) async {
    log?.add('numbers');
    return const {};
  }

  @override
  PostingPlan plan(PayIn cmd, Shift state, Map<String, int> numbers, PostingRun run) {
    log?.add('plan');
    final id = run.ctx.commandId ?? newId();
    return PostingPlan(order: cmd.order, steps: [
      AuditStep(AuditRecord(cmd.failIn == 'audit' ? 'no.such_code' : AuditCodes.cashPayIn,
          userId: cmd.userId, entity: 'shift', entityId: shiftId, details: '${cmd.amount}; ')),
      EffectStep(Effect(
          journal: EffectJournal.customer,
          docType: docType,
          docId: id,
          kind: CustomerLedgerKinds.debtSale,
          lineRef: 0,
          data: {'amount': cmd.amount})),
      EffectStep(Effect(
          journal: EffectJournal.stock,
          docType: docType,
          docId: id,
          kind: 'stock',
          lineRef: 1,
          data: {'fail': cmd.failIn == 'stock'})),
      RowWrite('cash_movements', id,
          values: CashMovementsCompanion.insert(
              id: id, shiftId: shiftId, kind: 'pay_in', amount: cmd.amount, userId: Value(cmd.userId))),
    ], events: [
      DomainEvent(EventNames.cashPaidIn, docType: docType, docId: id, payload: {'amount': cmd.amount}),
    ]);
  }

  @override
  Future<void> writeRow(RowWrite row, PostingRun run) async {
    log?.add('row:${row.table}');
    await run.db.into(run.db.cashMovements).insert(row.values! as CashMovementsCompanion);
  }

  @override
  Future<String> result(PayIn cmd, Shift state, PostingPlan plan, PostingRun run) async {
    log?.add('result');
    return (plan.steps.whereType<RowWrite>().single).id;
  }
}

/// Writer of [journal] that records each effect as a `settings` row
/// `effect:<journal>:<row id>` and appends to [log].
final class RecordingWriter implements EffectWriter {
  RecordingWriter(this.journal, this.log);
  @override
  final EffectJournal journal;
  final List<String> log;

  @override
  Future<void> apply(Effect effect, PostingRun run) async {
    log.add('${journal.name}:${effect.kind}');
    if (effect.data['fail'] == true) throw BusinessException('writer refused', code: 'test_writer');
    await run.db.setSetting('effect:${journal.name}:${run.rowIdOf(effect)}', effect.kind);
  }
}

/// Stage guard that logs and optionally refuses.
final class LoggingStageGuard implements StageGuard {
  LoggingStageGuard(this.id, this.log, {this.refuse = false});
  @override
  final String id;
  final List<String> log;
  final bool refuse;
  @override
  Future<void> check(GuardRequirement r, CommandContext ctx) async {
    log.add('guard:$id');
    if (refuse) throw BusinessException('$id refused', code: 'test_$id');
  }
}

Future<int> countRows(AppDatabase db, String table) async =>
    (await db.customSelect('SELECT COUNT(*) AS n FROM "$table"').getSingle()).read<int>('n');

Future<int> effectRows(AppDatabase db) async =>
    (await db.customSelect("SELECT COUNT(*) AS n FROM settings WHERE key LIKE 'effect:%'").getSingle()).read<int>('n');
