// Product photos: M04 store (downscale, replace, delete, corrupt file), the
// photo index provider, the photo widget, the till tile, and the editor field
// with a fake file picker.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/diagnostics/crash_log.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/core/widgets/product_photo.dart';
import 'package:dreampos/features/catalog/product_editor.dart';
import 'package:dreampos/features/catalog/product_photo_field.dart';
import 'package:dreampos/features/catalog/product_ui.dart' show PBtn;
import 'package:dreampos/features/pos/widgets/product_area.dart';
import 'package:dreampos/modules/m03_access/domain/auth_service.dart';
import 'package:dreampos/modules/m04_catalog/application/product_photo_store.dart';
import 'package:dreampos/modules/m04_catalog/data/products_repo.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../../helpers.dart';
import '../../support/png_fixture.dart';

class _TestSession extends SessionNotifier {
  _TestSession(this.user);
  final User user;
  @override
  Session? build() => Session(user);
}

/// Lets real IO and image decoding finish between frames (each IO step of
/// the fake-async zone needs a real wait and a pump).
Future<void> _settleReal(WidgetTester tester, [int rounds = 30]) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump(const Duration(milliseconds: 20));
  }
}

/// Loads the photos shown under [at] into the image cache (real decode).
Future<void> _precache(WidgetTester tester, Finder at) async {
  for (final img in tester.widgetList<Image>(find.descendant(of: at, matching: find.byType(Image)))) {
    await tester.runAsync(() => precacheImage(img.image, tester.element(at)));
  }
  await tester.pump();
}

