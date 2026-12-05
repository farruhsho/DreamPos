// Screenshots of «Снять фото» in the product editor: a phone (390x844) and
// a 1024x768 tablet as Android (the button, a refused camera with «Открыть
// настройки», a taken photo), a 1024x768 and a 1440x900 Windows computer
// (no camera button). ru and uz; any render error (overflow) fails.
// Run: SCREENSHOTS=1 flutter test test/features/products/photo_camera_ux_screens_test.dart
import 'dart:async';

import 'package:dreampos/features/catalog/product_photo_field.dart';
import 'package:dreampos/l10n/l10n.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/png_fixture.dart';
import '../../ux/harness.dart';

void main() {
  for (final lang in ['ru', 'uz']) {
    testWidgets('product photo camera ux screens ($lang)', (tester) async {
      Future<PickedPhoto?> shot() async =>
          PickedPhoto('camera.jpg', makeTestPng(900, 1200, from: 0xF59E0B, to: 0x7C2D12));
      Future<PickedPhoto?> Function() camera = () async => throw const PhotoPickException(PhotoPickFailure.cameraDenied);
      final h = await UxHarness.start(tester, locale: lang, overrides: [
        // the device decides: Android has the camera, Windows does not
        productPhotoCameraProvider
            .overrideWith((ref) => defaultTargetPlatform == TargetPlatform.android ? () => camera() : null),
      ]);
      final l = L.of(h.locale);
      final problems = <String>[];
      Future<void> capture(String name) async {
        // the whole photo block in sight (a message above changes the layout)
        final preview = find.byKey(const Key('product-photo-preview'));
        if (preview.evaluate().isNotEmpty) {
          unawaited(Scrollable.ensureVisible(tester.element(preview), alignment: 0.1));
          await h.settle();
        }
        final e = await h.shot(name);
        if (e.isNotEmpty) problems.add('${h.sizeName} $name: ${e.first.split('\n').first}');
      }

      Future<void> tap(Finder f) async {
        await tester.ensureVisible(f);
        await tester.tap(f, warnIfMissed: false);
        await h.settle();
      }

      Future<void> openEditor(bool phone) async {
        await h.go('/products');
        await h.settle();
        if (phone) {
          await tap(find.byType(FloatingActionButton));
        } else {
          await tap(find.text(l.prodNewProduct).first);
        }
        await tester.scrollUntilVisible(find.byKey(const Key('product-photo-pick')), 200,
            scrollable: find.descendant(of: find.byType(Form).last, matching: find.byType(Scrollable)).first);
        await h.settle();
      }

      // the editor's own close asks about the unsaved photo: the route is
      // simply popped (screenshots only)
      Future<void> closeEditor() async {
        final form = find.byType(Form);
        if (form.evaluate().isEmpty) return;
        Navigator.of(tester.element(form.last)).pop();
        await h.settle();
        expect(find.byKey(const Key('product-photo-preview')), findsNothing, reason: 'editor closed');
      }

      for (final (size, android) in [('phone', true), ('tablet', true), ('tablet', false), ('desktop', false)]) {
        if (size == 'tablet' && android) {
          // after the phone: already Android, only the window grows
          tester.view.physicalSize = uxSizes[size]!;
          tester.view.devicePixelRatio = 1;
          h.sizeName = 'tablet_android';
        } else {
          h.setSize(size);
        }
        expect(defaultTargetPlatform, android ? TargetPlatform.android : TargetPlatform.windows);
        h.container.invalidate(productPhotoCameraProvider);
        await h.settle();
        await openEditor(size == 'phone');
        final button = find.byKey(const Key('product-photo-camera'));
        expect(button, android ? findsOneWidget : findsNothing, reason: '${h.sizeName}: camera only on Android');
        await capture('products_photo_camera');
        if (android) {
          camera = () async => throw const PhotoPickException(PhotoPickFailure.cameraDenied);
          await tap(button);
          expect(find.text(l.prodPhotoErrCameraDenied), findsOneWidget);
          expect(find.text(l.coreScanOpenSettings), findsOneWidget);
          await capture('products_photo_camera_denied');
          camera = () async => throw const PhotoPickException(PhotoPickFailure.tooLarge);
          await tap(button);
          await capture('products_photo_camera_too_large');
          camera = shot;
          await tap(button);
          for (var i = 0; i < 20 && find.text(l.prodPhotoReplace).evaluate().isEmpty; i++) {
            await h.settle(2);
          }
          expect(find.text(l.prodPhotoReplace), findsOneWidget, reason: 'the shot is the new photo');
          await capture('products_photo_camera_taken');
        }
        await closeEditor();
      }
      await h.finish();
      expect(problems, isEmpty);
    }, skip: !screenshotsEnabled, timeout: const Timeout(Duration(minutes: 8)));
  }
}
