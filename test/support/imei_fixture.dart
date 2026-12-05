// IMEI test helpers: valid IMEIs, phones, phone shop on, the posting calls
// the screens make (receipt with IMEIs, sale / void / return of a phone).
import 'package:drift/drift.dart';
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/platform/subscription.dart';
import 'package:dreampos/modules/m06_stock/domain/imei/imei_number.dart';
import 'package:dreampos/modules/m07_purchasing/domain/receipt_service.dart';
import 'package:dreampos/modules/m08_pos/domain/sale_service.dart';

/// A valid IMEI (Luhn check digit added) made from [n].
String imeiOf(int n, {String prefix = '35'}) {
  final body = '$prefix${'$n'.padLeft(12, '0')}';
  var sum = 0;
  for (var i = 0; i < body.length; i++) {
    var d = body.codeUnitAt(body.length - 1 - i) - 0x30;
    if (i.isEven) {
      d *= 2;
      if (d > 9) d -= 9;
    }
    sum += d;
  }
  return '$body${(10 - sum % 10) % 10}';
}

/// Switches the store feature «Магазин телефонов» on (or off) for [db], the
/// way the app's subscription gate carries it.
void setPhoneShop(AppDatabase db, bool on) => SubscriptionGate.install(
    db,
    SubscriptionGate(
        CachedSubscription(
            storeId: 's',
            subscription: StoreSubscription(tariff: Tariff.pilot, features: {SubFeature.phoneShop: on}),
            fetchedAt: DateTime.now().toUtc()),
        storeId: 's'));

/// A phone product (stock 0 unless [stock]).
Future<Product> phoneProduct(AppDatabase db, String name, {int price = 500000, int cost = 300000, double stock = 0}) async {
  final id = newId();
  await db.into(db.products).insert(ProductsCompanion.insert(
        id: id,
        name: name,
        price: price,
        costPrice: Value(cost),
        stockQty: Value(stock),
      ));
  if (stock != 0) {
    // the stock as a movement, so the ledger and the cache agree
    await db.into(db.stockMovements).insert(StockMovementsCompanion.insert(
        id: newId(), productId: id, type: 'adjustment', qty: stock, qtyAfter: stock, refType: const Value('manual')));
  }
  return (db.select(db.products)..where((p) => p.id.equals(id))).getSingle();
}

/// Posts a receipt of [imeis] (one phone each) of [productId] at [cost].
Future<PostedReceipt> receivePhones(AppDatabase db, String productId, List<String> imeis,
        {int cost = 300000, String? userId, List<String?>? imei2}) =>
    ReceiptService(db).post(lines: [
      ReceiptLineInput(
        productId: productId,
        qty: imeis.length.toDouble(),
        unitCost: cost,
        imeis: [for (var i = 0; i < imeis.length; i++) ImeiPair(imeis[i], imei2?[i])],
      ),
    ], userId: userId);

/// Sells the phone [imei] of [productId] (cash).
Future<CheckoutResult> sellPhone(AppDatabase db, String productId, String? imei,
        {required String cashierId,
        String? shiftId,
        int price = 500000,
        String? customerId,
        bool skipped = false,
        DateTime? now}) =>
    SaleService(db).checkout(CheckoutRequest(
      lines: [CheckoutLine(productId: productId, qty: 1, unitPrice: price, imei: imei, imeiSkipped: skipped)],
      payments: [PaymentInput('cash', price)],
      cashierId: cashierId,
      shiftId: shiftId,
      customerId: customerId,
      now: now,
    ));
