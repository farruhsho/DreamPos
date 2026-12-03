import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The key a slow Bluetooth scanner is programmed to send before every code
/// (PICKER_SPEC §7.5 п. 9, `scan_hid_prefix`, ПР‑ПДБ‑12). Neither depends on
/// the keyboard layout (`~` comes as «Ё» on a Russian one).
enum HidScanPrefix {
  /// No prefix: a scan is told by speed only.
  none,

  /// The control character STX, which a keyboard-wedge scanner types as
  /// Ctrl+B.
  stx,

  /// The function key F7 (not used by the till).
  f7,
}

/// Keyboard-wedge scanner settings of this device (PICKER_SPEC §7.5 пп. 2,
/// 9; ПР‑ПДБ‑08, ПР‑ПДБ‑12). Kept on the device: they belong to the scanner
/// plugged into it.
class ScanConfig {
  const ScanConfig({
    this.prefix = HidScanPrefix.none,
    this.maxIntervalMs = defaultIntervalMs,
    this.minLength = defaultMinLength,
  });

  static const defaultIntervalMs = 30;
  static const defaultMinLength = 4;

  /// The values the settings offer (anything else stored is ignored).
  static const intervalChoices = [20, 30, 40, 50, 60, 80];
  static const minLengthChoices = [3, 4, 5, 6, 8];

  final HidScanPrefix prefix;

  /// `scan_hid_max_interval_ms`: characters closer than this are a scanner.
  final int maxIntervalMs;

  /// `scan_min_length`: a shorter fast burst is a person.
  final int minLength;

  Duration get maxGap => Duration(milliseconds: maxIntervalMs);

  ScanConfig copyWith({HidScanPrefix? prefix, int? maxIntervalMs, int? minLength}) => ScanConfig(
        prefix: prefix ?? this.prefix,
        maxIntervalMs: maxIntervalMs ?? this.maxIntervalMs,
        minLength: minLength ?? this.minLength,
      );

  @override
  bool operator ==(Object other) =>
      other is ScanConfig &&
      other.prefix == prefix &&
      other.maxIntervalMs == maxIntervalMs &&
      other.minLength == minLength;

  @override
  int get hashCode => Object.hash(prefix, maxIntervalMs, minLength);
}

/// [ScanConfig] in SharedPreferences; reads and writes never throw (no
/// prefs in tests: the defaults stay).
class ScanConfigNotifier extends Notifier<ScanConfig> {
  static const prefixKey = 'scan_hid_prefix';
  static const intervalKey = 'scan_hid_max_interval_ms';
  static const minLengthKey = 'scan_min_length';

  bool _changed = false;

  @override
  ScanConfig build() {
    _load();
    return const ScanConfig();
  }

  Future<void> _load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final prefix = HidScanPrefix.values.where((e) => e.name == p.getString(prefixKey)).firstOrNull;
      final interval = p.getInt(intervalKey);
      final minLength = p.getInt(minLengthKey);
      final loaded = ScanConfig(
        prefix: prefix ?? HidScanPrefix.none,
        maxIntervalMs:
            ScanConfig.intervalChoices.contains(interval) ? interval! : ScanConfig.defaultIntervalMs,
        minLength: ScanConfig.minLengthChoices.contains(minLength) ? minLength! : ScanConfig.defaultMinLength,
      );
      if (ref.mounted && !_changed && loaded != state) state = loaded;
    } catch (_) {/* no prefs: keep the defaults */}
  }

  Future<void> set(ScanConfig c) async {
    _changed = true;
    state = c;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(prefixKey, c.prefix.name);
      await p.setInt(intervalKey, c.maxIntervalMs);
      await p.setInt(minLengthKey, c.minLength);
    } catch (_) {}
  }
}

final scanConfigProvider = NotifierProvider<ScanConfigNotifier, ScanConfig>(ScanConfigNotifier.new);
