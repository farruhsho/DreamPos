// Web build (docs/WEB.md): DreamPOS runs in ONE tab of a browser. A second
// tab would run a second sync loop under the same register id, so it waits
// here until the user takes over («Открыть здесь»); the tab that lost
// DreamPOS shows the [taken] variant.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import '../core/design/design.dart';
import '../core/platform/web_runtime.dart';
import '../core/theme.dart';
import '../l10n/l10n.dart';

/// The whole app while another tab has DreamPOS open.
class WebTabBlockedApp extends StatelessWidget {
  const WebTabBlockedApp({super.key, required this.uiLocale, required this.taken, required this.onOpenHere});

  final String uiLocale;

  /// This tab was running and another tab took over (else: another tab was
  /// already running when this one opened).
  final bool taken;

  final VoidCallback onOpenHere;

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
        home: WebTabBlockedScreen(taken: taken, onOpenHere: onOpenHere),
      );
}

class WebTabBlockedScreen extends StatelessWidget {
  const WebTabBlockedScreen({super.key, required this.taken, required this.onOpenHere});

  final bool taken;
  final VoidCallback onOpenHere;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Scaffold(
      key: const ValueKey('web-tab-blocked'),
      backgroundColor: context.dd.colors.canvas,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(DdSpace.s24),
            child: DdEmptyState(
              kind: DdEmptyKind.empty,
              title: taken ? l.appWebTabTakenTitle : l.appWebTabBusyTitle,
              message: taken ? l.appWebTabTakenMessage : l.appWebTabBusyMessage,
              actionLabel: l.appWebTabOpenHere,
              onAction: onOpenHere,
            ),
          ),
        ),
      ),
    );
  }
}

/// Web build: the app could not start (the browser database did not open).
/// Shown instead of a blank page; «Обновить страницу» tries again.
class WebStartErrorApp extends StatelessWidget {
  const WebStartErrorApp({super.key, required this.uiLocale, required this.details});

  final String uiLocale;

  /// The error, for support.
  final String details;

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
        home: Builder(builder: (context) {
          final l = context.l10n;
          final dd = context.dd;
          return Scaffold(
            key: const ValueKey('web-start-error'),
            backgroundColor: dd.colors.canvas,
            body: SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(DdSpace.s24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      DdEmptyState(
                        kind: DdEmptyKind.error,
                        title: l.webStartFailedTitle,
                        message: l.webStartFailedMessage,
                        actionLabel: l.webReload,
                        onAction: WebRuntime.reload,
                      ),
                      const SizedBox(height: DdSpace.s16),
                      SelectableText(
                        details,
                        textAlign: TextAlign.center,
                        style: dd.type.monoSm.copyWith(color: dd.colors.textTertiary),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }),
      );
}
