// «Снять фото» in the product photo field (the owner, 2026-12-05:
// «невозможно добавить фото товара с камеры, только с галереи»): where the
// button shows (Android, a phone's browser; not Windows), a shot from the
// system camera app is checked, downscaled, saved with the product and
// recorded for sync, cancel does nothing, and every failure (permission,
// no camera app, busy, unreadable / broken / huge shot) has its own message
// and a crash-log line without paths. Phone size 390x844 as Android.
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Variable;
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/db/sync_tables.dart' show productPhotoEntity;
import 'package:dreampos/core/diagnostics/crash_log.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/features/catalog/product_editor.dart';
import 'package:dreampos/features/catalog/product_photo_field.dart';
import 'package:dreampos/features/catalog/product_ui.dart' show PBtn;
import 'package:dreampos/l10n/l10n.dart';
import 'package:dreampos/modules/m03_access/domain/auth_service.dart';
import 'package:dreampos/modules/m04_catalog/application/product_photo_store.dart';
import 'package:dreampos/modules/m04_catalog/data/products_repo.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

import '../../helpers.dart';
import '../../support/png_fixture.dart';

class _TestSession extends SessionNotifier {
  _TestSession(this.user);
  final User user;
  @override
  Session? build() => Session(user);
}

/// Lets real IO and image decoding finish between frames.
Future<void> _settleReal(WidgetTester tester, [int rounds = 30]) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump(const Duration(milliseconds: 20));
  }
}

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// A camera JPEG: [width] x [height] pixels as stored, turned by the EXIF
/// [orientation] like a phone's photo (6 = the camera held upright).
Uint8List _cameraJpeg(int width, int height, {int orientation = 1}) {
  final picture = img.Image(width: width, height: height);
  for (final px in picture) {
    px
      ..r = px.x * 255 ~/ width
      ..g = 120
      ..b = px.y * 255 ~/ height;
  }
  if (orientation != 1) picture.exif.imageIfd.orientation = orientation;
  return img.encodeJpg(picture, quality: 85);
}

Future<List<(String, String)>> _photoOutbox(AppDatabase db) async => [
      for (final r in await db
          .customSelect('SELECT entity_id, op FROM sync_outbox WHERE entity = ? AND synced_at IS NULL ORDER BY seq',
              variables: [Variable.withString(productPhotoEntity)])
          .get())
        (r.read<String>('entity_id'), r.read<String>('op')),
    ];

const _camera = Key('product-photo-camera');
const _settings = Key('product-photo-camera-settings');

