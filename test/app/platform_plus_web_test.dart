// Platform-plus in the browser build (docs/WEB.md 1.4a): the parts that
// differ on the web are shown with their reason. kIsWeb cannot be set in a
// test, so the widgets take a `web` flag that defaults to kIsWeb.
import 'package:dreampos/app/instance_lock_web.dart' as web_lock;
import 'package:dreampos/app/store_profiles_ui.dart';
import 'package:dreampos/core/db/db_location.dart';
import 'package:dreampos/core/db/store_profiles.dart' show kDefaultProfileId;
import 'package:dreampos/features/platform/platform_updates.dart';
import 'package:dreampos/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _wrap(Widget child) => ProviderScope(
      child: MaterialApp(
        locale: const Locale('ru'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(body: SingleChildScrollView(child: child)),
      ),
    );

void main() {
  testWidgets('web: Settings → Данные shows why there are no store profiles', (tester) async {
    await tester.pumpWidget(_wrap(const StoreProfilesSettingsGroup(web: true)));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('settings-profiles-web')), findsOneWidget);
    expect(find.textContaining('одним магазином'), findsOneWidget);
    expect(find.byKey(const ValueKey('settings-profiles')), findsNothing);
  });

  testWidgets('native without profiles: the settings group stays empty', (tester) async {
    await tester.pumpWidget(_wrap(const StoreProfilesSettingsGroup(web: false)));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('settings-profiles-web')), findsNothing);
    expect(find.byKey(const ValueKey('settings-profiles')), findsNothing);
  });

  testWidgets('web: the console has no update channel switch', (tester) async {
    await tester.pumpWidget(_wrap(const PlatformUpdateChannelCard(web: true)));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('platform-update-channel-web')), findsOneWidget);
    expect(find.byKey(const ValueKey('platform-update-channel-switch')), findsNothing);
  });

  testWidgets('native: the console keeps the update channel switch', (tester) async {
    await tester.pumpWidget(_wrap(const PlatformUpdateChannelCard(web: false)));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('platform-update-channel-switch')), findsOneWidget);
    expect(find.byKey(const ValueKey('platform-update-channel-web')), findsNothing);
  });

  test('web: the tab lock is the instance lock (nothing else is held)', () async {
    expect(await web_lock.holdAppInstance(() async => 'ru'), isTrue);
  });

  test('the default profile keeps the single-store names', () {
    expect(DbLocation.activeProfileId, kDefaultProfileId);
    expect(DbLocation.driftName, 'dreampos');
    expect(DbLocation.prefKey('register_id'), 'register_id');
  });
}
