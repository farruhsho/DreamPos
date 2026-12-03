// Part 2 steps of money and shifts (DB §8.3 steps 1, 2, 3, 4, 5, 7, 12 and
// the part of step 20 for `cash_op`; §8.5 V1, V9, V13; §4.6 I-M12;
// E5_SCHEMA_FREEZE §2.7, §2.9, §3, §4 steps 7-12 and 17, Р-28, Р-29, Р-34,
// Р-37; E5 G6):
//
//  step 1  `currencies`: the base row from the v7 keys `currency_*` (the
//          values v7 used, `CurrencyConfig.fromSettings`), `cash_rounding`,
//          `pos_banknotes`, inactive rows of the other presets; then the M2
//          tail: the keys `store_*`, `currency_*`, `demo_mode` leave
//          `settings` (their values are in the organization rows, I-M12);
//  step 2  `gl_accounts` (template v1, names in `receipt_locale`);
//  step 3  `finance_accounts`: the cash account of every register, the
//          branch safe and card clearing, the bank of the legal entity;
//  step 4  `payment_methods` + `payment_method_accounts`;
//  step 5  ONE rebuild of `shifts` (register: the existing one, else the
//          register the other shifts of its device code use, else the
//          register with that code, else R0); the v7 shifts are recorded in
//          `v8_legacy_rows` (step 6, E5 G9b, works on them only);
//  step 7  `cash_movements` (ADD COLUMN): number per device series by
//          (created_at, id), accounts, article; `money_movements`
//          `cash.<kind>` leg 1 (cash account, with the shift) and the
//          collection's leg 2 (safe, no shift); an operation whose shift is
//          missing keeps its row, its money goes to R0's cash account with
//          `shift_id` NULL (Р-29; LEFT JOIN);
//  step 12 `supplier.pay` (−) and, for a cancelled payment, `supplier.pay_cancel`
//          (+, at `cancelled_at`) with the SAME `shift_id`; account by method;
//  step 20 counter `cash_op` = MAX of this device's series.
// Every derived row takes the time of its source row, seed rows `:seed_ts`
// (Р-28); ids are `dp_uuid5` / `dp_effect_id` (DB §8.1 п. 3).
import '../../finance_seed.dart';
import '../../requisite_settings.dart';
import '../legacy_v7/legacy_sql.dart';
import 'checks.dart' show CheckFinding;
import 'ddl.dart';
import 'm3_access.dart' show hasTempTable;
import 'migration_v8.dart';
import 'report.dart';

/// `_v7_g6_shifts` (DB §4.4 M0): what v7 knew of every shift (I-S5: the X/Z
/// figures of a closed shift are kept as they were).
const s5ShiftsSnapshot = M0Snapshot('_v7_g6_shifts', {
  'shifts': ['id', 'number', 'device_code', 'opened_by', 'closed_by', 'opened_at', 'closed_at', 'opening_cash', //
    'expected_cash', 'counted_cash', 'status', 'note'],
}, 'SELECT id, number, device_code, opened_by, opened_at, closed_at, opening_cash, expected_cash, counted_cash, status, '
    'note FROM shifts');

/// The register map of step 5 (temp): shift → register, rule.
const s5ShiftRegisterTable = '_v8_shift_register';

/// R0 (DB §8.1 п. 1): the first live register by (created_at, id), else any
/// register — the same row on every device of a shop.
const _r0Sql = '(SELECT r.id FROM registers r ORDER BY r.deleted_at IS NOT NULL, r.created_at, r.id LIMIT 1)';

// ------------------------------------------------------------ steps 1-4

