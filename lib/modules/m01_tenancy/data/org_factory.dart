// The rows of a NEW organization (DB §3.1, §4.2; E5 G1b): the same formulas
// as migration step M2 (lib/core/db/migration/v8/migration_v8.dart) with a
// new organization id — organization, main legal entity, main branch, its
// sales floor, the transit warehouse and `device_settings.org_id`. Used by
// the setup wizard (lib/features/onboarding/setup_screen.dart), the demo
// seeder and the in-memory databases of the tests. Later E5 groups extend it
// with their seed rows (price lists, currencies, accounts …). G2a: the role
// templates and the 1.x roles (lib/core/db/migration/v8/access_seed.dart, the
// rows of migration step M3). G3: the system units, the retail / wholesale
// price lists and the label templates (lib/core/db/catalog_store.dart, the
// rows of migration step M4); new registers sell from the retail list. G6:
// currencies, the chart of accounts, the money accounts and the payment
// methods (lib/core/db/finance_seed.dart, the rows of steps 1-4); the
// requisites keys move out of `settings`.
//
// Every seed row of a new organization is identical on the registers of that
// organization (deterministic ids, the same time stamp): they are written
// with the change capture silenced and never queued.
//
// Raw SQL over [LegacySql], so it also runs inside `onCreate` (test
// databases). Idempotent: a file that has an organization keeps it.
import 'package:uuid/uuid.dart';

import '../../../core/db/catalog_store.dart';
import '../../../core/db/finance_seed.dart';
import '../../../core/db/database.dart';
import '../../../core/db/migration/legacy_v7/legacy_sql.dart';
import '../../../core/db/migration/v8/access_seed.dart';
import '../../../core/db/migration/v8/context.dart'
    show countryTimezones, currencyCountries;
import '../../../core/db/migration/v8/s18_audit.dart' show seedSubscription;
import '../../../core/db/migration/v8/seed_names.dart';
import '../../../core/ids/effect_key.dart';

/// Ids of the organization of a file and its main rows.
final class OrgDefaults {
  const OrgDefaults({
    required this.orgId,
    required this.branchId,
    required this.warehouseId,
  });

  final String orgId;
  final String branchId;

  /// The sales floor of the main branch (registers sell from it).
  final String warehouseId;
}

final class OrgFactory {
  OrgFactory(AppDatabase db) : sql = DriftLegacySql(db);

  OrgFactory.raw(this.sql);

  final LegacySql sql;

  /// The organization of this file and its main branch / sales floor; null
  /// when the file has none yet (before the setup wizard).
  Future<OrgDefaults?> current() async {
    final org = await sql.select(
      'SELECT id FROM organizations WHERE deleted_at IS NULL ORDER BY created_at, id LIMIT 1',
    );
    if (org.isEmpty) return null;
    final orgId = org.first['id']! as String;
    final branch = await sql.select(
      "SELECT id FROM branches WHERE deleted_at IS NULL ORDER BY code <> 'MAIN', sort_order, created_at, id LIMIT 1",
    );
    if (branch.isEmpty) return null;
    final branchId = branch.first['id']! as String;
    final wh = await sql.select(
      "SELECT id FROM warehouses WHERE branch_id = ? AND type = 'sales_floor' AND deleted_at IS NULL "
      'ORDER BY sort_order, created_at, id LIMIT 1',
      [branchId],
    );
    if (wh.isEmpty) return null;
    return OrgDefaults(
      orgId: orgId,
      branchId: branchId,
      warehouseId: wh.first['id']! as String,
    );
  }

