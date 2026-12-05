// Small helpers of the console: initials without quotes, relative times,
// export file names.
import 'package:dreampos/features/platform/platform_kit.dart';
import 'package:dreampos/features/platform/platform_widgets.dart';
import 'package:dreampos/l10n/l10n.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('initials skip quotes and dashes', () {
    expect(platformInitials('Магазин «Нур»'), 'МН');
    expect(platformInitials('Бутик «Ипак йули»'), 'БИ');
    expect(platformInitials('“Korzinka” Mini'), 'KM');
    expect(platformInitials('owner@dreamdev.test'), 'OW');
    expect(platformInitials('«»'), '?');
  });

  test('relative times', () {
    final l = L.current;
    final now = DateTime(2026, 12, 5, 14, 30);
    expect(platformAgo(l, null, now: now), '—');
    expect(platformAgo(l, now.subtract(const Duration(seconds: 20)), now: now), 'только что');
    expect(platformAgo(l, now.subtract(const Duration(minutes: 5)), now: now), '5 мин назад');
    expect(platformAgo(l, now.subtract(const Duration(hours: 3)), now: now), '3 ч назад');
    expect(platformAgo(l, now.subtract(const Duration(days: 2)), now: now), '2 дн. назад');
    expect(platformAgo(l, DateTime(2026, 11, 1, 12), now: now), '01.11.2026');
  });

  test('export file name', () {
    expect(platformExportName('stores', DateTime(2026, 12, 5, 9, 7)), 'dreampos_stores_20261205_0907.csv');
  });
}