/// Step 1 (+ the M2 tail): currencies, then the requisites leave `settings`.
Future<void> step1Currencies(V8Run run) async {
  final db = run.db;
  final c = run.ctx;
  final rows = await db.select('SELECT key, value FROM settings');
  final settings = {for (final r in rows) '${r['key']}': r['value'] as String?};
  final base = baseCurrencyFromSettings(settings);
  final missing = [
    for (final k in const ['currency_symbol', 'currency_decimals'])
      if (!settings.containsKey(k) && settings.containsKey('currency_code')) k,
  ];
  if (missing.isNotEmpty) run.report.warnings.add(ReportItem('currency_keys_missing', {'keys': missing.join(',')}));
  await seedCurrencies(db, base: base, locale: c.locale, ts: c.seedTs);
  final tinBefore = await db.select('SELECT tin FROM legal_entities WHERE id = ?', [c.legalEntity]);
  final moved = await moveRequisitesFromSettings(db, nowS: c.seedTs);
  final tinAfter = await db.select('SELECT tin FROM legal_entities WHERE id = ?', [c.legalEntity]);
  if (tinBefore.isNotEmpty && tinBefore.first['tin'] == null && tinAfter.first['tin'] != null) {
    run.report.warnings.add(const ReportItem('tin_kept_as_entered'));
  }
  run.report.counts['requisite_keys_moved'] = moved.length;
}

/// Step 2: the chart of accounts template v1 in the document language.
Future<void> step2GlAccounts(V8Run run) => seedGlAccounts(run.db, locale: run.ctx.locale, ts: run.ctx.seedTs);

/// Step 3: the money accounts (balances from the movements, M10).
Future<void> step3FinanceAccounts(V8Run run) => seedFinanceAccounts(run.db,
    branch: run.ctx.branch,
    legalEntity: run.ctx.legalEntity,
    currency: run.ctx.currency,
    locale: run.ctx.locale,
    ts: run.ctx.seedTs);

/// Step 4: payment methods and the card account of the main branch.
Future<void> step4PaymentMethods(V8Run run) => seedPaymentMethods(run.db,
    branch: run.ctx.branch, legalEntity: run.ctx.legalEntity, locale: run.ctx.locale, ts: run.ctx.seedTs);

// ------------------------------------------------------------ step 5

