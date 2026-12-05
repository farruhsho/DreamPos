// Screenshots of «Не заполнено» and «Печать характеристик» (ux harness):
//   SCREENSHOTS=1 flutter test test/features/products/gap_filter_screens_test.dart
//   SCREENSHOTS=1 SCREENSHOTS_LOCALE=uz flutter test test/features/products/gap_filter_screens_test.dart
// Files: build/screens/<size>_catalog_gap_*.png (…_uz.png); the test fails
// on any overflow or render error.
import 'package:dreampos/app/routes.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/features/catalog/product_widgets.dart';
import 'package:dreampos/l10n/l10n.dart';
import 'package:dreampos/modules/m04_catalog/data/products_repo.dart';
import 'package:dreampos/modules/m04_catalog/domain/product_logic.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../ux/harness.dart';

/// A phone shop's gaps on top of the demo store.
Future<void> _seedGaps(AppDatabase db) async {
  final repo = ProductsRepo(db);
  await repo.saveProduct(ProductDraft(
      name: 'iPhone 15, 128 ГБ, ОЗУ 6 ГБ, Чёрный',
      price: 12990000,
      costPrice: 0,
      warrantyMonths: 12,
      description: 'Экран: 6,1" Super Retina XDR OLED\nПроцессор: Apple A16 Bionic\nОсновная камера: 48 Мп + 12 Мп\n'
          'Аккумулятор: 3349 мА·ч\nSIM: nano-SIM + eSIM\nОС: iOS 17'));
  await repo.saveProduct(ProductDraft(name: 'Samsung Galaxy A55, 256 ГБ, ОЗУ 8 ГБ, Голубой', price: 5490000));
  await repo.saveProduct(
      ProductDraft(name: 'Redmi Note 13, 128 ГБ, ОЗУ 6 ГБ, Зелёный', price: 2190000, costPrice: 2400000));
  await repo.saveProduct(ProductDraft(name: 'Защитное стекло iPhone 15', price: 59000, costPrice: 0));
}

void main() {
  testWidgets('catalog «Не заполнено» and the spec card dialog', (tester) async {
    final h = await UxHarness.start(tester, seed: _seedGaps);
    final l = L.of(h.locale);
    final errors = <String, List<String>>{};
    Future<void> shot(String name) async {
      final e = await h.shot(name);
      if (e.isNotEmpty) errors['${h.sizeName}_$name'] = e;
    }

    Future<void> tap(Finder f) async {
      await tester.ensureVisible(f);
      await tester.pump();
      await tester.tap(f, warnIfMissed: false);
      await h.settle();
    }

    for (final size in ['desktop', 'tablet', 'phone']) {
      h.setSize(size);
      // the notification's link
      await h.go(AppRoutes.catalogMissing(ProductGap.noCost.name));
      await shot('catalog_gap_nocost');
      expect(find.byType(ProductRow), findsWidgets);

      // the menu with the counts
      await tap(find.byKey(const ValueKey('products-gap-filter')));
      await shot('catalog_gap_menu');
      await tap(find.byKey(const ValueKey('products-gap-belowCost')));
      await shot('catalog_gap_below_cost');

      // the spec card dialog from the product card
      await tap(find.byType(ProductRow).first);
      await tap(find.byKey(const ValueKey('product-spec-card')));
      await shot('catalog_spec_card_dialog');
      await tap(find.text(l.commonCancel).last);
      if (size == 'phone') {
        await tap(find.byType(BackButton).first);
      }

      // the owner's notices (the «Каталог» kind)
      await h.go(AppRoutes.notifications);
      await tap(find.textContaining('${l.notifKindCatalog} ('));
      await shot('catalog_gap_notifications');
      // leave the gap link, so the next size opens it afresh
      await h.go(AppRoutes.dashboard);
    }
    await h.finish();
    expect(errors, isEmpty, reason: errors.entries.map((e) => '${e.key}: ${e.value.first}').join('\n'));
  }, skip: !screenshotsEnabled, timeout: const Timeout(Duration(minutes: 10)));
}
