// Idempotent repeat of the "shift" commands (DEVELOPMENT_ROADMAP §7.1 row 3,
// SA ПР-104, invariant I-3; plan_engine §7): a create-and-post command
// repeated with the same command id returns what it posted and does not
// change the database — every row, id and timestamp stays as it was. The
// command id is the shift id, the cash movement id, or (v7 has no header)
// the id of the single ledger row of a bonus correction. The shift close
// keeps its status refusal: the repeat is refused and changes nothing either.
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/events/event_names.dart';
import 'package:dreampos/core/registries/error_codes.g.dart';
import 'package:dreampos/domain/errors.dart';
import 'package:dreampos/domain/posting/command_context.dart';
import 'package:dreampos/domain/posting/event_outbox.dart';
import 'package:dreampos/domain/posting/posting_diagnostics.dart';
import 'package:dreampos/domain/posting/posting_registry.dart';
import 'package:dreampos/modules/m12_credit/domain/customer_service.dart';
import 'package:dreampos/modules/m14_shifts/domain/shift_logic.dart';
import 'package:dreampos/modules/m14_shifts/domain/shift_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers.dart';
import '../support/builders.dart';
import 'pos_shadow_fixtures.dart';

const _cmd = '00000000-0000-4000-8000-0000000c2001';

CommandContext _ctx(String? userId, {String? registerId}) =>
    CommandContext.of(userId, registerId: registerId, commandId: _cmd);

