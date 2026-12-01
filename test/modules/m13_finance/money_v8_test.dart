// E5 G6 — money of the shift documents and supplier payments on v8 (DB
// §5.2.1, §5.2.3, §5.5.3, §5.5.6; FINANCIAL_LOGIC ПР-ФЛ-01, ПР-ФЛ-02;
// E5_SCHEMA_FREEZE Р-37):
//  * a new organization has its currencies, chart of accounts, money
//    accounts and payment methods; the requisites are not in `settings`;
//  * a shift opens on a register (the default register when the file has
//    none) with the register's cash account and the set H; the close writes
//    `posted_at/by` and `cash_difference`; no difference movements yet;
//  * a cash operation gets its number of the series `cash_op`, its accounts
//    and article and its money: leg 1 on the register with the shift, the
//    collection's leg 2 in the safe; a repeat writes nothing again;
//  * a supplier payment writes `supplier.pay`, its cancel `supplier.pay_cancel`
//    in the same shift on the same account (cash) / the bank (card, transfer);
//  * `finance_accounts.balance` = Σ movements (V1) after every command;
//  * the store settings (name, phone, tax id, currency, demo flag) are
//    saved to and read from the organization rows, the X/Z is unchanged.
import 'package:dreampos/core/db/aggregates.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/db/finance_seed.dart';
import 'package:dreampos/core/db/requisite_settings.dart';
import 'package:dreampos/core/ids/effect_key.dart' show effectKey;
import 'package:dreampos/core/money.dart';
import 'package:dreampos/core/roles.dart';
import 'package:dreampos/domain/posting/command_context.dart';
import 'package:dreampos/modules/m01_tenancy/domain/settings_logic.dart';
import 'package:dreampos/modules/m07_purchasing/domain/supplier_service.dart';
import 'package:dreampos/modules/m14_shifts/domain/shift_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';
import '../../support/builders.dart';

