// Posting engine core (Э4): step order, guards, idempotent repeat, rollback,
// audit in the transaction, events only after the commit, nested scopes,
// fail-closed registry, build.posting_ek gate.
import 'package:dreampos/app/posting_setup.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/events/event_names.dart';
import 'package:dreampos/core/registries/audit_codes.g.dart';
import 'package:dreampos/core/registries/error_codes.g.dart';
import 'package:dreampos/core/registries/permission_catalog.g.dart';
import 'package:dreampos/domain/errors.dart';
import 'package:dreampos/domain/posting/command_context.dart';
import 'package:dreampos/domain/posting/document_poster.dart';
import 'package:dreampos/domain/posting/effects.dart';
import 'package:dreampos/domain/posting/event_outbox.dart';
import 'package:dreampos/domain/posting/posting_diagnostics.dart';
import 'package:dreampos/domain/posting/posting_guard.dart';
import 'package:dreampos/domain/posting/posting_plan.dart';
import 'package:dreampos/domain/posting/posting_registry.dart';
import 'package:dreampos/domain/posting/posting_scope.dart';
import 'package:dreampos/modules/m03_access/domain/permission_guard.dart';
import 'package:dreampos/modules/m03_access/domain/permission_resolver.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers.dart';
import 'posting_fixtures.dart';