void main() {
  late Directory tmp;
  setUp(() async => tmp = await Directory.systemTemp.createTemp('dreampos_photos_test'));
  tearDown(() async {
    if (await tmp.exists()) await tmp.delete(recursive: true);
  });

  group('store', () {
    late ProductPhotoStore store;
    setUp(() => store = ProductPhotoStore(() async => Directory(p.join(tmp.path, 'product_photos'))));

    test('sniffs jpg, png and webp signatures', () {
      expect(sniffImageFormat(makeTestPng(2, 2)), 'png');
      expect(sniffImageFormat([0xFF, 0xD8, 0xFF, 0xE0]), 'jpg');
      expect(sniffImageFormat([...'RIFF'.codeUnits, 0, 0, 0, 0, ...'WEBP'.codeUnits]), 'webp');
      expect(sniffImageFormat('hello world!'.codeUnits), isNull);
    });

    test('downscales a large photo to 400 px on the long side', () async {
      final f = await store.save('p1', makeTestPng(1000, 600));
      expect(p.basename(f.path), 'p1.png');
      expect(pngSize(await f.readAsBytes()), (400, 240));
      final tall = await preparePhoto(makeTestPng(300, 900));
      expect((tall.width, tall.height), (133, 400));
    });

    test('keeps a small photo as is', () async {
      final small = makeTestPng(120, 90);
      final f = await store.save('p2', small);
      expect(await f.readAsBytes(), small);
    });

    test('replace overwrites, delete removes, scan lists only photos', () async {
      await store.save('p1', makeTestPng(50, 50, from: 0xFF0000));
      final second = makeTestPng(60, 40, from: 0x00FF00);
      final f = await store.save('p1', second);
      expect(await f.readAsBytes(), second);
      // a photo with another extension is replaced too
      final dir = Directory(p.join(tmp.path, 'product_photos'));
      File(p.join(dir.path, 'p3.jpg')).writeAsBytesSync([0xFF, 0xD8, 0xFF]);
      await store.save('p3', makeTestPng(10, 10));
      expect(File(p.join(dir.path, 'p3.jpg')).existsSync(), isFalse);
      expect(File(p.join(dir.path, 'p3.png')).existsSync(), isTrue);
      File(p.join(dir.path, 'notes.txt')).writeAsStringSync('x');
      expect((await store.scan()).keys.toSet(), {'p1', 'p3'});
      expect(await store.delete('p1'), isTrue);
      expect(await store.delete('p1'), isFalse);
      expect(await store.fileFor('p1'), isNull);
      expect((await store.scan()).keys.toSet(), {'p3'});
    });

    test('refuses corrupt files and unsafe ids, keeps the old photo', () async {
      await store.save('p1', makeTestPng(20, 20));
      final good = await (await store.fileFor('p1'))!.readAsBytes();
      expect(() => store.save('p1', Uint8List.fromList('not an image'.codeUnits)),
          throwsA(isA<ProductPhotoException>()));
      final png = makeTestPng(20, 20);
      final truncated = Uint8List.fromList(png.sublist(0, png.length ~/ 2));
      await expectLater(store.save('p1', truncated), throwsA(isA<ProductPhotoException>()));
      expect(await (await store.fileFor('p1'))!.readAsBytes(), good);
      expect(() => store.save('../evil', png), throwsArgumentError);
    });

    test('refuses a huge image before decoding it (bomb PNG, huge file)', () async {
      final bomb = makePngHeaderOnly(20000, 20000);
      expect(bomb.length, lessThan(200), reason: 'tiny on disk');
      Matcher refused(String why) =>
          throwsA(isA<ProductPhotoException>().having((e) => e.message, 'message', contains(why)));
      await expectLater(preparePhoto(bomb), refused('image too large'));
      await expectLater(preparePhoto(makePngHeaderOnly(13000, 10)), refused('image too large'));
      final huge = Uint8List(ProductPhotoStore.maxFileBytes + 1)..setAll(0, makeTestPng(2, 2));
      await expectLater(preparePhoto(huge), refused('file too large'));
      await expectLater(store.save('p1', bomb), throwsA(isA<ProductPhotoException>()));
      expect(await store.fileFor('p1'), isNull);
    });

    test('a missing folder is no photos', () async {
      expect(await store.scan(), isEmpty);
      expect(await store.fileFor('p1'), isNull);
    });
  });

  group('index provider', () {
    test('loads the folder, bumps revisions on set and remove', () async {
      final dir = Directory(p.join(tmp.path, 'product_photos'))..createSync();
      File(p.join(dir.path, 'a.png')).writeAsBytesSync(makeTestPng(8, 8));
      final c = ProviderContainer(overrides: [productPhotoDirProvider.overrideWithValue(() async => dir)]);
      addTearDown(c.dispose);
      c.listen(productPhotosProvider, (_, _) {});
      await c.read(productPhotosProvider.notifier).reload();
      var s = c.read(productPhotosProvider);
      expect(s.loaded, isTrue);
      expect(s.fileOf('a'), isNotNull);
      final before = s.imageOf('a')!;
      expect(s.imageOf('b'), isNull);

      await c.read(productPhotosProvider.notifier).setPhoto('a', makeTestPng(9, 9));
      s = c.read(productPhotosProvider);
      final after = s.imageOf('a')!;
      expect(after.file.path, before.file.path);
      expect(after == before, isFalse, reason: 'a replaced photo is a new image cache key');
      expect(s.imageOf('a'), after, reason: 'stable while unchanged');

      await c.read(productPhotosProvider.notifier).removePhoto('a');
      expect(c.read(productPhotosProvider).imageOf('a'), isNull);
      expect(File(p.join(dir.path, 'a.png')).existsSync(), isFalse);
    });

    test('an unreadable folder is an empty index, not an error', () async {
      final c = ProviderContainer(overrides: [
        productPhotoDirProvider.overrideWithValue(() async => throw const FileSystemException('no dir')),
      ]);
      addTearDown(c.dispose);
      c.listen(productPhotosProvider, (_, _) {});
      await c.read(productPhotosProvider.notifier).reload();
      expect(c.read(productPhotosProvider).loaded, isTrue);
      expect(c.read(productPhotosProvider).files, isEmpty);
    });
  });

  group('widgets', () {
    Widget host(Widget child, List overrides) => ProviderScope(
          overrides: [...overrides],
          child: MaterialApp(home: Scaffold(body: Center(child: child))),
        );

    testWidgets('DdProductPhoto: missing or corrupt file shows the placeholder, no error', (tester) async {
      final corrupt = File(p.join(tmp.path, 'bad.png'))..writeAsBytesSync([0x89, 0x50, 0x4E, 0x47, 1, 2, 3]);
      for (final img in <ImageProvider?>[
        null,
        ProductPhotoImage(File(p.join(tmp.path, 'missing.png')), revision: 1),
        ProductPhotoImage(corrupt, revision: 1),
      ]) {
        await tester.pumpWidget(host(SizedBox(width: 80, height: 60, child: DdProductPhoto(image: img)), const []));
        await _settleReal(tester);
        expect(find.byKey(const ValueKey('product-photo-placeholder')), findsOneWidget, reason: '$img');
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('till tile shows the photo when there is one, else the placeholder', (tester) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final dir = Directory(p.join(tmp.path, 'product_photos'))..createSync();
      final db = memoryDb();
      addTearDown(db.close);
      final owner = await AuthService(db).createUser(name: 'Owner', role: Role.owner, pin: '2580');
      final repo = ProductsRepo(db);
      // in stock: an item that checkout would refuse is not tappable
      final withId = await repo.saveProduct(ProductDraft(name: 'С фото', price: 1000, initialStock: 5), userId: owner.id);
      final withoutId = await repo.saveProduct(ProductDraft(name: 'Без фото', price: 2000, initialStock: 5), userId: owner.id);
      final products = await db.select(db.products).get();
      final withPhoto = products.firstWhere((x) => x.id == withId);
      final withoutPhoto = products.firstWhere((x) => x.id == withoutId);
      await tester.runAsync(() async => File(p.join(dir.path, '$withId.png')).writeAsBytes(makeTestPng(80, 60)));

      final container = ProviderContainer(overrides: [productPhotoDirProvider.overrideWithValue(() async => dir)]);
      addTearDown(container.dispose);
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (final x in [withPhoto, withoutPhoto])
                SizedBox(
                  width: 180,
                  height: ProductGrid.tileExtent(180),
                  child: ProductTile(key: ValueKey(x.id), product: x, onTap: () {}),
                ),
            ]),
          ),
        ),
      ));
      await tester.runAsync(() => container.read(productPhotosProvider.notifier).reload());
      await _settleReal(tester);
      final tileWith = find.byKey(ValueKey(withId));
      final tileWithout = find.byKey(ValueKey(withoutId));
      await _precache(tester, tileWith);
      final img = tester.widget<Image>(
          find.descendant(of: tileWith, matching: find.byKey(const ValueKey('product-photo-image'))));
      final provider = img.image;
      expect(provider is ResizeImage ? provider.imageProvider : provider, isA<ProductPhotoImage>());
      if (provider is ResizeImage) expect(provider.width, lessThanOrEqualTo(400), reason: 'decoded at the shown size');
      expect(find.descendant(of: tileWith, matching: find.byKey(const ValueKey('product-photo-placeholder'))),
          findsNothing,
          reason: 'the photo has loaded');
      expect(find.descendant(of: tileWithout, matching: find.byKey(const ValueKey('product-photo-image'))),
          findsNothing);
      expect(find.descendant(of: tileWithout, matching: find.byKey(const ValueKey('product-photo-placeholder'))),
          findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'no overflow');
      // the tap feedback is drawn above the photo, not under it (ink is
      // painted under the children of its Material)
      expect(
          find.ancestor(
              of: find.descendant(of: tileWith, matching: find.byType(DdProductPhoto)),
              matching: find.byType(InkWell)),
          findsNothing);
      expect(find.descendant(of: tileWith, matching: find.byType(InkWell)), findsOneWidget);
      // a tap on the photo picks the product
      var taps = 0;
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 180,
                height: ProductGrid.tileExtent(180),
                child: ProductTile(key: ValueKey(withId), product: withPhoto, onTap: () => taps++),
              ),
            ),
          ),
        ),
      ));
      await tester.pump();
      await tester.tapAt(tester.getCenter(find.byType(DdProductPhoto)));
      await tester.pump(const Duration(milliseconds: 300));
      expect(taps, 1);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('editor: picker failure shows a localized message, not the exception', (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final db = memoryDb();
      addTearDown(db.close);
      final owner = await AuthService(db).createUser(name: 'Owner', role: Role.owner, pin: '2580');
      await ProductsRepo(db).saveProduct(ProductDraft(name: 'Хлеб', price: 3000), userId: owner.id);
      final product = (await db.select(db.products).get()).single;
      final container = ProviderContainer(overrides: [
        databaseProvider.overrideWithValue(db),
        sessionProvider.overrideWith(() => _TestSession(owner)),
        productPhotoDirProvider.overrideWithValue(() async => Directory(p.join(tmp.path, 'product_photos'))),
        productPhotoPickerProvider
            .overrideWithValue((_) async => throw PlatformException(code: 'no_portal', message: 'zenity missing')),
      ]);
      addTearDown(container.dispose);
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp(home: Scaffold(body: ProductEditor(product: product))),
      ));
      await _settleReal(tester);
      await tester.tap(find.byKey(const Key('product-photo-pick')));
      await _settleReal(tester);
      expect(find.text('Не удалось открыть выбор файла'), findsOneWidget);
      expect(find.textContaining('PlatformException'), findsNothing);
      expect(find.textContaining('zenity'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('editor: a failed photo save shows one warning, not a success toast', (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      // the photo folder path is taken by a file: the photo cannot be written
      final blocked = File(p.join(tmp.path, 'product_photos'))..writeAsStringSync('not a folder');
      final db = memoryDb();
      addTearDown(db.close);
      final owner = await AuthService(db).createUser(name: 'Owner', role: Role.owner, pin: '2580');
      await ProductsRepo(db).saveProduct(ProductDraft(name: 'Хлеб', price: 3000), userId: owner.id);
      final product = (await db.select(db.products).get()).single;
      final picks = <PickedPhoto?>[PickedPhoto('a.png', makeTestPng(40, 30))];
      final container = ProviderContainer(overrides: [
        databaseProvider.overrideWithValue(db),
        sessionProvider.overrideWith(() => _TestSession(owner)),
        productPhotoDirProvider.overrideWithValue(() async => Directory(blocked.path)),
        productPhotoPickerProvider.overrideWithValue((_) async => picks.removeAt(0)),
      ]);
      addTearDown(container.dispose);
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        // the editor is a route over a page, as in the app: the toast shows
        // on the page after the editor closes
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (c) => TextButton(
                onPressed: () => Navigator.of(c).push(
                    MaterialPageRoute<void>(builder: (_) => Scaffold(body: ProductEditor(product: product)))),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await _settleReal(tester);
      await tester.tap(find.byKey(const Key('product-photo-pick')));
      await _settleReal(tester);
      await tester.tap(find.text('Сохранить'));
      await _settleReal(tester, 60);
      expect(find.text('Товар «Хлеб» сохранён, но фото не сохранено. Откройте товар и добавьте фото ещё раз'),
          findsOneWidget);
      expect(find.text('Изменения сохранены'), findsNothing);
      expect(find.textContaining('FileSystemException'), findsNothing);
      expect(container.read(productPhotosProvider).imageOf(product.id), isNull);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('editor: add, replace and delete a photo with a fake picker', (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final dir = Directory(p.join(tmp.path, 'product_photos'));
      final db = memoryDb();
      addTearDown(db.close);
      final owner = await AuthService(db).createUser(name: 'Owner', role: Role.owner, pin: '2580');
      final id = await ProductsRepo(db).saveProduct(ProductDraft(name: 'Хлеб', price: 3000), userId: owner.id);
      final product = (await db.select(db.products).get()).single;
      expect(product.id, id);

      final picks = <PickedPhoto?>[];
      final container = ProviderContainer(overrides: [
        databaseProvider.overrideWithValue(db),
        sessionProvider.overrideWith(() => _TestSession(owner)),
        productPhotoDirProvider.overrideWithValue(() async => dir),
        productPhotoPickerProvider.overrideWithValue((_) async => picks.removeAt(0)),
      ]);
      addTearDown(container.dispose);
      Future<void> open() async {
        // a fresh app each time: saving pops the editor route
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(UncontrolledProviderScope(
          container: container,
          child: MaterialApp(home: Scaffold(body: ProductEditor(product: product))),
        ));
        await _settleReal(tester);
      }

      // waits for the save to land (a fixed number of real-time rounds was
      // too short when the full suite loads the machine)
      Future<void> save(bool Function() done) async {
        await tester.tap(find.text('Сохранить'));
        await _settleReal(tester, 60);
        for (var i = 0; i < 300 && !done(); i++) {
          await _settleReal(tester, 1);
        }
      }

      File photo() => File(p.join(dir.path, '$id.png'));

      // add: a big photo is downscaled before it is stored
      await open();
      expect(find.text('Фото'), findsOneWidget);
      expect(find.text('Добавить фото'), findsOneWidget);
      expect(find.text('Заменить'), findsNothing);
      picks.add(PickedPhoto('big.png', makeTestPng(800, 800)));
      await tester.tap(find.byKey(const Key('product-photo-pick')));
      await _settleReal(tester);
      expect(find.text('Заменить'), findsOneWidget);
      expect(photo().existsSync(), isFalse, reason: 'stored only on save');
      await save(() => container.read(productPhotosProvider).imageOf(id) != null);
      expect(photo().existsSync(), isTrue);
      expect(pngSize(photo().readAsBytesSync()), (400, 400));
      final rev1 = container.read(productPhotosProvider).imageOf(id)!.revision;

      // corrupt file: message, nothing changes
      await open();
      expect(find.text('Заменить'), findsOneWidget, reason: 'the stored photo is shown');
      picks.add(PickedPhoto('broken.jpg', Uint8List.fromList([0xFF, 0xD8, 0xFF, 1, 2, 3])));
      await tester.tap(find.byKey(const Key('product-photo-pick')));
      await _settleReal(tester);
      expect(find.text('Не удалось открыть изображение «broken.jpg»'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // replace
      final second = makeTestPng(100, 50, from: 0x22C55E);
      picks.add(PickedPhoto('second.png', second));
      await tester.tap(find.byKey(const Key('product-photo-pick')));
      await _settleReal(tester);
      await save(() => (container.read(productPhotosProvider).imageOf(id)?.revision ?? rev1) > rev1);
      expect(photo().readAsBytesSync(), second);
      expect(container.read(productPhotosProvider).imageOf(id)!.revision, greaterThan(rev1));

      // delete
      await open();
      await tester.tap(find.byKey(const Key('product-photo-remove')));
      await _settleReal(tester);
      expect(find.text('Добавить фото'), findsOneWidget);
      await save(() => container.read(productPhotosProvider).imageOf(id) == null);
      expect(photo().existsSync(), isFalse);
      expect(container.read(productPhotosProvider).imageOf(id), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('pick failures', () {
    late CrashLog log;
    setUp(() => log = CrashLog(Directory(p.join(tmp.path, 'logs'))));

    List<Map<String, dynamic>> logLines() => log.file!.existsSync()
        ? [for (final l in log.file!.readAsLinesSync()) jsonDecode(l) as Map<String, dynamic>]
        : const [];

    /// Two photo fields (the second one checks one dialog at a time) with
    /// [picker]; returns the edits made.
    Future<List<PhotoEdit?>> pumpField(WidgetTester tester, ProductPhotoPicker picker, {bool two = false}) async {
      final edits = <PhotoEdit?>[];
      await tester.pumpWidget(ProviderScope(
        overrides: [
          productPhotoPickerProvider.overrideWithValue(picker),
          crashLogProvider.overrideWithValue(log),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Column(children: [
              for (var i = 0; i < (two ? 2 : 1); i++)
                ProductPhotoField(key: ValueKey('f$i'), productId: null, edit: null, onChanged: edits.add),
            ]),
          ),
        ),
      ));
      return edits;
    }

    Finder pickButton([int i = 0]) =>
        find.descendant(of: find.byKey(ValueKey('f$i')), matching: find.byKey(const Key('product-photo-pick')));

    testWidgets('dialog failure: "file dialog" message; the log has the step and no user folder', (tester) async {
      final edits = await pumpField(
          tester,
          (_) async => throw PlatformException(
              code: 'System error', message: 'Could not show dialog', details: r'C:\Users\Ivanov\Pictures'));
      await tester.tap(pickButton());
      await _settleReal(tester, 5);
      expect(find.text('Не удалось открыть выбор файла'), findsOneWidget);
      expect(edits, isEmpty);
      final lines = logLines();
      expect(lines, hasLength(1));
      expect(lines.single['kind'], CrashKinds.handled);
      expect(lines.single['message'], contains('product photo: dialog'));
      expect(lines.single['message'], contains('Could not show dialog'));
      expect(jsonEncode(lines), isNot(contains('Ivanov')), reason: 'the Windows user name is scrubbed');
      expect(tester.widget<PBtn>(find.byKey(const Key('product-photo-pick'))).onPressed, isNotNull);
    });

    testWidgets('unreadable file (no path, read error): "could not read" with the file name', (tester) async {
      for (final error in <Object>[
        const PhotoPickException(PhotoPickFailure.unreadable, fileName: 'scan.jpg', detail: 'no file path'),
        const FileSystemException('Cannot open file', 'scan.jpg', OSError('Access is denied', 5)),
      ]) {
        await pumpField(tester, (_) async => PickedPhoto.lazy('scan.jpg', () async => throw error));
        await tester.tap(pickButton());
        await _settleReal(tester, 5);
        expect(
            find.text('Не удалось прочитать файл «scan.jpg». Скопируйте его в обычную папку на компьютере и '
                'выберите ещё раз'),
            findsOneWidget,
            reason: '$error');
        expect(logLines().last['message'], contains('product photo: read'));
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('too large: a file over the limit and a bomb PNG get the "too large" message', (tester) async {
      const message =
          'Фото «big.png» слишком большое: нужен файл до 30 МБ, не больше 50 Мп и не больше 12000 пикселей по длинной стороне';
      await pumpField(
          tester,
          (_) async => PickedPhoto.lazy('big.png',
              () async => throw const PhotoPickException(PhotoPickFailure.tooLarge, fileName: 'big.png')));
      await tester.tap(pickButton());
      await _settleReal(tester, 5);
      expect(find.text(message), findsOneWidget);
      await tester.pumpWidget(const SizedBox());

      final edits = await pumpField(tester, (_) async => PickedPhoto('big.png', makePngHeaderOnly(20000, 20000)));
      await tester.tap(pickButton());
      await _settleReal(tester);
      expect(find.text(message), findsOneWidget);
      expect(edits, isEmpty);
      expect(logLines().last['message'], contains('product photo: decode'));
      await tester.pumpWidget(const SizedBox());

      // a wide panorama: 26 MP and a few bytes, refused for its long side
      // only; the message names that limit too
      await pumpField(tester, (_) async => PickedPhoto('big.png', makePngHeaderOnly(13000, 2000)));
      await tester.tap(pickButton());
      await _settleReal(tester);
      expect(find.text(message), findsOneWidget);
      expect(find.textContaining('12000'), findsOneWidget);
    });

    testWidgets('a read that never ends frees the button after the timeout', (tester) async {
      final never = Completer<Uint8List>();
      final edits = await pumpField(tester, (_) async => PickedPhoto.lazy('cloud.jpg', () => never.future));
      await tester.tap(pickButton());
      await tester.pump();
      expect(tester.widget<PBtn>(find.byKey(const Key('product-photo-pick'))).onPressed, isNull, reason: 'busy');
      await tester.pump(photoReadTimeout + const Duration(seconds: 1));
      await tester.pump();
      expect(tester.widget<PBtn>(find.byKey(const Key('product-photo-pick'))).onPressed, isNotNull);
      expect(find.textContaining('Не удалось прочитать файл «cloud.jpg»'), findsOneWidget);
      expect(logLines().single['message'], contains('TimeoutException'));
      // the late bytes are ignored
      never.complete(makeTestPng(4, 4));
      await _settleReal(tester, 5);
      expect(edits, isEmpty);
    });

    testWidgets('cancel: no message, nothing logged; one dialog at a time across fields', (tester) async {
      final gate = Completer<PickedPhoto?>();
      var calls = 0;
      await pumpField(tester, (_) {
        calls++;
        return gate.future;
      }, two: true);
      await tester.tap(pickButton(0));
      await tester.pump();
      await tester.tap(pickButton(1));
      await tester.pump();
      expect(calls, 1, reason: 'the second field does not open a dialog inside the first one');
      gate.complete(null);
      await _settleReal(tester, 5);
      expect(find.textContaining('Не удалось'), findsNothing);
      expect(logLines(), isEmpty);
      await tester.tap(pickButton(1));
      await tester.pump();
      expect(calls, 2, reason: 'free again after the dialog closed');
    });
  });
}
