// The database was not opened (lib/app/bootstrap.dart DbBlock other than
// `newer`, which keeps lib/app/newer_db_screen.dart): the v7 -> v8 migration
// is off in this build (E5_SCHEMA_FREEZE Р-26), could not start (P1 free
// space, P2 copy, P6 dangling references) or failed and rolled back (DB
// §4.5), or the file belongs to another organization (SA ПР-103 F-1).
// Nothing was written; the user can copy the diagnostics (codes only, no
// personal data) and exit.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import '../core/design/design.dart';
import '../core/theme.dart';
import '../core/widgets/widgets.dart' show showSuccess;
import '../l10n/l10n.dart';
import '../modules/m01_tenancy/domain/settings_logic.dart' show formatBytes;
import 'bootstrap.dart';

/// The whole app when bootstrap blocked the database.
class MigrationBlockedApp extends StatelessWidget {
  const MigrationBlockedApp({super.key, required this.uiLocale, required this.boot, this.onExit});

  final String uiLocale;
  final Bootstrap boot;

  /// Replaces closing the process (tests).
  final VoidCallback? onExit;

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'DreamPOS',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Brightness.light),
        darkTheme: buildTheme(Brightness.dark),
        locale: Locale(AppLocalizations.supportedLocales.any((l) => l.languageCode == uiLocale) ? uiLocale : 'ru'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: MigrationBlockedScreen(boot: boot, onExit: onExit),
      );
}

class MigrationBlockedScreen extends StatelessWidget {
  const MigrationBlockedScreen({super.key, required this.boot, this.onExit});

  final Bootstrap boot;
  final VoidCallback? onExit;

  static Future<void> _exit() async {
    await SystemNavigator.pop();
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) exit(0);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final schema = boot.fileSchema ?? '';
    final (title, message) = switch (boot.block) {
      DbBlock.migrationDisabled => (l.appMigrationDisabledTitle, l.appMigrationDisabledMessage(schema)),
      DbBlock.diskSpace => (l.appMigrationDiskTitle, l.appMigrationDiskMessage(formatBytes(boot.needBytes ?? 0, l))),
      DbBlock.backupFailed => (l.appMigrationBackupTitle, l.appMigrationBackupMessage),
      DbBlock.dangling => (l.appMigrationDanglingTitle, l.appMigrationDanglingMessage('${boot.count ?? 0}')),
      DbBlock.orgMismatch => (l.appOrgMismatchTitle, l.appOrgMismatchMessage),
      _ => (l.appMigrationFailedTitle, l.appMigrationFailedMessage),
    };
    final diagnostics = boot.diagnostics;
    return Scaffold(
      key: const ValueKey('migration-blocked-screen'),
      backgroundColor: context.dd.colors.canvas,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(DdSpace.s24),
            child: DdEmptyState(
              kind: DdEmptyKind.error,
              title: title,
              message: message,
              code: diagnostics?.split('\n').first,
              actionLabel: l.appNewerDbExit,
              onAction: onExit ?? _exit,
              secondaryActionLabel: diagnostics == null ? null : l.appCopyDiagnostics,
              onSecondaryAction: diagnostics == null
                  ? null
                  : () async {
                      await Clipboard.setData(ClipboardData(text: diagnostics));
                      if (context.mounted) showSuccess(context, l.appDiagnosticsCopied);
                    },
            ),
          ),
        ),
      ),
    );
  }
}