  /// Creates the organization rows unless the file has an organization;
  /// returns the ids either way. Values not given come from the settings the
  /// wizard wrote (`store_name`, `currency_code`, `receipt_locale`,
  /// `demo_mode`, `store_tax_id`, `default_vat_percent`, `store_phone`,
  /// `store_address`). [at] (Unix seconds) stamps the rows (tests use a fixed
  /// value; the app the current time). The outbox rows the triggers write
  /// belong to a file that is not connected (pruned on the next open;
  /// creating a store uploads every row anyway, enqueueEverything).
  Future<OrgDefaults> ensure({
    String? orgId,
    String? ownerUserId,
    int? at,
  }) async {
    final existing = await current();
    if (existing != null) {
      // a file of level 1 (G1b) has its organization but no roles yet
      final roles = await sql.select('SELECT 1 FROM roles LIMIT 1');
      if (roles.isEmpty) await _seedRoles(existing.orgId, at);
      // ... and a file of level 2 (G2a) no subscription rows (E5 G2b)
      final license = await sql.select('SELECT 1 FROM license_cache LIMIT 1');
      if (license.isEmpty) {
        await seedSubscription(sql, org: existing.orgId, nowS: at ?? DateTime.now().millisecondsSinceEpoch ~/ 1000);
      }
      // ... and a file of level 3 (G2b) no catalog rows (E5 G3)
      final lists = await sql.select('SELECT 1 FROM price_lists LIMIT 1');
      if (lists.isEmpty) {
        final o = await sql.select('SELECT default_locale, base_currency_code, created_at FROM organizations WHERE id = ?',
            [existing.orgId]);
        await _seedCatalog(existing.orgId, at ?? (o.first['created_at']! as num).toInt(),
            '${o.first['default_locale']}', '${o.first['base_currency_code']}');
      }
      // ... and a file of level 6 (G5) no finance rows (E5 G6)
      final currencies = await sql.select('SELECT 1 FROM currencies LIMIT 1');
      if (currencies.isEmpty) {
        final o = await sql.select('SELECT default_locale, created_at FROM organizations WHERE id = ?', [existing.orgId]);
        final le = await sql.select('SELECT legal_entity_id FROM branches WHERE id = ?', [existing.branchId]);
        await _seedFinance(existing.branchId, '${le.first['legal_entity_id']}',
            at ?? (o.first['created_at']! as num).toInt(), '${o.first['default_locale']}');
      }
      return existing;
    }
    Future<String?> setting(String key) async {
      final r = await sql.select('SELECT value FROM settings WHERE key = ?', [
        key,
      ]);
      final v = r.isEmpty ? null : '${r.first['value']}'.trim();
      return v == null || v.isEmpty ? null : v;
    }

    final org = orgId ?? const Uuid().v7();
    final ts = at ?? DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final name = await setting('store_name') ?? seedOrgName;
    final currency = (await setting('currency_code'))?.toUpperCase() ?? 'UZS';
    final country = currencyCountries[currency] ?? 'UZ';
    final tz = countryTimezones[country]!;
    final rawLocale = await setting('receipt_locale');
    final locale = seedLocales.contains(rawLocale) ? rawLocale! : 'ru';
    final demo = await setting('demo_mode') == '1';
    final phone = await setting('store_phone');
    final address = await setting('store_address');
    final rawTin = (await setting(
      'store_tax_id',
    ))?.replaceAll(RegExp(r'\s'), '');
    final tin = rawTin != null && RegExp(r'^\d{9,14}$').hasMatch(rawTin)
        ? rawTin
        : null;
    final vat =
        double.tryParse(
          (await setting('default_vat_percent') ?? '').replaceAll(',', '.'),
        ) ??
        0;
    final regime = vat > 0 ? TaxRegimes.vatGeneral : TaxRegimes.turnoverTax;
    final names = seedNamesFor(locale);
    final le = v8MigrationId('legal_entity:main:$org');
    final branch = v8MigrationId('branch:main:$org');
    final wh = v8MigrationId('warehouse:main:$org');
    final transit = v8MigrationId('warehouse:transit:$org');

    await sql.exec(
      'INSERT OR IGNORE INTO organizations (id, created_at, updated_at, name, country_code, base_currency_code, '
      'business_profile, default_locale, timezone, environment, is_demo, phone, primary_owner_user_id, pin_key_epoch) '
      "VALUES (?, ?, ?, ?, ?, ?, 'general', ?, ?, ?, ?, ?, ?, 1)",
      [
        org,
        ts,
        ts,
        name,
        country,
        currency,
        locale,
        tz,
        demo ? 'test' : 'production',
        demo ? 1 : 0,
        phone,
        ownerUserId,
      ],
    );
    await sql.exec(
      'INSERT OR IGNORE INTO legal_entities (id, created_at, updated_at, name, kind, tin, tax_regime, '
      'turnover_tax_percent, turnover_tax_base, tax_period, vat_payer, is_default, is_active) '
      "VALUES (?, ?, ?, ?, 'llc', ?, ?, ?, 'net_revenue', 'month', ?, 1, 1)",
      [
        le,
        ts,
        ts,
        name,
        tin,
        regime,
        regime == TaxRegimes.turnoverTax ? 4.0 : null,
        vat > 0 ? 1 : 0,
      ],
    );
    await sql.exec(
      'INSERT OR IGNORE INTO branches (id, created_at, updated_at, legal_entity_id, name, code, kind, receipt_name, '
      "address, phone, timezone, default_warehouse_id, sort_order, is_active) VALUES (?, ?, ?, ?, ?, 'MAIN', 'store', "
      '?, ?, ?, ?, ?, 0, 1)',
      [
        branch,
        ts,
        ts,
        le,
        names.branch,
        name == seedOrgName ? null : name,
        address,
        phone,
        tz,
        wh,
      ],
    );
    await sql.exec(
      'INSERT OR IGNORE INTO warehouses (id, created_at, updated_at, branch_id, code, name, type, is_sellable, '
      "sort_order, is_active) VALUES (?, ?, ?, ?, 'MAIN', ?, 'sales_floor', 1, 0, 1)",
      [wh, ts, ts, branch, names.salesFloor],
    );
    await sql.exec(
      'INSERT OR IGNORE INTO warehouses (id, created_at, updated_at, branch_id, code, name, type, is_sellable, '
      "sort_order, is_active) VALUES (?, ?, ?, NULL, 'TRANSIT', ?, 'transit', 0, 1, 1)",
      [transit, ts, ts, names.transit],
    );
    await _seedCatalog(org, ts, locale, currency);
    await sql.exec(
      'UPDATE registers SET branch_id = ?, warehouse_id = ? WHERE branch_id IS NULL',
      [branch, wh],
    );
    // currencies, chart of accounts, money accounts, payment methods; the
    // requisites leave `settings` (E5 G6, DB §8.3 steps 1-4)
    await _seedFinance(branch, le, ts, locale);
    await sql.exec('UPDATE registers SET price_list_id = ? WHERE price_list_id IS NULL', [CatalogIds.retailList(org)]);
    await sql.exec(
      "INSERT OR REPLACE INTO device_settings (key, value, updated_at) VALUES ('org_id', ?, ?)",
      [org, ts],
    );
    await _seedRoles(org, ts);
    // the local license «without end» and the usage of the plan limits
    // (Р-6, OQ-E5-04/05; the same rows as migration step 18)
    await seedSubscription(sql, org: org, nowS: ts);
    return OrgDefaults(orgId: org, branchId: branch, warehouseId: wh);
  }

