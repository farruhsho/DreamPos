// Seed rows of finance (DB §5.5.1-§5.5.5, §5.6.1, §8.3 steps 1-4; E5 G6):
// currencies, the chart of accounts template v1, the money accounts of the
// branch, the organization and every register, the payment methods and the
// account of a method per branch. The same rows for the v7 -> v8 migration
// and for a new organization (OrgFactory), with deterministic ids so every
// register of a shop writes identical rows (DB §4.1 п. 4, Р-28).
//
// Raw SQL over [LegacySql] (runs inside the migration and `onCreate`).
// Idempotent: INSERT OR IGNORE by id.
import 'dart:convert';

import '../ids/effect_key.dart';
import '../registries/gl_accounts.g.dart';
import 'finance_seed_names.dart';
import 'migration/legacy_v7/legacy_sql.dart';
import 'migration/v8/seed_names.dart' show seedNamesFor;
import 'requisite_settings.dart' show moveRequisitesFromSettings;

/// Ids of the finance seed rows.
abstract final class FinanceIds {
  /// `UUIDv5('currency:{code}')` (DB §5.5.1).
  static String currency(String code) => uuid5Of('currency:$code');

  /// `UUIDv5('gl_account:{code}')` (DB §5.6.1).
  static String glAccount(String code) => uuid5Of('gl_account:$code');

  /// `UUIDv5('payment_method:{code}')` (DB §5.5.4).
  static String paymentMethod(String code) => uuid5Of('payment_method:$code');

  /// `UUIDv5('payment_method_account:{method}:{branch}')` (DB §5.5.5).
  static String paymentMethodAccount(String methodId, String branchId) =>
      uuid5Of('payment_method_account:$methodId:$branchId');

  /// `UUIDv5('fa:cash:{register}:{currency}')` (DB §5.5.3).
  static String registerCash(String registerId, String currency) => uuid5Of('fa:cash:$registerId:$currency');

  /// The safe of a branch (`v8:fa:safe:{branch}`, DB §8.3 step 3).
  static String safe(String branchId) => v8MigrationId('fa:safe:$branchId');

  /// The card clearing account of a branch.
  static String clearing(String branchId) => v8MigrationId('fa:clearing:$branchId');

  /// The bank account of a legal entity.
  static String bank(String legalEntityId) => v8MigrationId('fa:bank:$legalEntityId');
}

/// Money account types (DB §5.5.3).
abstract final class FinanceAccountTypes {
  static const cashRegister = 'cash_register';
  static const cashSafe = 'cash_safe';
  static const bank = 'bank';
  static const acquiringClearing = 'acquiring_clearing';
}

/// GL account of each money account type (DB §5.5.3, §5.6.1).
const financeAccountGl = <String, String>{
  FinanceAccountTypes.cashRegister: '1010',
  FinanceAccountTypes.cashSafe: '1020',
  FinanceAccountTypes.bank: '1030',
  FinanceAccountTypes.acquiringClearing: '1040',
  'e_wallet': '1050',
  'employee_imprest': '1060',
};

/// The base currency of the organization as v7 kept it in `settings`
/// (`CurrencyConfig.fromSettings`: the values v7 actually used, its
/// defaults included, so stored amounts keep their meaning).
final class BaseCurrencySeed {
  const BaseCurrencySeed({
    required this.code,
    required this.symbol,
    required this.decimals,
    required this.symbolBefore,
    this.cashRoundingStep,
    this.banknotesJson,
  });

  final String code;
  final String symbol;
  final int decimals;
  final bool symbolBefore;
  final int? cashRoundingStep;
  final String? banknotesJson;
}

/// The presets of `CurrencyConfig` (DB §8.3 step 1): code, symbol, decimals,
/// symbol before.
const currencyPresetSeeds = <(String, String, int, bool)>[
  ('UZS', 'сум', 0, false), // l10n-ignore: currency symbol
  ('TJS', 'сом.', 2, false), // l10n-ignore: currency symbol
  ('KZT', 'тг', 0, false), // l10n-ignore: currency symbol
  ('KGS', 'сом', 2, false), // l10n-ignore: currency symbol
  ('RUB', '₽', 2, false),
  ('USD', r'$', 2, true),
];

