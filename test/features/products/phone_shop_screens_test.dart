// Screenshots of «Магазин телефонов» and «Добавить вариант» (ux harness):
//   SCREENSHOTS=1 flutter test test/features/products/phone_shop_screens_test.dart
//   SCREENSHOTS=1 SCREENSHOTS_LOCALE=uz flutter test test/features/products/phone_shop_screens_test.dart
// Files: build/screens/<size>_phone_shop_*.png (…_uz.png): the catalog rows
// with «⋯», the row menu, the variant editor, the product card menu, the
// phone's product lookup with «Характеристики» and its dialog (phone size),
// and the console's «Подписка» card with the «Магазин телефонов» switch;
// «Привести телефоны к формату» (the «Ещё» item, the «было → станет»
// preview, the renamed list) and the catalog's camera search (the button,
// the card of a scanned phone, «Товара нет в каталоге»).
// The test fails on any overflow or render error.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:dreampos/app/app.dart';
import 'package:dreampos/app/app_hooks.dart';
import 'package:dreampos/app/router.dart';
import 'package:dreampos/app/routes.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/hardware/camera/camera_scan.dart';
import 'package:dreampos/core/platform/platform_providers.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/features/catalog/phone_names_dialog.dart';
import 'package:dreampos/features/catalog/product_detail.dart';
import 'package:dreampos/features/catalog/product_widgets.dart';
import 'package:dreampos/l10n/l10n.dart';
import 'package:dreampos/modules/m04_catalog/data/products_repo.dart';
import 'package:dreampos/modules/m04_catalog/domain/product_logic.dart' show ProductQuery;
import 'package:dreampos/modules/m22_data/application/subscription_providers.dart' show phoneShopProvider;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../design/support/load_dd_fonts.dart';
import '../../helpers.dart';
import '../../support/platform_fixture.dart';
import '../../ux/harness.dart';

/// A phone shop's models on top of the demo store.
Future<void> _seedPhones(AppDatabase db) async {
  final repo = ProductsRepo(db);
  await repo.saveProduct(ProductDraft(
      name: 'iPhone 15, 128 ГБ, ОЗУ 6 ГБ, Чёрный',
      price: 12990000,
      costPrice: 11000000,
      barcode: '4006381333931',
      warrantyMonths: 12,
      description: 'Экран: 6,1" Super Retina XDR OLED\nПроцессор: Apple A16 Bionic'));
  await repo.saveProduct(ProductDraft(name: 'Samsung Galaxy A55, 256 ГБ, ОЗУ 8 ГБ, Голубой', price: 5490000));
}

/// Phones typed by hand before the chips (the owner's «Poco C85 5G 8/256
/// black»), two of them doubtful.
Future<void> _seedHandTyped(AppDatabase db) async {
  await _seedPhones(db);
  final repo = ProductsRepo(db);
  for (final n in [
    'Poco C85 5G 8/256 black',
    'iPhone 13 128gb blue',
    'Redmi Note 13 Pro 8+256 Midnight Black',
    'Tecno Spark 20 8/256 qora',
    'Samsung A05 64 black',
    'Poco X6 8/256 Aurora',
  ]) {
    await repo.saveProduct(ProductDraft(name: n, price: 2500000));
  }
}

/// A camera that "sees" [code].
class _Scanner extends CameraScanner {
  String? code;
  @override
  Future<String?> scanOne(BuildContext context, {String? title}) async => code;
  @override
  Future<void> scanMany(BuildContext context, {required ScanHandler onCode, String? title}) async {}
}

