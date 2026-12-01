// Pure-Dart parts of the browser camera scanner (unit-tested on the VM).

/// How the browser decodes barcodes from the camera picture.
enum WebScanEngine {
  /// The browser's own `BarcodeDetector` (Android Chrome, macOS Chrome/Edge).
  native,

  /// zxing-wasm, self-hosted under `vendor/zxing-wasm/` (only when the files
  /// were added to the site, docs/WEB.md).
  zxing,

  /// No decoder: the scanner page offers manual code entry only.
  none,
}

/// Self-hosted zxing-wasm files (needs the owner's consent to download,
/// docs/WEB.md); the paths are relative to the app's base URL.
abstract final class ZxingFiles {
  static const version = '3.1.6';
  static const dir = 'vendor/zxing-wasm/$version';
  static const script = '$dir/index.js';
  static const wasm = '$dir/zxing_reader.wasm';
}

/// `BarcodeDetector.getSupportedFormats()` names the app needs: retail
/// codes at least (EAN-13), else the native detector is useless here.
bool nativeFormatsUsable(Iterable<String> formats) => formats.contains('ean_13');
