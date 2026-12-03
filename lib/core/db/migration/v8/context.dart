// Context of the v7 -> v8 migration (DB §4.3 P3-P5, §4.2; E5_SCHEMA_FREEZE
// Р-4, Р-11, Р-24, Р-28): ids of the organization and its main rows, country,
// time zone, environment, this device, the seed time stamp, leader flag.
// Every value comes from the file (or from the inputs the caller read
// outside it), never from the device clock, so two registers of one shop
// derive the same rows (DB §4.1 п. 4).
import 'package:uuid/uuid.dart';

import '../../../ids/effect_key.dart';
import '../../sync_tables.dart';
import '../legacy_v7/legacy_sql.dart';
import 'inputs.dart';
import 'level.dart';
import 'report.dart';

/// ISO 4217 base currency -> country (DB §4.3 P5).
const currencyCountries = {'UZS': 'UZ', 'KGS': 'KG', 'KZT': 'KZ', 'TJS': 'TJ', 'RUB': 'RU'};

/// Country -> IANA time zone (DB §3.1.1).
const countryTimezones = {
  'UZ': 'Asia/Tashkent',
  'KG': 'Asia/Bishkek',
  'KZ': 'Asia/Almaty',
  'TJ': 'Asia/Dushanbe',
  'RU': 'Europe/Moscow',
};

/// Country -> fixed UTC offset in seconds for the business dates of v7 rows
/// (DB §4.1 п. 8; Р-11: KZ is UTC+5 since 2024-03-01; no daylight saving).
const countryOffsets = {'UZ': 18000, 'TJ': 18000, 'KZ': 18000, 'KG': 21600, 'RU': 10800};

/// The `:org`, `:branch` … values of DB §4.2-§4.3.
final class V8Context {
  V8Context({
    required this.org,
    required this.country,
    required this.currency,
    required this.locale,
    required this.env,
    required this.isDemo,
    required this.deviceId,
    required this.deviceCode,
    required this.thisRegister,
    required this.seedTs,
    required this.connected,
    required this.rehearsal,
    required this.decisions,
    required this.nowS,
  })  : legalEntity = v8MigrationId('legal_entity:main:$org'),
        branch = v8MigrationId('branch:main:$org'),
        wh = v8MigrationId('warehouse:main:$org'),
        transit = v8MigrationId('warehouse:transit:$org'),
        defaultRegister = v8MigrationId('register:default:$org');

  final String org;
  final String legalEntity;
  final String branch;
  final String wh;
  final String transit;
  final String defaultRegister;
  final String country;
  final String currency;

  /// Document language (`receipt_locale`): ru | uz | ky | en.
  final String locale;

  /// test | production (D-026).
  final String env;
  final bool isDemo;
  final String? deviceId;
  final String? deviceCode;
  final String? thisRegister;

  /// `:seed_ts` (Р-28), Unix seconds.
  final int seedTs;

  /// The file has (or had) a cloud store: it migrates as a non-leader (Р-4).
  final bool connected;
  final bool rehearsal;
  final V8Decisions decisions;

  /// Device clock of this run (own rows only), Unix seconds.
  final int nowS;

  /// A standalone file is always the leader (DB §8.4, Р-4).
  bool get leader => !connected;
  String get timezone => countryTimezones[country]!;
  int get tzOffsetS => countryOffsets[country]!;

