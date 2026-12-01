// E5 G6 — money and shifts in v8 (DB §5.2, §5.5, §5.6.1, §8.3 steps 1-5, 7,
// 12, 20; §8.5 V1, V9, V13; §4.6 I-M12; E5_SCHEMA_FREEZE §2.7, §2.9, §3,
// Р-28, Р-29, Р-34, Р-37): the base currency is the one v7 used and the
// requisites leave `settings` with their values kept; the chart of accounts,
// the money accounts and the payment methods are seeded; every shift is
// rebuilt on a register with its cash account and its v7 figures; every
// cash operation is numbered per device series with its accounts and its
// money legs (a collection: leg 2 in the safe; no shift: R0, shift NULL,
// reported); every supplier payment has its money, a cancelled one the pair
// in the same shift; balances = Σ movements; X/Z of v7 = Σ money of a shift
// that only has cash operations / supplier payments; a level-6 file is
// completed by level 7; two registers derive the same rows; a failure in a
// step of the group leaves a valid v7 file.
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/db/finance_seed.dart';
import 'package:dreampos/core/db/migration/v8/s1_money.dart';
import 'package:dreampos/core/db/requisite_settings.dart';
import 'package:dreampos/core/ids/effect_key.dart' show effectKey;
import 'package:dreampos/core/money.dart';
import 'package:dreampos/core/registries/conflict_kinds.g.dart';
import 'package:dreampos/core/registries/error_codes.g.dart';
import 'package:dreampos/core/registries/gl_accounts.g.dart' as reg;
import 'package:dreampos/modules/m14_shifts/domain/shift_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sql;

import 'fixture_loader.dart';
import 'harness.dart';

/// Fixtures that migrate (orphan_notnull is refused by P6).
final _migrating = [for (final f in v7Fixtures) if (f != 'orphan_notnull') f];

List<Map<String, Object?>> _raw(File f, String q) {
  final c = sql.sqlite3.open(f.path, mode: sql.OpenMode.readOnly);
  try {
    return [for (final r in c.select(q)) {for (final k in r.keys) k: r[k]}];
  } finally {
    c.dispose();
  }
}

void _exec(File f, List<String> statements) {
  final c = sql.sqlite3.open(f.path);
  try {
    for (final s in statements) {
      c.execute(s);
    }
  } finally {
    c.dispose();
  }
}

void _eq(Object? a, Object? b, String reason) => expect(a, b, reason: reason);

int _n(Object? v) => (v! as num).toInt();

