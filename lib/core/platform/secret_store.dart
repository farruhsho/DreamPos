// Secrets in the OS storage (SA ПР‑124, CANON §22.12): the cloud refresh
// token is not kept in plain text in SQLite where the OS can protect it.
//
// Windows: DPAPI (`CryptProtectData` / `CryptUnprotectData` of crypt32,
// current-user scope) through dart:ffi only, no package. The stored value is
// `dpapi:` + base64 of the protected blob: only the same Windows user on the
// same machine can read it back (a copied database file asks to sign in to
// the cloud again).
//
// Other platforms keep the value as it is until the owner agrees to the
// `flutter_secure_storage` download (Android Keystore / macOS Keychain).
//
// Web build: there is no OS store in a browser, the value stays plain text
// in the browser database, the same as the Android fallback (risk in
// docs/WEB.md).
import 'web/secret_store_platform_io.dart' if (dart.library.js_interop) 'web/secret_store_platform_web.dart';

export 'web/secret_store_platform_io.dart' if (dart.library.js_interop) 'web/secret_store_platform_web.dart'
    show WindowsDpapiSecretStore;

/// Protects small secrets for storage on this machine.
abstract class SecretStore {
  const SecretStore();

  /// The store of this platform: DPAPI on Windows, plain elsewhere.
  factory SecretStore.platform() => createPlatformSecretStore();

  /// Value to store for [plain].
  String protect(String plain);

  /// The secret of a stored [value]; null when it cannot be read here (a
  /// protected value of another user / machine, or damaged). A value
  /// without the [prefix] is plain text written by an older version and is
  /// returned as it is.
  String? unprotect(String value);

  /// Whether [protect] really protects (false: plain text).
  bool get protects;

  /// Prefix of DPAPI-protected values.
  static const prefix = 'dpapi:';

  /// [value] was written by [protect] of a protecting store.
  static bool isProtected(String value) => value.startsWith(prefix);
}

/// No protection (non-Windows until ПР‑124 consent; tests).
class PlainSecretStore extends SecretStore {
  const PlainSecretStore();

  @override
  String protect(String plain) => plain;

  /// A DPAPI value cannot be read on this platform: null (sign in again).
  @override
  String? unprotect(String value) => SecretStore.isProtected(value) ? null : value;

  @override
  bool get protects => false;
}