  /// Resolves the context of [db] (read only).
  static Future<V8Context> resolve(LegacySql db, V8MigrationInputs inputs, MigrationReport report) async {
    Future<bool> hasTable(String t) async =>
        (await db.select("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?", [t])).isNotEmpty;
    Future<String?> one(String sql, [List<Object?> args = const []]) async {
      final r = await db.select(sql, args);
      if (r.isEmpty) return null;
      final v = r.first.values.first;
      return v == null ? null : '$v';
    }

    final hasDeviceSettings = await hasTable('device_settings');
    Future<String?> setting(String key) async {
      if (hasDeviceSettings && isLocalSettingKey(key)) {
        final v = await one('SELECT value FROM device_settings WHERE key = ?', [key]);
        if (v != null) return v;
      }
      return one('SELECT value FROM settings WHERE key = ?', [key]);
    }

    Future<String?> state(String key) => one('SELECT value FROM sync_state WHERE key = ?', [key]);

    // :org (Р-24): the organization of a file migrated at a lower level ->
    // the cloud store of a connected file -> the inputs (tests, rehearsal)
    // -> the device's registry entry for this file -> a new UUID v7.
    String? org;
    String source;
    if (await hasTable('organizations')) {
      org = await one('SELECT id FROM organizations WHERE deleted_at IS NULL ORDER BY created_at, id LIMIT 1');
    }
    final storeId = await state('store_id');
    if (org != null) {
      source = 'existing';
    } else if (storeId != null && storeId.isNotEmpty) {
      org = storeId;
      source = 'store_id';
    } else if (inputs.orgId != null) {
      org = inputs.orgId;
      source = 'inputs';
    } else if (inputs.registryOrgId != null) {
      org = inputs.registryOrgId;
      source = 'registry';
    } else {
      org = const Uuid().v7();
      source = 'new';
    }
    report
      ..orgId = org
      ..orgIdSource = source;

    final currency = (await setting('currency_code'))?.trim().toUpperCase();
    var country = currencyCountries[currency];
    if (country == null) {
      country = 'UZ';
      report.warnings.add(ReportItem('country_guessed', {'currency': currency, 'country': country}));
    }
    final rawLocale = await setting('receipt_locale');
    final locale = const ['ru', 'uz', 'ky', 'en'].contains(rawLocale) ? rawLocale! : 'ru';
    final isDemo = (await setting('demo_mode')) == '1';
    final storeEnv = await state('store_env');
    final env = storeEnv == 'production' || storeEnv == 'test' ? storeEnv! : (isDemo ? 'test' : 'production');

    final deviceId = await state('device_id');
    final code = (await setting(deviceCodeSettingKey))?.trim();

    // :this_register (P3): the SharedPreferences binding of the inputs, or
    // the one stored by an earlier level; only a register of this file.
    var reg = inputs.thisRegister;
    if (reg == null && hasDeviceSettings) {
      reg = await one("SELECT value FROM device_settings WHERE key = 'register_id'");
    }
    if (reg != null && reg.isNotEmpty) {
      final exists = await one('SELECT id FROM registers WHERE id = ? AND deleted_at IS NULL', [reg]);
      if (exists == null) {
        report.warnings.add(ReportItem('register_binding_missing', {'register_id': reg}));
        reg = null;
      }
    } else {
      reg = null;
    }

    final seed = await seedTimestamp(db);
    final connected = storeId != null && storeId.isNotEmpty;
    report
      ..leader = !connected
      ..connected = connected
      ..decisions = inputs.decisions.toJson();
    return V8Context(
      org: org!,
      country: country,
      currency: currency ?? 'UZS',
      locale: locale,
      env: env,
      isDemo: isDemo,
      deviceId: deviceId,
      deviceCode: code == null || code.isEmpty ? null : code,
      thisRegister: reg,
      seedTs: seed,
      connected: connected,
      rehearsal: inputs.rehearsal,
      decisions: inputs.decisions,
      nowS: inputs.clock().millisecondsSinceEpoch ~/ 1000,
    );
  }
}

/// `:seed_ts` (Р-28): the latest `updated_at` over the synced tables of the
/// file, or [kV8SeedTs] for a file without data rows.
Future<int> seedTimestamp(LegacySql db) async {
  var max = 0;
  final tables = {
    for (final r in await db.select("SELECT name FROM sqlite_master WHERE type = 'table'")) r['name']! as String,
  };
  for (final t in syncedTables) {
    if (!tables.contains(t)) continue;
    if (!(await legacyColumnNames(db, t)).contains('updated_at')) continue;
    final r = await db.select('SELECT MAX(updated_at) AS m FROM "$t"');
    final v = r.first['m'];
    if (v is int && v > max) max = v;
  }
  return max == 0 ? kV8SeedTs : max;
}
