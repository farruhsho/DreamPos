import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/database.dart';

/// Product editor hooks (dependency inversion, plan_final §3 / G7).
///
/// Stock screens (lib/features/stock) offer «Создать товар» for an unknown
/// barcode and «Изменить» on a found product, but may not import the catalog
/// editor (features-isolation, tool/arch_allow.txt). lib/app wires the real
/// editor in `appHookOverrides`; the value is null (and the buttons are
/// hidden) when the signed-in user has no «Редактирование товаров» right:
/// catalog writes have no service-level guard yet, so this check is the guard.

/// Opens the new-product editor with [barcode] / [name] prefilled; the
/// created product's id (or an existing one the user picked in the
/// «похожий товар» warning), or null when cancelled.
typedef ProductCreator = Future<String?> Function(BuildContext context, {String? barcode, String? name});

/// Opens the editor of [product]; the product's id when saved.
typedef ProductEditorHook = Future<String?> Function(BuildContext context, Product product);

final productCreatorProvider = Provider<ProductCreator?>((_) => null);

final productEditorProvider = Provider<ProductEditorHook?>((_) => null);

/// Opens the price tag printing (a phone's specs included) for [ids]: the
/// phone's product lookup prints without importing the catalog (the owner,
/// 2026-12-05). Wired by lib/app for everyone who may see products.
typedef PriceLabelsHook = Future<void> Function(BuildContext context, Set<String> ids);

final priceLabelsProvider = Provider<PriceLabelsHook?>((_) => null);

/// Opens «Печать характеристик» (the spec card: A4 / A5 / A6, preview and
/// print) for [product]: the phone's product lookup prints it next to the
/// price tag without importing the catalog (agreed with 1.1.8, 2026-12-05).
/// Printing changes nothing: wired by lib/app for everyone signed in.
typedef SpecCardHook = Future<void> Function(BuildContext context, Product product);

final specCardProvider = Provider<SpecCardHook?>((_) => null);
