import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'web_camera_grace.dart';

/// One photo from the phone camera through
/// `<input type=file accept=image/* capture=environment>`; the bytes, or null
/// when cancelled. Must be called straight from a button's handler (before
/// any `await`): browsers open a file input only during a user gesture.
///
/// Chrome 113+ / Safari 16.4+ report a closed camera with a `cancel` event.
/// An older browser reports nothing, so with [cancelAfterReturn] the capture
/// also ends as cancelled when the page got the focus back and still has no
/// file that long after (the product photo button would otherwise stay busy
/// until the editor is closed). A taken photo is in `files` as soon as the
/// browser gets the focus back, so the wait only covers a slow `change`.
/// The wait stops whenever the page loses the focus or is hidden again
/// ([CameraReturnGrace]): the camera opening after the permission prompt.
Future<Uint8List?> captureWebCameraPhoto({Duration? cancelAfterReturn}) {
  final done = Completer<Uint8List?>();
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..accept = 'image/*'
    ..capture = 'environment'
    ..style.display = 'none';
  CameraReturnGrace? grace;
  final listeners = <(web.EventTarget, String, JSFunction)>[];
  void cleanUp() {
    grace?.cancel();
    for (final (target, type, f) in listeners) {
      target.removeEventListener(type, f);
    }
    listeners.clear();
    input.remove();
  }

  void finish(Uint8List? v) {
    if (!done.isCompleted) done.complete(v);
    cleanUp();
  }

  Future<void> read() async {
    final file = input.files?.item(0);
    if (file == null) return finish(null);
    try {
      final buf = await file.arrayBuffer().toDart;
      finish(buf.toDart.asUint8List());
    } catch (e) {
      if (!done.isCompleted) done.completeError(e);
      cleanUp();
    }
  }

  input.onchange = ((web.Event _) {
    unawaited(read());
  }).toJS;
  input.addEventListener('cancel', ((web.Event _) => finish(null)).toJS);
  if (cancelAfterReturn != null) {
    final g = grace = CameraReturnGrace(cancelAfterReturn, () {
      if ((input.files?.length ?? 0) == 0) finish(null);
    });
    void listen(web.EventTarget target, String type, void Function() handler) {
      final f = ((web.Event _) => handler()).toJS;
      listeners.add((target, type, f));
      target.addEventListener(type, f);
    }

    listen(web.window, 'focus', g.back);
    listen(web.window, 'blur', g.away);
    listen(web.document, 'visibilitychange', () => web.document.hidden ? g.away() : g.back());
  }
  web.document.body!.append(input);
  input.click();
  return done.future;
}