/// The base currency of v7 [settings] (keys `currency_*`, `cash_rounding`,
/// `pos_banknotes`), with the defaults of `CurrencyConfig.fromSettings`.
BaseCurrencySeed baseCurrencyFromSettings(Map<String, String?> settings) {
  final rounding = int.tryParse((settings['cash_rounding'] ?? '').trim());
  final notes = <int>[];
  for (final p in (settings['pos_banknotes'] ?? '').split(',')) {
    final v = int.tryParse(p.trim());
    if (v != null && v > 0) notes.add(v);
  }
  return BaseCurrencySeed(
    code: (settings['currency_code'] ?? 'UZS').trim().toUpperCase().isEmpty
        ? 'UZS'
        : (settings['currency_code'] ?? 'UZS').trim().toUpperCase(),
    symbol: settings['currency_symbol'] ?? 'сум', // l10n-ignore: v7 default symbol
    decimals: int.tryParse(settings['currency_decimals'] ?? '') ?? 0,
    symbolBefore: settings['currency_symbol_before'] == '1',
    cashRoundingStep: rounding != null && rounding > 0 ? rounding : null,
    banknotesJson: notes.isEmpty ? null : jsonEncode(notes),
  );
}

/// Currencies: the base row (active, `is_base`) and inactive rows of the
/// other presets (DB §8.3 step 1).
Future<void> seedCurrencies(LegacySql sql, {required BaseCurrencySeed base, required String locale, required int ts}) async {
  await sql.exec(
      'INSERT OR IGNORE INTO currencies (id, created_at, updated_at, code, name, symbol, decimals, symbol_before, '
      'is_base, is_active, cash_rounding_step, banknotes_json, sort_order) VALUES (?, ?, ?, ?, ?, ?, ?, ?, 1, 1, ?, ?, 0)',
      [
        FinanceIds.currency(base.code), ts, ts, base.code, currencySeedName(base.code, locale), base.symbol, //
        base.decimals, base.symbolBefore ? 1 : 0, base.cashRoundingStep, base.banknotesJson,
      ]);
  for (final (i, (code, symbol, decimals, before)) in currencyPresetSeeds.indexed) {
    if (code == base.code) continue;
    await sql.exec(
        'INSERT OR IGNORE INTO currencies (id, created_at, updated_at, code, name, symbol, decimals, symbol_before, '
        'is_base, is_active, sort_order) VALUES (?, ?, ?, ?, ?, ?, ?, ?, 0, 0, ?)',
        [FinanceIds.currency(code), ts, ts, code, currencySeedName(code, locale), symbol, decimals, before ? 1 : 0, i + 1]);
  }
}

/// Expense / income article flags of a seeded account (DB §5.6.1 «Ст»).
bool _expenseArticle(GlAccountSpec a) =>
    a.isArticle && const {'expense', 'other_expense', 'tax'}.contains(a.accountClass);
bool _incomeArticle(GlAccountSpec a) => a.isArticle && a.accountClass == 'other_income';

/// The chart of accounts template v1 in [locale] (DB §8.3 step 2).
Future<void> seedGlAccounts(LegacySql sql, {required String locale, required int ts}) async {
  for (final a in GlAccounts.all) {
    await sql.exec(
        'INSERT OR IGNORE INTO gl_accounts (id, created_at, updated_at, code, name, name_key, parent_code, class, '
        'normal_balance, is_group, is_system, allow_manual, is_expense_category, is_income_category, allow_in_expense, '
        'allow_in_income, subledger, cf_article, pnl_line, is_active) VALUES (?, ?, ?, ?, ?, NULL, ?, ?, ?, ?, ?, ?, ?, ?, '
        '?, ?, ?, ?, NULL, 1)',
        [
          FinanceIds.glAccount(a.code), ts, ts, a.code, glSeedName(a.code, locale), a.parent, a.accountClass, //
          a.normalBalance, a.isGroup ? 1 : 0, a.isSystem ? 1 : 0, a.allowManual ? 1 : 0, _expenseArticle(a) ? 1 : 0,
          _incomeArticle(a) ? 1 : 0, a.allowInExpense ? 1 : 0, a.allowInIncome ? 1 : 0, a.subledger, a.cfArticle,
        ]);
  }
}

