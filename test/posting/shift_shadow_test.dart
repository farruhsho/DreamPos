// Э4 shadow comparison of the "shift" documents (DEVELOPMENT_ROADMAP §7
// «Э4» «Готово, когда»; plan_engine §12.5, §12.14, §13.2–13.4): shift open,
// cash operations (pay-in, pay-out, expense, collection), shift close (direct
// and with a collection, closeShiftWithCollection) and the manual bonus
// correction (the last mutating service method that was not on the engine).
// Each step runs through the frozen pre-engine code (test/posting/legacy/)
// on one database and through today's services — the posting engine — on an
// identically seeded other one; after every step the outcomes and the
// canonical dumps must be equal (no allowed differences).
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/domain/posting/command_context.dart';
import 'package:dreampos/modules/m08_pos/domain/sale_service.dart';
import 'package:dreampos/modules/m12_credit/domain/customer_service.dart';
import 'package:dreampos/modules/m14_shifts/domain/shift_logic.dart';
import 'package:dreampos/modules/m14_shifts/domain/shift_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/shadow_harness.dart';
import 'legacy/legacy_customer_service.dart';
import 'legacy/legacy_sale_service.dart';
import 'legacy/legacy_shift_service.dart';
import 'pos_shadow_fixtures.dart';

/// A step and whether it must succeed (on the legacy side).
typedef _Case = (ShadowStep, bool ok);

_Case _step(
  String name,
  Future<Object?> Function(AppDatabase db) legacy,
  Future<Object?> Function(AppDatabase db) engine, {
  bool ok = true,
  String Function(Object?)? describe,
}) => (ShadowStep(name, legacy: legacy, engine: engine, describe: describe), ok);

String _describeShift(Object? v) {
  final s = v! as Shift;
  return 'shift #${s.number} ${s.status} opening=${s.openingCash} register=${s.registerId} code=${s.deviceCode}';
}

String _describeReport(Object? v) {
  final r = v! as ShiftReport;
  return 'shift #${r.shift.number} ${r.shift.status} expected=${r.expectedCash} counted=${r.shift.countedCash} '
      'diff=${r.difference} in=${r.payIn} out=${r.payOut} sales=${r.salesCount}/${r.salesTotal}';
}

_Case _open(
  String name, {
  String userId = ownerId,
  int cash = 5000,
  String? register,
  CommandContext? ctx,
  bool ok = true,
}) => _step(
  name,
  (db) => LegacyShiftService(db).open(userId: userId, openingCash: cash, registerId: register, ctx: ctx),
  (db) => ShiftService(db).open(userId: userId, openingCash: cash, registerId: register, ctx: ctx),
  ok: ok,
  describe: _describeShift,
);

_Case _cash(
  String name,
  String kind,
  int amount, {
  String shift = shiftOpen,
  String userId = ownerId,
  String? reason = ' till ',
  String? category,
  CommandContext? ctx,
  bool ok = true,
}) => _step(
  name,
  (db) => LegacyShiftService(db).cashMovement(
    shiftId: shift,
    kind: kind,
    amount: amount,
    userId: userId,
    reason: reason,
    expenseCategory: category,
    ctx: ctx,
  ),
  (db) => ShiftService(db).cashMovement(
    shiftId: shift,
    kind: kind,
    amount: amount,
    userId: userId,
    reason: reason,
    expenseCategory: category,
    ctx: ctx,
  ),
  ok: ok,
);

_Case _close(String name, String shift, int counted, {String userId = ownerId, String? note, bool ok = true}) => _step(
  name,
  (db) => LegacyShiftService(db).close(shiftId: shift, userId: userId, countedCash: counted, note: note),
  (db) => ShiftService(db).close(shiftId: shift, userId: userId, countedCash: counted, note: note),
  ok: ok,
  describe: _describeReport,
);

_Case _closeWith(
  String name,
  String shift,
  int counted,
  int collection, {
  String userId = ownerId,
  String? note,
  bool ok = true,
}) => _step(
  name,
  (db) => legacyCloseShiftWithCollection(
    db,
    shiftId: shift,
    userId: userId,
    counted: counted,
    collection: collection,
    note: note,
  ),
  (db) => closeShiftWithCollection(
    db,
    shiftId: shift,
    userId: userId,
    counted: counted,
    collection: collection,
    note: note,
  ),
  ok: ok,
  describe: _describeReport,
);

_Case _bonus(
  String name,
  String customer,
  int delta, {
  String userId = ownerId,
  String reason = 'gift',
  bool ok = true,
}) => _step(
  name,
  (db) => LegacyCustomerService(db).adjustBonus(customerId: customer, delta: delta, userId: userId, reason: reason),
  (db) => CustomerService(db).adjustBonus(customerId: customer, delta: delta, userId: userId, reason: reason),
  ok: ok,
);

/// A sale in the open shift, so the expected cash has sales in it.
_Case _sale(String name) {
  final req = sale([line(milk, 2, 1000)], [PaymentInput('cash', 2000)], cashier: ownerId);
  return _step(name, (db) => LegacySaleService(db).checkout(req), (db) => SaleService(db).checkout(req));
}

