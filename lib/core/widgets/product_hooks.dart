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

/// A phone's name as the catalog's phone chips read it (memory / RAM in any
/// UI language, `readPhoneName`): the model and (heading, value) rows for
/// memory, RAM and colour; null when the chips did not write the name. The
/// till and the receipt form use it to offer «Сканируйте IMEI» for phones
/// (`ImeiRules.looksLikePhone`), the IMEI card to show the specs; wired by
/// lib/app (null: no phone is recognised by its name).
typedef PhoneNameReader = ({String model, List<(String, String)> parts})? Function(String name);

final phoneNameReaderProvider = Provider<PhoneNameReader?>((_) => null);

/// What the till's «Сканируйте IMEI» gave: the IMEI (15 digits) of one
/// phone, or «Без IMEI» ([skipped], audited with the sale).
typedef ImeiAtSale = ({String? imei, bool skipped});

/// What the goods receipt's «Сканируйте IMEI» gave: each phone's IMEI 1
/// and optional IMEI 2, or «Без IMEI» ([skipped], audited with the
/// receipt).
typedef ImeiScanned = ({List<(String, String?)> imeis, bool skipped});

/// What a scan of an IMEI in the till's search field found: the product to
/// sell with that IMEI, [handled] alone when a warning was already shown
/// (sold, written off, blocked…), or nothing (not a known IMEI: the search
/// goes on with the barcodes).
typedef ImeiScanAtSale = ({Product? product, String? imei, bool handled});

/// The IMEI screens of phone shops (lib/features/stock/imei_*.dart) for the
/// catalog, the till and the sales journal, which may not import the stock
/// feature. Wired by lib/app for every signed-in user (each screen checks
/// its own rights: cost only with «Видеть себестоимость», «Добавить IMEI»
/// with the right to receive goods).
class ImeiHooks {
  const ImeiHooks({
    required this.openCard,
    required this.openLookup,
    required this.addToStock,
    required this.askAtSale,
    required this.scanAtSale,
    required this.askAtReceipt,
  });

  /// The card of the phone [unitId] (status, received, sold, history).
  final Future<void> Function(BuildContext context, String unitId) openCard;

  /// «Узнать по IMEI»: a field and the camera; [query] typed in first.
  final Future<void> Function(BuildContext context, {String? query}) openLookup;

  /// «Добавить IMEI» for phones of [product] already in stock.
  final Future<void> Function(BuildContext context, WidgetRef ref, Product product) addToStock;

  /// The till's «Сканируйте IMEI» for one phone of [product] ([mandatory]:
  /// no «Без IMEI»); [taken] = IMEIs already in the receipt, [sameProduct]
  /// = those of [product] (phones from before IMEIs among them count
  /// against the phones without an IMEI); [prefill]: an IMEI read with the
  /// product's barcode (checked at once). Null when cancelled.
  final Future<ImeiAtSale?> Function(BuildContext context, WidgetRef ref, Product product,
      {required bool mandatory, Set<String> taken, Set<String> sameProduct, String? prefill}) askAtSale;

  /// An IMEI ([digits], checked) scanned into the till's search field.
  final Future<ImeiScanAtSale> Function(BuildContext context, WidgetRef ref, String digits, {Set<String> taken})
      scanAtSale;

  /// The goods receipt's «Сканируйте IMEI» for [total] phones of [product]
  /// (receiving a purchase order); [initial] already scanned, [taken] =
  /// IMEIs of the document's other lines. Null when closed.
  final Future<ImeiScanned?> Function(BuildContext context, WidgetRef ref, Product product,
      {required int total, List<(String, String?)> initial, Set<String> taken}) askAtReceipt;
}

final imeiHooksProvider = Provider<ImeiHooks?>((_) => null);