  /// Units, price lists and label templates of the organization (DB §3.3.3,
  /// §3.3.10, §3.3.15; the rows of migration step M4), change capture
  /// silenced like the role rows.
  Future<void> _seedCatalog(String org, int ts, String locale, String currency) =>
      seedOrgCatalog(sql, org: org, ts: ts, locale: locale, currency: currency, quiet: true);

  /// The finance rows of the organization (DB §8.3 steps 1-4: the same rows
  /// as the migration) from the currency the wizard wrote in `settings`; then
  /// the requisites leave `settings` (they are in the organization rows;
  /// lib/core/db/requisite_settings.dart). Change capture silenced: the seed
  /// rows are identical on every register.
  Future<void> _seedFinance(String branch, String le, int ts, String locale) =>
      seedNewOrgFinance(sql, branch: branch, legalEntity: le, locale: locale, ts: ts);

  /// The retail price list of the organization (new registers sell from it,
  /// DB §3.1.5, Р-39); null before the setup wizard.
  Future<String?> retailPriceListId() => defaultPriceListId(sql);

  /// The role rows of the organization (templates + 1.x roles, DB §4.2).
  /// Identical on every register (deterministic ids): not queued for sync.
  Future<void> _seedRoles(String org, int? at) =>
      seedOrgRoles(sql, org: org, ts: at ?? DateTime.now().millisecondsSinceEpoch ~/ 1000, quiet: true);

  /// The primary owner of the organization (SUBSCRIPTION_LOGIC §1.2) when it
  /// has none yet: the first owner assigned (E5 G2a). Filling the empty
  /// reference of the seed row keeps its time stamp (Р-28: two registers of
  /// one shop keep identical organization rows).
  Future<void> setPrimaryOwnerIfMissing(String userId) async {
    final o = await current();
    if (o == null) return;
    await sql.exec(
      'UPDATE organizations SET primary_owner_user_id = ? WHERE id = ? AND primary_owner_user_id IS NULL',
      [userId, o.orgId],
    );
  }
}