void main() {
  setUp(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  testWidgets('till: «Привести телефоны к формату», the camera search of the catalog', (tester) async {
    final scanner = _Scanner();
    final h = await UxHarness.start(tester, seed: _seedHandTyped, overrides: [
      ...appHookOverrides,
      phoneShopProvider.overrideWithValue(true),
      cameraScanSupportProvider.overrideWithValue(true),
      cameraScannerProvider.overrideWithValue(scanner),
    ]);
    final l = L.of(h.locale);
    final errors = <String, List<String>>{};
    Future<void> shot(String name) async {
      final e = await h.shot(name);
      if (e.isNotEmpty) errors['${h.sizeName}_$name'] = e;
    }

    Future<void> tap(Finder f, [int rounds = 6]) async {
      await tester.ensureVisible(f.first);
      await tester.pump();
      await tester.tap(f.first, warnIfMissed: false);
      await h.settle(rounds);
    }

    for (final size in ['desktop', 'tablet', 'phone']) {
      h.setSize(size);
      await h.go(AppRoutes.catalogProducts);
      await shot('catalog_camera_search');

      // «Ещё» → «Привести телефоны к формату» → the preview
      await tap(find.byKey(const ValueKey('products-more')));
      await shot('phone_names_menu');
      await tap(find.byKey(const ValueKey('products-phone-names')), 12);
      await shot('phone_names_preview');
      if (size != 'phone') {
        await tap(find.descendant(of: find.byType(PhoneNamesPreview), matching: find.text(l.commonCancel)));
      } else {
        // the doubtful group at the bottom of the page, then «Применить»
        await tester.ensureVisible(find.byKey(const ValueKey('phone-names-all-unsure')));
        await h.settle(2);
        await shot('phone_names_preview_unsure');
        await tap(find.byKey(const ValueKey('phone-names-apply')), 12);
        await shot('phone_names_done');
      }

      // the camera: a phone's card, an unknown code
      scanner.code = '4006381333931';
      await tap(find.byKey(const ValueKey('camera-scan')), 10);
      await shot('catalog_scan_card');
      if (size == 'phone') await tap(find.byType(BackButton).first);
      scanner.code = '4600000000017';
      await tap(find.byKey(const ValueKey('camera-scan')), 8);
      await shot('catalog_scan_not_found');
      await tap(find.text(l.commonClose).last);
      await h.go(AppRoutes.dashboard);
    }
    await h.finish();
    expect(errors, isEmpty, reason: errors.entries.map((e) => '${e.key}: ${e.value.first}').join('\n'));
  }, skip: !screenshotsEnabled, timeout: const Timeout(Duration(minutes: 10)));

  testWidgets('till: row «⋯», «Добавить вариант», the card menu, «Характеристики» on the phone', (tester) async {
    final h = await UxHarness.start(tester,
        seed: _seedPhones, overrides: [...appHookOverrides, phoneShopProvider.overrideWithValue(true)]);
    final l = L.of(h.locale);
    final errors = <String, List<String>>{};
    Future<void> shot(String name) async {
      final e = await h.shot(name);
      if (e.isNotEmpty) errors['${h.sizeName}_$name'] = e;
    }

    Future<void> tap(Finder f, [int rounds = 6]) async {
      await tester.ensureVisible(f.first);
      await tester.pump();
      await tester.tap(f.first, warnIfMissed: false);
      await h.settle(rounds);
    }

    final phone = (await tester.runAsync(
        () => ProductsRepo(h.db).listProducts(const ProductQuery(search: 'iPhone 15', limit: 0))))!.single;

    for (final size in ['desktop', 'tablet', 'phone']) {
      h.setSize(size);
      await h.go(AppRoutes.catalogProducts);
      await tester.enterText(find.byType(TextField).first, 'ГБ');
      await h.settle(8);
      await shot('phone_shop_catalog');

      // the row's «⋯» and «Добавить вариант» (a narrow list pane beside an
      // open card has no row «⋯»: the card has the same menu)
      final rowMenu = find.byKey(ValueKey('product-row-menu-${phone.id}'));
      if (rowMenu.evaluate().isEmpty) {
        expect(size, 'tablet');
        await tap(find.textContaining('iPhone 15'));
        await tap(find.descendant(of: find.byType(ProductDetailView), matching: find.byTooltip(l.commonMore)));
        await tap(find.byKey(const ValueKey('product-add-variant')), 12);
      } else {
        await tap(rowMenu);
        await shot('phone_shop_row_menu');
        await tap(find.byKey(ValueKey('product-row-variant-${phone.id}')), 12);
      }
      await shot('phone_shop_variant_editor');
      await tap(find.byKey(const ValueKey('phone-storage-256')));
      await shot('phone_shop_variant_256');
      if (size == 'phone') {
        await tap(find.byTooltip(l.commonClose));
      } else {
        await tap(find.text(l.commonCancel).last);
      }
      // «Закрыть без сохранения?» after a change
      if (find.byType(AlertDialog).evaluate().isNotEmpty) {
        await tap(find.descendant(of: find.byType(AlertDialog), matching: find.byType(FilledButton)));
      }

      // the product card's «⋯» with «Добавить вариант»
      await tap(find.byType(ProductRow).first);
      await tap(find.descendant(of: find.byType(ProductDetailView), matching: find.byTooltip(l.commonMore)));
      await shot('phone_shop_card_menu');
      await tester.tapAt(const Offset(2, 2));
      await h.settle();
      if (size == 'phone') await tap(find.byType(BackButton).first);

      if (size == 'phone') {
        // the phone's «Поиск товара»: «Ценник» and «Характеристики»
        await h.go(AppRoutes.stockBalances);
        await tap(find.byKey(const ValueKey('hub-lookup')), 8);
        await tester.enterText(find.byType(TextField).first, 'iPhone 15');
        await h.settle(10);
        await tap(find.textContaining('iPhone 15').last, 8);
        await shot('phone_shop_lookup');
        await tap(find.byKey(const ValueKey('lookup-spec-card')), 8);
        await shot('phone_shop_lookup_spec_card');
        await tap(find.text(l.commonCancel).last);
        await tap(find.byType(BackButton).first);
      }
      await h.go(AppRoutes.dashboard);
    }
    await h.finish();
    expect(errors, isEmpty, reason: errors.entries.map((e) => '${e.key}: ${e.value.first}').join('\n'));
  }, skip: !screenshotsEnabled, timeout: const Timeout(Duration(minutes: 10)));

  testWidgets('console: «Магазин телефонов» in the store\'s «Подписка»', (tester) async {
    await tester.runAsync(loadUxFonts);
    await tester.runAsync(loadDdFonts);
    final lang = screenshotsLocale;
    SharedPreferences.setMockInitialValues({'ui_locale': lang});
    L.reset();
    final w = (await tester.runAsync(seedPlatform))!;
    final id = w.marketId!;
    await tester.runAsync(() async {
      final api = platformTestApi(w.emu);
      await api.signIn(email: platformOwnerEmail, password: platformPassword);
      await api.changeSubscription(id,
          action: 'create',
          summary: 'Пилот',
          change: (_) => const StoreSubscription(tariff: Tariff.pilot, features: {SubFeature.phoneShop: true}),
          createOnly: true);
    });
    final f = (await tester.runAsync(() async {
      final f = await Fixture.create();
      await f.db.setSetting('setup_done', '1');
      return f;
    }))!;
    final c = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(f.db),
      uiLocaleProvider.overrideWith(() => UiLocaleNotifier(lang)),
      ...platformOverrides(w.emu),
    ]);
    final key = GlobalKey();
    final dir = Directory(Platform.environment['SCREENSHOTS_DIR'] ?? 'build/screens')..createSync(recursive: true);
    final errors = <String>[];
    var sizeName = 'desktop';
    void setSize(String name) {
      sizeName = name;
      tester.view.physicalSize = uxSizes[name]!;
      tester.view.devicePixelRatio = 1;
    }

    Future<void> settle([int n = 10]) async {
      for (var i = 0; i < n; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> tapKey(String k, [int n = 10]) async {
      final f = find.byKey(ValueKey(k));
      if (f.first.hitTestable().evaluate().isEmpty) {
        await tester.ensureVisible(f.first);
        await settle(2);
      }
      await tester.tap(f.first);
      await settle(n);
    }

    Future<void> shot(String name) async {
      final file = '${dir.path}/${sizeName}_$name${lang == 'ru' ? '' : '_$lang'}.png';
      await tester.runAsync(() async {
        final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final img = await boundary.toImage(pixelRatio: 1);
        final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
        File(file).writeAsBytesSync(bytes!.buffer.asUint8List());
      });
      Object? e;
      while ((e = tester.takeException()) != null) {
        errors.add('$file: $e');
      }
    }

    setSize('desktop');
    await tester.pumpWidget(RepaintBoundary(
      key: key,
      child: UncontrolledProviderScope(container: c, child: const DreamPosApp()),
    ));
    await settle();
    c.read(routerProvider).go('/platform');
    await settle();
    await tester.enterText(find.byKey(const ValueKey('sync-email')), platformOwnerEmail);
    await tester.enterText(find.byKey(const ValueKey('sync-password')), platformPassword);
    await tapKey('sync-sign-in', 14);
    for (final size in ['desktop', 'tablet', 'phone']) {
      setSize(size);
      await settle(4);
      await tapKey('platform-tab-stores');
      await tapKey('platform-store-$id', 14);
      await tester.ensureVisible(find.byKey(const ValueKey('platform-sub-phone-shop')));
      await settle(4);
      await shot('phone_shop_console');
      // back to the list for the next size
      final back = find.byType(BackButton);
      if (back.evaluate().isNotEmpty) {
        await tester.tap(back.first);
        await settle(6);
      }
    }
    await tester.pumpWidget(const SizedBox());
    c.dispose();
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(f.db.close);
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    L.reset();
    expect(errors, isEmpty, reason: errors.join('\n'));
  }, skip: !screenshotsEnabled, timeout: const Timeout(Duration(minutes: 10)));
}
