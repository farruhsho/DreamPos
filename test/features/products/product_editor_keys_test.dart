// Product editor as a desktop dialog (Windows, mouse): Ctrl+S / Esc after a
// click outside a text field (the photo button, blank space), and the
// "nothing happens" save with a required field below the fold (scrolled to,
// focused, named in a toast drawn inside the dialog).
import 'dart:io';

import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/design/design.dart' show DdTextField;
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/core/widgets/widgets.dart' show MoneyField;
import 'package:dreampos/features/catalog/product_editor.dart';
import 'package:dreampos/features/catalog/product_photo_field.dart';
import 'package:dreampos/modules/m03_access/domain/auth_service.dart';
import 'package:dreampos/modules/m04_catalog/application/product_photo_store.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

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

Future<void> _ctrlS(WidgetTester t) async {
  await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await t.sendKeyEvent(LogicalKeyboardKey.keyS);
  await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
}

final _windows = TargetPlatformVariant.only(TargetPlatform.windows);

void main() {
  late Directory tmp;
  late AppDatabase db;
  late ProviderContainer container;

  Future<void> open(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tmp = (await tester.runAsync(() => Directory.systemTemp.createTemp('dreampos_editor_keys')))!;
    addTearDown(() => tmp.deleteSync(recursive: true));
    db = memoryDb();
    addTearDown(db.close);
    final owner = await AuthService(db).createUser(name: 'Owner', role: Role.owner, pin: '2580');
    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        sessionProvider.overrideWith(() => _TestSession(owner)),
        productPhotoDirProvider.overrideWithValue(() async => Directory(p.join(tmp.path, 'photos'))),
        // the dialog is cancelled
        productPhotoPickerProvider.overrideWithValue((_) async => null),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (c) => TextButton(onPressed: () => openProductEditor(c), child: const Text('open')),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await _settle(tester);
    expect(find.byType(Dialog), findsOneWidget);
  }

  Finder priceInput() => find.descendant(
    of: find.ancestor(of: find.text('Розничная цена *'), matching: find.byType(MoneyField)).first,
    matching: find.byType(EditableText),
  );

  Future<int> productCount(WidgetTester t) async => (await t.runAsync(() => db.select(db.products).get()))!.length;

  testWidgets('Ctrl+S saves after a mouse click on the photo button (focus left the text field)', (tester) async {
    await open(tester, const Size(1280, 720));
    await tester.enterText(find.byType(EditableText).first, 'Хлеб');
    await tester.enterText(priceInput(), '5000');
    await tester.pump();
    await tester.ensureVisible(find.byKey(const Key('product-photo-pick')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('product-photo-pick')), kind: PointerDeviceKind.mouse);
    await _settle(tester);
    expect(
      FocusManager.instance.primaryFocus?.context?.widget,
      isNot(isA<EditableText>()),
      reason: 'the click moved the focus out of the text field',
    );
    await _ctrlS(tester);
    await _settle(tester, 60);
    expect(await productCount(tester), 1);
    expect(find.byType(ProductEditor), findsNothing, reason: 'the editor closed');
    await tester.pumpWidget(const SizedBox());
  }, variant: _windows);

  testWidgets('Ctrl+S in the price field saves; a quick second Ctrl+S makes no duplicate', (tester) async {
    await open(tester, const Size(1280, 720));
    await tester.enterText(find.byType(EditableText).first, 'Хлеб');
    await tester.enterText(priceInput(), '5000');
    await tester.pump();
    await _ctrlS(tester);
    await _ctrlS(tester);
    await _settle(tester, 60);
    expect(await productCount(tester), 1);
    expect(find.byType(ProductEditor), findsNothing);
    await tester.pumpWidget(const SizedBox());
  }, variant: _windows);

  testWidgets('Esc after a click on blank space closes the editor', (tester) async {
    await open(tester, const Size(1280, 720));
    // the dialog title: not focusable, takes the focus out of the name field
    await tester.tap(find.text('Новый товар'), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus?.context?.widget, isNot(isA<EditableText>()));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await _settle(tester);
    expect(find.byType(ProductEditor), findsNothing);
    await tester.pumpWidget(const SizedBox());
  }, variant: _windows);

  for (final size in const [Size(1280, 720), Size(1707, 1000)]) {
    testWidgets('empty price below the fold ($size): scrolled to, focused, named in a toast that covers neither '
        'the field nor its error', (tester) async {
      await open(tester, size);
      await tester.enterText(find.byType(EditableText).first, 'Хлеб');
      await tester.pump();
      final dialog = tester.getRect(find.byType(Dialog));
      await tester.tap(find.text('Создать товар'), kind: PointerDeviceKind.mouse);
      await _settle(tester);

      final error = find.text('Обязательное поле');
      expect(error, findsOneWidget);
      final errorRect = tester.getRect(error);
      expect(errorRect.top, greaterThan(dialog.top));
      expect(errorRect.bottom, lessThan(dialog.bottom - 60), reason: 'the error is on screen, above the footer');
      final focused = FocusManager.instance.primaryFocus;
      expect(tester.widget<EditableText>(priceInput()).focusNode, same(focused), reason: 'the price field has focus');

      final toast = find.text('Проверьте поле «Розничная цена»');
      expect(toast, findsOneWidget);
      expect(
        find.descendant(of: find.byType(Dialog), matching: toast),
        findsOneWidget,
        reason: 'drawn inside the dialog, not under the barrier',
      );
      final hit = tester.hitTestOnBinding(tester.getCenter(toast));
      final toastBox = tester.renderObject(toast);
      expect(hit.path.any((e) => identical(e.target, toastBox)), isTrue, reason: 'nothing covers the toast');
      final toastRect = tester.getRect(find.byType(SnackBar));
      final fieldRect = tester.getRect(
        find.ancestor(of: find.text('Розничная цена *'), matching: find.byType(MoneyField)).first,
      );
      expect(toastRect.overlaps(fieldRect), isFalse, reason: 'the toast does not cover the price field');
      expect(toastRect.overlaps(errorRect), isFalse, reason: 'the toast does not cover the error line');
      final viewport = tester.getRect(
        find.descendant(of: find.byType(ProductEditor), matching: find.byType(SingleChildScrollView)).first,
      );
      expect(fieldRect.top, greaterThanOrEqualTo(viewport.top));
      expect(errorRect.bottom, lessThanOrEqualTo(viewport.bottom), reason: 'the error line is not cut off');
      expect(errorRect.bottom, lessThan(toastRect.top), reason: 'the field and its error sit above the toast');
      expect(await productCount(tester), 0);
      expect(find.byType(AlertDialog), findsNothing, reason: 'no zero-price confirm');
      // the button still works: fill the price and save
      await tester.enterText(priceInput(), '5000');
      await tester.tap(find.text('Создать товар'), kind: PointerDeviceKind.mouse);
      await _settle(tester, 60);
      expect(await productCount(tester), 1);
      await tester.pumpWidget(const SizedBox());
    }, variant: _windows);
  }

  testWidgets('a field scrolled out of sight is still validated (no lazy list)', (tester) async {
    await open(tester, const Size(1000, 600));
    await tester.enterText(find.byType(EditableText).first, 'Хлеб');
    await tester.enterText(priceInput(), '5000');
    final warranty = find.descendant(
      of: find.byWidgetPredicate((w) => w is DdTextField && w.label == 'Гарантия'),
      matching: find.byType(EditableText),
    );
    await tester.ensureVisible(warranty);
    await tester.enterText(warranty, '999');
    await tester.pump();
    // back to the top: the warranty field is far below the fold
    await tester.ensureVisible(find.byType(EditableText).first);
    await _settle(tester, 5);
    await tester.tap(find.text('Создать товар'), kind: PointerDeviceKind.mouse);
    await _settle(tester);
    expect(find.text('От 0 до 240 месяцев'), findsOneWidget);
    expect(tester.widget<EditableText>(warranty).focusNode, same(FocusManager.instance.primaryFocus));
    expect(await productCount(tester), 0);
    await tester.pumpWidget(const SizedBox());
  }, variant: _windows);
}