/// Step 5: ONE rebuild of `shifts` in its v8 shape (skipped when the file
/// already has it).
Future<void> step5Shifts(V8Run run) async {
  final db = run.db;
  final c = run.ctx;
  if ((await legacyColumnNames(db, 'shifts')).contains('cash_account_id')) {
    for (final sql in v8ShiftsIndexes) {
      await db.exec(sql);
    }
    return;
  }
  // every shift of this file is a shift of the v7 shape (its v7 history or
  // a shift a lower level's build wrote): step 6 (G9b) works on these only
  await db.exec("INSERT OR IGNORE INTO v8_legacy_rows (table_name, row_id) SELECT 'shifts', id FROM shifts");

  // the register of each shift (DB §8.3 step 5)
  await db.exec('DROP TABLE IF EXISTS temp.$s5ShiftRegisterTable');
  await db.exec('CREATE TEMP TABLE $s5ShiftRegisterTable (id TEXT PRIMARY KEY, register_id TEXT NOT NULL, rule TEXT NOT NULL, '
      'v7_register TEXT)');
  await db.exec(
      "INSERT INTO $s5ShiftRegisterTable (id, register_id, rule, v7_register) SELECT s.id, s.register_id, 'existing', "
      's.register_id FROM shifts s WHERE s.register_id IN (SELECT id FROM registers)');
  await db.exec(
      'INSERT INTO $s5ShiftRegisterTable (id, register_id, rule, v7_register) SELECT s.id, (SELECT x.register_id FROM '
      'shifts x JOIN registers r ON r.id = x.register_id WHERE x.device_code = s.device_code GROUP BY x.register_id '
      "ORDER BY COUNT(*) DESC, x.register_id LIMIT 1), 'device_code', s.register_id FROM shifts s "
      'WHERE s.device_code IS NOT NULL AND s.id NOT IN (SELECT id FROM $s5ShiftRegisterTable) AND EXISTS '
      '(SELECT 1 FROM shifts x JOIN registers r ON r.id = x.register_id WHERE x.device_code = s.device_code)');
  await db.exec(
      'INSERT INTO $s5ShiftRegisterTable (id, register_id, rule, v7_register) SELECT s.id, (SELECT r.id FROM registers r '
      "WHERE r.code = s.device_code ORDER BY r.created_at, r.id LIMIT 1), 'register_code', s.register_id FROM shifts s "
      'WHERE s.device_code IS NOT NULL AND s.id NOT IN (SELECT id FROM $s5ShiftRegisterTable) AND EXISTS '
      '(SELECT 1 FROM registers r WHERE r.code = s.device_code)');
  await db.exec(
      "INSERT INTO $s5ShiftRegisterTable (id, register_id, rule, v7_register) SELECT s.id, $_r0Sql, 'r0', s.register_id "
      'FROM shifts s WHERE s.id NOT IN (SELECT id FROM $s5ShiftRegisterTable)');
  for (final r in await db.select("SELECT id, register_id, rule, v7_register FROM $s5ShiftRegisterTable "
      "WHERE rule <> 'existing' ORDER BY id")) {
    final details = {'rule': r['rule'], 'register': r['register_id'], 'v7_register': r['v7_register']};
    run.report.reconciliation.add(ReportItem('shift_register_fallback', {'shift': r['id'], ...details}));
    if (r['v7_register'] != null) {
      await run.conflict('shifts', '${r['id']}', {'reason': 'register_fallback', ...details});
    }
  }
  // the cash account of every register a shift lands on
  for (final r in await db.select('SELECT DISTINCT register_id AS r FROM $s5ShiftRegisterTable ORDER BY 1')) {
    await ensureRegisterCashAccount(db, '${r['r']}',
        ts: c.seedTs, currency: c.currency, locale: c.locale, fallbackBranch: c.branch);
  }

  await db.exec('DROP TABLE IF EXISTS shifts_v8');
  await db.exec(v8ShiftsDdl);
  const closed = "s.status = 'closed'";
  await db.exec(
      'INSERT INTO shifts_v8 (id, created_at, updated_at, deleted_at, number, device_code, register_id, branch_id, doc_date, '
      'business_date, status, posted_at, posted_by, created_by, reversal_of, replaces_doc_id, source_doc_type, source_doc_id, '
      'approval_request_id, currency_code, rate_e9, lines_rev, note, cash_account_id, opened_by, closed_by, opened_at, '
      'closed_at, opening_cash, opening_expected, opening_difference, expected_cash, counted_cash, cash_difference, '
      'over_short_disposition, over_short_employee_id, discrepancy_status, discrepancy_approval_status, '
      'discrepancy_approval_id, blind_close, collected_at_close, fiscal_shift_no, fiscal_z_status, fiscal_z_at) '
      'SELECT s.id, s.created_at, s.updated_at, s.deleted_at, s.number, s.device_code, m.register_id, '
      "IFNULL((SELECT r.branch_id FROM registers r WHERE r.id = m.register_id), ?), s.opened_at, date(s.opened_at + ?, 'unixepoch'), "
      's.status, CASE WHEN $closed THEN s.closed_at END, '
      'CASE WHEN $closed THEN (SELECT u.id FROM users u WHERE u.id = s.closed_by) END, s.opened_by, NULL, NULL, NULL, NULL, '
      "NULL, ?, 1000000000, NULL, s.note, dp_uuid5('fa:cash:' || m.register_id || ':' || ?), s.opened_by, s.closed_by, "
      's.opened_at, s.closed_at, s.opening_cash, 0, 0, s.expected_cash, s.counted_cash, '
      'CASE WHEN $closed AND s.counted_cash IS NOT NULL AND s.expected_cash IS NOT NULL '
      "THEN s.counted_cash - s.expected_cash END, 'pnl', NULL, "
      "CASE WHEN $closed AND IFNULL(s.counted_cash - s.expected_cash, 0) <> 0 THEN 'accepted_pnl' ELSE 'none' END, "
      "CASE WHEN $closed AND IFNULL(s.counted_cash - s.expected_cash, 0) <> 0 THEN 'accepted' ELSE 'none' END, "
      "NULL, 0, 0, NULL, 'not_required', NULL FROM shifts s JOIN $s5ShiftRegisterTable m ON m.id = s.id",
      [c.branch, c.tzOffsetS, c.currency, c.currency]);
  await db.exec('DROP TABLE shifts');
  await db.exec('ALTER TABLE shifts_v8 RENAME TO shifts');
  for (final sql in v8ShiftsIndexes) {
    await db.exec(sql);
  }
  run.report.counts['shifts'] = ((await db.select('SELECT COUNT(*) AS n FROM shifts')).first['n']! as num).toInt();
}

