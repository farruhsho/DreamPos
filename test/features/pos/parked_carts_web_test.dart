// Web build: parked receipts have no file next to the database; they stay in
// shared_preferences (localStorage of the site) and survive a reload.
import 'package:dreampos/modules/m08_pos/application/parked_carts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _one = '[{"id":"1","createdAt":"2026-11-20T10:00:00.000","note":"Иван","cashierName":"Кассир",'
    '"cart":{"lines":[{"key":"a","productId":"a","name":"Товар a","unit":"pcs","basePrice":1000,"unitPrice":1000,"qty":2}]}}]';

void main() {
  ProviderContainer browser() {
    final c = ProviderContainer(overrides: [
      parkedCartsInPrefsProvider.overrideWithValue(true),
      parkedCartsFileProvider.overrideWithValue(() async => throw StateError('no files in a browser')),
    ]);
    addTearDown(c.dispose);
    return c;
  }

  test('the list is read from and written to shared_preferences', () async {
    SharedPreferences.setMockInitialValues({ParkedCartsController.prefsKey: _one});
    final c = browser();
    final list = await c.read(parkedCartsProvider.future);
    expect(list.single.note, 'Иван');
    // the key stays: it is the storage now, not a legacy copy
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(ParkedCartsController.prefsKey), isNotNull);

    final taken = await c.read(parkedCartsProvider.notifier).take('1');
    expect(taken?.note, 'Иван');
    expect(prefs.containsKey(ParkedCartsController.prefsKey), isFalse);
    expect(await browser().read(parkedCartsProvider.future), isEmpty);
  });
}