void main() {
  late Directory tmp;
  setUp(() async => tmp = await Directory.systemTemp.createTemp('dreampos_camera_test'));
  tearDown(() async {
    if (await tmp.exists()) await tmp.delete(recursive: true);
  });

  group('where the camera is', () {
    test('Android and a phone browser have a camera; Windows, a computer browser and iOS do not', () {
      ProductPhotoCamera? on(TargetPlatform platform, {bool web = false, bool phone = false}) =>
          productPhotoCameraFor(web: web, phoneBrowser: phone, platform: platform);
      expect(on(TargetPlatform.android), same(takePhotoWithDeviceCamera));
      expect(on(TargetPlatform.windows), isNull);
      expect(on(TargetPlatform.linux), isNull);
      expect(on(TargetPlatform.macOS), isNull);
      expect(on(TargetPlatform.iOS), isNull, reason: 'the iOS app has no camera channel');
      expect(on(TargetPlatform.android, web: true, phone: true), same(takePhotoWithBrowserCamera));
      expect(on(TargetPlatform.iOS, web: true, phone: true), same(takePhotoWithBrowserCamera));
      expect(on(TargetPlatform.windows, web: true), isNull, reason: 'a computer: the file picker is enough');
      expect(on(TargetPlatform.android, web: true), isNull, reason: 'the web build decides by the browser');
    });

    Future<void> pumpField(WidgetTester tester, {List<Override> overrides = const []}) async {
      _phone(tester);
      await tester.pumpWidget(ProviderScope(
        overrides: overrides,
        child: MaterialApp(
          home: Scaffold(body: ProductPhotoField(productId: null, edit: null, onChanged: (_) {})),
        ),
      ));
    }

    testWidgets('the button shows on Android', (tester) async {
      await pumpField(tester);
      expect(find.byKey(_camera), findsOneWidget);
      expect(find.text('Снять фото'), findsOneWidget);
      expect(find.byKey(const Key('product-photo-pick')), findsOneWidget, reason: 'the gallery stays');
      expect(tester.takeException(), isNull);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('no button on Windows (or iOS): only the file picker', (tester) async {
      await pumpField(tester);
      expect(find.byKey(_camera), findsNothing);
      expect(find.text('Снять фото'), findsNothing);
      expect(find.byKey(const Key('product-photo-pick')), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('no button in the iOS app', (tester) async {
      await pumpField(tester);
      expect(find.byKey(_camera), findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('a camera from the provider shows the button (a phone browser)', (tester) async {
      await pumpField(tester, overrides: [
        productPhotoCameraProvider.overrideWithValue(() async => null),
      ]);
      expect(find.byKey(_camera), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  });

  group('Android camera app', () {
    test('reads the shot once and deletes the cache file', () async {
      final shot = File(p.join(tmp.path, 'photo_1733.jpg'))..writeAsBytesSync(_cameraJpeg(40, 30));
      final picked = (await takePhotoWithDeviceCamera(take: () async => shot.path))!;
      expect(picked.name, 'photo_1733.jpg', reason: 'no folder');
      expect(await picked.read(), _cameraJpeg(40, 30));
      expect(shot.existsSync(), isFalse, reason: 'the cache copy is gone; the store keeps its own');
    });

    test('cancelled: null, nothing read', () async {
      expect(await takePhotoWithDeviceCamera(take: () async => null), isNull);
    });

    test('channel errors become camera failures without paths', () async {
      Future<PhotoPickException> failure(PlatformException e) async {
        try {
          await takePhotoWithDeviceCamera(take: () async => throw e);
        } on PhotoPickException catch (x) {
          return x;
        }
        throw StateError('no exception');
      }

      expect((await failure(PlatformException(code: 'CAMERA_DENIED', message: 'Camera permission denied'))).failure,
          PhotoPickFailure.cameraDenied);
      final none = await failure(PlatformException(
          code: 'NO_CAMERA_APP',
          message: 'No Activity found to handle Intent { act=android.media.action.IMAGE_CAPTURE '
              'clip={text/uri-list U(content://uz.dreamdev.dreampos.fileprovider/invoices/photo_1.jpg)} (has extras) }'));
      expect(none.failure, PhotoPickFailure.noCamera);
      expect(none.detail, contains('NO_CAMERA_APP'));
      expect(none.detail, isNot(contains('content://')));
      expect(none.detail, isNot(contains('photo_1.jpg')));
      expect((await failure(PlatformException(code: 'BUSY'))).failure, PhotoPickFailure.camera);
    });

    test('an unreadable or huge shot: the file name only', () async {
      final missing = p.join(tmp.path, 'cache', 'invoices', 'photo_2.jpg');
      final picked = (await takePhotoWithDeviceCamera(take: () async => missing))!;
      final e = await picked.read().then<Object?>((_) => null, onError: (Object e) => e);
      expect(e, isA<PhotoPickException>().having((x) => x.failure, 'failure', PhotoPickFailure.unreadable));
      expect('$e', contains('photo_2.jpg'));
      expect('$e', isNot(contains(tmp.path)));

      final big = File(p.join(tmp.path, 'photo_3.jpg'));
      final raf = big.openSync(mode: FileMode.write)
        ..setPositionSync(ProductPhotoStore.maxFileBytes)
        ..writeByteSync(0);
      raf.closeSync();
      final huge = (await takePhotoWithDeviceCamera(take: () async => big.path))!;
      await expectLater(
          huge.read(),
          throwsA(isA<PhotoPickException>().having((x) => x.failure, 'failure', PhotoPickFailure.tooLarge)));
      expect(big.existsSync(), isFalse, reason: 'deleted even when refused');
    });

    test('scrubs paths and URIs from log details', () {
      expect(scrubPhotoPaths(r"Cannot open file, path = 'C:\Users\Ivanov\Pictures\a.jpg' (OS Error)"),
          isNot(contains('Ivanov')));
      expect(scrubPhotoPaths('PathNotFoundException: /data/user/0/uz.dreamdev.dreampos/cache/invoices/p.jpg'),
          isNot(contains('/data/user')));
      expect(scrubPhotoPaths('U(content://x.fileprovider/invoices/p.jpg)'), isNot(contains('content://')));
      expect(scrubPhotoPaths(r"path = 'C:\Users\Ivanov\a.jpg' (OS Error)"), "path = '…' (OS Error)",
          reason: 'the text around a path stays');
      expect(scrubPhotoPaths('/data/a.jpg /data/b.jpg'), '… …');
      expect(scrubPhotoPaths('Camera permission denied'), 'Camera permission denied');
      expect(scrubPhotoPaths('text/uri-list'), 'text/uri-list');
    });

    testWidgets('a phone photo (EXIF upright) is turned and downscaled like a picked file', (tester) async {
      final prepared = (await tester.runAsync(
          () => preparePhoto(_cameraJpeg(1200, 900, orientation: 6), keepBytes: 0)))!;
      expect((prepared.width, prepared.height), (300, 400), reason: 'portrait, 400 px on the long side');
      expect(prepared.ext, 'png');
    });
  });

  group('editor at 390x844 (Android)', () {
    late AppDatabase db;
    late User owner;
    late CrashLog log;

    setUp(() {
      log = CrashLog(Directory(p.join(tmp.path, 'logs')));
    });

    List<Map<String, dynamic>> logLines() => log.file!.existsSync()
        ? [for (final l in log.file!.readAsLinesSync()) jsonDecode(l) as Map<String, dynamic>]
        : const [];

    Future<Product> product(WidgetTester tester) async {
      db = memoryDb();
      addTearDown(db.close);
      return (await tester.runAsync(() async {
        owner = await AuthService(db).createUser(name: 'Owner', role: Role.owner, pin: '2580');
        await ProductsRepo(db).saveProduct(ProductDraft(name: 'Хлеб', price: 3000), userId: owner.id);
        return (await db.select(db.products).get()).single;
      }))!;
    }

    Future<ProviderContainer> open(WidgetTester tester, Product product, ProductPhotoCamera camera,
        {ProductPhotoPicker? picker}) async {
      _phone(tester);
      final container = ProviderContainer(overrides: [
        databaseProvider.overrideWithValue(db),
        sessionProvider.overrideWith(() => _TestSession(owner)),
        productPhotoDirProvider.overrideWithValue(() async => Directory(p.join(tmp.path, 'product_photos'))),
        productPhotoCameraProvider.overrideWithValue(camera),
        crashLogProvider.overrideWithValue(log),
        if (picker != null) productPhotoPickerProvider.overrideWithValue(picker),
      ]);
      addTearDown(container.dispose);
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp(home: Scaffold(body: ProductEditor(product: product))),
      ));
      await _settleReal(tester);
      return container;
    }

    Future<void> take(WidgetTester tester) async {
      // a message above the button changes the layout: bring it back
      await tester.ensureVisible(find.byKey(_camera));
      await tester.pump();
      await tester.tap(find.byKey(_camera));
      await _settleReal(tester);
    }

    testWidgets('a shot is saved with the product and recorded for sync', (tester) async {
      final p0 = await product(tester);
      final shot = File(p.join(tmp.path, 'cache', 'photo_10.jpg'));
      await tester.runAsync(() async {
        await shot.parent.create(recursive: true);
        await shot.writeAsBytes(_cameraJpeg(1200, 900, orientation: 6));
      });
      var calls = 0;
      final c = await open(tester, p0, () {
        calls++;
        return takePhotoWithDeviceCamera(take: () async => shot.path);
      });
      expect(find.text('Снять фото'), findsOneWidget);
      expect(find.text('Добавить фото'), findsOneWidget);
      await take(tester);
      expect(calls, 1);
      expect(find.text('Заменить'), findsOneWidget, reason: 'the shot is the new photo');
      expect(find.textContaining('Не удалось'), findsNothing);
      expect(shot.existsSync(), isFalse, reason: 'the camera cache file is read once and deleted');
      expect(await tester.runAsync(() => _photoOutbox(db)), isEmpty, reason: 'stored only on save');

      await tester.tap(find.text('Сохранить'));
      // waits for the save to land by the clock: a number of rounds was too
      // short while the full suite loads the machine
      final clock = Stopwatch()..start();
      var outbox = const <(String, String)>[];
      while (clock.elapsed < const Duration(seconds: 60)) {
        await _settleReal(tester, 1);
        // the outbox entry is written right after the photo file
        outbox = (await tester.runAsync(() => _photoOutbox(db)))!;
        if (c.read(productPhotosProvider).imageOf(p0.id) != null && outbox.isNotEmpty) break;
      }
      final file = File(p.join(tmp.path, 'product_photos', '${p0.id}.png'));
      expect(file.existsSync(), isTrue);
      expect(pngSize(file.readAsBytesSync()), (300, 400), reason: 'upright and downscaled');
      expect(outbox, [(p0.id, 'upsert')], reason: 'syncs like any photo');
      expect(logLines(), isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('cancel: no change, no message, nothing logged, the buttons are free again', (tester) async {
      final p0 = await product(tester);
      await open(tester, p0, () => takePhotoWithDeviceCamera(take: () async => null));
      await take(tester);
      expect(find.text('Добавить фото'), findsOneWidget);
      expect(find.text('Заменить'), findsNothing);
      expect(find.textContaining('Не удалось'), findsNothing);
      expect(find.byKey(_settings), findsNothing);
      expect(logLines(), isEmpty);
      expect(tester.widget<PBtn>(find.byKey(_camera)).onPressed, isNotNull);
      expect(tester.widget<PBtn>(find.byKey(const Key('product-photo-pick'))).onPressed, isNotNull);
      await tester.pumpWidget(const SizedBox());
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('one at a time: the gallery waits while the camera is open', (tester) async {
      final p0 = await product(tester);
      var picks = 0;
      await open(tester, p0, () => Future<PickedPhoto?>.delayed(const Duration(seconds: 1)), picker: (_) async {
        picks++;
        return null;
      });
      await tester.ensureVisible(find.byKey(_camera));
      await tester.pump();
      await tester.tap(find.byKey(_camera));
      await tester.pump();
      expect(tester.widget<PBtn>(find.byKey(_camera)).loading, isTrue);
      expect(tester.widget<PBtn>(find.byKey(const Key('product-photo-pick'))).onPressed, isNull);
      await tester.tap(find.byKey(const Key('product-photo-pick')), warnIfMissed: false);
      await tester.pump(const Duration(seconds: 2));
      expect(picks, 0);
      expect(tester.widget<PBtn>(find.byKey(const Key('product-photo-pick'))).onPressed, isNotNull);
      await tester.pumpWidget(const SizedBox());
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('failures: each has its own message and a log line without paths', (tester) async {
      final p0 = await product(tester);
      final missing = p.join(tmp.path, 'Ivanov', 'photo_5.jpg');
      final broken = File(p.join(tmp.path, 'photo_6.jpg'));
      final bomb = File(p.join(tmp.path, 'photo_7.png'));
      await tester.runAsync(() async {
        await broken.writeAsBytes([0xFF, 0xD8, 0xFF, 1, 2, 3]);
        await bomb.writeAsBytes(makePngHeaderOnly(20000, 20000));
      });
      Object? next;
      await open(tester, p0, () => takePhotoWithDeviceCamera(take: () async {
            final n = next;
            if (n is PlatformException) throw n;
            return n as String?;
          }));

      final cases = <(Object, String, String)>[
        (
          PlatformException(code: 'CAMERA_DENIED', message: 'Camera permission denied'),
          'Нет доступа к камере. Разрешите DreamPOS пользоваться камерой в настройках телефона',
          'product photo (camera): open',
        ),
        (
          PlatformException(
              code: 'NO_CAMERA_APP',
              message: 'No Activity found to handle Intent { clip={U(content://x.fileprovider/invoices/photo_4.jpg)} }'),
          'На устройстве нет приложения камеры. Выберите готовое фото из галереи',
          'product photo (camera): open',
        ),
        (
          PlatformException(code: 'BUSY', message: 'A photo is already being taken'),
          'Не удалось открыть камеру. Попробуйте ещё раз',
          'product photo (camera): open',
        ),
        (missing, 'Не удалось прочитать снимок. Снимите ещё раз', 'product photo (camera): read'),
        (broken.path, 'Не удалось прочитать снимок. Снимите ещё раз', 'product photo (camera): decode'),
        (
          bomb.path,
          'Снимок слишком большой: нужно не больше 50 Мп и не больше 12000 пикселей по длинной стороне. '
              'Уменьшите разрешение в настройках камеры и снимите ещё раз',
          'product photo (camera): decode',
        ),
      ];
      for (final (error, message, where) in cases) {
        next = error;
        await take(tester);
        expect(find.text(message), findsOneWidget, reason: '$error');
        expect(find.textContaining('PlatformException'), findsNothing);
        expect(find.textContaining('photo_'), findsNothing, reason: 'no cache file name for a shot');
        final denied = error is PlatformException && error.code == 'CAMERA_DENIED';
        expect(find.byKey(_settings), denied ? findsOneWidget : findsNothing,
            reason: '«Открыть настройки» only for a refused permission');
        expect(find.text('Заменить'), findsNothing, reason: 'nothing changed');
        expect(logLines().last['kind'], CrashKinds.handled);
        expect(logLines().last['message'], contains(where));
        expect(tester.widget<PBtn>(find.byKey(_camera)).onPressed, isNotNull, reason: 'free again');
        expect(tester.takeException(), isNull, reason: 'no overflow at 390 px');
      }
      expect(logLines(), hasLength(cases.length));
      final all = jsonEncode(logLines());
      expect(all, isNot(contains('Ivanov')));
      expect(all, isNot(contains('content://')));
      expect(all, isNot(contains(tmp.path.replaceAll(r'\', r'\\'))));
      expect(all, isNot(contains(tmp.path)));

      // the settings button opens the system page (a no-op off Android)
      next = PlatformException(code: 'CAMERA_DENIED');
      await take(tester);
      await tester.ensureVisible(find.byKey(_settings));
      await tester.pump();
      await tester.tap(find.byKey(_settings));
      await tester.pump();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('uz: the button and a failure lay out at 390 px', (tester) async {
      L.setCurrent('uz');
      final p0 = await product(tester);
      await open(tester, p0,
          () => takePhotoWithDeviceCamera(take: () async => throw PlatformException(code: 'CAMERA_DENIED')));
      expect(find.text('Suratga olish'), findsOneWidget);
      await take(tester);
      expect(
          find.text('Kameraga ruxsat yoʻq. Telefon sozlamalarida DreamPOS ga kameradan foydalanishga ruxsat bering'),
          findsOneWidget);
      expect(find.text('Sozlamalarni ochish'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  });
}