// ------------------------------------------------------------ step 7

/// Step 7: the v8 columns of the cash operations and their money.
Future<void> step7CashMovements(V8Run run) async {
  final db = run.db;
  final c = run.ctx;
  final off = c.tzOffsetS;
  final safe = FinanceIds.safe(c.branch);
  final r0Cash = "dp_uuid5('fa:cash:' || $_r0Sql || ':' || '${c.currency}')";
  await ensureRegisterCashAccount(db, '${(await db.select('SELECT $_r0Sql AS r')).first['r']}',
      ts: c.seedTs, currency: c.currency, locale: c.locale, fallbackBranch: c.branch);
  final orphans = await db.select('SELECT m.id AS id, m.shift_id AS s FROM cash_movements m WHERE m.number IS NULL '
      'AND NOT EXISTS (SELECT 1 FROM shifts s WHERE s.id = m.shift_id) ORDER BY m.id');

  // (1) the set H and the accounts of the v7 rows (number IS NULL)
  await db.exec(
      'UPDATE cash_movements SET device_code = (SELECT s.device_code FROM shifts s WHERE s.id = cash_movements.shift_id), '
      'register_id = IFNULL((SELECT s.register_id FROM shifts s WHERE s.id = cash_movements.shift_id), $_r0Sql), '
      "branch_id = ?, doc_date = created_at, business_date = date(created_at + ?, 'unixepoch'), status = 'posted', "
      'posted_at = created_at, posted_by = (SELECT u.id FROM users u WHERE u.id = cash_movements.user_id), '
      'created_by = (SELECT u.id FROM users u WHERE u.id = cash_movements.user_id), currency_code = ?, '
      'rate_e9 = 1000000000, amount_base = amount, '
      'account_id = IFNULL((SELECT s.cash_account_id FROM shifts s WHERE s.id = cash_movements.shift_id), $r0Cash), '
      "counter_account_id = CASE WHEN kind = 'collection' THEN ? END, "
      "gl_account_id = CASE kind WHEN 'pay_in' THEN dp_uuid5('gl_account:3200') WHEN 'pay_out' THEN dp_uuid5('gl_account:3300') "
      "WHEN 'expense' THEN dp_uuid5('gl_account:' || ${glCodeOfExpenseCategorySql('expense_category')}) END "
      'WHERE number IS NULL',
      [c.branch, off, c.currency, safe]);
  // (2) numbers: per device series (the shift's code) by (created_at, id),
  // after the numbers the series already has
  await db.exec('DROP TABLE IF EXISTS temp._v8_cash_numbers');
  await db.exec('CREATE TEMP TABLE _v8_cash_numbers (id TEXT PRIMARY KEY, n INTEGER NOT NULL)');
  await db.exec(
      "INSERT INTO _v8_cash_numbers (id, n) SELECT t.id, (SELECT IFNULL(MAX(x.number), 0) FROM cash_movements x "
      "WHERE ifnull(x.device_code, '') = ifnull(t.device_code, '')) + ROW_NUMBER() OVER (PARTITION BY "
      "ifnull(t.device_code, '') ORDER BY t.created_at, t.id) FROM cash_movements t WHERE t.number IS NULL");
  await db.exec('UPDATE cash_movements SET number = (SELECT n FROM _v8_cash_numbers x WHERE x.id = cash_movements.id) '
      'WHERE id IN (SELECT id FROM _v8_cash_numbers)');
  await db.exec('DROP TABLE temp._v8_cash_numbers');
  for (final sql in v8MoneyAddedIndexes) {
    await db.exec(sql);
  }

  // (3) money: leg 1 on the register's cash account with the shift (LEFT
  // JOIN: no shift -> shift_id NULL, Р-29), leg 2 of a collection in the
  // safe without a shift
  await db.exec(
      'INSERT OR IGNORE INTO money_movements (id, created_at, updated_at, doc_type, doc_id, line_no, effect_date, '
      'business_date, account_id, branch_id, kind, amount, currency_code, rate_e9, amount_base, cf_article, gl_account_id, '
      'counterparty_type, shift_id, register_id, user_id) '
      "SELECT dp_effect_id('cash_movements', m.id, 'cash.' || m.kind, 1), m.created_at, m.created_at, 'cash_movements', "
      "m.id, 1, m.doc_date, m.business_date, m.account_id, m.branch_id, 'cash.' || m.kind, "
      "CASE m.kind WHEN 'pay_in' THEN m.amount ELSE -m.amount END, m.currency_code, 1000000000, "
      "CASE m.kind WHEN 'pay_in' THEN m.amount ELSE -m.amount END, "
      "CASE m.kind WHEN 'collection' THEN 'internal_transfer' WHEN 'pay_in' THEN 'owner_contribution' "
      "ELSE coalesce(g.cf_article, 'other_expense') END, m.gl_account_id, 'none', s.id, m.register_id, "
      '(SELECT u.id FROM users u WHERE u.id = m.user_id) FROM cash_movements m LEFT JOIN shifts s ON s.id = m.shift_id '
      'LEFT JOIN gl_accounts g ON g.id = m.gl_account_id WHERE m.deleted_at IS NULL '
      "UNION ALL SELECT dp_effect_id('cash_movements', m.id, 'cash.collection', 2), m.created_at, m.created_at, "
      "'cash_movements', m.id, 2, m.doc_date, m.business_date, m.counter_account_id, m.branch_id, 'cash.collection', "
      "m.amount, m.currency_code, 1000000000, m.amount, 'internal_transfer', NULL, 'none', NULL, NULL, "
      "(SELECT u.id FROM users u WHERE u.id = m.user_id) FROM cash_movements m WHERE m.deleted_at IS NULL AND m.kind = 'collection'");
  for (final o in orphans) {
    run.report.reconciliation.add(ReportItem('cash_op_without_shift', {'cash_movement': o['id'], 'shift': o['s']}));
  }
  run.report.counts['cash_movements'] =
      ((await db.select('SELECT COUNT(*) AS n FROM cash_movements')).first['n']! as num).toInt();
}

