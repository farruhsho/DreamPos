import 'dart:typed_data';

/// localStorage of the browser build; native builds have none.
abstract final class LocalKv {
  static String? get(String key) => null;
  static bool set(String key, String value) => false;
  static void remove(String key) {}
}

/// IndexedDB file store of the browser build; native builds have none.
class BlobStore {
  BlobStore(this.store);

  /// Object store name (one of [stores]).
  final String store;

  static const photos = 'photos';
  static const invoices = 'invoices';
  static const restore = 'restore';
  static const backups = 'backups';
  static const stores = [photos, invoices, restore, backups];

  Never _unsupported() => throw UnsupportedError('BlobStore is only available in the browser build');

  Future<Uint8List?> get(String key) async => _unsupported();
  Future<void> put(String key, Uint8List bytes) async => _unsupported();
  Future<void> delete(String key) async => _unsupported();
  Future<List<String>> keys() async => _unsupported();
}
