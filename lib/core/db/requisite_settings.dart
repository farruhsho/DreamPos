// The requisites of v7 `settings` (store name, address, phone, taxpayer
// number, currency, demo flag) live in the organization rows since v8 (DB
// §3.1.7, §5.5.1, §8.3 step 1 + the M2 tail; E5_SCHEMA_FREEZE §3; E5 G6):
//
// | v7 key                  | v8 place                                              |
// |-------------------------|-------------------------------------------------------|
// | store_name              | branches.receipt_name (+ organizations.name, legal name) |
// | store_address           | branches.address                                      |
// | store_phone             | branches.phone (+ organizations.phone)                |
// | store_tax_id            | legal_entities.tin (the branch's legal entity)        |
// | currency_code           | organizations.base_currency_code, currencies.is_base  |
// | currency_symbol / _decimals / _symbol_before | the base row of `currencies`     |
// | demo_mode               | organizations.is_demo                                 |
//
// The keys are gone from `settings` (I-M12). `AppDatabase.getSetting`,
// `setSetting`, `allSettings` and `watchSettings` read and write them here,
// so every reader (receipt and PDF headers, `Money.currency`, the settings
// forms, the demo badges) sees the same values under the same keys and the
// settings screens look and behave as in 1.x. Before the organization exists
// (the setup wizard) the keys are written to `settings`; OrgFactory moves
// them ([moveRequisitesFromSettings]).
import 'finance_seed.dart';
import 'migration/legacy_v7/legacy_sql.dart';

/// The v7 settings keys that live in the organization rows since v8.
const requisiteSettingKeys = <String>{
  'store_name',
  'store_address',
  'store_phone',
  'store_tax_id',
  'currency_code',
  'currency_symbol',
  'currency_decimals',
  'currency_symbol_before',
  'demo_mode',
};

/// True for a key of [requisiteSettingKeys].
bool isRequisiteSettingKey(String key) => requisiteSettingKeys.contains(key);

/// The organization of the file.
const _org = '(SELECT o.id FROM organizations o WHERE o.deleted_at IS NULL ORDER BY o.created_at, o.id LIMIT 1)';

/// The branch of this device's register, else the main branch.
const _branch = '(SELECT b.id FROM branches b WHERE b.deleted_at IS NULL ORDER BY b.id IS NOT '
    "(SELECT r.branch_id FROM registers r WHERE r.id = (SELECT d.value FROM device_settings d WHERE d.key = 'register_id')), "
    "b.code <> 'MAIN', b.sort_order, b.created_at, b.id LIMIT 1)";

/// The legal entity of that branch.
const _le = '(SELECT b.legal_entity_id FROM branches b WHERE b.id = $_branch)';

/// The base currency row.
const _cur = '(SELECT c.id FROM currencies c WHERE c.deleted_at IS NULL AND c.code = '
    '(SELECT o.base_currency_code FROM organizations o WHERE o.id = $_org) LIMIT 1)';

/// `key, value` rows of the requisites (none before the organization exists).
const requisiteSettingsSql = "SELECT 'store_name' AS key, b.receipt_name AS value FROM branches b "
    'WHERE b.id = $_branch AND b.receipt_name IS NOT NULL '
    "UNION ALL SELECT 'store_address', b.address FROM branches b WHERE b.id = $_branch AND b.address IS NOT NULL "
    "UNION ALL SELECT 'store_phone', b.phone FROM branches b WHERE b.id = $_branch AND b.phone IS NOT NULL "
    "UNION ALL SELECT 'store_tax_id', l.tin FROM legal_entities l WHERE l.id = $_le AND l.tin IS NOT NULL "
    "UNION ALL SELECT 'currency_code', c.code FROM currencies c WHERE c.id = $_cur "
    "UNION ALL SELECT 'currency_symbol', c.symbol FROM currencies c WHERE c.id = $_cur "
    "UNION ALL SELECT 'currency_decimals', CAST(c.decimals AS TEXT) FROM currencies c WHERE c.id = $_cur "
    "UNION ALL SELECT 'currency_symbol_before', CAST(c.symbol_before AS TEXT) FROM currencies c WHERE c.id = $_cur "
    "UNION ALL SELECT 'demo_mode', CAST(o.is_demo AS TEXT) FROM organizations o WHERE o.id = $_org";

/// True when the file has its organization (the requisites live there).
Future<bool> hasOrganization(LegacySql sql) async =>
    (await sql.select('SELECT 1 FROM organizations WHERE deleted_at IS NULL LIMIT 1')).isNotEmpty;

