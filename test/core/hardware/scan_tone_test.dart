// The double low tone of a refused scan (PICKER_SPEC §7.5 п. 4) as played on
// Windows: a valid 16-bit mono PCM WAV image with two tones and a silence.
import 'dart:typed_data';

import 'package:dreampos/core/hardware/scan_tone.dart';
import 'package:flutter_test/flutter_test.dart';

String _ascii(Uint8List b, int at, int n) => String.fromCharCodes(b.sublist(at, at + n));

void main() {
  test('a WAV header that PlaySound accepts', () {
    final wav = refusalToneWav();
    final d = ByteData.sublistView(wav);
    expect(_ascii(wav, 0, 4), 'RIFF');
    expect(d.getUint32(4, Endian.little), wav.length - 8);
    expect(_ascii(wav, 8, 8), 'WAVEfmt ');
    expect(d.getUint16(20, Endian.little), 1, reason: 'PCM');
    expect(d.getUint16(22, Endian.little), 1, reason: 'mono');
    expect(d.getUint32(24, Endian.little), 22050);
    expect(d.getUint16(34, Endian.little), 16);
    expect(_ascii(wav, 36, 4), 'data');
    expect(d.getUint32(40, Endian.little), wav.length - 44);
    expect(identical(refusalToneWav(), wav), isTrue, reason: 'built once (PlaySound keeps reading it)');
  });

  test('two tones of 140 ms, 90 ms of silence between, no clicks at the edges', () {
    final wav = toneWav(sampleRate: 1000, frequency: 50);
    final pcm = Int16List.sublistView(wav, 44);
    expect(pcm.length, 140 + 90 + 140);
    int peak(int from, int to) => pcm.sublist(from, to).map((v) => v.abs()).reduce((a, b) => a > b ? a : b);
    expect(peak(0, 140), greaterThan(10000));
    expect(peak(140, 230), 0, reason: 'the gap is silent');
    expect(peak(230, 370), greaterThan(10000));
    expect(pcm.first, 0);
    expect(pcm[139].abs(), lessThan(3000), reason: 'faded out');
    expect(peak(0, 370), lessThan(32767 * 0.45), reason: 'not too loud');
  });
}