// ------------------------------------------------------------ step 12

/// Step 12: the money of the supplier payments (DB §8.3 step 12).
Future<void> step12SupplierPayments(V8Run run) async {
  final db = run.db;
  final c = run.ctx;
  final off = c.tzOffsetS;
  final bank = FinanceIds.bank(c.legalEntity);
  final r0Cash = "dp_uuid5('fa:cash:' || $_r0Sql || ':' || '${c.currency}')";
  // the account of each payment by its method (cash: the cash account of the
  // shift's register; card, transfer: the bank, DB §8.3 step 12)
  await db.exec(
      "UPDATE supplier_payments SET account_id = CASE WHEN method = 'cash' THEN IFNULL((SELECT s.cash_account_id FROM shifts s "
      'WHERE s.id = supplier_payments.shift_id), $r0Cash) ELSE ? END WHERE account_id IS NULL',
      [bank]);
  for (final p in await db.select("SELECT p.id AS id, p.shift_id AS s FROM supplier_payments p WHERE p.shift_id IS NOT NULL "
      'AND NOT EXISTS (SELECT 1 FROM shifts s WHERE s.id = p.shift_id) ORDER BY p.id')) {
    await run.conflict('supplier_payments', '${p['id']}', {'reason': 'shift_missing', 'shift': p['s']});
    run.report.reconciliation.add(ReportItem('supplier_payment_without_shift', {'payment': p['id'], 'shift': p['s']}));
  }
  const cols = 'id, created_at, updated_at, doc_type, doc_id, line_no, effect_date, business_date, account_id, branch_id, '
      'kind, amount, currency_code, rate_e9, amount_base, cf_article, gl_account_id, counterparty_type, counterparty_id, '
      'shift_id, register_id, user_id';
  const shiftOf = '(SELECT s.id FROM shifts s WHERE s.id = p.shift_id)';
  const registerOf = '(SELECT s.register_id FROM shifts s WHERE s.id = p.shift_id)';
  await db.exec(
      'INSERT OR IGNORE INTO money_movements ($cols) SELECT '
      "dp_effect_id('supplier_payments', p.id, 'supplier.pay', 1), p.created_at, p.created_at, 'supplier_payments', p.id, 1, "
      "p.created_at, date(p.created_at + ?, 'unixepoch'), p.account_id, IFNULL(p.branch_id, ?), 'supplier.pay', -p.amount, "
      "IFNULL(p.currency_code, ?), 1000000000, -p.amount, 'supplier_payments', dp_uuid5('gl_account:2110'), 'supplier', "
      'p.supplier_id, $shiftOf, $registerOf, (SELECT u.id FROM users u WHERE u.id = p.user_id) '
      'FROM supplier_payments p WHERE p.deleted_at IS NULL '
      'UNION ALL SELECT '
      "dp_effect_id('supplier_payments', p.id, 'supplier.pay_cancel', 1), p.cancelled_at, p.cancelled_at, "
      "'supplier_payments', p.id, 1, p.cancelled_at, date(p.cancelled_at + ?, 'unixepoch'), p.account_id, "
      "IFNULL(p.branch_id, ?), 'supplier.pay_cancel', p.amount, IFNULL(p.currency_code, ?), 1000000000, p.amount, "
      "'supplier_payments', dp_uuid5('gl_account:2110'), 'supplier', p.supplier_id, $shiftOf, $registerOf, "
      '(SELECT u.id FROM users u WHERE u.id = IFNULL(p.cancelled_by, p.user_id)) '
      'FROM supplier_payments p WHERE p.deleted_at IS NULL AND p.cancelled_at IS NOT NULL',
      [off, c.branch, c.currency, off, c.branch, c.currency]);
}

