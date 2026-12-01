import 'dart:typed_data';

/// Native builds write files themselves; only the web build downloads.
void downloadBytes(String fileName, Uint8List bytes, {String mime = 'application/octet-stream'}) =>
    throw UnsupportedError('downloadBytes is only available in the browser build');
