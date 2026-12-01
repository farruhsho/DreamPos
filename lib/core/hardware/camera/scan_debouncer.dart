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

  /// Forgets every code (e.g. after the camera was paused).
  void reset() => _lastSeen.clear();
}
