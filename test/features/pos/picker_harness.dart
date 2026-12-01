// Shared setup of the till picker tests: the POS screen on an in-memory
// store, with photos in a temp folder and mocked SharedPreferences.
import 'dart:io';

import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/providers.dart';
import 'package:dreampos/features/pos/pos_screen.dart';
import 'package:dreampos/modules/m04_catalog/application/product_photo_store.dart';
import 'package:dreampos/modules/m08_pos/application/parked_carts.dart' show parkedCartsFileProvider;
import 'package:drift/drift.dart' show Value;
import 'package:flutter/foundation.dart' hide Category;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';

class PickerTestSession extends SessionNotifier {
  PickerTestSession(this.user);
  final User user;
  @override
  Session? build() => Session(user);
}

/// Real IO (drift streams, files) between frames.
Future<void> settlePicker(WidgetTester tester, [int rounds = 10]) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// A category row.
Future<Category> addCategory(AppDatabase db, String name, {String? parentId, int color = 0xFF2563EB, int sort = 0}) async {
  final id = newId();
  await db.into(db.categories).insert(CategoriesCompanion.insert(
        id: id,
        name: name,
        parentId: Value(parentId),
        color: Value(color),
        sortOrder: Value(sort),
      ));
  return (db.select(db.categories)..where((c) => c.id.equals(id))).getSingle();
}

class PickerApp {
  PickerApp(this.tester, this.f, this.container, this.photos);
  final WidgetTester tester;
  final Fixture f;
  final ProviderContainer container;
  final Directory photos;

  /// Pumps the POS screen [size] big (DPR 1). [desktop] emulates Windows
  /// (scanner refocus, key hints); reset by [close].
  static Future<PickerApp> pump(
    WidgetTester tester,
    Fixture f, {
    Size size = const Size(1400, 900),
    bool desktop = false,
    double textScale = 1,
    double keyboard = 0,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    if (keyboard > 0) tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    if (desktop) debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final photos = (await tester.runAsync(() => Directory.systemTemp.createTemp('picker_photos')))!;
    final container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(f.db),
      sessionProvider.overrideWith(() => PickerTestSession(f.owner)),
      productPhotoDirProvider.overrideWithValue(() async => photos),
      parkedCartsFileProvider.overrideWithValue(() async => null),
    ]);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: PosScreen()),
    ));
    await settlePicker(tester);
    return PickerApp(tester, f, container, photos);
  }

  Future<void> resize(Size size) async {
    tester.view.physicalSize = size;
    await settlePicker(tester, 4);
  }

  Future<void> close() async {
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    debugDefaultTargetPlatformOverride = null;
    await tester.pump(const Duration(seconds: 2));
    await tester.runAsync(() async {
      await f.db.close().timeout(const Duration(seconds: 5), onTimeout: () {});
      if (await photos.exists()) await photos.delete(recursive: true);
    });
    await tester.pump(const Duration(seconds: 1));
  }
}
