import '../secret_store.dart';

/// No OS secret store in a browser: plain, like the Android fallback
/// (docs/WEB.md, risks).
SecretStore createPlatformSecretStore() => const PlainSecretStore();

/// Not available in the browser build; never constructed there.
class WindowsDpapiSecretStore extends PlainSecretStore {
  WindowsDpapiSecretStore() {
    throw UnsupportedError('DPAPI is only available on Windows');
  }
}