List<_Case> _scenario() => [
  // Without a device code the seeded open shift is this register's.
  _open('O0 while the seeded shift is open (refused)', ok: false),

  // ---- cash operations (§12.14)
  _cash('M1 pay-in', 'pay_in', 10000),
  _sale('M2 a cash sale in the shift'),
  _cash('M3 cashier pay-out', 'pay_out', 3000, userId: cashierId),
  _cash('M4 cashier second pay-out (cumulative limit)', 'pay_out', 2000, userId: cashierId),
  _cash('M5 pay-out over the drawer (refused)', 'pay_out', 1000000, ok: false),
  _cash('M6 expense with a category', 'expense', 1000, category: 'rent', reason: null),
  _cash('M7 collection', 'collection', 2000),
  _cash('M8 pay-in without a reason', 'pay_in', 500, reason: null),
  _cash('M9 storekeeper pay-in (refused)', 'pay_in', 100, userId: storekeeperId, ok: false),
  _cash('M10 cashier expense', 'expense', 100, userId: cashierId),
  _cash('M11 cashier collection', 'collection', 100, userId: cashierId),
  _cash('M12 closed shift (refused)', 'pay_in', 100, shift: shiftClosed, ok: false),
  _cash('M13 unknown shift (refused)', 'pay_in', 100, shift: '00000000-0000-4000-8000-0000000effff', ok: false),
  _cash('M14 amount 0 (refused)', 'pay_in', 0, ok: false),
  _cash('M15 unknown kind (refused)', 'refund', 100, ok: false),
  _cash('M16 explicit context', 'pay_in', 700, ctx: CommandContext.of(ownerId)),
  _cash('M17 pay-in on the other register\'s shift', 'pay_in', 300, shift: shiftOther),

  // ---- bonus correction (§12.5)
  _bonus('B1 add', ali, 500),
  _bonus('B2 remove', ali, -200),
  _bonus('B3 below zero (refused)', ali, -100000, ok: false),
  _bonus('B4 zero (nothing written)', ali, 0),
  _bonus('B5 cashier (refused)', vip, 100, userId: cashierId, ok: false),
  _bonus('B6 unknown customer (refused)', '00000000-0000-4000-8000-0000000cffff', 100, ok: false),
  _bonus('B7 manager', vip, 50, userId: managerId),

  // ---- close (§12.14)
  _close('C1 storekeeper (refused)', shiftOpen, 0, userId: storekeeperId, ok: false),
  _close('C2 negative counted (refused)', shiftOpen, -1, ok: false),
  _close('C3 cashier with a big shortage', shiftOpen, 0, userId: cashierId, note: 'short'),
  _close('C4 closed again (refused)', shiftOpen, 0, ok: false),
  _close('C5 unknown shift (refused)', '00000000-0000-4000-8000-0000000effff', 0, ok: false),
  _closeWith('C6 collection bigger than the drawer (refused, nothing written)', shiftOther, 100000, 100000, ok: false),
  _closeWith('C7 with a collection', shiftOther, 5300, 300, note: 'ok'),
  _closeWith('C8 closed with a collection again (refused)', shiftOther, 100, 50, ok: false),

  // ---- open (§12.14)
  _open('O1 negative (refused)', cash: -1, ok: false),
  _open('O2 storekeeper (refused)', userId: storekeeperId, ok: false),
  _open('O3 owner'),
  _open('O4 again (refused: already open)', ok: false),
  _open('O5 another register', register: 'r2', cash: 0, userId: cashierId),
  _open('O6 that register again (refused)', register: 'r2', ok: false),
  _open(
    'O7 explicit context, third register',
    register: 'r3',
    ctx: CommandContext.of(ownerId, registerId: 'r3'),
  ),
  _cash('O8 pay-in in the new shift', 'pay_in', 100, shift: shiftOpen, ok: false),
];

Future<void> _expectClean(List<_Case> cases, {String? deviceCode}) async {
  final report = await runShadow(
    seed: (db) => seedPos(db, deviceCode: deviceCode),
    steps: [for (final c in cases) c.$1],
    exactTimestamps: exactTimestamps,
  );
  expect(report.isClean, isTrue, reason: report.toString());
  final wrong = [
    for (var i = 0; i < cases.length; i++)
      if ((report.steps[i].legacy.error == null) != cases[i].$2)
        '${cases[i].$1.name}: expected ${cases[i].$2 ? 'success' : 'refusal'}, got ${report.steps[i].legacy}',
  ];
  expect(wrong, isEmpty, reason: wrong.join('\n'));
}

void main() {
  test(
    'shift documents and the bonus correction: legacy and engine write the same rows, step by step',
    () => _expectClean(_scenario()),
  );

  test('shift documents with sync numbering (device code) as well', () async {
    // With a device code the seeded open shifts carry no code, so they are not
    // this register's: the first open succeeds and the later one is refused
    // (the same on both sides).
    final cases = [
      for (final c in _scenario())
        if (c.$1.name.startsWith('O0')) (c.$1, true) else if (c.$1.name.startsWith('O3')) (c.$1, false) else c,
    ];
    await _expectClean(cases, deviceCode: 'A');
  });
}