void main() {
  late AppDatabase db;
  setUp(() async {
    db = memoryDb();
    await seedPos(db);
    // E5 G6: the register of a shift is a required FK (r9 is opened below)
    await ensureRegister(db, 'r9');
  });
  tearDown(() => db.close());

  Future<void> expectNoChange(Future<void> Function() repeat) async {
    final before = await rawDump(db);
    final replays = PostingDiagnostics.replays;
    await repeat();
    expect(await rawDump(db), before);
    expect(PostingDiagnostics.replays, greaterThan(replays));
  }

  Future<void> expectRefusedNoChange(Future<void> Function() repeat, {String? code}) async {
    final before = await rawDump(db);
    await expectLater(
      repeat(),
      throwsA(isA<BusinessException>().having((e) => code == null || e.code == code, 'code $code', isTrue)),
    );
    expect(await rawDump(db), before);
  }

  group('shift open', () {
    test('the repeat returns the stored shift before the «already open» check and writes nothing', () async {
      final svc = ShiftService(db);
      final first = await svc.open(
        userId: ownerId,
        openingCash: 5000,
        registerId: 'r9',
        ctx: _ctx(ownerId, registerId: 'r9'),
      );
      expect(first.id, _cmd);
      late Shift again;
      await expectNoChange(
        () async => again = await svc.open(
          userId: ownerId,
          openingCash: 5000,
          registerId: 'r9',
          ctx: _ctx(ownerId, registerId: 'r9'),
        ),
      );
      expect(again, first);
    });

    test('a refused open and its retry post once', () async {
      final svc = ShiftService(db);
      // The seeded shift of this register is open.
      await expectLater(
        svc.open(userId: ownerId, openingCash: 0, ctx: _ctx(ownerId)),
        throwsA(isA<BusinessException>()),
      );
      await svc.close(shiftId: shiftOpen, userId: ownerId, countedCash: 0);
      await svc.close(shiftId: shiftOther, userId: ownerId, countedCash: 0);
      final s = await svc.open(userId: ownerId, openingCash: 0, ctx: _ctx(ownerId));
      expect(s.id, _cmd);
      await expectNoChange(() => svc.open(userId: ownerId, openingCash: 0, ctx: _ctx(ownerId)));
    });

    test('the id of another user\'s or another amount\'s shift is already_posted', () async {
      final svc = ShiftService(db);
      await svc.open(
        userId: ownerId,
        openingCash: 5000,
        registerId: 'r9',
        ctx: _ctx(ownerId, registerId: 'r9'),
      );
      await expectRefusedNoChange(
        () => svc.open(
          userId: cashierId,
          openingCash: 5000,
          registerId: 'r9',
          ctx: _ctx(cashierId, registerId: 'r9'),
        ),
        code: ErrorCodes.alreadyPosted,
      );
      await expectRefusedNoChange(
        () => svc.open(
          userId: ownerId,
          openingCash: 1,
          registerId: 'r9',
          ctx: _ctx(ownerId, registerId: 'r9'),
        ),
        code: ErrorCodes.alreadyPosted,
      );
    });
  });

  group('cash operations', () {
    test('the repeat writes nothing (movement id = command id)', () async {
      final svc = ShiftService(db);
      await svc.cashMovement(shiftId: shiftOpen, kind: 'pay_in', amount: 1000, userId: ownerId, ctx: _ctx(ownerId));
      expect((await (db.select(db.cashMovements)..where((m) => m.id.equals(_cmd))).getSingle()).amount, 1000);
      await expectNoChange(
        () => svc.cashMovement(shiftId: shiftOpen, kind: 'pay_in', amount: 1000, userId: ownerId, ctx: _ctx(ownerId)),
      );
    });

    test('a pay-out repeated after the shift ran out of cash is still the posted one', () async {
      final svc = ShiftService(db);
      await svc.cashMovement(shiftId: shiftOpen, kind: 'pay_in', amount: 1000, userId: ownerId);
      await svc.cashMovement(
        shiftId: shiftOpen,
        kind: 'pay_out',
        amount: 1000,
        userId: cashierId,
        ctx: _ctx(cashierId),
      );
      await expectNoChange(
        () => svc.cashMovement(
          shiftId: shiftOpen,
          kind: 'pay_out',
          amount: 1000,
          userId: cashierId,
          ctx: _ctx(cashierId),
        ),
      );
    });

    test('the id of another operation is already_posted', () async {
      final svc = ShiftService(db);
      await svc.cashMovement(shiftId: shiftOpen, kind: 'pay_in', amount: 1000, userId: ownerId, ctx: _ctx(ownerId));
      for (final (kind, amount, user) in [
        ('pay_in', 900, ownerId),
        ('collection', 1000, ownerId),
        ('pay_in', 1000, managerId),
      ]) {
        await expectRefusedNoChange(
          () => svc.cashMovement(shiftId: shiftOpen, kind: kind, amount: amount, userId: user, ctx: _ctx(user)),
          code: ErrorCodes.alreadyPosted,
        );
      }
    });

    test('a refused pay-out and its retry post once', () async {
      final svc = ShiftService(db);
      await expectLater(
        svc.cashMovement(shiftId: shiftOpen, kind: 'pay_out', amount: 500, userId: ownerId, ctx: _ctx(ownerId)),
        throwsA(isA<BusinessException>()),
      );
      await svc.cashMovement(shiftId: shiftOpen, kind: 'pay_in', amount: 500, userId: ownerId);
      await svc.cashMovement(shiftId: shiftOpen, kind: 'pay_out', amount: 500, userId: ownerId, ctx: _ctx(ownerId));
      await expectNoChange(
        () => svc.cashMovement(shiftId: shiftOpen, kind: 'pay_out', amount: 500, userId: ownerId, ctx: _ctx(ownerId)),
      );
      final rows = await (db.select(db.cashMovements)..where((m) => m.kind.equals('pay_out'))).get();
      expect(rows, hasLength(1));
    });
  });

  group('shift close', () {
    test('a close repeated is refused and changes nothing', () async {
      final svc = ShiftService(db);
      await svc.close(shiftId: shiftOpen, userId: ownerId, countedCash: 0);
      await expectRefusedNoChange(() => svc.close(shiftId: shiftOpen, userId: ownerId, countedCash: 0));
    });

    test('a close with a collection repeated is refused and changes nothing', () async {
      await ShiftService(db).cashMovement(shiftId: shiftOpen, kind: 'pay_in', amount: 1000, userId: ownerId);
      await closeShiftWithCollection(db, shiftId: shiftOpen, userId: ownerId, counted: 1000, collection: 400);
      await expectRefusedNoChange(
        () => closeShiftWithCollection(db, shiftId: shiftOpen, userId: ownerId, counted: 1000, collection: 400),
      );
    });
  });

  group('bonus correction', () {
    test('the repeat writes nothing (ledger row id = command id)', () async {
      final svc = CustomerService(db);
      await svc.adjustBonus(customerId: ali, delta: 300, userId: ownerId, reason: 'gift', ctx: _ctx(ownerId));
      expect((await (db.select(db.customerLedger)..where((l) => l.id.equals(_cmd))).getSingle()).amount, 300);
      await expectNoChange(
        () => svc.adjustBonus(customerId: ali, delta: 300, userId: ownerId, reason: 'gift', ctx: _ctx(ownerId)),
      );
    });

    test('the id of another correction or another ledger row is already_posted', () async {
      final svc = CustomerService(db);
      await svc.adjustBonus(customerId: ali, delta: 300, userId: ownerId, reason: 'gift', ctx: _ctx(ownerId));
      await expectRefusedNoChange(
        () => svc.adjustBonus(customerId: ali, delta: -300, userId: ownerId, reason: 'x', ctx: _ctx(ownerId)),
        code: ErrorCodes.alreadyPosted,
      );
      await expectRefusedNoChange(
        () => svc.adjustBonus(customerId: vip, delta: 300, userId: ownerId, reason: 'x', ctx: _ctx(ownerId)),
        code: ErrorCodes.alreadyPosted,
      );
      // A debt payment's ledger row id is not a bonus correction.
      await expectRefusedNoChange(
        () => CustomerService(
          db,
        ).payDebt(customerId: ali, amount: 1, method: 'card', userId: ownerId, ctx: _ctx(ownerId)),
        code: ErrorCodes.alreadyPosted,
      );
    });
  });

  group('close with a collection posts in one scope (events after the outer commit)', () {
    late List<DomainEvent> delivered;
    setUp(() {
      delivered = [];
      PostingRegistry.of(db).bus.subscribe(delivered.add);
    });

    test('the collection and the close go out once, after the commit', () async {
      await ShiftService(db).cashMovement(shiftId: shiftOpen, kind: 'pay_in', amount: 1000, userId: ownerId);
      delivered.clear();
      await closeShiftWithCollection(db, shiftId: shiftOpen, userId: ownerId, counted: 1000, collection: 400);
      expect(delivered.map((e) => e.name), [EventNames.cashCollected, EventNames.shiftClosed]);
    });

    test('a failed close rolls the collection back and delivers nothing', () async {
      await ShiftService(db).cashMovement(shiftId: shiftOpen, kind: 'pay_in', amount: 1000, userId: ownerId);
      delivered.clear();
      final before = await rawDump(db);
      // The collection is written, then the close refuses a negative float.
      await expectLater(
        closeShiftWithCollection(db, shiftId: shiftOpen, userId: ownerId, counted: 300, collection: 400),
        throwsA(isA<BusinessException>()),
      );
      expect(delivered, isEmpty);
      expect(await rawDump(db), before);
    });
  });
}
