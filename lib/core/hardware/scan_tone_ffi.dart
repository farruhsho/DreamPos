import 'dart:ffi';
import 'dart:io' show Platform;
import 'dart:typed_data';

typedef _PlaySoundC = Int32 Function(Pointer<Void> sound, IntPtr module, Uint32 flags);
typedef _PlaySoundDart = int Function(Pointer<Void> sound, int module, int flags);
typedef _LocalAllocC = Pointer<Void> Function(Uint32 flags, IntPtr bytes);
typedef _LocalAllocDart = Pointer<Void> Function(int flags, int bytes);

const _sndAsync = 0x0001;
const _sndNoDefault = 0x0002;
const _sndMemory = 0x0004;
const _lmemFixed = 0x0000;

_PlaySoundDart? _playSound;
_LocalAllocDart? _localAlloc;
bool _unavailable = false;

/// Native copies of the WAV images played so far. PlaySound reads an
/// asynchronous sound from this memory while it plays, so a copy is made
/// once per image and never freed.
final _copies = Expando<Pointer<Uint8>>();

/// Plays [wav] (a whole WAV image) through winmm's PlaySound, without
/// waiting. False off Windows or when the call failed.
bool playWav(Uint8List wav) {
  if (!Platform.isWindows || _unavailable) return false;
  try {
    final play = _playSound ??=
        DynamicLibrary.open('winmm.dll').lookupFunction<_PlaySoundC, _PlaySoundDart>('PlaySoundW');
    final copy = _copies[wav] ??= _copy(wav);
    return play(copy.cast(), 0, _sndAsync | _sndNoDefault | _sndMemory) != 0;
  } catch (_) {
    _unavailable = true;
    return false;
  }
}

Pointer<Uint8> _copy(Uint8List bytes) {
  final alloc = _localAlloc ??=
      DynamicLibrary.open('kernel32.dll').lookupFunction<_LocalAllocC, _LocalAllocDart>('LocalAlloc');
  final p = alloc(_lmemFixed, bytes.length).cast<Uint8>();
  if (p == nullptr) throw StateError('LocalAlloc failed');
  p.asTypedList(bytes.length).setAll(0, bytes);
  return p;
}