void main() {
  late AppDatabase db;
  late String owner;

  setUp(() async {
    db = memoryDb();
    owner = (await createUser(db, name: 'Владелец', role: Role.owner)).id;
  });
  tearDown(() => db.close());

  Future<List<Map<String, Object?>>> q(String sql, [List<Object?> args = const []]) => DriftLegacySql(db).select(sql, args);

  Future<void> balancesHold() async {
    final m = (await SyncAggregates.verifyAll(db)).where((m) => m.table == 'finance_accounts');
    expect(m, isEmpty, reason: 'finance_accounts.balance = Σ money_movements (V1)');
  }

  test('a new organization has its finance seed rows; the requisites are not in settings', () async {
    expect((await q('SELECT COUNT(*) AS n FROM gl_accounts')).single['n'], greaterThan(100));
    expect((await q('SELECT code FROM currencies WHERE is_base = 1')).single['code'], 'UZS');
    expect({for (final r in await q('SELECT type FROM finance_accounts')) r['type']},
        containsAll(['cash_safe', 'acquiring_clearing', 'bank']));
    expect((await q('SELECT COUNT(*) AS n FROM payment_methods')).single['n'], paymentMethodSeedCodes.length);
    expect(await q('SELECT key FROM settings WHERE key IN (${requisiteSettingKeys.map((k) => "'$k'").join(', ')})'), isEmpty);
    expect(await db.getSetting('currency_code'), 'UZS');
  });

  test('a shift opens on a register with its cash account; cash operations post their money legs', () async {
    final svc = ShiftService(db);
    final shift = await svc.open(userId: owner, openingCash: 10000);
    final reg = (await q('SELECT * FROM registers')).single;
    expect([shift.registerId, shift.cashAccountId, shift.currencyCode, shift.docDate, shift.branchId],
        [reg['id'], FinanceIds.registerCash(reg['id']! as String, 'UZS'), 'UZS', shift.openedAt, reg['branch_id']]);
    expect([shift.openingExpected, shift.openingDifference], [0, 0], reason: 'E5 G9b (Р-37)');

    await svc.cashMovement(shiftId: shift.id, kind: 'pay_in', amount: 5000, userId: owner);
    await svc.cashMovement(shiftId: shift.id, kind: 'expense', amount: 1000, userId: owner, expenseCategory: 'Аренда');
    final ctx = CommandContext.of(owner, commandId: newId());
    await svc.cashMovement(shiftId: shift.id, kind: 'collection', amount: 3000, userId: owner, ctx: ctx);
    // a repeat of the same command writes nothing again
    await svc.cashMovement(shiftId: shift.id, kind: 'collection', amount: 3000, userId: owner, ctx: ctx);

    final ops = await q('SELECT * FROM cash_movements ORDER BY number');
    expect([for (final o in ops) o['number']], [1, 2, 3]);
    expect((await q("SELECT value FROM counters WHERE name = 'cash_op'")).single['value'], 3);
    final expense = ops[1];
    expect(expense['gl_account_id'], FinanceIds.glAccount('6210'));
    final coll = ops[2];
    expect(coll['counter_account_id'], FinanceIds.safe(reg['branch_id']! as String));
    final legs = await q('SELECT * FROM money_movements WHERE doc_id = ? ORDER BY line_no', [coll['id']]);
    expect([for (final l in legs) l['id']], [
      effectKey('cash_movements', coll['id']! as String, 'cash.collection', 1),
      effectKey('cash_movements', coll['id']! as String, 'cash.collection', 2),
    ]);
    expect([legs[0]['amount'], legs[0]['shift_id'], legs[1]['amount'], legs[1]['shift_id']], [-3000, shift.id, 3000, null]);
    final cash = (await q('SELECT balance FROM finance_accounts WHERE id = ?', [shift.cashAccountId])).single['balance'];
    expect(cash, 5000 - 1000 - 3000);
    await balancesHold();

    // X/Z keeps the v7 formula; the money of the shift is its cash part
    final rep = await svc.report(shift.id);
    expect(rep.expectedCash, 10000 + 5000 - 1000 - 3000);
    final closed = await svc.close(shiftId: shift.id, userId: owner, countedCash: rep.expectedCash - 500);
    final s = closed.shift;
    expect([s.status, s.postedAt, s.postedBy, s.cashDifference, s.discrepancyStatus, s.discrepancyApprovalStatus],
        ['closed', s.closedAt, owner, -500, 'open', 'accepted']);
    expect(await q("SELECT 1 FROM money_movements WHERE kind LIKE 'shift.%'"), isEmpty, reason: 'E5 G9b (Р-37)');
  });

  test('a supplier payment and its cancel: supplier.pay / supplier.pay_cancel in the same shift', () async {
    final shift = await ShiftService(db).open(userId: owner, openingCash: 50000);
    final sid = newId();
    await db.into(db.suppliers).insert(SuppliersCompanion.insert(id: sid, name: 'Поставщик'));
    final sup = SupplierLedgerService(db);
    final cashPay = await sup.pay(supplierId: sid, amount: 2000, method: 'cash', shiftId: shift.id, userId: owner, allowOverpay: true);
    final cardPay = await sup.pay(supplierId: sid, amount: 700, method: 'card', userId: owner, allowOverpay: true);
    await sup.cancelPayment(cashPay, reason: 'ошибка', userId: owner);
    final pair = await q("SELECT * FROM money_movements WHERE doc_id = ? ORDER BY kind", [cashPay]);
    expect([for (final r in pair) r['kind']], ['supplier.pay', 'supplier.pay_cancel']);
    expect([for (final r in pair) r['amount']], [-2000, 2000]);
    expect([for (final r in pair) r['shift_id']], [shift.id, shift.id]);
    expect([for (final r in pair) r['account_id']], [shift.cashAccountId, shift.cashAccountId]);
    final card = (await q('SELECT * FROM money_movements WHERE doc_id = ?', [cardPay])).single;
    final le = (await q('SELECT id FROM legal_entities')).single['id']! as String;
    expect([card['amount'], card['account_id'], card['shift_id']], [-700, FinanceIds.bank(le), null]);
    final p = (await q('SELECT account_id FROM supplier_payments WHERE id = ?', [cashPay])).single;
    expect(p['account_id'], shift.cashAccountId);
    await balancesHold();
    // the X/Z leaves the cancelled payment out of the shift, as in 1.x
    expect((await ShiftService(db).report(shift.id)).supplierCashPaid, 0);
  });

  test('the store settings are saved to the organization rows and read back the same', () async {
    final changed = await saveSettings(db, {
      SettingKeys.storeName: 'Магазин',
      SettingKeys.storeAddress: 'Ташкент',
      SettingKeys.storePhone: '+998 71 000 00 00',
      SettingKeys.storeTaxId: '301234567',
      ...currencySettings(const CurrencyConfig(code: 'KGS', symbol: 'сом', decimals: 2)),
      SettingKeys.demoMode: '1',
    }, userId: owner);
    expect(changed, greaterThan(0));
    final s = await db.allSettings();
    expect([s['store_name'], s['store_address'], s['store_phone'], s['store_tax_id']],
        ['Магазин', 'Ташкент', '+998 71 000 00 00', '301234567']);
    expect([s['currency_code'], s['currency_symbol'], s['currency_decimals'], s['demo_mode']], ['KGS', 'сом', '2', '1']);
    expect(await q('SELECT key FROM settings WHERE key IN (${requisiteSettingKeys.map((k) => "'$k'").join(', ')})'), isEmpty);
    final org = (await q('SELECT name, base_currency_code, is_demo FROM organizations')).single;
    expect([org['name'], org['base_currency_code'], org['is_demo']], ['Магазин', 'KGS', 1]);
    // a second save of the same values changes nothing
    expect(await saveSettings(db, {SettingKeys.storeName: 'Магазин'}, userId: owner), 0);
    // the live settings map follows the organization rows
    final next = db.watchSettings().firstWhere((m) => m['store_address'] == 'Самарканд');
    await db.setSetting('store_address', 'Самарканд');
    expect((await next)['store_address'], 'Самарканд');
  });
}