/// The safe and the card clearing of [branch], the bank account of
/// [legalEntity] and the cash account of every live register (DB §8.3
/// step 3; balances 0, then from the movements).
Future<void> seedFinanceAccounts(LegacySql sql,
    {required String branch,
    required String legalEntity,
    required String currency,
    required String locale,
    required int ts}) async {
  final bank = FinanceIds.bank(legalEntity);
  Future<void> account(String id, String type, {String? branchId, String? le, String? settlement, int sort = 0}) =>
      sql.exec(
          'INSERT OR IGNORE INTO finance_accounts (id, created_at, updated_at, name, type, currency_code, branch_id, '
          'register_id, legal_entity_id, settlement_account_id, default_fee_percent, is_primary, allow_negative, '
          'gl_account_id, is_active, sort_order, balance) VALUES (?, ?, ?, ?, ?, ?, ?, NULL, ?, ?, 0, 0, 0, ?, 1, ?, 0)',
          [
            id, ts, ts, financeAccountSeedName(type, locale), type, currency, branchId, le, settlement, //
            FinanceIds.glAccount(financeAccountGl[type]!), sort,
          ]);
  await account(bank, FinanceAccountTypes.bank, le: legalEntity, sort: 30);
  await account(FinanceIds.safe(branch), FinanceAccountTypes.cashSafe, branchId: branch, sort: 10);
  await account(FinanceIds.clearing(branch), FinanceAccountTypes.acquiringClearing,
      branchId: branch, settlement: bank, sort: 20);
  for (final r in await sql.select('SELECT id FROM registers WHERE deleted_at IS NULL ORDER BY created_at, id')) {
    await ensureRegisterCashAccount(sql, '${r['id']}', ts: ts, currency: currency, locale: locale, fallbackBranch: branch);
  }
}

/// The primary cash account of [registerId] in the base currency: created
/// with its deterministic id when missing (DB §5.5.3: the same row on every
/// device). Returns its id.
Future<String> ensureRegisterCashAccount(LegacySql sql, String registerId,
    {required int ts, String? currency, String? locale, String? fallbackBranch}) async {
  final org = await sql.select(
      'SELECT base_currency_code AS c, default_locale AS l FROM organizations WHERE deleted_at IS NULL '
      'ORDER BY created_at, id LIMIT 1');
  final cur = currency ?? (org.isEmpty ? 'UZS' : '${org.first['c']}');
  final loc = locale ?? (org.isEmpty ? 'ru' : '${org.first['l']}');
  final id = FinanceIds.registerCash(registerId, cur);
  final have = await sql.select('SELECT 1 FROM finance_accounts WHERE id = ?', [id]);
  if (have.isNotEmpty) return id;
  final reg = await sql.select('SELECT name, branch_id FROM registers WHERE id = ?', [registerId]);
  final regName = reg.isEmpty ? '' : '${reg.first['name']}'.trim();
  final cash = financeAccountSeedName(FinanceAccountTypes.cashRegister, loc);
  var name = regName.isEmpty ? cash : '$regName — $cash';
  if (name.length > 120) name = name.substring(0, 120);
  await sql.exec(
      'INSERT OR IGNORE INTO finance_accounts (id, created_at, updated_at, name, type, currency_code, branch_id, '
      'register_id, legal_entity_id, settlement_account_id, default_fee_percent, is_primary, allow_negative, '
      "gl_account_id, is_active, sort_order, balance) VALUES (?, ?, ?, ?, 'cash_register', ?, ?, ?, NULL, NULL, 0, 1, 0, "
      '?, 1, 0, 0)',
      [
        id, ts, ts, name, cur, reg.isEmpty ? fallbackBranch : (reg.first['branch_id'] ?? fallbackBranch), //
        registerId, FinanceIds.glAccount('1010'),
      ]);
  // the soft reference of the register (DB §3.1.5)
  await sql.exec('UPDATE registers SET cash_account_id = ? WHERE id = ? AND cash_account_id IS NULL', [id, registerId]);
  return id;
}

