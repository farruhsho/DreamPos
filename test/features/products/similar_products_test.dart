// «Похожий товар» and the phone specs in the product editor (owner,
// 2026-12-05): a new product that looks like an existing one is shown with
// «Это он» (no duplicate; an archived one is restored, a barcode is linked),
// saving a near-duplicate asks first, and a phone's memory / RAM / colour are
// picked from chips and written into the name, so another colour or memory
// is another product. The import preview flags «Похож на «…»».
import 'package:drift/drift.dart' show Value;
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/core/widgets/widgets.dart' show MoneyField;
import 'package:dreampos/features/catalog/import_export.dart';
import 'package:dreampos/features/catalog/product_editor.dart';
import 'package:dreampos/l10n/l10n.dart' show L;
import 'package:dreampos/modules/m03_access/domain/auth_service.dart';
import 'package:dreampos/modules/m22_data/application/subscription_providers.dart' show phoneShopProvider;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers.dart';

class _TestSession extends SessionNotifier {
  _TestSession(this.user);
  final User user;
  @override
  Session? build() => Session(user);
}

Future<void> _settle(WidgetTester t, [int n = 30]) async {
  for (var i = 0; i < n; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await t.pump(const Duration(milliseconds: 20));
  }
}

void main() {
  late AppDatabase db;
  late ProviderContainer container;
  String? returned;

  Future<String> insert(String name, {String? barcode, bool active = true, int price = 15000}) async {
    final id = newId();
    await db.into(db.products).insert(ProductsCompanion.insert(
        id: id, name: name, price: price, barcode: Value(barcode), isActive: Value(active)));
    return id;
  }

  Future<List<Product>> products(WidgetTester t) async =>
      (await t.runAsync(() => (db.select(db.products)..where((p) => p.deletedAt.isNull())).get()))!;

  /// Opens the app shell with an «open» button that runs [open].
  Future<void> start(WidgetTester tester, Future<String?> Function(BuildContext c) open,
      {Future<void> Function()? seed}) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    db = memoryDb();
    addTearDown(db.close);
    final owner = (await tester.runAsync(() => AuthService(db).createUser(name: 'Owner', role: Role.owner, pin: '2580')))!;
    if (seed != null) await tester.runAsync(seed);
    container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      sessionProvider.overrideWith(() => _TestSession(owner)),
      // A phone shop (the platform owner's «Магазин телефонов»).
      phoneShopProvider.overrideWithValue(true),
    ]);
    addTearDown(container.dispose);
    returned = null;
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (c) => TextButton(onPressed: () async => returned = await open(c), child: const Text('open')),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await _settle(tester);
  }

  Finder input(String key) =>
      find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(EditableText)).first;

  Finder priceInput() => find.descendant(
      of: find.ancestor(of: find.text('Розничная цена *'), matching: find.byType(MoneyField)).first,
      matching: find.byType(EditableText));

  Future<void> typeName(WidgetTester t, String name) async {
    await t.enterText(input('product-name'), name);
    await t.pump(const Duration(milliseconds: 400));
    await _settle(t, 10);
  }

  Future<void> tapKey(WidgetTester t, String key) async {
    await t.ensureVisible(find.byKey(ValueKey(key)));
    await t.pump();
    await t.tap(find.byKey(ValueKey(key)));
    await _settle(t);
  }

  testWidgets('a look-alike is shown while typing; «Это он» returns it and creates nothing', (tester) async {
    late String sugar;
    await start(tester, (c) => openProductEditor(c), seed: () async {
      sugar = await insert('Сахар 1 кг');
      await insert('Соль 1 кг');
    });
    expect(find.byKey(const ValueKey('similar-panel')), findsNothing);
    await typeName(tester, 'sahar 1000 gr');
    expect(find.byKey(const ValueKey('similar-panel')), findsOneWidget);
    expect(find.text('Похоже, такой товар уже есть'), findsOneWidget);
    expect(find.text('Сахар 1 кг'), findsOneWidget);
    expect(find.text('Соль 1 кг'), findsNothing);
    await tapKey(tester, 'similar-use-$sugar');
    expect(find.byType(Dialog), findsNothing, reason: 'the editor closed');
    expect(returned, sugar);
    expect((await products(tester)).length, 2, reason: 'no duplicate created');
  });

  testWidgets('saving a near-duplicate asks; «Отмена» keeps editing, «Всё равно создать» creates', (tester) async {
    await start(tester, (c) => openProductEditor(c), seed: () async {
      await insert('Coca-Cola 1.5 L');
    });
    await typeName(tester, 'Кока-Кола 1,5 л');
    await tester.enterText(priceInput(), '15000');
    await tester.pump();
    await tester.tap(find.text('Создать товар'));
    await _settle(tester);
    expect(find.byKey(const ValueKey('similar-dialog')), findsOneWidget);
    await tapKey(tester, 'similar-dialog-cancel');
    expect(find.byKey(const ValueKey('similar-dialog')), findsNothing);
    expect(find.byType(Dialog), findsOneWidget, reason: 'still editing');
    expect((await products(tester)).length, 1);

    await tester.tap(find.text('Создать товар'));
    await _settle(tester);
    await tapKey(tester, 'similar-dialog-create');
    expect(find.byType(Dialog), findsNothing);
    final all = await products(tester);
    expect(all.length, 2);
    expect(all.map((p) => p.name), contains('Кока-Кола 1,5 л'));
  });

  testWidgets('another size is not a duplicate: no question on saving', (tester) async {
    await start(tester, (c) => openProductEditor(c), seed: () async {
      await insert('Coca-Cola 1.5 L');
    });
    await typeName(tester, 'Coca-Cola 0.5 L');
    await tester.enterText(priceInput(), '8000');
    await tester.pump();
    await tester.tap(find.text('Создать товар'));
    await _settle(tester);
    expect(find.byKey(const ValueKey('similar-dialog')), findsNothing);
    expect((await products(tester)).length, 2);
  });

  testWidgets('an archived look-alike is restored by «Это он, вернуть из архива»', (tester) async {
    late String bread;
    await start(tester, (c) => openProductEditor(c), seed: () async {
      bread = await insert('Хлеб белый', active: false);
    });
    await typeName(tester, 'Хлеб белый');
    expect(find.text('в архиве'), findsOneWidget);
    expect(find.text('Это он, вернуть из архива'), findsOneWidget);
    await tapKey(tester, 'similar-use-$bread');
    expect(returned, bread);
    final p = (await products(tester)).single;
    expect(p.isActive, isTrue);
  });

  testWidgets('a scanned unknown barcode can be linked to the existing product', (tester) async {
    late String bread;
    await start(tester, (c) => openProductEditor(c, barcode: '4870001234561'), seed: () async {
      bread = await insert('Хлеб белый');
    });
    await typeName(tester, 'хлеб белый');
    expect(find.text('Это он, привязать штрихкод'), findsOneWidget);
    await tapKey(tester, 'similar-use-$bread');
    expect(returned, bread);
    final p = (await products(tester)).single;
    expect(p.barcode, '4870001234561');
  });

  testWidgets('the same barcode in another spelling is found as «тот же код»', (tester) async {
    late String cola;
    await start(tester, (c) => openProductEditor(c, barcode: '05449000000439'), seed: () async {
      cola = await insert('Coca-Cola 1.5 L', barcode: '5449000000439');
    });
    await typeName(tester, 'Новый напиток');
    expect(find.byKey(ValueKey('similar-use-$cola')), findsOneWidget);
    expect(find.text('тот же код'), findsOneWidget);
  });

  testWidgets('phone specs: chips make the name; another colour is not a duplicate, the same phone is',
      (tester) async {
    await start(tester, (c) => openProductEditor(c), seed: () async {
      await insert('iPhone 15, 128 ГБ, ОЗУ 6 ГБ, Чёрный');
    });
    await tapKey(tester, 'phone-specs-switch');
    expect(find.text('Модель *'), findsOneWidget);
    await typeName(tester, 'iPhone 15');
    await tapKey(tester, 'phone-storage-128');
    await tapKey(tester, 'phone-ram-6');
    await tapKey(tester, 'phone-color-white');
    expect(find.text('Название в каталоге и чеке: iPhone 15, 128 ГБ, ОЗУ 6 ГБ, Белый'), findsOneWidget);
    await tester.enterText(priceInput(), '9000000');
    await tester.pump();
    await tester.tap(find.text('Создать товар'));
    await _settle(tester);
    expect(find.byKey(const ValueKey('similar-dialog')), findsNothing, reason: 'white is not the black one');
    expect((await products(tester)).map((p) => p.name), contains('iPhone 15, 128 ГБ, ОЗУ 6 ГБ, Белый'));
    expect((await tester.runAsync(SharedPreferences.getInstance))!.getBool(ProductEditor.phoneSpecsPrefsKey), isTrue);

    // The next new product opens with the specs on; the same phone again is
    // a duplicate.
    await tester.tap(find.text('open'));
    await _settle(tester);
    expect(find.byKey(const ValueKey('phone-specs')), findsOneWidget);
    await typeName(tester, 'iPhone 15');
    await tapKey(tester, 'phone-storage-128');
    await tapKey(tester, 'phone-ram-6');
    await tapKey(tester, 'phone-color-black');
    expect(find.text('Похоже, такой товар уже есть'), findsOneWidget);
  });

  testWidgets('a hand-typed name is never rewritten; the switch off keeps the specs in the name', (tester) async {
    late Product shirt;
    await start(tester, (c) => openProductEditor(c, product: shirt), seed: () async {
      final id = await insert('iPhone 13, 128 Гб');
      shirt = await (db.select(db.products)..where((p) => p.id.equals(id))).getSingle();
    });
    expect(find.byKey(const ValueKey('phone-specs')), findsNothing, reason: '«Гб» was typed by hand');
    expect(tester.widget<EditableText>(input('product-name')).controller.text, 'iPhone 13, 128 Гб');

    // Turning the specs on and off again loses nothing.
    await tapKey(tester, 'phone-specs-switch');
    await tapKey(tester, 'phone-storage-256');
    await tapKey(tester, 'phone-specs-switch');
    expect(tester.widget<EditableText>(input('product-name')).controller.text, 'iPhone 13, 128 Гб, 256 ГБ');
  });

  testWidgets('a phone named in Russian opens with its chips in an Uzbek UI and keeps its Russian name',
      (tester) async {
    late Product phone;
    L.setCurrent('uz');
    addTearDown(L.reset);
    await start(tester, (c) => openProductEditor(c, product: phone), seed: () async {
      final id = await insert('Redmi 13, 256 ГБ, ОЗУ 8 ГБ, Синий');
      phone = await (db.select(db.products)..where((p) => p.id.equals(id))).getSingle();
    });
    expect(find.byKey(const ValueKey('phone-specs')), findsOneWidget);
    expect(tester.widget<ChoiceChip>(find.byKey(const ValueKey('phone-ram-8'))).selected, isTrue);
    expect(find.text('Katalog va chekdagi nomi: Redmi 13, 256 ГБ, ОЗУ 8 ГБ, Синий'), findsOneWidget);
    await typeName(tester, 'Redmi 13C');
    expect(find.text('Katalog va chekdagi nomi: Redmi 13C, 256 ГБ, ОЗУ 8 ГБ, Синий'), findsOneWidget,
        reason: 'the preview follows the model field; the name stays in Russian');
  });

  testWidgets('saving at once, before the catalogue index loaded, still asks', (tester) async {
    await start(tester, (c) => openProductEditor(c, name: 'Coca-Cola 1.5 L'), seed: () async {
      await insert('Coca-Cola 1.5 L');
    });
    await tester.enterText(priceInput(), '15000');
    await tester.tap(find.text('Создать товар'));
    await _settle(tester);
    expect(find.byKey(const ValueKey('similar-dialog')), findsOneWidget);
  });

  testWidgets('a copy of a phone opens with its chips, without «(копия)»', (tester) async {
    late Product phone;
    await start(tester, (c) => openProductEditor(c, copyOf: phone), seed: () async {
      final id = await insert('Samsung Galaxy A55, 256 ГБ, ОЗУ 8 ГБ, Синий');
      phone = await (db.select(db.products)..where((p) => p.id.equals(id))).getSingle();
    });
    expect(find.byKey(const ValueKey('phone-specs')), findsOneWidget);
    final name = tester.widget<EditableText>(input('product-name'));
    expect(name.controller.text, 'Samsung Galaxy A55');
    final storage = tester.widget<ChoiceChip>(find.byKey(const ValueKey('phone-storage-256')));
    expect(storage.selected, isTrue);
    expect(tester.widget<ChoiceChip>(find.byKey(const ValueKey('phone-color-blue'))).selected, isTrue);
    await tapKey(tester, 'phone-color-black');
    expect(find.text('Название в каталоге и чеке: Samsung Galaxy A55, 256 ГБ, ОЗУ 8 ГБ, Чёрный'), findsOneWidget);
  });

  testWidgets('import preview flags «Похож на «…»» for new rows', (tester) async {
    await start(tester, (c) async {
      await showImportDialog(c);
      return null;
    }, seed: () async {
      await insert('Сахар 1 кг');
    });
    final text = find.descendant(of: find.byType(Dialog), matching: find.byType(EditableText)).first;
    await tester.enterText(text, 'name;price\nсахар 1000 гр;14500\nМука 2 кг;9000');
    await tester.pump();
    await tester.tap(find.text('Проверить'));
    await _settle(tester);
    expect(find.byKey(const ValueKey('import-similar-count')), findsOneWidget);
    expect(find.text('Похожих: 1'), findsOneWidget);
    expect(find.textContaining('Похож на «Сахар 1 кг»'), findsOneWidget);
  });
}