// ------------------------------------------------------------ step 20 (cash_op)

/// Step 20, counter `cash_op`: MAX(number) of this device's series (DB
/// §8.3 step 20; a larger counter of a level re-run stays).
Future<void> step20CashOpCounter(V8Run run) async {
  final code = run.ctx.deviceCode;
  await run.db.exec(
      "INSERT INTO counters (name, value) SELECT 'cash_op', IFNULL((SELECT MAX(number) FROM cash_movements "
      "WHERE ifnull(device_code, '') = ?), 0) WHERE true ON CONFLICT(name) DO UPDATE SET value = "
      'MAX(value, excluded.value)',
      [code ?? '']);
}

// ------------------------------------------------------------ M10 / M11

/// M10: `finance_accounts.balance` = Σ of its movements (DB §8.3 step 3:
/// «балансы — из движений»).
Future<void> recomputeFinanceBalances(V8Run run) => run.db.exec(
    'UPDATE finance_accounts SET balance = (SELECT IFNULL(SUM(m.amount), 0) FROM money_movements m '
    'WHERE m.account_id = finance_accounts.id AND m.deleted_at IS NULL) WHERE balance IS NOT (SELECT IFNULL(SUM(m.amount), 0) '
    'FROM money_movements m WHERE m.account_id = finance_accounts.id AND m.deleted_at IS NULL)');

/// M11 (Р-34, OQ-E5-28): the money rows of the unsent v7 cash operations and
/// supplier payments (and the operation itself, with its new columns); the
/// base currency row when a `currency_*` edit was unsent.
Future<List<(String, String)>> m11MoneyRows(V8Run run) async {
  final db = run.db;
  if (!await hasTempTable(db, '_v8_pending')) return const [];
  final out = <(String, String)>[];
  for (final t in ['cash_movements', 'supplier_payments']) {
    for (final r in await db.select(
        'SELECT pe.entity_id AS id FROM _v8_pending pe JOIN "$t" x ON x.id = pe.entity_id WHERE pe.entity = ? '
        'ORDER BY pe.entity_id',
        [t])) {
      final id = '${r['id']}';
      for (final m in await db.select(
          "SELECT id FROM money_movements WHERE doc_type = ? AND doc_id = ? ORDER BY line_no, kind, id", [t, id])) {
        out.add(('money_movements', '${m['id']}'));
      }
      if (t == 'cash_movements') out.add((t, id));
    }
  }
  final cur = await db.select("SELECT 1 FROM _v8_pending WHERE entity = 'settings' AND entity_id IN "
      "('currency_code', 'currency_symbol', 'currency_decimals', 'currency_symbol_before') LIMIT 1");
  if (cur.isNotEmpty) out.add(('currencies', FinanceIds.currency(run.ctx.currency)));
  return out;
}

// ------------------------------------------------------------ checks

