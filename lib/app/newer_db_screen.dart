// Bridge 1.9 item 1 (DEVELOPMENT_ROADMAP §4.1, DB ч.1 §4.5): the database
// file was written by a newer DreamPOS (its `user_version` is above this
// build's schema). Nothing is opened or written; the user can only exit and
// install the newer version.
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import '../core/app_version.g.dart';
import '../core/design/design.dart';
import '../core/platform/web_runtime.dart';
import '../core/theme.dart';
import '../l10n/l10n.dart';

/// The whole app when the database is newer than this build.
class NewerDatabaseApp extends StatelessWidget {
  const NewerDatabaseApp({super.key, required this.uiLocale, required this.fileSchema, this.onExit});

  final String uiLocale;

  /// `user_version` of the file.
  final int fileSchema;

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
        home: NewerDatabaseScreen(fileSchema: fileSchema, onExit: onExit),
      );
}

class NewerDatabaseScreen extends StatelessWidget {
  const NewerDatabaseScreen({super.key, required this.fileSchema, this.onExit});

  final int fileSchema;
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
              // Web build: this page is an old copy from the browser cache;
              // reloading loads the newer DreamPOS that wrote the data.
              message: kIsWeb
                  ? l.appNewerDbWebMessage('$fileSchema', kAppVersion, '$kSchemaVersion')
                  : l.appNewerDbMessage('$fileSchema', kAppVersion, '$kSchemaVersion'),
              code: l.appNewerDbCode('$fileSchema', '$kSchemaVersion'),
              actionLabel: kIsWeb ? l.appNewerDbReload : l.appNewerDbExit,
              onAction: onExit ?? (kIsWeb ? WebRuntime.reload : _exit),
            ),
          ),
        ),
      ),
    );
  }
}
