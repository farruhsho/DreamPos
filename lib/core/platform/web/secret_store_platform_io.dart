// DPAPI secret store of the native build (moved unchanged from
// secret_store.dart so the web build never compiles dart:ffi).
import 'dart:convert';
import 'dart:ffi';
import 'dart:io' show Platform;
import 'dart:typed_data';

import '../secret_store.dart';

/// DPAPI on Windows, plain elsewhere ([SecretStore.platform]).
SecretStore createPlatformSecretStore() {
  if (Platform.isWindows) {
    try {
      return WindowsDpapiSecretStore();
    } catch (_) {
      // crypt32 not loadable (very unusual): keep the old behaviour.
    }
  }
  return const PlainSecretStore();
}

// ----------------------------------------------------------------- DPAPI

/// `DATA_BLOB { DWORD cbData; BYTE *pbData; }`.
final class _DataBlob extends Struct {
  @Uint32()
  external int cbData;

  external Pointer<Uint8> pbData;
}

typedef _CryptProtectNative = Int32 Function(Pointer<_DataBlob> dataIn, Pointer<Uint16> description,
    Pointer<_DataBlob> entropy, Pointer<Void> reserved, Pointer<Void> prompt, Uint32 flags, Pointer<_DataBlob> dataOut);
typedef _CryptProtectDart = int Function(Pointer<_DataBlob> dataIn, Pointer<Uint16> description,
    Pointer<_DataBlob> entropy, Pointer<Void> reserved, Pointer<Void> prompt, int flags, Pointer<_DataBlob> dataOut);
typedef _CryptUnprotectNative = Int32 Function(Pointer<_DataBlob> dataIn, Pointer<Pointer<Uint16>> description,
    Pointer<_DataBlob> entropy, Pointer<Void> reserved, Pointer<Void> prompt, Uint32 flags, Pointer<_DataBlob> dataOut);
typedef _CryptUnprotectDart = int Function(Pointer<_DataBlob> dataIn, Pointer<Pointer<Uint16>> description,
    Pointer<_DataBlob> entropy, Pointer<Void> reserved, Pointer<Void> prompt, int flags, Pointer<_DataBlob> dataOut);
typedef _LocalAllocNative = Pointer<Void> Function(Uint32 flags, IntPtr bytes);
typedef _LocalAllocDart = Pointer<Void> Function(int flags, int bytes);
typedef _LocalFreeNative = Pointer<Void> Function(Pointer<Void> mem);
typedef _LocalFreeDart = Pointer<Void> Function(Pointer<Void> mem);

/// Windows DPAPI through dart:ffi (crypt32 + kernel32; memory with
/// LocalAlloc / LocalFree, no package:ffi).
class WindowsDpapiSecretStore extends SecretStore {
  WindowsDpapiSecretStore() {
    final crypt32 = DynamicLibrary.open('crypt32.dll');
    final kernel32 = DynamicLibrary.open('kernel32.dll');
    _protect = crypt32.lookupFunction<_CryptProtectNative, _CryptProtectDart>('CryptProtectData');
    _unprotect = crypt32.lookupFunction<_CryptUnprotectNative, _CryptUnprotectDart>('CryptUnprotectData');
    _alloc = kernel32.lookupFunction<_LocalAllocNative, _LocalAllocDart>('LocalAlloc');
    _free = kernel32.lookupFunction<_LocalFreeNative, _LocalFreeDart>('LocalFree');
  }

  late final _CryptProtectDart _protect;
  late final _CryptUnprotectDart _unprotect;
  late final _LocalAllocDart _alloc;
  late final _LocalFreeDart _free;

  static const _lptr = 0x0040; // LMEM_ZEROINIT | LMEM_FIXED
  static const _uiForbidden = 0x1; // CRYPTPROTECT_UI_FORBIDDEN

  /// Extra entropy: a value protected by another program of the same user
  /// is not accepted as ours.
  static final _entropy = utf8.encode('DreamPOS.refresh_token.v1');

  @override
  bool get protects => true;

  Pointer<T> _allocate<T extends NativeType>(int bytes) {
    final p = _alloc(_lptr, bytes);
    if (p.address == 0) throw StateError('LocalAlloc');
    return p.cast<T>();
  }

  Pointer<_DataBlob> _blob(List<int> bytes) {
    final blob = _allocate<_DataBlob>(sizeOf<_DataBlob>());
    final data = _allocate<Uint8>(bytes.isEmpty ? 1 : bytes.length);
    data.asTypedList(bytes.isEmpty ? 1 : bytes.length).setAll(0, bytes);
    blob.ref
      ..cbData = bytes.length
      ..pbData = data;
    return blob;
  }

  void _freeBlob(Pointer<_DataBlob> blob) {
    if (blob.ref.pbData.address != 0) _free(blob.ref.pbData.cast());
    _free(blob.cast());
  }

  /// Runs CryptProtectData / CryptUnprotectData over [input]; null on failure.
  Uint8List? _run(List<int> input, {required bool protect}) {
    final inBlob = _blob(input);
    final entropy = _blob(_entropy);
    final out = _allocate<_DataBlob>(sizeOf<_DataBlob>());
    try {
      final ok = protect
          ? _protect(inBlob, nullptr, entropy, nullptr, nullptr, _uiForbidden, out)
          : _unprotect(inBlob, nullptr, entropy, nullptr, nullptr, _uiForbidden, out);
      if (ok == 0 || out.ref.pbData.address == 0) return null;
      // Copy out before freeing the system buffer.
      return Uint8List.fromList(out.ref.pbData.asTypedList(out.ref.cbData));
    } finally {
      // The output buffer was allocated by DPAPI with LocalAlloc.
      if (out.ref.pbData.address != 0) _free(out.ref.pbData.cast());
      _free(out.cast());
      _freeBlob(entropy);
      _freeBlob(inBlob);
    }
  }

  @override
  String protect(String plain) {
    final blob = _run(utf8.encode(plain), protect: true);
    if (blob == null) throw StateError('CryptProtectData failed');
    return '${SecretStore.prefix}${base64.encode(blob)}';
  }

  @override
  String? unprotect(String value) {
    if (!SecretStore.isProtected(value)) return value;
    final List<int> raw;
    try {
      raw = base64.decode(value.substring(SecretStore.prefix.length));
    } on FormatException {
      return null;
    }
    final plain = _run(raw, protect: false);
    if (plain == null) return null;
    try {
      return utf8.decode(plain);
    } on FormatException {
      return null;
    }
  }
}
