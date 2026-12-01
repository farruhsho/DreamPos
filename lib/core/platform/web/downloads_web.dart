import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// Saves [bytes] as [fileName] through the browser (the «Загрузки» folder or
/// the share sheet on iPhone).
void downloadBytes(String fileName, Uint8List bytes, {String mime = 'application/octet-stream'}) {
  final blob = web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: mime));
  final url = web.URL.createObjectURL(blob);
  final a = web.document.createElement('a') as web.HTMLAnchorElement
    ..href = url
    ..download = fileName
    ..style.display = 'none';
  web.document.body?.append(a);
  a.click();
  a.remove();
  // The browser has started reading the blob; free it a little later.
  Timer(const Duration(minutes: 1), () => web.URL.revokeObjectURL(url));
}
