// Report of the v7 -> v8 migration (DB §8.6, CSI ONB-10, E5_SCHEMA_FREEZE
// §6.1 «Итог сверки»): stored in `import_jobs` (`kind = migration_report`,
// `errors_json`) by M12, returned by the rehearsal. JSON of codes, ids and
// numbers only: the screens of G10 render the texts from the ARB files.
import 'dart:convert';

/// One entry of a report section: a [code] (what happened) and its data.
final class ReportItem {
  const ReportItem(this.code, [this.data = const {}]);

  final String code;
  final Map<String, Object?> data;

  Map<String, Object?> toJson() => {'code': code, ...data};
}

/// Time a step took.
final class StepTiming {
  const StepTiming(this.step, this.elapsed, {this.skipped = false});

  final String step;
  final Duration elapsed;
  final bool skipped;

  Map<String, Object?> toJson() => {'step': step, 'ms': elapsed.inMilliseconds, if (skipped) 'skipped': true};
}

final class MigrationReport {
  MigrationReport({required this.fromVersion, this.fromLevel, required this.toLevel, required this.rehearsal});

  /// `user_version` before the run (7, or 8 for a re-run of a lower level;
  /// < 7 for a file that went through the frozen v7 chain first).
  final int fromVersion;

  /// Migration level of a v8 file before a re-run.
  final int? fromLevel;
  final int toLevel;
  final bool rehearsal;

  String? orgId;

  /// How `orgId` was chosen (Р-24): existing | store_id | inputs | registry | new.
  String? orgIdSource;
  bool leader = true;
  bool connected = false;

  /// The ONB-10 decisions the run used.
  Map<String, Object?> decisions = const {};

  /// Row counts of interest (unsent changes, registers …).
  final Map<String, int> counts = {};

  /// Things the owner should know (country guessed from the currency, a
  /// taxpayer number that is not 9-14 digits …).
  final List<ReportItem> warnings = [];

  /// P2a: `verifyAll` of v7 before the migration («расхождения v7 до
  /// переноса»).
  final List<ReportItem> v7Discrepancies = [];

  /// §6.1 class О: discrepancies carried over from v7 (and the kept dangling
  /// references), each also a `migration_v8` conflict («Итог сверки»).
  final List<ReportItem> reconciliation = [];

  /// Р-29: nullable references to a missing row, set to NULL.
  final List<ReportItem> danglingNullified = [];

  /// Р-29 / P6: required references to a missing row; the migration does not
  /// start while this list is not empty (OQ-E5-29).
  final List<ReportItem> danglingRequired = [];

  /// Roles and PINs (M3, UR §10.4 п. 5): unknown v7 roles mapped to
  /// cashier (`role_unknown`, the audit `migration.role_unknown` of M12, G2b),
  /// users sharing one PIN verifier (`pin_duplicate`).
  final List<ReportItem> roles = [];

  /// Catalog (M4, E5 G3): duplicate SKUs set to NULL (`sku_duplicate`),
  /// unknown unit codes (`unit_unknown`), supplier links to a missing
  /// supplier (`supplier_missing`), goods made services by the ONB-10
  /// decision (`made_service`).
  final List<ReportItem> catalog = [];

  /// Stock (M5, E5 G4): cache differences of v7 aligned by a `stock_fix`
  /// movement (`stock_fix`), the opening value document (`opening_value`:
  /// lines and Σ delta), negative stock carried at a negative value
  /// (`negative_stock_value`), goods whose stock tracking the ONB-10
  /// decision turned on with stock 0 (`tracked_with_zero`).
  final List<ReportItem> stock = [];

  /// Conflicts the migration wrote (kind, entity, id).
  final List<ReportItem> conflicts = [];

  /// Checks that are not applied on a non-leader file (§6.1).
  final List<String> exemptChecks = [];

  final List<StepTiming> steps = [];

  /// Code of the failure of a rehearsal (null: the run would succeed).
  String? failureCode;
  Map<String, Object?>? failureDetails;

  bool get refused => danglingRequired.isNotEmpty;

  Map<String, Object?> toJson() => {
        'from_version': fromVersion,
        if (fromLevel != null) 'from_level': fromLevel,
        'to_level': toLevel,
        'rehearsal': rehearsal,
        'org_id': orgId,
        'org_id_source': orgIdSource,
        'leader': leader,
        'connected': connected,
        'decisions': decisions,
        'counts': counts,
        'warnings': [for (final w in warnings) w.toJson()],
        'v7_discrepancies': [for (final w in v7Discrepancies) w.toJson()],
        'reconciliation': [for (final w in reconciliation) w.toJson()],
        'dangling_nullified': [for (final w in danglingNullified) w.toJson()],
        'dangling_required': [for (final w in danglingRequired) w.toJson()],
        'roles': [for (final w in roles) w.toJson()],
        'catalog': [for (final w in catalog) w.toJson()],
        'stock': [for (final w in stock) w.toJson()],
        'conflicts': [for (final w in conflicts) w.toJson()],
        'exempt_checks': exemptChecks,
        'steps': [for (final s in steps) s.toJson()],
        if (failureCode != null) 'failure': {'code': failureCode, ...?failureDetails},
      };

  String encode() => jsonEncode(toJson());
}
