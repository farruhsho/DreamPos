// Bridge 1.9 item 1 (DEVELOPMENT_ROADMAP §4.1, DB ч.1 §4.5): the database
// file was written by a newer DreamPOS (its `user_version` is above this
// build's schema). Nothing is opened or written; the user can only exit and
// install the newer version.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import '../core/app_version.g.dart';
import '../core/design/design.dart';
import '../core/theme.dart';
import '../l10n/l10n.dart';

/// The whole app when the database is newer than this build.
class NewerDatabaseApp extends StatelessWidget {
  const NewerDatabaseApp({super.key, required this.uiLocale, required this.fileSchema, this.fileLabel, this.onExit});

  final String uiLocale;

  /// `user_version` of the file.
  final int fileSchema;

  /// Schema label with the migration level of a v8 file (`8.3`, E5 Р-25).
  final String? fileLabel;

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
        home: NewerDatabaseScreen(fileSchema: fileSchema, fileLabel: fileLabel, onExit: onExit),
      );
}

class NewerDatabaseScreen extends StatelessWidget {
  const NewerDatabaseScreen({super.key, required this.fileSchema, this.fileLabel, this.onExit});

  final int fileSchema;
  final String? fileLabel;
  final VoidCallback? onExit;

  static Future<void> _exit() async {
    await SystemNavigator.pop();
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) exit(0);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Scaffold(
      key: const ValueKey('newer-db-screen'),
      backgroundColor: context.dd.colors.canvas,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(DdSpace.s24),
            child: DdEmptyState(
              kind: DdEmptyKind.error,
              title: l.appNewerDbTitle,
              message: l.appNewerDbMessage(fileLabel ?? '$fileSchema', kAppVersion, '$kSchemaVersion'),
              code: l.appNewerDbCode(fileLabel ?? '$fileSchema', '$kSchemaVersion'),
              actionLabel: l.appNewerDbExit,
              onAction: onExit ?? _exit,
            ),
          ),
        ),
      ),
    );
  }
}