/// I-S5 (step 5): every shift of v7 is there with its number, opener, times,
/// opening, expected and counted cash, status and note; `cash_difference` of
/// a closed shift = counted − expected (the v7 values, DB §8.3 step 5);
/// `doc_date` = `opened_at`; a closed shift is posted at its close.
Future<List<CheckFinding>> iS5(LegacySql db) async {
  final out = <CheckFinding>[];
  if (await hasTempTable(db, '_v7_g6_shifts')) {
    for (final r in await db.select('SELECT v.id AS id FROM _v7_g6_shifts v LEFT JOIN shifts s ON s.id = v.id WHERE s.id IS NULL '
        'OR s.number IS NOT v.number OR s.device_code IS NOT v.device_code OR s.opened_by IS NOT v.opened_by '
        'OR s.opened_at IS NOT v.opened_at OR s.closed_at IS NOT v.closed_at OR s.opening_cash IS NOT v.opening_cash '
        'OR s.expected_cash IS NOT v.expected_cash OR s.counted_cash IS NOT v.counted_cash OR s.status IS NOT v.status '
        'OR s.note IS NOT v.note ORDER BY v.id')) {
      out.add(CheckFinding('I-S5', 'shifts', '${r['id']}', const {'changed': true}));
    }
  }
  for (final r in await db.select("SELECT id FROM shifts WHERE doc_date IS NOT opened_at OR (status = 'closed' AND "
      '(posted_at IS NOT closed_at OR (counted_cash IS NOT NULL AND expected_cash IS NOT NULL AND '
      'cash_difference IS NOT counted_cash - expected_cash))) ORDER BY id')) {
    out.add(CheckFinding('I-S5', 'shifts', '${r['id']}', const {'invalid': 'v8_columns'}));
  }
  return out;
}

/// V1 (DB §8.5): `finance_accounts.balance` = Σ `money_movements.amount`;
/// every movement is in the currency of its account.
Future<List<CheckFinding>> v1(LegacySql db) async => [
      for (final r in await db.select('SELECT a.id AS id, a.balance AS cached, (SELECT IFNULL(SUM(m.amount), 0) FROM '
          'money_movements m WHERE m.account_id = a.id AND m.deleted_at IS NULL) AS derived FROM finance_accounts a ORDER BY a.id'))
        if (r['cached'] != r['derived'])
          CheckFinding('V1', 'finance_accounts', '${r['id']}', {'cached': r['cached'], 'derived': r['derived']}),
      for (final r in await db.select('SELECT m.id AS id FROM money_movements m JOIN finance_accounts a ON a.id = m.account_id '
          'WHERE m.currency_code <> a.currency_code OR m.amount = 0 ORDER BY m.id'))
        CheckFinding('V1', 'money_movements', '${r['id']}', const {'invalid': 'currency_or_zero'}),
    ];

/// V9 (DB §8.5), money part: the safes are not negative. The cash accounts of
/// the registers join in E5 G9b, when they have their opening balances and
/// the money of sales (Р-37). A finding is a `negative_account` conflict and
/// a report line, never a failure.
Future<List<CheckFinding>> v9Accounts(LegacySql db) async => [
      for (final r in await db.select(
          "SELECT id, balance FROM finance_accounts WHERE type = 'cash_safe' AND balance < 0 AND deleted_at IS NULL ORDER BY id"))
        CheckFinding('V9', 'finance_accounts', '${r['id']}', {'balance': r['balance']}),
    ];

/// V13 (DB §8.5), series `cash_op`: the counter is at least the greatest
/// number of this device's series.
Future<List<CheckFinding>> v13CashOp(LegacySql db, String? deviceCode) async {
  final r = (await db.select(
      "SELECT IFNULL((SELECT value FROM counters WHERE name = 'cash_op'), 0) AS c, IFNULL((SELECT MAX(number) FROM "
      "cash_movements WHERE ifnull(device_code, '') = ?), 0) AS m",
      [deviceCode ?? ''])).first;
  return [
    if ((r['c']! as num) < (r['m']! as num))
      CheckFinding('V13', 'counters', 'cash_op', {'counter': r['c'], 'max': r['m']}),
  ];
}