/// The value of the requisite [key] (null when unset).
Future<String?> readRequisite(LegacySql sql, String key) async {
  final r = await sql.select('SELECT value FROM ($requisiteSettingsSql) WHERE key = ?', [key]);
  return r.isEmpty ? null : r.first['value'] as String?;
}

/// Every requisite as a map.
Future<Map<String, String>> readRequisites(LegacySql sql) async => {
      for (final r in await sql.select(requisiteSettingsSql))
        if (r['value'] != null) '${r['key']}': '${r['value']}',
    };

/// Writes the requisite [key] into the organization rows (an empty value
/// clears it). [nowS] stamps the rows that change.
Future<void> writeRequisite(LegacySql sql, String key, String value, {required int nowS}) async {
  final v = value.trim();
  final orNull = v.isEmpty ? null : v;
  Future<void> set(String table, String column, Object? val, String idSql) => sql.exec(
      'UPDATE $table SET $column = ?, updated_at = ? WHERE id = $idSql AND $column IS NOT ?', [val, nowS, val]);
  switch (key) {
    case 'store_name':
      await set('branches', 'receipt_name', orNull, _branch);
      if (orNull != null) {
        final name = v.length > 120 ? v.substring(0, 120) : v;
        await set('organizations', 'name', name, _org);
        await set('legal_entities', 'name', name, _le);
      }
    case 'store_address':
      await set('branches', 'address', orNull, _branch);
    case 'store_phone':
      await set('branches', 'phone', orNull, _branch);
      await set('organizations', 'phone', orNull, _org);
    case 'store_tax_id':
      await set('legal_entities', 'tin', orNull, _le);
    case 'currency_code':
      if (orNull == null) return;
      final code = v.toUpperCase();
      final preset = [for (final p in currencyPresetSeeds) if (p.$1 == code) p];
      final locale = await sql.select('SELECT default_locale AS l FROM organizations WHERE id = $_org');
      await seedCurrencies(sql,
          base: BaseCurrencySeed(
              code: code,
              symbol: preset.isEmpty ? code : preset.first.$2,
              decimals: preset.isEmpty ? 0 : preset.first.$3,
              symbolBefore: preset.isNotEmpty && preset.first.$4),
          locale: locale.isEmpty ? 'ru' : '${locale.first['l']}',
          ts: nowS);
      await sql.exec(
          'UPDATE currencies SET is_base = CASE WHEN code = ? THEN 1 ELSE 0 END, '
          'is_active = CASE WHEN code = ? THEN 1 ELSE is_active END, updated_at = ? '
          'WHERE is_base IS NOT (CASE WHEN code = ? THEN 1 ELSE 0 END) OR (code = ? AND is_active = 0)',
          [code, code, nowS, code, code]);
      await set('organizations', 'base_currency_code', code, _org);
    case 'currency_symbol':
      if (orNull != null) await set('currencies', 'symbol', v, _cur);
    case 'currency_decimals':
      final d = int.tryParse(v);
      if (d != null) await set('currencies', 'decimals', d, _cur);
    case 'currency_symbol_before':
      await set('currencies', 'symbol_before', v == '1' ? 1 : 0, _cur);
    case 'demo_mode':
      await set('organizations', 'is_demo', v == '1' ? 1 : 0, _org);
    default:
      throw ArgumentError.value(key, 'key', 'not a requisite');
  }
}

/// Moves the requisites a file still keeps in `settings` (the setup wizard
/// before the organization existed; the M2 tail of the migration) into the
/// organization rows and deletes the keys (DB §8.3 step 1 + M2 tail). The
/// rows the organization was created with already hold the values; what M2
/// could not take over as it was (a taxpayer number that is not 9-14 digits)
/// is written as entered, so nothing is lost. Returns the moved keys.
Future<List<String>> moveRequisitesFromSettings(LegacySql sql, {required int nowS, bool fillOnly = true}) async {
  final keys = requisiteSettingKeys.map((k) => "'$k'").join(', ');
  final rows = await sql.select('SELECT key, value FROM settings WHERE key IN ($keys) ORDER BY key');
  final moved = <String>[];
  for (final r in rows) {
    final key = '${r['key']}';
    final value = '${r['value'] ?? ''}'.trim();
    if (!fillOnly) {
      await writeRequisite(sql, key, value, nowS: nowS);
    } else if (key == 'store_tax_id' && value.isNotEmpty) {
      // M2 keeps only a valid TIN; the text of v7 is kept as entered
      await sql.exec('UPDATE legal_entities SET tin = ? WHERE id = $_le AND tin IS NULL', [value]);
    }
    moved.add(key);
  }
  await sql.exec('DELETE FROM settings WHERE key IN ($keys)');
  return moved;
}
