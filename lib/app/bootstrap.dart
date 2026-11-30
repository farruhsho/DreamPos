import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/db/database.dart';
import '../core/db/db_location.dart';
import '../core/money.dart';
import '../core/providers.dart';
import '../core/registries/audit_codes.g.dart';
import '../domain/posting/flags.dart';
import 'posting_setup.dart';

/// What [bootstrap] prepared before the first frame: the open database and
/// the UI language, handed to the root `ProviderScope` as [overrides].
class Bootstrap {
  const Bootstrap({required this.db, required this.uiLocale, required this.restored});

  final AppDatabase db;

  /// UI language (device preference, default `ru`).
  final String uiLocale;

  /// A pending backup restore was applied on this start.
  final bool restored;

  List<Override> get overrides => [
        databaseProvider.overrideWithValue(db),
        uiLocaleProvider.overrideWith(() => UiLocaleNotifier(uiLocale)),
      ];
}

/// Composition root (SA §2.4 RP‑4, §2.6): everything that must happen before
/// the first frame, in this order:
/// 1. apply a pending backup restore (before the database is opened);
/// 2. register the posting kernel, open the database (build.posting_ek
///    refuses a database below v8) and audit the applied restore;
/// 3. load the currency, so amounts never flash in the wrong format;
/// 4. read the UI language.
///
/// The parameters replace the platform pieces in tests.
// TODO(E5): org registry — one database file per organization and a
// ProviderContainer per active organization (RP‑3).
// TODO(E14): load the licence state for guard G4.
Future<Bootstrap> bootstrap({
  Future<bool> Function()? applyRestore,
  AppDatabase Function()? openDb,
  Future<SharedPreferences> Function()? prefs,
}) async {
  // Must run before the DB is opened (see DbLocation docs).
  final restored = await (applyRestore ?? DbLocation.applyPendingRestore)();
  installPosting();
  final db = (openDb ?? AppDatabase.new)();
  assertPostingEkSupported(db.schemaVersion);
  if (restored) await db.audit(AuditCodes.backupRestoreApplied);
  final settings = await db.select(db.settings).get();
  Money.currency = CurrencyConfig.fromSettings({for (final s in settings) s.key: s.value});
  String? uiLocale;
  try {
    uiLocale = (await (prefs ?? SharedPreferences.getInstance)()).getString(UiLocaleNotifier.prefsKey);
  } catch (_) {}
  return Bootstrap(db: db, uiLocale: uiLocale ?? 'ru', restored: restored);
}
