import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Phone idle lock (plan_final G8): a warehouse phone is often shared and
/// left lying around, so on Android the session ends when the app comes
/// back after [idleLockTimeoutProvider] in the background; the PIN screen
/// shows (the same logout path as «Заблокировать», audited as
/// `auth.idle_lock`). Desktop tills are unchanged.

/// On where the idle lock applies (Android). Overridable in tests.
final idleLockEnabledProvider = Provider<bool>((_) => !kIsWeb && Platform.isAndroid);

/// Time in the background after which the phone locks.
final idleLockTimeoutProvider = Provider<Duration>((_) => const Duration(minutes: 5));

/// Clock of the idle lock. Overridable in tests.
final idleLockClockProvider = Provider<DateTime Function()>((_) => DateTime.now);

/// Background-time bookkeeping of the idle lock (pure, no Flutter).
class IdleLockTimer {
  IdleLockTimer({required this.timeout, required this.clock});
  final Duration timeout;
  final DateTime Function() clock;
  DateTime? _since;

  /// The app went to the background (first call wins until [resumed]).
  void backgrounded() => _since ??= clock();

  /// The app is in the foreground again: true when it was away long enough
  /// to lock.
  bool resumed() {
    final since = _since;
    _since = null;
    return since != null && clock().difference(since) >= timeout;
  }
}
