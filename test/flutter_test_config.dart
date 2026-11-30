// Applies to every test file: the UI and receipt languages start as ru, so
// tests that find widgets by Russian text never depend on test order; the
// posting kernel gets the app's wiring (lib/app/posting_setup.dart).
import 'dart:async';

import 'package:dreampos/app/posting_setup.dart';
import 'package:dreampos/l10n/l10n.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  installPosting();
  setUp(L.reset);
  await testMain();
}