void main() {
  tearDownAll(deleteFixtureTempDirs);
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('every fixture: currencies, accounts, methods, shifts, cash, supplier money (V1, V13, I-M12, I-S5, I-S7)', () {
    for (final name in _migrating) {
      test('«$name»', () async {
        final f = loadV7Fixture(name);
        final v7Settings = {for (final r in _raw(f, 'SELECT key, value FROM settings')) r['key']! as String: r['value'] as String?};
        final v7Shifts = _raw(f, 'SELECT * FROM shifts');
        final v7Cash = _raw(f, 'SELECT * FROM cash_movements');
        final v7Pay = _raw(f, 'SELECT * FROM supplier_payments');
        final (_, db) = await migrated(name);
        addTearDown(db.close);
        final legacy = DriftLegacySql(db);
        final base = baseCurrencyFromSettings(v7Settings);
        final org = (await rows(db, 'SELECT * FROM organizations')).single;
        final branch = (await rows(db, "SELECT id, legal_entity_id FROM branches WHERE code = 'MAIN'")).single;

        // step 1: the base currency v7 used; presets inactive; requisites
        final cur = await rows(db, 'SELECT * FROM currencies ORDER BY sort_order');
        final b = cur.where((c) => c['is_base'] == 1).single;
        expect([b['id'], b['code'], b['symbol'], b['decimals'], b['symbol_before'], b['is_active']],
            [FinanceIds.currency(base.code), base.code, base.symbol, base.decimals, base.symbolBefore ? 1 : 0, 1]);
        expect(b['code'], org['base_currency_code']);
        expect([b['cash_rounding_step'], b['banknotes_json']], [base.cashRoundingStep, base.banknotesJson]);
        expect({for (final c in cur) c['code']}, containsAll(['UZS', 'TJS', 'KZT', 'KGS', 'RUB', 'USD']));
        expect(cur.where((c) => c['is_base'] == 0 && c['is_active'] == 1), isEmpty);
        expect(await rows(db, 'SELECT key FROM settings WHERE key IN (${requisiteSettingKeys.map((k) => "'$k'").join(', ')})'),
            isEmpty);
        final now = await db.allSettings();
        for (final k in requisiteSettingKeys) {
          final v = (v7Settings[k] ?? '').trim();
          if (v.isEmpty) continue;
          expect(now[k], switch (k) { 'currency_symbol' => v7Settings[k], 'currency_code' => v.toUpperCase(), _ => v },
              reason: k);
        }
        expect(CurrencyConfig.fromSettings(now).decimals, CurrencyConfig.fromSettings(v7Settings.cast()).decimals);
        expect(CurrencyConfig.fromSettings(now).symbol, CurrencyConfig.fromSettings(v7Settings.cast()).symbol);

        // step 2: the chart of accounts template v1
        final gl = await rows(db, 'SELECT * FROM gl_accounts');
        expect(gl, hasLength(reg.GlAccounts.all.length));
        for (final a in gl) {
          expect(a['id'], FinanceIds.glAccount(a['code']! as String));
          expect(a['created_at'], a['updated_at']);
        }
        // step 3: a cash account per register; safe, clearing, bank
        final regs = await rows(db, 'SELECT id FROM registers WHERE deleted_at IS NULL');
        for (final r in regs) {
          final a = (await rows(db, 'SELECT * FROM finance_accounts WHERE id = ?',
              [FinanceIds.registerCash(r['id']! as String, base.code)])).single;
          expect([a['type'], a['register_id'], a['is_primary'], a['gl_account_id']],
              ['cash_register', r['id'], 1, FinanceIds.glAccount('1010')]);
        }
        for (final (id, type) in [
          (FinanceIds.safe(branch['id']! as String), 'cash_safe'),
          (FinanceIds.clearing(branch['id']! as String), 'acquiring_clearing'),
          (FinanceIds.bank(branch['legal_entity_id']! as String), 'bank'),
        ]) {
          expect((await rows(db, 'SELECT type FROM finance_accounts WHERE id = ?', [id])).single['type'], type);
        }
        // step 4: payment methods; card -> clearing, transfer -> bank
        final pm = await rows(db, 'SELECT * FROM payment_methods');
        expect({for (final p in pm) p['code']}, paymentMethodSeedCodes.toSet());
        for (final p in pm) {
          expect(p['id'], FinanceIds.paymentMethod(p['code']! as String));
        }
        expect(pm.firstWhere((p) => p['code'] == 'transfer')['account_id'], FinanceIds.bank(branch['legal_entity_id']! as String));
        final pma = (await rows(db, 'SELECT * FROM payment_method_accounts')).single;
        expect([pma['payment_method_id'], pma['account_id']],
            [FinanceIds.paymentMethod('card'), FinanceIds.clearing(branch['id']! as String)]);

        // step 5: every shift with its v7 figures, a register and its cash account
        for (final s in v7Shifts) {
          final n = (await rows(db, 'SELECT * FROM shifts WHERE id = ?', [s['id']])).single;
          expect([n['number'], n['device_code'], n['opening_cash'], n['expected_cash'], n['counted_cash'], n['status']],
              [s['number'], s['device_code'], s['opening_cash'], s['expected_cash'], s['counted_cash'], s['status']]);
          expect([n['doc_date'], n['currency_code'], n['opening_expected'], n['opening_difference']],
              [s['opened_at'], base.code, 0, 0]);
          expect(n['cash_account_id'], FinanceIds.registerCash(n['register_id']! as String, base.code));
          if (s['status'] == 'closed' && s['counted_cash'] != null && s['expected_cash'] != null) {
            expect(n['cash_difference'], _n(s['counted_cash']) - _n(s['expected_cash']));
            expect(n['posted_at'], s['closed_at']);
          }
          expect(await rows(db, "SELECT 1 FROM v8_legacy_rows WHERE table_name = 'shifts' AND row_id = ?", [s['id']]),
              isNotEmpty);
        }
        // step 7: numbered per series, accounts, money legs
        for (final m in v7Cash) {
          final n = (await rows(db, 'SELECT * FROM cash_movements WHERE id = ?', [m['id']])).single;
          expect([n['amount_base'], n['doc_date'], n['status'], n['currency_code']], [m['amount'], m['created_at'], 'posted', base.code]);
          expect(n['number'], isNotNull);
          final legs = await rows(db, 'SELECT * FROM money_movements WHERE doc_type = ? AND doc_id = ? ORDER BY line_no',
              ['cash_movements', m['id']]);
          if (m['deleted_at'] != null) {
            expect(legs, isEmpty);
            continue;
          }
          final kind = 'cash.${m['kind']}';
          expect(legs.first['id'], effectKey('cash_movements', m['id']! as String, kind, 1));
          expect(legs.first['amount'], m['kind'] == 'pay_in' ? m['amount'] : -_n(m['amount']));
          expect(legs.first['account_id'], n['account_id']);
          if (m['kind'] == 'collection') {
            expect(legs[1]['id'], effectKey('cash_movements', m['id']! as String, kind, 2));
            expect([legs[1]['amount'], legs[1]['account_id'], legs[1]['shift_id']],
                [m['amount'], FinanceIds.safe(branch['id']! as String), null]);
          } else {
            expect(legs, hasLength(1));
          }
        }
        for (final r in await rows(db, "SELECT ifnull(device_code, '') AS c, COUNT(*) AS n, MAX(number) AS m, "
            'COUNT(DISTINCT number) AS d FROM cash_movements GROUP BY 1')) {
          expect([r['m'], r['d']], [r['n'], r['n']], reason: 'numbers 1..n of series ${r['c']}');
        }
        // step 12: supplier.pay (−), supplier.pay_cancel (+) in the same shift
        for (final p in v7Pay) {
          final pay = (await rows(db, 'SELECT * FROM money_movements WHERE id = ?',
              [effectKey('supplier_payments', p['id']! as String, 'supplier.pay', 1)])).single;
          expect([pay['amount'], pay['effect_date'], pay['counterparty_id']], [-_n(p['amount']), p['created_at'], p['supplier_id']]);
          final cancel = await rows(db, 'SELECT * FROM money_movements WHERE id = ?',
              [effectKey('supplier_payments', p['id']! as String, 'supplier.pay_cancel', 1)]);
          if (p['cancelled_at'] == null) {
            expect(cancel, isEmpty);
          } else {
            expect([cancel.single['amount'], cancel.single['effect_date'], cancel.single['shift_id'], cancel.single['account_id']],
                [p['amount'], p['cancelled_at'], pay['shift_id'], pay['account_id']]);
          }
          final bank = FinanceIds.bank(branch['legal_entity_id']! as String);
          if (p['method'] != 'cash') expect([pay['account_id'], pay['shift_id']], [bank, null]);
        }
        // the checks of the group on the migrated file
        expect(await v1(legacy), isEmpty);
        expect(await iMoney(legacy), isEmpty);
        expect(await iS5(legacy), isEmpty);
        expect(await iM12Requisites(legacy), isEmpty);
        final code = (await rows(db, "SELECT value FROM device_settings WHERE key = 'device_code'"));
        expect(await v13CashOp(legacy, code.isEmpty ? null : code.single['value'] as String?), isEmpty);
        expect(await v9Accounts(legacy), isEmpty);
        // the indexes of the rebuilt shifts and the numbered cash operations
        final idx = {for (final r in await rows(db, "SELECT name FROM sqlite_master WHERE type = 'index'")) r['name']};
        expect(idx, containsAll(['ix_shifts_code_number', 'ux_cash_movements_number', 'ix_shifts_open']));
      });
    }
  });

  test('rich: a collection posts leg 1 on the register and leg 2 in the safe; balances = Σ movements', () async {
    final (_, db) = await migrated('rich');
    addTearDown(db.close);
    final c = (await rows(db, "SELECT * FROM cash_movements WHERE kind = 'collection'")).first;
    final legs = await rows(db, "SELECT * FROM money_movements WHERE doc_id = ? ORDER BY line_no", [c['id']]);
    expect([for (final l in legs) l['kind']], ['cash.collection', 'cash.collection']);
    expect([legs[0]['amount'], legs[0]['shift_id'], legs[0]['cf_article']], [-_n(c['amount']), c['shift_id'], 'internal_transfer']);
    expect([legs[1]['amount'], legs[1]['shift_id'], legs[1]['register_id']], [c['amount'], null, null]);
    final safe = (await rows(db, 'SELECT balance FROM finance_accounts WHERE id = ?', [c['counter_account_id']])).single;
    expect(safe['balance'], c['amount']);
    // the expense maps its category to an article (DB §5.2.3); pay-in 3200, pay-out 3300
    for (final r in await rows(db, 'SELECT m.kind, m.expense_category, g.code FROM cash_movements m '
        'LEFT JOIN gl_accounts g ON g.id = m.gl_account_id')) {
      expect(r['code'], switch (r['kind']) {
        'pay_in' => '3200',
        'pay_out' => '3300',
        'expense' => glCodeOfExpenseCategory(r['expense_category'] as String?),
        _ => null,
      });
    }
  });

  test('rich: the cash operation of a missing shift keeps its row; its money is on R0 without a shift (Р-29)', () async {
    MigrationReport? report;
    final (_, db) = await migrated('rich', inputs: fixtureInputs(onReport: (r) => report = r));
    addTearDown(db.close);
    final orphan = (await rows(db, 'SELECT * FROM cash_movements m WHERE NOT EXISTS (SELECT 1 FROM shifts s WHERE s.id = m.shift_id)'))
        .single;
    final leg = (await rows(db, 'SELECT * FROM money_movements WHERE doc_id = ?', [orphan['id']])).single;
    final r0 = (await rows(db, 'SELECT id FROM registers ORDER BY deleted_at IS NOT NULL, created_at, id LIMIT 1')).single['id'];
    expect([leg['shift_id'], leg['account_id']], [null, FinanceIds.registerCash(r0! as String, 'UZS')]);
    expect(report!.reconciliation.where((i) => i.code == 'cash_op_without_shift'), hasLength(1));
    expect(await rows(db, "SELECT 1 FROM sync_conflicts WHERE kind = ? AND entity = 'cash_movements' AND entity_id = ?",
        [ConflictKinds.migrationV8, orphan['id']]), isNotEmpty);
  });

  test('rich: the shift of a missing register lands on its device code\'s register, with a conflict', () async {
    final f = loadV7Fixture('rich');
    final lost = _raw(f, 'SELECT id, device_code FROM shifts s WHERE s.register_id IS NOT NULL AND NOT EXISTS '
            '(SELECT 1 FROM registers r WHERE r.id = s.register_id)')
        .single;
    final usual = _raw(f, "SELECT register_id, COUNT(*) AS n FROM shifts WHERE device_code = '${lost['device_code']}' "
            'AND register_id IN (SELECT id FROM registers) GROUP BY register_id ORDER BY n DESC, register_id LIMIT 1')
        .single['register_id'];
    final db = openWith(f, fixtureInputs());
    expect(await openError(db), isNull);
    addTearDown(db.close);
    expect((await rows(db, 'SELECT register_id FROM shifts WHERE id = ?', [lost['id']])).single['register_id'], usual);
    expect(await rows(db, "SELECT 1 FROM sync_conflicts WHERE entity = 'shifts' AND entity_id = ?", [lost['id']]), isNotEmpty);
  });

  test('a cancelled cash payment and its cancel stay in the shift of the payment (step 12)', () async {
    final f = loadV7Fixture('rich');
    final shift = _raw(f, "SELECT id FROM shifts WHERE status = 'closed' ORDER BY opened_at LIMIT 1 OFFSET 1").single['id'];
    final p = _raw(f, 'SELECT id, amount FROM supplier_payments WHERE cancelled_at IS NOT NULL').single;
    _exec(f, ["UPDATE supplier_payments SET shift_id = '$shift', method = 'cash' WHERE id = '${p['id']}'"]);
    final db = openWith(f, fixtureInputs());
    expect(await openError(db), isNull);
    addTearDown(db.close);
    final pair = await rows(db, "SELECT kind, amount, shift_id FROM money_movements WHERE doc_type = 'supplier_payments' "
        'AND doc_id = ? ORDER BY kind', [p['id']]);
    expect([for (final r in pair) r['kind']], ['supplier.pay', 'supplier.pay_cancel']);
    expect([for (final r in pair) r['shift_id']], [shift, shift]);
    expect(pair.fold<int>(0, (s, r) => s + _n(r['amount'])), 0, reason: 'the pair cancels out inside the shift');
  });

  test('X/Z of v7: Σ money of a shift from cash operations and supplier payments = pay-in − pay-out − supplier cash', () async {
    var checked = 0;
    for (final name in _migrating) {
      final (_, db) = await migrated(name, dir: fixtureTempDir());
      for (final s in await rows(db, 'SELECT * FROM shifts')) {
        final rep = await ShiftService(db).report(s['id']! as String);
        final sum = (await rows(db, "SELECT IFNULL(SUM(amount), 0) AS t FROM money_movements WHERE shift_id = ? "
                "AND account_id = ? AND doc_type IN ('cash_movements', 'supplier_payments')",
                [s['id'], s['cash_account_id']]))
            .single['t'];
        expect(sum, rep.payIn - rep.payOut - rep.supplierCashPaid, reason: '$name shift ${s['number']}');
        if (s['status'] == 'closed') expect(rep.expectedCash, s['expected_cash'], reason: 'X/Z keeps the v7 formula');
        if (rep.payIn + rep.payOut + rep.supplierCashPaid > 0) checked++;
      }
      await db.close();
    }
    expect(checked, greaterThan(0), reason: 'the fixtures have shifts with cash operations');
  });

  test('KGS: the base currency of a Kyrgyz shop keeps its v7 symbol and decimals; money formats as before', () async {
    final f = loadV7Fixture('rich_kg');
    final v7 = {for (final r in _raw(f, 'SELECT key, value FROM settings')) r['key']! as String: '${r['value']}'};
    final (_, db) = await migrated('rich_kg', dir: fixtureTempDir());
    addTearDown(db.close);
    final now = await db.allSettings();
    final before = CurrencyConfig.fromSettings(v7), after = CurrencyConfig.fromSettings(now);
    expect([after.code, after.symbol, after.decimals, after.symbolBefore],
        [before.code, before.symbol, before.decimals, before.symbolBefore]);
    expect(Money.format(1234567, c: after), Money.format(1234567, c: before));
    expect((await rows(db, 'SELECT base_currency_code FROM organizations')).single['base_currency_code'], before.code.toUpperCase());
  });

  test('the requisites are written to the organization rows; the settings map reads them back', () async {
    final (_, db) = await migrated('demo', dir: fixtureTempDir());
    addTearDown(db.close);
    await db.setSetting('store_name', 'Новое имя');
    await db.setSetting('store_phone', '+998 90 111 22 33');
    await db.setSetting('store_tax_id', '123');
    await db.setSetting('currency_code', 'USD');
    await db.setSetting('currency_symbol', r'US$');
    expect(await db.getSetting('store_name'), 'Новое имя');
    final br = (await rows(db, "SELECT receipt_name, phone FROM branches WHERE code = 'MAIN'")).single;
    expect([br['receipt_name'], br['phone']], ['Новое имя', '+998 90 111 22 33']);
    expect((await rows(db, 'SELECT name FROM organizations')).single['name'], 'Новое имя');
    expect((await rows(db, 'SELECT tin FROM legal_entities')).single['tin'], '123');
    expect((await rows(db, "SELECT code FROM currencies WHERE is_base = 1")).single['code'], 'USD');
    final s = await db.allSettings();
    expect([s['currency_code'], s['currency_symbol'], s['currency_decimals']], ['USD', r'US$', '2']);
    expect(await rows(db, "SELECT key FROM settings WHERE key IN ('store_name', 'currency_code')"), isEmpty);
  });

  test('level 6 -> 7: shifts, cash operations and payments a level-6 build wrote get their money; truths unchanged', () async {
    final f = loadV7Fixture('rich');
    final level6 = openWith(f, const V8MigrationInputs(orgId: fixtureOrgId, untilLevel: 6));
    expect(await openError(level6), isNull);
    expect(await rows(level6, "SELECT name FROM sqlite_master WHERE name = 'money_movements'"), isEmpty);
    final owner = (await rows(level6, "SELECT ur.user_id AS id FROM user_roles ur JOIN roles r ON r.id = ur.role_id "
            "WHERE r.template_code = 'owner' AND ur.deleted_at IS NULL LIMIT 1"))
        .single['id'];
    final sup = (await rows(level6, 'SELECT id FROM suppliers ORDER BY id LIMIT 1')).single['id'];
    // the level-6 build: a shift (v7 shape), a pay-in, a cash supplier payment
    for (final s in [
      "INSERT INTO shifts (id, created_at, updated_at, number, device_code, opened_by, opened_at, opening_cash, status) "
          "VALUES ('l6-shift', 1790000000, 1790000000, 90, 'A', '$owner', 1790000000, 5000, 'open')",
      "INSERT INTO cash_movements (id, created_at, updated_at, shift_id, kind, amount, user_id) "
          "VALUES ('l6-cash', 1790000100, 1790000100, 'l6-shift', 'pay_in', 700, '$owner')",
      "INSERT INTO supplier_payments (id, created_at, updated_at, supplier_id, amount, method, shift_id) "
          "VALUES ('l6-pay', 1790000200, 1790000200, '$sup', 300, 'cash', 'l6-shift')",
    ]) {
      await level6.customStatement(s);
    }
    await level6.close();
    final db = openWith(f, fixtureInputs());
    expect(await openError(db), isNull);
    addTearDown(db.close);
    expect((await rows(db, "SELECT value FROM sync_state WHERE key = 'schema_v8_level'")).single['value'], '$kV8MigrationLevel');
    final sh = (await rows(db, "SELECT * FROM shifts WHERE id = 'l6-shift'")).single;
    expect(sh['cash_account_id'], FinanceIds.registerCash(sh['register_id']! as String, 'UZS'));
    final cash = (await rows(db, "SELECT * FROM money_movements WHERE doc_id = 'l6-cash'")).single;
    expect([cash['amount'], cash['shift_id'], cash['account_id']], [700, 'l6-shift', sh['cash_account_id']]);
    final pay = (await rows(db, "SELECT * FROM money_movements WHERE doc_id = 'l6-pay'")).single;
    expect([pay['amount'], pay['shift_id'], pay['account_id']], [-300, 'l6-shift', sh['cash_account_id']]);
    expect(await v1(DriftLegacySql(db)), isEmpty);
    final rep = await ShiftService(db).report('l6-shift');
    expect(rep.expectedCash - rep.shift.openingCash, _n(cash['amount']) + _n(pay['amount']));
  });

  test('connected: the unsent v7 cash operation leaves with its money row (M11, Р-34)', () async {
    final f = loadV7Fixture('connected');
    final unsent = _raw(f, "SELECT entity_id FROM sync_outbox WHERE synced_at IS NULL AND entity = 'cash_movements'");
    expect(unsent, isNotEmpty);
    final db = openWith(f, fixtureInputs(orgId: null));
    expect(await openError(db), isNull);
    addTearDown(db.close);
    for (final u in unsent) {
      final op = (await rows(db, 'SELECT kind FROM cash_movements WHERE id = ?', [u['entity_id']])).single;
      final key = effectKey('cash_movements', u['entity_id']! as String, 'cash.${op['kind']}', 1);
      expect(await rows(db, "SELECT 1 FROM sync_outbox WHERE entity = 'money_movements' AND entity_id = ? AND synced_at IS NULL",
          [key]), isNotEmpty);
    }
  });

  test('two registers of one shop derive the same money rows (deterministic ids and times)', () async {
    final dir = fixtureTempDir();
    final a = loadV7Fixture('connected', dir);
    final b = File('${dir.path}${Platform.pathSeparator}b.sqlite');
    a.copySync(b.path);
    _exec(b, ["INSERT OR REPLACE INTO sync_state (key, value) VALUES ('device_id', 'b0000000-0000-4000-8000-00000000000b')"]);
    final dumps = <List<String>>[];
    for (final file in [a, b]) {
      final db = openWith(file, fixtureInputs(orgId: null));
      expect(await openError(db), isNull);
      dumps.add([
        for (final t in [
          'currencies', 'gl_accounts', 'finance_accounts', 'payment_methods', 'payment_method_accounts', //
          'shifts', 'cash_movements', 'money_movements', 'supplier_payments',
        ])
          for (final r in await rows(db, 'SELECT * FROM $t ORDER BY id')) '$t $r',
      ]);
      await db.close();
    }
    expect(dumps[1], dumps[0]);
  });

  test('standalone rich as registers A and B with the injected org id: the same money rows', () async {
    final dumps = <List<String>>[];
    for (final reg in [null, 'second']) {
      final dir = fixtureTempDir();
      final f = loadV7Fixture('rich', dir);
      final regId = reg == null ? null : _raw(f, 'SELECT id FROM registers ORDER BY id DESC LIMIT 1').single['id'] as String;
      final db = openWith(f, fixtureInputs(thisRegister: regId));
      expect(await openError(db), isNull);
      dumps.add([
        for (final t in ['currencies', 'gl_accounts', 'finance_accounts', 'payment_methods', 'shifts', 'cash_movements', 'money_movements'])
          for (final r in await rows(db, 'SELECT * FROM $t ORDER BY id')) '$t $r',
      ]);
      await db.close();
    }
    expect(dumps[1], dumps[0]);
  });

  for (final step in ['step1', 'step2', 'step3', 'step4', 'step5', 'step7', 'step12', 'step20']) {
    test('a failure in $step rolls everything back: the file stays v7', () async {
      final f = loadV7Fixture('rich');
      final pristine = rawDump(f);
      final db = openWith(f, fixtureInputs(failAt: step));
      final err = await openError(db);
      await db.close();
      expect(err, isA<MigrationFailure>());
      expectValidV7(f, pristine, _eq);
    });
  }

  test('a money row changed by the migration rolls it back (I-S7 fatal)', () async {
    final f = loadV7Fixture('rich');
    final pristine = rawDump(f);
    final db = openWith(f, fixtureInputs(afterStep: {
      'step20': (s) => s.exec("UPDATE money_movements SET amount = amount + 1 WHERE kind = 'supplier.pay'"),
    }));
    final err = await openError(db);
    await db.close();
    expect(err, isA<MigrationFailure>().having((e) => e.code, 'code', ErrorCodes.migrationCheckFailed));
    expect((err! as MigrationFailure).details['check'], 'I-S7');
    expectValidV7(f, pristine, _eq);
  });

  test('a re-run of the level changes no money row (idempotent)', () async {
    final (f, db) = await migrated('rich', dir: fixtureTempDir());
    Future<List<String>> dump(AppDatabase d) async => [
          for (final t in ['currencies', 'finance_accounts', 'shifts', 'cash_movements', 'money_movements', 'counters'])
            for (final r in await rows(d, 'SELECT * FROM $t ORDER BY 1')) '$t $r',
        ];
    final before = await dump(db);
    await db.close();
    final raw = sql.sqlite3.open(f.path);
    raw.execute("UPDATE sync_state SET value = '6' WHERE key = 'schema_v8_level'");
    raw.dispose();
    final db2 = openWith(f, fixtureInputs());
    expect(await openError(db2), isNull);
    addTearDown(db2.close);
    expect(await dump(db2), before);
  });
}
