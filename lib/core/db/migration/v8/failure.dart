// Failures of the v7 -> v8 migration (DB §4.4 M10, §4.5; E5_SCHEMA_FREEZE §6.1)
// and the refusal to open a file of a newer schema or migration level
// (Р-10, Р-25). Codes are keys of docs/phase0/registries/error_codes.json
// (ERR-M22-027 … ERR-M22-034).
import '../../../registries/error_codes.g.dart';
import 'level.dart';

/// A step or a fatal check of the migration failed: the transaction rolls
/// back and the file stays a v7 file. [details] carries no personal data
/// (step and check ids, table and column names, row ids, counts), so
/// [diagnostics] may be copied to support.
final class MigrationFailure implements Exception {
  MigrationFailure(this.code, [this.details = const {}, this.cause]) {
    assert(ErrorCodes.all.contains(code), 'MigrationFailure code $code is not a registry key');
  }

  /// A key of [ErrorCodes] (`migration_failed`, `migration_check_failed` …).
  final String code;
  final Map<String, Object?> details;

  /// The underlying error (logged, never shown: it may quote data).
  final Object? cause;

  /// Text for «Скопировать диагностику» (CSI ONB-10): the code, the level of
  /// this build and the details.
  String get diagnostics {
    final b = StringBuffer('DreamPOS v8 migration failure: $code (level $kV8MigrationLevel)');
    for (final e in details.entries) {
      b.write('\n${e.key}: ${e.value}');
    }
    return b.toString();
  }

  @override
  String toString() => diagnostics;
}

/// The database file was written by a newer DreamPOS: its `user_version` is
/// above this build's schema, or its v8 migration level is above
/// [kV8MigrationLevel]. Thrown before anything is written; the file stays
/// byte-identical (lib/app/newer_db_screen.dart).
final class NewerSchemaException implements Exception {
  const NewerSchemaException(this.userVersion, {this.level});

  final int userVersion;

  /// The migration level of a v8 file above this build's level.
  final int? level;

  /// Code of [ErrorCodes] for the refusal.
  String get code => ErrorCodes.dbSchemaNewer;

  /// `8.3`-style label of the file's schema for the blocking screen.
  String get label => level == null ? '$userVersion' : '$userVersion.$level';

  @override
  String toString() => 'NewerSchemaException: file schema $label, this build $kSchemaV8.$kV8MigrationLevel';
}
