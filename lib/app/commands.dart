import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Screen commands the command palette (SCR-SYS-04) can start: the palette
/// opens the screen and the screen runs its own handler (the same one as
/// its button and Ctrl+N), so the result is exactly what the screen does.
enum ShellCommand { newProduct, newCustomer, newPromotion }

/// A posted [ShellCommand] waiting for its screen.
class PendingCommand {
  const PendingCommand(this.command, this.at);
  final ShellCommand command;
  final DateTime at;
}

/// The command posted by the palette until its screen takes it.
class PendingCommandNotifier extends Notifier<PendingCommand?> {
  /// A command not taken in this time is dropped (the screen did not open,
  /// e.g. a redirect), so it never fires on a later visit.
  static const ttl = Duration(seconds: 5);

  @override
  PendingCommand? build() => null;

  void post(ShellCommand c) => state = PendingCommand(c, DateTime.now());

  /// True (and clears it) when [c] is pending and fresh.
  /// A stale command is cleared by any read, so it can never fire later.
  bool take(ShellCommand c) {
    final p = state;
    if (p == null) return false;
    final fresh = DateTime.now().difference(p.at) <= ttl;
    if (!fresh) {
      state = null;
      return false;
    }
    if (p.command != c) return false;
    state = null;
    return true;
  }
}

final pendingCommandProvider = NotifierProvider<PendingCommandNotifier, PendingCommand?>(PendingCommandNotifier.new);

/// Runs [run] after the frame when [command] is posted: right away when the
/// palette has just opened this screen, or later while it is shown. Call in
/// `initState` of a [ConsumerState]; the subscription ends with the state.
void listenShellCommand(
  WidgetRef ref,
  ShellCommand command, {
  required bool Function() mounted,
  required VoidCallback run,
}) {
  ref.listenManual<PendingCommand?>(pendingCommandProvider, (_, next) {
    if (next?.command != command) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted()) return;
      if (ref.read(pendingCommandProvider.notifier).take(command)) run();
    });
  }, fireImmediately: true);
}