/// The register of a new shift (DB §5.2.1: `register_id` NN; the rule of
/// migration step 5 for a device): [preferred] when that register exists,
/// else the register whose code is [deviceCode], else the first live
/// register (R0), else the default register of the organization (the row of
/// DB §4.2, created by [ensureShiftRegister]).
Future<String> shiftRegisterFor(LegacySql sql, {String? preferred, String? deviceCode}) async {
  if (preferred != null && (await sql.select('SELECT 1 FROM registers WHERE id = ?', [preferred])).isNotEmpty) {
    return preferred;
  }
  if (deviceCode != null) {
    final r = await sql.select(
        'SELECT id FROM registers WHERE code = ? AND deleted_at IS NULL ORDER BY created_at, id LIMIT 1', [deviceCode]);
    if (r.isNotEmpty) return '${r.first['id']}';
  }
  final r0 = await sql.select('SELECT id FROM registers WHERE deleted_at IS NULL ORDER BY created_at, id LIMIT 1');
  if (r0.isNotEmpty) return '${r0.first['id']}';
  final org = await sql.select('SELECT id FROM organizations WHERE deleted_at IS NULL ORDER BY created_at, id LIMIT 1');
  if (org.isEmpty) throw StateError('the file has no organization');
  return v8MigrationId('register:default:${org.first['id']}');
}

/// Creates the default register [registerId] of the organization when the
/// file has no such row (DB §4.2: «Касса 1» in the document language, the
/// main branch and its sales floor, the retail price list), then its cash
/// account. Returns the id of the cash account.
Future<String> ensureShiftRegister(LegacySql sql, String registerId, {required int ts}) async {
  if ((await sql.select('SELECT 1 FROM registers WHERE id = ?', [registerId])).isEmpty) {
    final o = await sql.select(
        'SELECT o.id AS org, o.default_locale AS l, b.id AS b, w.id AS w FROM organizations o '
        "JOIN branches b ON b.deleted_at IS NULL JOIN warehouses w ON w.branch_id = b.id AND w.type = 'sales_floor' "
        "AND w.deleted_at IS NULL WHERE o.deleted_at IS NULL ORDER BY o.created_at, o.id, b.code <> 'MAIN', b.sort_order, "
        'b.created_at, b.id, w.sort_order, w.created_at, w.id LIMIT 1');
    if (o.isEmpty) throw StateError('the file has no organization');
    final pl = await sql.select("SELECT id FROM price_lists WHERE is_default = 1 AND deleted_at IS NULL "
        'ORDER BY created_at, id LIMIT 1');
    await sql.exec(
        'INSERT OR IGNORE INTO registers (id, created_at, updated_at, name, is_active, branch_id, warehouse_id, '
        "fiscal_mode, price_list_id) VALUES (?, ?, ?, ?, 1, ?, ?, 'none', ?)",
        [registerId, ts, ts, seedNamesFor('${o.first['l']}').register, o.first['b'], o.first['w'], //
          pl.isEmpty ? null : pl.first['id']]);
  }
  return ensureRegisterCashAccount(sql, registerId, ts: ts);
}

