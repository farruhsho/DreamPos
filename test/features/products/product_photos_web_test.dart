// Web build: product photos are bytes in the browser store (IndexedDB),
// not files; the index and images work the same way.
import 'dart:typed_data';

import 'package:dreampos/modules/m04_catalog/application/product_photo_store.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemoryPhotos implements PhotoBlobStore {
  final data = <String, Uint8List>{};

  @override
  Future<Map<String, Uint8List>> scan() async => Map.of(data);

  @override
  Future<Set<String>> keys() async => data.keys.toSet();

  @override
  Future<Uint8List?> get(String productId) async => data[productId];

  @override
  Future<void> put(String productId, Uint8List bytes) async => data[productId] = bytes;

  @override
  Future<bool> delete(String productId) async => data.remove(productId) != null;
}

void main() {
  test('save, show, reload and remove through the browser store', () async {
    final store = _MemoryPhotos()..data['old'] = Uint8List.fromList([9]);
    final c = ProviderContainer(overrides: [productPhotoBlobStoreProvider.overrideWithValue(store)]);
    addTearDown(c.dispose);
    c.read(productPhotosProvider);
    await c.read(productPhotosProvider.notifier).reload();
    expect(c.read(productPhotosProvider).photoOf('old'), isA<ProductPhotoBytesImage>());
    expect(c.read(productPhotosProvider).imageOf('old'), isNull, reason: 'no file');

    final n = c.read(productPhotosProvider.notifier);
    await n.setPrepared('p1', PreparedPhoto(Uint8List.fromList([1, 2, 3]), 'png', 1, 1));
    expect(store.data['p1'], [1, 2, 3]);
    final first = c.read(productPhotosProvider).photoOf('p1')! as ProductPhotoBytesImage;
    await n.setPrepared('p1', PreparedPhoto(Uint8List.fromList([4]), 'png', 1, 1));
    final second = c.read(productPhotosProvider).photoOf('p1')! as ProductPhotoBytesImage;
    expect(second, isNot(first), reason: 'a replaced photo is a new image cache key');
    expect(second.bytes, [4]);

    await n.removePhoto('p1');
    expect(store.data.containsKey('p1'), isFalse);
    expect(c.read(productPhotosProvider).photoOf('p1'), isNull);
    expect(() => n.setPrepared('../x', PreparedPhoto(Uint8List(1), 'png', 1, 1)), throwsArgumentError);
  });
}
