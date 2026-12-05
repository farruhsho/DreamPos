// Small helpers of the console: initials without quotes, relative times,
// export file names, and the counters' plurals (the store is the subject).
import 'package:dreampos/features/platform/platform_kit.dart';
import 'package:dreampos/features/platform/platform_widgets.dart';
import 'package:dreampos/l10n/l10n.dart';
import 'package:flutter/widgets.dart' show Locale;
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

  test('counters agree with their number; in uz / ky the store is the subject', () {
    final ru = lookupAppLocalizations(const Locale('ru'));
    expect(ru.platformMenuCountPending(1), '1 ждёт подтверждения');
    expect(ru.platformMenuCountPending(3), '3 ждут подтверждения');
    expect(ru.platformMenuCountPending(11), '11 ждут подтверждения');
    expect(ru.platformMenuCountPending(21), '21 ждёт подтверждения');
    expect(ru.platformMenuCountNeedPayment(1), '1 требует оплаты');
    expect(ru.platformMenuCountNeedPayment(2), '2 требуют оплаты');
    expect(ru.platformMenuCountNeedPayment(5), '5 требуют оплаты');
    expect(ru.platformRegistryDaysLeft(1), 'ещё 1 дн.');
    expect(ru.platformRegistryDaysOverdue(4), '4 дн. долга');

    final en = lookupAppLocalizations(const Locale('en'));
    expect(en.platformMenuCountNeedPayment(1), '1 needs payment');
    expect(en.platformMenuCountNeedPayment(2), '2 need payment');
    expect(en.platformRegistryDaysLeft(1), '1 day left');
    expect(en.platformRegistryDaysLeft(18), '18 days left');
    expect(en.platformRegistryDaysOverdue(1), '1 day overdue');
    expect(en.platformRegistryDaysOverdue(25), '25 days overdue');

    final uz = lookupAppLocalizations(const Locale('uz'));
    expect(uz.platformMenuCountNeedPayment(2), '2 ta doʻkon toʻlashi kerak');
    expect(uz.platformMenuCountPending(3), '3 ta doʻkon tasdiqlashni kutmoqda');
    expect(uz.platformSubPaidUntil, 'Toʻlov muddati');
    final ky = lookupAppLocalizations(const Locale('ky'));
    expect(ky.platformMenuCountNeedPayment(2), '2 дүкөн төлөшү керек');
    expect(ky.platformMenuCountPending(3), '3 дүкөн ырастоону күтүүдө');
  });
}
