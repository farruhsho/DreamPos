// Free disk space for P1 of the v7 -> v8 migration (DB §4.3: free space at
// least 2.5 x the database file and its `-wal`). Windows: GetDiskFreeSpaceExW
// through dart:ffi (no new dependency, as the DPAPI store). Elsewhere the
// space is unknown (null) and the check is skipped.
import 'dart:ffi';
import 'dart:io';

typedef _FreeNative = Int32 Function(Pointer<Uint16> dir, Pointer<Uint64> avail, Pointer<Uint64> total,
    Pointer<Uint64> free);
typedef _FreeDart = int Function(Pointer<Uint16> dir, Pointer<Uint64> avail, Pointer<Uint64> total,
    Pointer<Uint64> free);
typedef _AllocNative = Pointer<Void> Function(Uint32 flags, IntPtr bytes);
typedef _AllocDart = Pointer<Void> Function(int flags, int bytes);
typedef _FreeMemNative = Pointer<Void> Function(Pointer<Void> mem);
typedef _FreeMemDart = Pointer<Void> Function(Pointer<Void> mem);

/// Bytes available to this user on the volume of [dir]; null when unknown.
int? freeDiskSpace(String dir) {
  if (!Platform.isWindows) return null;
  try {
    final kernel32 = DynamicLibrary.open('kernel32.dll');
    final getFree = kernel32.lookupFunction<_FreeNative, _FreeDart>('GetDiskFreeSpaceExW');
    final alloc = kernel32.lookupFunction<_AllocNative, _AllocDart>('LocalAlloc');
    final release = kernel32.lookupFunction<_FreeMemNative, _FreeMemDart>('LocalFree');
    final units = dir.codeUnits;
    final mem = alloc(0x40 /* LPTR: zeroed */, (units.length + 1) * 2 + 24);
    if (mem == nullptr) return null;
    try {
      final path = mem.cast<Uint16>();
      for (var i = 0; i < units.length; i++) {
        path[i] = units[i];
      }
      path[units.length] = 0;
      final avail = Pointer<Uint64>.fromAddress(mem.address + (units.length + 1) * 2 + (8 - ((units.length + 1) * 2) % 8) % 8);
      final ok = getFree(path, avail, nullptr, nullptr);
      return ok == 0 ? null : avail.value;
    } finally {
      release(mem);
    }
  } catch (_) {
    return null;
  }
}
