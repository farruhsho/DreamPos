// CANON §22 #11: parked receipts moved from shared_preferences to
// `parked_carts.json` next to the DB. The first load moves an existing
// prefs list into the file and removes the prefs key.
import 'dart:io';

import 'package:dreampos/modules/m08_pos/application/parked_carts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

const _legacy = '[{"id":"1","createdAt":"2026-11-20T10:00:00.000","note":"Иван","cashierName":"Кассир",'
    '"cart":{"lines":[{"key":"a","productId":"a","name":"Товар a","unit":"pcs","basePrice":1000,"unitPrice":1000,"qty":2}]}}]';

void main() {
  late Directory dir;
  late File file;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('dp_parked_file');
    file = File(p.join(dir.path, 'parked_carts.json'));
  });
  tearDown(() => dir.deleteSync(recursive: true));

  ProviderContainer till({Future<String?> Function()? path}) {
    final c = ProviderContainer(
        overrides: [parkedCartsFileProvider.overrideWithValue(path ?? () async => file.path)]);
    addTearDown(c.dispose);
    return c;
  }

  test('prefs list is migrated to the file once, then the prefs key is removed', () async {
    SharedPreferences.setMockInitialValues({ParkedCartsController.prefsKey: _legacy});
    final list = await till().read(parkedCartsProvider.future);
    expect(list.single.note, 'Иван');
    expect(list.single.cart.lines.single.qty, 2);
    expect(file.existsSync(), isTrue);
    expect(decodeParked(file.readAsStringSync()).single.id, '1');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey(ParkedCartsController.prefsKey), isFalse);

    // the next start reads the file
    final again = await till().read(parkedCartsProvider.future);
    expect(again.single.note, 'Иван');
  });

  test('an existing file wins over a stale prefs value', () async {
    file.writeAsStringSync('[]');
    SharedPreferences.setMockInitialValues({ParkedCartsController.prefsKey: _legacy});
    expect(await till().read(parkedCartsProvider.future), isEmpty);
  });

  test('nothing anywhere: empty list, no file written', () async {
    SharedPreferences.setMockInitialValues({});
    expect(await till().read(parkedCartsProvider.future), isEmpty);
    expect(file.existsSync(), isFalse);
  });

  test('writes are atomic (no temporary file left) and in order', () async {
    SharedPreferences.setMockInitialValues({ParkedCartsController.prefsKey: _legacy});
    final c = till();
    final n = c.read(parkedCartsProvider.notifier);
    final list = await c.read(parkedCartsProvider.future);
    await Future.wait([n.take(list.single.id), n.remove('nope')]);
    expect(decodeParked(file.readAsStringSync()), isEmpty);
    expect(File('${file.path}.tmp').existsSync(), isFalse);
  });

  test('no file location: kept in memory, no crash', () async {
    SharedPreferences.setMockInitialValues({});
    final c = till(path: () async => throw const FileSystemException('no app dir'));
    expect(await c.read(parkedCartsProvider.future), isEmpty);
  });

  // Audit 2026-12-13: a failed write left the list on screen as if saved.
  test('a write that fails puts the list on screen back and tells the caller', () async {
    SharedPreferences.setMockInitialValues({});
    // the «file» is a folder: every write fails
    final blocked = Directory(p.join(dir.path, 'blocked'))..createSync();
    final c = till(path: () async => blocked.path);
    expect(await c.read(parkedCartsProvider.future), isEmpty);
    final n = c.read(parkedCartsProvider.notifier);
    final cart = decodeParked(_legacy).single.cart;
    await expectLater(n.park(cart, note: 'x'), throwsA(anything));
    expect(c.read(parkedCartsProvider).value, isEmpty, reason: 'not shown as parked when it is not');
  });

  test('a receipt taken out whose re-park fails too stays on screen (memory only)', () async {
    SharedPreferences.setMockInitialValues({});
    final blocked = Directory(p.join(dir.path, 'blocked2'))..createSync();
    final c = till(path: () async => blocked.path);
    expect(await c.read(parkedCartsProvider.future), isEmpty);
    final n = c.read(parkedCartsProvider.notifier);
    final taken = decodeParked(_legacy).single;
    await n.keepShown(taken);
    expect(c.read(parkedCartsProvider).value!.single.id, taken.id);
    await n.keepShown(taken);
    expect(c.read(parkedCartsProvider).value, hasLength(1), reason: 'once');
  });
}
