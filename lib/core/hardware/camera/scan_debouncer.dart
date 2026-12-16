/// Repeat filter for continuous camera scanning (plan_final G11, D4).
///
/// The camera reports the same barcode on every frame while it is in view.
/// A code is accepted once and then ignored until it has been **out of
/// view** for [gap] (every sighting refreshes its timer), so holding the
/// phone over one box counts it once; other codes pass at once. Counting the
/// same product again is done by moving away for [gap], or with «+1» /
/// «Кол-во…» on the scanner page.
class ScanDebouncer {
  ScanDebouncer({this.gap = const Duration(milliseconds: 1500), DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  final Duration gap;
  final DateTime Function() _clock;
  final Map<String, DateTime> _lastSeen = {};

  /// Records a sighting of [code]; true when it should be handled.
  bool accept(String code) {
    final now = _clock();
    final last = _lastSeen[code];
    _lastSeen[code] = now;
    if (_lastSeen.length > 64) {
      _lastSeen.removeWhere((_, t) => now.difference(t) >= gap);
    }
    return last == null || now.difference(last) >= gap;
  }

  /// Records sightings of [codes] that were handled before, without
  /// handling anything: a frame that is not handled (a scan still running,
  /// several codes to choose from) keeps a code that never left the view
  /// from counting again later. Codes never handled stay new.
  void refresh(Iterable<String> codes) {
    final now = _clock();
    for (final c in codes) {
      if (_lastSeen.containsKey(c)) _lastSeen[c] = now;
    }
  }

  /// Forgets every code (e.g. after the camera was paused).
  void reset() => _lastSeen.clear();

  /// Treats every known code as seen just now: after a pause (a dialog
  /// above the camera) the code still in view is not counted again.
  void holdAll() {
    final now = _clock();
    for (final k in _lastSeen.keys.toList()) {
      _lastSeen[k] = now;
    }
  }
}