void main() {
  late AppDatabase db;
  late List<String> log;
  late List<DomainEvent> delivered;
  late PostingRegistry registry;
  late PostingEngine engine;

  PostingRegistry build({GuardChain? guards}) {
    final r = registerPosting(db);
    final reg = PostingRegistry(
      guards: guards ?? r.guards,
      transaction: r.transaction,
      writers: [RecordingWriter(EffectJournal.stock, log), RecordingWriter(EffectJournal.customer, log)],
    );
    reg.bus.subscribe((e) => delivered.add(e));
    return PostingRegistry.install(db, reg);
  }

  setUp(() async {
    db = memoryDb();
    await seedUsersAndShift(db);
    log = [];
    delivered = [];
    PostingDiagnostics.reset();
    registry = build();
    engine = PostingEngine(db, registry: registry);
  });
  tearDown(() => db.close());

  CommandContext ctxOf(String userId, {String? commandId}) => CommandContext.of(userId, commandId: commandId);

  group('post', () {
    test('runs the steps in MM §5.1 order and applies the plan in canonical order', () async {
      final steps = <String>[];
      final id = await engine.post(PayInPoster(log: steps), const PayIn(500), ctxOf(ownerId));
      expect(steps, ['findExisting', 'requirement', 'load', 'validate', 'numbers', 'plan', 'row:cash_movements', 'result']);
      // customer listed before stock in the plan; applied stock → customer
      expect(log, ['stock:stock', 'customer:debt_sale']);
      final row = await (db.select(db.cashMovements)..where((c) => c.id.equals(id))).getSingle();
      expect(row.amount, 500);
      final audit = await db.select(db.auditLog).get();
      expect(audit.map((a) => a.action), [AuditCodes.cashPayIn]);
      expect(await effectRows(db), 2);
      expect(delivered.map((e) => e.name), [EventNames.cashPaidIn]);
      expect(delivered.single.docId, id);
    });

    test('asWritten keeps the poster order (v7 write-order fidelity)', () async {
      final steps = <String>[];
      await engine.post(PayInPoster(log: steps), const PayIn(1, order: PlanOrder.asWritten), ctxOf(ownerId));
      expect(log, ['customer:debt_sale', 'stock:stock']);
      expect(steps.indexOf('row:cash_movements'), steps.indexOf('plan') + 1);
    });

    test('PostingPlan.applyOrder sorts stably by phase', () {
      Effect e(EffectJournal j, int line) =>
          Effect(journal: j, docType: 'sales', docId: 'd', kind: 'stock', lineRef: line);
      final plan = PostingPlan(steps: [
        EffectStep(e(EffectJournal.supplier, 1)),
        const RowWrite('sales', 's', phase: PlanPhase.status),
        EffectStep(e(EffectJournal.stock, 2)),
        const RowWrite('sale_items', 'l', phase: PlanPhase.lines),
        EffectStep(e(EffectJournal.stock, 1)),
        const RowWrite('sales', 'h'),
        EffectStep(e(EffectJournal.customer, 1)),
        EffectStep(e(EffectJournal.docCache, 1)),
      ]);
      expect(plan.applyOrder.map((s) => s.toString()), [
        'Row(insert sales:h)',
        'Row(insert sale_items:l)',
        'Effect(stock sales:d:stock:2)',
        'Effect(stock sales:d:stock:1)',
        'Effect(customer sales:d:stock:1)',
        'Effect(supplier sales:d:stock:1)',
        'Effect(docCache sales:d:stock:1)',
        'Row(insert sales:s)',
      ]);
    });
  });

  group('idempotent repeat (SA ПР-104)', () {
    test('the same commandId returns the posted document without guards, writes, audit or events', () async {
      const cid = '00000000-0000-4000-8000-0000000000c1';
      final first = await engine.post(PayInPoster(), const PayIn(700), ctxOf(ownerId, commandId: cid));
      expect(first, cid);
      final outbox = await countRows(db, 'sync_outbox');
      log.clear();
      delivered.clear();

      // A guard that refuses everything proves the repeat skips the guards.
      final g = <String>[];
      final strict = build(guards: GuardChain(permission: _RefuseAll(), tariff: LoggingStageGuard('tariff', g, refuse: true)));
      final steps = <String>[];
      final again =
          await PostingEngine(db, registry: strict).post(PayInPoster(log: steps), const PayIn(700), ctxOf(ownerId, commandId: cid));
      expect(again, cid);
      expect(steps, ['findExisting']);
      expect(g, isEmpty);
      expect(log, isEmpty);
      expect(delivered, isEmpty);
      expect(await countRows(db, 'cash_movements'), 1);
      expect(await countRows(db, 'audit_log'), 1);
      expect(await countRows(db, 'sync_outbox'), outbox);
      expect(PostingDiagnostics.replays, 1);
    });
  });

  group('rollback', () {
    for (final step in ['validate', 'stock', 'audit']) {
      test('a failure in $step leaves no row, effect, audit or event', () async {
        final outbox = await countRows(db, 'sync_outbox');
        await expectLater(engine.post(PayInPoster(), PayIn(300, failIn: step), ctxOf(ownerId)),
            throwsA(step == 'audit' ? isA<ArgumentError>() : isA<BusinessException>()));
        expect(await countRows(db, 'cash_movements'), 0);
        expect(await effectRows(db), 0);
        expect(await countRows(db, 'audit_log'), 0);
        expect(await countRows(db, 'sync_outbox'), outbox);
        expect(delivered, isEmpty);
      });
    }

    test('a missing journal writer fails closed and rolls back', () async {
      final reg = PostingRegistry.install(
          db, PostingRegistry(guards: registry.guards, writers: [RecordingWriter(EffectJournal.customer, log)]));
      await expectLater(PostingEngine(db, registry: reg).post(PayInPoster(), const PayIn(1), ctxOf(ownerId)),
          throwsA(isA<StateError>()));
      expect(await countRows(db, 'cash_movements'), 0);
      expect(await countRows(db, 'audit_log'), 0);
    });
  });

  group('guards', () {
    test('a role without the key is refused inside the transaction and nothing is written', () async {
      expect(LegacyRolePermissionResolver(db).keysOfRole('storekeeper'), isNot(contains(PermKeys.cashInOut)));
      await expectLater(engine.post(PayInPoster(), const PayIn(5, userId: storekeeperId), ctxOf(storekeeperId)),
          throwsA(isA<BusinessException>().having((e) => e.code, 'code', ErrorCodes.noPermission)));
      expect(await countRows(db, 'cash_movements'), 0);
      expect(await countRows(db, 'audit_log'), 0);
      expect(delivered, isEmpty);
    });

    test('a role with the key passes', () async {
      await engine.post(PayInPoster(), const PayIn(5, userId: cashierId), ctxOf(cashierId));
      expect(await countRows(db, 'cash_movements'), 1);
    });

    test('chain order: permission → tariff → period → register; a stage refusal rolls back', () async {
      final g = <String>[];
      final perm = _LoggingPermission(g);
      PostingRegistry chain({String? refuse}) => build(
          guards: GuardChain(
              permission: perm,
              tariff: LoggingStageGuard('tariff', g, refuse: refuse == 'tariff'),
              period: LoggingStageGuard('period', g, refuse: refuse == 'period'),
              register: LoggingStageGuard('register', g, refuse: refuse == 'register')));
      await PostingEngine(db, registry: chain()).post(PayInPoster(), const PayIn(1), ctxOf(ownerId));
      expect(g, ['permission:${PermKeys.cashInOut}', 'guard:tariff', 'guard:period', 'guard:register']);
      g.clear();
      await expectLater(PostingEngine(db, registry: chain(refuse: 'period')).post(PayInPoster(), const PayIn(1), ctxOf(ownerId)),
          throwsA(isA<BusinessException>().having((e) => e.code, 'code', 'test_period')));
      expect(g, ['permission:${PermKeys.cashInOut}', 'guard:tariff', 'guard:period']);
      expect(await countRows(db, 'cash_movements'), 1);
    });

    test('report mode records the refusal and lets the command through', () async {
      final chain = GuardChain(permission: PermissionGuard.forDb(db), modes: {'cash_movements': GuardMode.report});
      await PostingEngine(db, registry: build(guards: chain))
          .post(PayInPoster(), const PayIn(5, userId: storekeeperId), ctxOf(storekeeperId));
      expect(await countRows(db, 'cash_movements'), 1);
      expect(PostingDiagnostics.guardReports.single.code, ErrorCodes.noPermission);
      expect(PostingDiagnostics.guardReports.single.guard, 'permission');
    });

    test('stubs allow everything on v7', () async {
      const r = GuardRequirement(docType: 'sales');
      final c = CommandContext.of(ownerId);
      await const TariffGuardStub().check(r, c);
      await const PeriodGuardStub().check(r, c);
      await const RegisterBindingGuardStub().check(r, c);
    });
  });

  group('events', () {
    test('are dispatched only after the commit, outside the transaction', () async {
      final seen = <(bool inScope, int rows)>[];
      registry.bus.subscribe((e) async {
        seen.add((PostingScope.current(db) != null, await countRows(db, 'cash_movements')));
      });
      final dispatchedDuringWrite = <int>[];
      final reg = PostingRegistry.install(
          db,
          PostingRegistry(guards: registry.guards, bus: registry.bus, writers: [
            _ProbeWriter(EffectJournal.stock, () => dispatchedDuringWrite.add(delivered.length)),
            RecordingWriter(EffectJournal.customer, log),
          ]));
      await PostingEngine(db, registry: reg).post(PayInPoster(), const PayIn(9), ctxOf(ownerId));
      expect(dispatchedDuringWrite, [0]);
      expect(seen, [(false, 1)]);
      expect(delivered, hasLength(1));
    });

    test('a nested posting dispatches once, after the outer commit', () async {
      final atInnerReturn = <int>[];
      await PostingScope.run(db, (scope) async {
        await engine.post(PayInPoster(), const PayIn(1), ctxOf(ownerId));
        atInnerReturn.add(delivered.length);
        await engine.post(PayInPoster(), const PayIn(2), ctxOf(ownerId));
        expect(scope.events.events, hasLength(2));
      }, transaction: registry.transaction, bus: registry.bus);
      expect(atInnerReturn, [0]);
      expect(delivered, hasLength(2));
    });

    test('a failed nested posting caught by the outer scope rolls back alone and drops its events', () async {
      await PostingScope.run(db, (scope) async {
        await engine.post(PayInPoster(), const PayIn(1), ctxOf(ownerId));
        await expectLater(engine.post(PayInPoster(), const PayIn(2, failIn: 'stock'), ctxOf(ownerId)),
            throwsA(isA<BusinessException>()));
      }, transaction: registry.transaction, bus: registry.bus);
      expect(await countRows(db, 'cash_movements'), 1);
      expect(await countRows(db, 'audit_log'), 1);
      expect(delivered, hasLength(1));
    });

    test('an outer failure drops the events of finished nested postings', () async {
      await expectLater(
          PostingScope.run(db, (scope) async {
            await engine.post(PayInPoster(), const PayIn(1), ctxOf(ownerId));
            throw BusinessException('outer', code: 'test_outer');
          }, transaction: registry.transaction, bus: registry.bus),
          throwsA(isA<BusinessException>()));
      expect(await countRows(db, 'cash_movements'), 0);
      expect(delivered, isEmpty);
    });

    test('a failing subscriber does not undo the document; others still get the event', () async {
      final bus = EventBus();
      final got = <String>[];
      bus.subscribe((e) => throw StateError('subscriber bug'));
      bus.subscribe((e) => got.add(e.name), name: EventNames.cashPaidIn);
      bus.subscribe((e) => got.add('other'), name: EventNames.salePosted);
      final reg = PostingRegistry.install(db, PostingRegistry(guards: registry.guards, bus: bus, writers: [
        RecordingWriter(EffectJournal.stock, log),
        RecordingWriter(EffectJournal.customer, log),
      ]));
      await PostingEngine(db, registry: reg).post(PayInPoster(), const PayIn(3), ctxOf(ownerId));
      expect(await countRows(db, 'cash_movements'), 1);
      expect(got, [EventNames.cashPaidIn]);
      expect(PostingDiagnostics.subscriberFailures.single.error, isA<StateError>());
    });

    test('event ids are deterministic and names are validated', () {
      final a = DomainEvent(EventNames.salePosted, docType: 'sales', docId: 'x');
      final b = DomainEvent(EventNames.salePosted, docType: 'sales', docId: 'x');
      final c = DomainEvent(EventNames.saleVoided, docType: 'sales', docId: 'x');
      expect(a.id, b.id);
      expect(a.id, isNot(c.id));
      expect(() => DomainEvent('Sale Posted', docType: 'sales', docId: 'x'), throwsArgumentError);
    });
  });

  group('registry', () {
    test('fails closed without a factory', () {
      final saved = PostingRegistry.defaultFactory;
      PostingRegistry.defaultFactory = null;
      addTearDown(() => PostingRegistry.defaultFactory = saved);
      final other = memoryDb();
      addTearDown(other.close);
      expect(() => PostingRegistry.of(other), throwsStateError);
    });

    test('the test configuration installs the app wiring', () {
      final other = memoryDb();
      addTearDown(other.close);
      final r = PostingRegistry.of(other);
      expect(r.guards.permission, same(PermissionGuard.forDb(other)));
      expect(identical(PostingRegistry.of(other), r), isTrue);
    });

    test('one writer per journal; v8 journals need build.posting_ek', () {
      final r = PostingRegistry(guards: registry.guards, postingEk: false);
      r.register(RecordingWriter(EffectJournal.stock, log));
      expect(() => r.register(RecordingWriter(EffectJournal.stock, log)), throwsStateError);
      for (final j in v8OnlyJournals) {
        expect(() => r.register(RecordingWriter(j, log)), throwsStateError, reason: j.name);
      }
      PostingRegistry(guards: registry.guards, postingEk: true).register(RecordingWriter(EffectJournal.money, log));
    });
  });
}

final class _RefuseAll implements PostingGuard {
  @override
  Future<void> require(CommandContext ctx, String key,
          {Map<String, Object> values = const {}, required String docType, String? docId}) async =>
      throw BusinessException('no', code: ErrorCodes.noPermission);
  @override
  Future<void> requireKey(CommandContext ctx, String key) async =>
      throw BusinessException('no', code: ErrorCodes.noPermission);
}

final class _LoggingPermission implements PostingGuard {
  _LoggingPermission(this.log);
  final List<String> log;
  @override
  Future<void> require(CommandContext ctx, String key,
      {Map<String, Object> values = const {}, required String docType, String? docId}) async {
    log.add('permission:$key');
  }

  @override
  Future<void> requireKey(CommandContext ctx, String key) async => log.add('permission-key:$key');
}

final class _ProbeWriter implements EffectWriter {
  _ProbeWriter(this.journal, this.probe);
  @override
  final EffectJournal journal;
  final void Function() probe;
  @override
  Future<void> apply(Effect effect, PostingRun run) async => probe();
}
