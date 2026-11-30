/// Role snapshots of signed-in sessions (OQ-P2).
///
/// The UI decides with the role the user had when they signed in
/// (`Session.can`, lib/core/providers.dart); the guard reads the `users` row
/// inside the transaction. They differ only when the role or the active flag
/// changed after sign-in (edited on another register and synced). Until the
/// owner decides (OQ-P2), the session the UI showed wins: when the database
/// row refuses a key that the session's role grants, the command proceeds and
/// [mismatches] is incremented (an in-memory diagnostic, no audit row).
///
/// The session layer (lib/core/providers.dart) calls [signIn]/[signOut].
abstract final class SessionSnapshots {
  static final Map<String, String> _roles = {};

  /// Commands that ran on the session snapshot although the database row
  /// refused them.
  static int mismatches = 0;

  static void signIn(String userId, String role) => _roles[userId] = role;
  static void signOut(String userId) => _roles.remove(userId);

  /// The role name the session of [userId] was opened with, or null.
  static String? roleOf(String userId) => _roles[userId];

  /// Tests: forget every session and reset the counter.
  static void reset() {
    _roles.clear();
    mismatches = 0;
  }
}