/// Step 7 / 12 (DB §8.3): every live v7 cash operation has its numbered row,
/// accounts and money (leg 2 for a collection); every supplier payment its
/// `supplier.pay` and a cancelled one its `supplier.pay_cancel` with the same
/// shift; every shift its register and cash account.
Future<List<CheckFinding>> iMoney(LegacySql db) async {
  final out = <CheckFinding>[];
  for (final r in await db.select('SELECT m.id AS id FROM cash_movements m WHERE m.number IS NULL OR m.account_id IS NULL '
      'OR m.doc_date IS NULL OR m.currency_code IS NULL '
      "OR (m.kind = 'collection' AND m.counter_account_id IS NULL) "
      "OR (m.deleted_at IS NULL AND NOT EXISTS (SELECT 1 FROM money_movements x WHERE x.doc_type = 'cash_movements' "
      'AND x.doc_id = m.id AND x.line_no = 1)) '
      "OR (m.deleted_at IS NULL AND m.kind = 'collection' AND NOT EXISTS (SELECT 1 FROM money_movements x "
      "WHERE x.doc_type = 'cash_movements' AND x.doc_id = m.id AND x.line_no = 2)) ORDER BY m.id")) {
    out.add(CheckFinding('I-Money', 'cash_movements', '${r['id']}', const {'invalid': 'columns_or_money'}));
  }
  for (final r in await db.select("SELECT p.id AS id FROM supplier_payments p WHERE p.deleted_at IS NULL AND (NOT EXISTS "
      "(SELECT 1 FROM money_movements x WHERE x.doc_type = 'supplier_payments' AND x.doc_id = p.id AND x.kind = 'supplier.pay' "
      'AND x.amount = -p.amount) OR (p.cancelled_at IS NOT NULL AND NOT EXISTS (SELECT 1 FROM money_movements x JOIN '
      "money_movements y ON y.doc_id = x.doc_id AND y.kind = 'supplier.pay' WHERE x.doc_type = 'supplier_payments' "
      "AND x.doc_id = p.id AND x.kind = 'supplier.pay_cancel' AND x.amount = p.amount AND x.shift_id IS y.shift_id))) "
      'ORDER BY p.id')) {
    out.add(CheckFinding('I-Money', 'supplier_payments', '${r['id']}', const {'invalid': 'money'}));
  }
  for (final r in await db.select('SELECT s.id AS id FROM shifts s LEFT JOIN finance_accounts a ON a.id = s.cash_account_id '
      'WHERE a.id IS NULL OR a.register_id IS NOT s.register_id ORDER BY s.id')) {
    out.add(CheckFinding('I-Money', 'shifts', '${r['id']}', const {'invalid': 'register_cash_account'}));
  }
  return out;
}

/// I-M12, requisites (DB §4.6; E5_SCHEMA_FREEZE §3): no requisite key is
/// left in `settings`, and each one v7 had (non-empty) reads back with the
/// same value from the organization rows.
Future<List<CheckFinding>> iM12Requisites(LegacySql db) async {
  final out = <CheckFinding>[
    for (final r in await db.select('SELECT key FROM settings ORDER BY key'))
      if (isRequisiteSettingKey('${r['key']}')) CheckFinding('I-M12', 'settings', '${r['key']}', const {'left': true}),
  ];
  if (!await hasTempTable(db, '_v7_settings')) return out;
  final now = await readRequisites(db);
  for (final r in await db.select('SELECT key, value FROM _v7_settings ORDER BY key')) {
    final key = '${r['key']}';
    if (!isRequisiteSettingKey(key)) continue;
    final v7 = '${r['value'] ?? ''}'.trim();
    if (v7.isEmpty) continue;
    final v8 = now[key];
    final same = switch (key) {
      'currency_code' => v8?.toUpperCase() == v7.toUpperCase(),
      'currency_decimals' => int.tryParse(v7) == null || v8 == '${int.parse(v7)}',
      'currency_symbol_before' || 'demo_mode' => (v8 == '1') == (v7 == '1'),
      'currency_symbol' => v8 == r['value'],
      _ => v8 == v7,
    };
    if (!same) out.add(CheckFinding('I-M12', 'requisites', key, {'v7': v7, 'v8': v8}));
  }
  return out;
}