/// One seeded payment method (DB §5.5.4 «Засев»).
typedef _Method = ({
  String code,
  String type,
  String? currency,
  String mode,
  String fiscal,
  bool active,
  bool customer,
  bool system,
});

const _methods = <_Method>[
  (code: 'cash', type: 'cash', currency: null, mode: 'register_cash', fiscal: 'cash', active: true, customer: false, system: false),
  (code: 'cash_usd', type: 'cash', currency: 'USD', mode: 'register_cash', fiscal: 'cash', active: false, customer: false, system: false),
  (code: 'card', type: 'card', currency: null, mode: 'per_branch', fiscal: 'card', active: true, customer: false, system: false),
  (code: 'card_uzcard', type: 'card', currency: null, mode: 'per_branch', fiscal: 'card', active: false, customer: false, system: false),
  (code: 'card_humo', type: 'card', currency: null, mode: 'per_branch', fiscal: 'card', active: false, customer: false, system: false),
  (code: 'card_visa', type: 'card', currency: null, mode: 'per_branch', fiscal: 'card', active: false, customer: false, system: false),
  (code: 'card_mastercard', type: 'card', currency: null, mode: 'per_branch', fiscal: 'card', active: false, customer: false, system: false),
  (code: 'transfer', type: 'transfer', currency: null, mode: 'fixed', fiscal: 'none', active: true, customer: false, system: false),
  (code: 'qr_uzqr', type: 'qr', currency: null, mode: 'per_branch', fiscal: 'card', active: false, customer: false, system: false),
  (code: 'qr_payme', type: 'qr', currency: null, mode: 'per_branch', fiscal: 'card', active: false, customer: false, system: false),
  (code: 'qr_click', type: 'qr', currency: null, mode: 'per_branch', fiscal: 'card', active: false, customer: false, system: false),
  (code: 'qr_uzum', type: 'qr', currency: null, mode: 'per_branch', fiscal: 'card', active: false, customer: false, system: false),
  (code: 'bonus', type: 'bonus', currency: null, mode: 'none', fiscal: 'none', active: true, customer: true, system: true),
  (code: 'gift_card', type: 'gift_card', currency: null, mode: 'none', fiscal: 'none', active: true, customer: false, system: true),
  (code: 'debt', type: 'debt', currency: null, mode: 'none', fiscal: 'none', active: true, customer: true, system: true),
  (code: 'installment', type: 'installment', currency: null, mode: 'none', fiscal: 'none', active: false, customer: true, system: true),
  (code: 'advance', type: 'advance', currency: null, mode: 'none', fiscal: 'none', active: true, customer: true, system: true),
  (code: 'exchange', type: 'exchange', currency: null, mode: 'none', fiscal: 'none', active: true, customer: false, system: true),
];

/// Codes of the seeded payment methods.
final paymentMethodSeedCodes = [for (final m in _methods) m.code];

/// The payment methods and the card account of [branch] (DB §8.3 step 4:
/// `card` → the clearing of the branch, `transfer` → the bank).
Future<void> seedPaymentMethods(LegacySql sql,
    {required String branch, required String legalEntity, required String locale, required int ts}) async {
  final fee = FinanceIds.glAccount('6310');
  for (final (i, m) in _methods.indexed) {
    final electronic = m.type == 'card' || m.type == 'qr';
    await sql.exec(
        'INSERT OR IGNORE INTO payment_methods (id, created_at, updated_at, code, name, name_key, type, currency_code, '
        'account_mode, account_id, fee_percent, fee_fixed, refund_fee_policy, fee_gl_account_id, fiscal_payment_type, '
        'requires_customer, requires_reference, requires_online, allow_change, allow_refund, opens_drawer, '
        "branch_ids_json, is_system, is_active, sort_order) VALUES (?, ?, ?, ?, ?, NULL, ?, ?, ?, ?, 0, 0, 'keep', ?, ?, "
        '?, 0, 0, ?, 1, ?, NULL, ?, ?, ?)',
        [
          FinanceIds.paymentMethod(m.code), ts, ts, m.code, paymentMethodSeedName(m.code, locale), m.type, m.currency, //
          m.mode, m.mode == 'fixed' ? FinanceIds.bank(legalEntity) : null, electronic ? fee : null, m.fiscal,
          m.customer ? 1 : 0, m.type == 'cash' ? 1 : 0, m.type == 'cash' ? 1 : 0, m.system ? 1 : 0, m.active ? 1 : 0, i,
        ]);
  }
  final card = FinanceIds.paymentMethod('card');
  await sql.exec(
      'INSERT OR IGNORE INTO payment_method_accounts (id, created_at, updated_at, payment_method_id, branch_id, account_id) '
      'VALUES (?, ?, ?, ?, ?, ?)',
      [FinanceIds.paymentMethodAccount(card, branch), ts, ts, card, branch, FinanceIds.clearing(branch)]);
}

