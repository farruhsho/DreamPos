import 'dart:async';

/// The wait of a phone-browser camera capture once the page is in front
/// again (an older browser reports no `cancel` for a closed camera):
/// [onExpired] runs when the page has stayed in front for [after] with no
/// photo. Leaving the page again stops the wait — Chrome's first-use camera
/// permission prompt gives the page the focus back before the camera opens,
/// and a user framing the shot then must not be cut off.
class CameraReturnGrace {
  CameraReturnGrace(this.after, this.onExpired);

  final Duration after;
  final void Function() onExpired;
  Timer? _timer;

  /// The page got the focus back or became visible: the wait (re)starts.
  void back() {
    _timer?.cancel();
    _timer = Timer(after, () {
      _timer = null;
      onExpired();
    });
  }

  /// The page lost the focus or was hidden (the camera is in front).
  void away() {
    _timer?.cancel();
    _timer = null;
  }

  /// The capture ended.
  void cancel() => away();

  bool get waiting => _timer != null;
}
