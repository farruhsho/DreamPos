import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';

import 'camera/device_channel.dart';
import 'scan_tone_stub.dart' if (dart.library.ffi) 'scan_tone_ffi.dart' as native;

/// The double low tone of a refused scan (PICKER_SPEC §7.5 п. 4): Windows
/// plays [refusalToneWav] through winmm, Android its own low tone twice, the
/// browser a low WebAudio tone twice; elsewhere (or when that fails) the
/// system alert. Never throws; silent under `flutter test`.
Future<void> playScanRefusal() async {
  try {
    if (kIsWeb || Platform.isAndroid) return await DeviceChannel.refusalBeep();
    if (Platform.environment.containsKey('FLUTTER_TEST')) return;
    if (Platform.isWindows && native.playWav(refusalToneWav())) return;
  } catch (_) {/* fall back to the system sound */}
  await SystemSound.play(SystemSoundType.alert);
}

Uint8List? _refusalWav;

/// The refusal tone as a WAV image (built once).
Uint8List refusalToneWav() => _refusalWav ??= toneWav();

/// Two short tones as a 16-bit mono PCM WAV image: [toneMs] each, [gapMs]
/// apart, [frequency] Hz, with 5 ms fades (no clicks).
Uint8List toneWav({
  int sampleRate = 22050,
  double frequency = 330,
  int toneMs = 140,
  int gapMs = 90,
}) {
  final tone = sampleRate * toneMs ~/ 1000;
  final gap = sampleRate * gapMs ~/ 1000;
  final fade = sampleRate * 5 ~/ 1000;
  final samples = Int16List(tone * 2 + gap);
  for (final start in [0, tone + gap]) {
    for (var i = 0; i < tone; i++) {
      final edge = math.min(i, tone - 1 - i);
      final envelope = edge < fade ? edge / fade : 1.0;
      samples[start + i] = (math.sin(2 * math.pi * frequency * i / sampleRate) * envelope * 0.4 * 32767).round();
    }
  }
  final data = samples.buffer.asUint8List();
  final out = ByteData(44 + data.length);
  void ascii(int at, String s) {
    for (var i = 0; i < s.length; i++) {
      out.setUint8(at + i, s.codeUnitAt(i));
    }
  }

  ascii(0, 'RIFF');
  out.setUint32(4, 36 + data.length, Endian.little);
  ascii(8, 'WAVE');
  ascii(12, 'fmt ');
  out.setUint32(16, 16, Endian.little); // PCM header size
  out.setUint16(20, 1, Endian.little); // PCM
  out.setUint16(22, 1, Endian.little); // mono
  out.setUint32(24, sampleRate, Endian.little);
  out.setUint32(28, sampleRate * 2, Endian.little); // bytes per second
  out.setUint16(32, 2, Endian.little); // block align
  out.setUint16(34, 16, Endian.little); // bits per sample
  ascii(36, 'data');
  out.setUint32(40, data.length, Endian.little);
  return out.buffer.asUint8List()..setRange(44, 44 + data.length, data);
}