/// The finance rows of a NEW organization (OrgFactory; the rows of steps
/// 1-4) from the currency the setup wizard wrote in `settings`, then the
/// requisites leave `settings` (requisite_settings.dart). Change capture
/// silenced: the seed rows are identical on every register, never queued.
Future<void> seedNewOrgFinance(LegacySql sql,
    {required String branch, required String legalEntity, required String locale, required int ts}) async {
  final settings = {
    for (final r in await sql.select('SELECT key, value FROM settings')) '${r['key']}': r['value'] as String?,
  };
  final flag = await sql.select('SELECT applying FROM sync_flags WHERE id = 1');
  if (flag.isNotEmpty) await sql.exec('UPDATE sync_flags SET applying = 1 WHERE id = 1');
  try {
    await seedOrgFinance(sql,
        branch: branch, legalEntity: legalEntity, base: baseCurrencyFromSettings(settings), locale: locale, ts: ts);
    await moveRequisitesFromSettings(sql, nowS: ts);
  } finally {
    if (flag.isNotEmpty) await sql.exec('UPDATE sync_flags SET applying = ? WHERE id = 1', [flag.first['applying']]);
  }
}

/// Every finance seed row of an organization (DB §8.3 steps 1-4).
Future<void> seedOrgFinance(LegacySql sql,
    {required String branch,
    required String legalEntity,
    required BaseCurrencySeed base,
    required String locale,
    required int ts}) async {
  await seedCurrencies(sql, base: base, locale: locale, ts: ts);
  await seedGlAccounts(sql, locale: locale, ts: ts);
  await seedFinanceAccounts(sql, branch: branch, legalEntity: legalEntity, currency: base.code, locale: locale, ts: ts);
  await seedPaymentMethods(sql, branch: branch, legalEntity: legalEntity, locale: locale, ts: ts);
}

/// GL article of a v7 cash expense category (DB §5.2.3: «Аренда» → 6210 …,
/// «Прочее» and anything else → 6990). The v7 categories are the Russian
/// texts of `expenseCategories` (shift_logic.dart).
String glCodeOfExpenseCategory(String? category) => switch (category?.trim()) {
      'Аренда' => '6210', // l10n-ignore: stored v7 category
      'Зарплата' => '6110', // l10n-ignore: stored v7 category
      'Хозтовары' => '6810', // l10n-ignore: stored v7 category
      'Транспорт' => '6710', // l10n-ignore: stored v7 category
      'Коммунальные' => '6220', // l10n-ignore: stored v7 category
      _ => '6990',
    };

/// The same mapping as SQL (migration step 7) over the column [col].
String glCodeOfExpenseCategorySql(String col) => "CASE trim($col) WHEN 'Аренда' THEN '6210' " // l10n-ignore
    "WHEN 'Зарплата' THEN '6110' WHEN 'Хозтовары' THEN '6810' WHEN 'Транспорт' THEN '6710' " // l10n-ignore
    "WHEN 'Коммунальные' THEN '6220' ELSE '6990' END"; // l10n-ignore
