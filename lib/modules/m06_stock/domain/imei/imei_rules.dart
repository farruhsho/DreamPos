// When the till and the receipt form ask for IMEIs (pure decisions the UI
// calls; the sale poster enforces [ImeiPrompt.required] on its own).
//
// Owner's rule (spec «Маркер»): a phone shop (store feature `phone_shop`,
// set by the platform owner) records IMEIs per phone. A product is
// IMEI-tracked once it has an `imei_units` row (the shop started recording
// IMEIs for it — synced data, the same on every register; v8 maps it to
// `products.tracking = 'serial'`):
//  * tracked product in a phone shop → IMEI REQUIRED at sale
//    (`serial_required`), one sale line per phone;
//  * a product whose name the phone chips wrote ([looksLikePhone], M04
//    `readPhoneName`) but without units → the till OFFERS «Сканируйте IMEI»
//    with «Без IMEI»; skipping writes an audit row (`serial.status_change`,
//    details `imei_skipped`, through `CheckoutLine.imeiSkipped`). The name
//    alone is not enough to require it: it also matches «Карта памяти,
//    64 ГБ», laptops and Wi-Fi tablets;
//  * anything else, or a store without `phone_shop` → nothing.
//
// Mixed fleet: registers still on 1.1.8 sell without any of this. The
// requirement only holds on registers with this build; see the report of
// the IMEI branch for the proposed gate (appcast minVersion).
import '../../../../core/platform/subscription.dart' show SubFeature, SubscriptionGate;
import '../../../m04_catalog/domain/phone_specs.dart';

/// What the till / receipt form does about IMEIs for one product.
enum ImeiPrompt {
  /// Nothing (not a phone shop, or not a phone).
  none,

  /// «Сканируйте IMEI» with «Без IMEI» (skipping is audited at sale).
  offer,

  /// The IMEI must be scanned (the sale is refused without it).
  required,
}

abstract final class ImeiRules {
  /// The till's decision for one product.
  static ImeiPrompt atSale({required bool phoneShop, required bool tracked, required bool looksLikePhone}) {
    if (!phoneShop) return ImeiPrompt.none;
    if (tracked) return ImeiPrompt.required;
    return looksLikePhone ? ImeiPrompt.offer : ImeiPrompt.none;
  }

  /// The receipt form's decision for one product line: a phone shop scans
  /// the IMEIs of tracked products and offers it for phone-named ones (a
  /// receipt is never refused without them: phones received without IMEIs
  /// get them later, «Добавить IMEI», or at the till).
  static ImeiPrompt atReceipt({required bool phoneShop, required bool tracked, required bool looksLikePhone}) =>
      !phoneShop ? ImeiPrompt.none : (tracked || looksLikePhone ? ImeiPrompt.offer : ImeiPrompt.none);

  /// True when [name] was written by the phone chips (memory / RAM in any
  /// of [labelSets], see `readPhoneName`).
  static bool looksLikePhone(String name, List<PhoneSpecLabels> labelSets) => readPhoneName(name, labelSets) != null;

  /// The store feature `phone_shop` as the database's subscription gate
  /// knows it (the same cache the UI's `phoneShopProvider` reads; off when
  /// no gate is installed, and when the cache belongs to another store than
  /// the gate's — a store just joined, not read yet).
  static bool phoneShopOn(Object db) {
    final gate = SubscriptionGate.of(db);
    final cache = gate?.cache;
    if (gate == null || cache == null || cache.storeId != gate.storeId) return false;
    return cache.subscription?.feature(SubFeature.phoneShop) ?? false;
  }
}
