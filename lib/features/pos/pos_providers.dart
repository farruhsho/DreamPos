// Read-side providers of the POS screen (live drift streams + live quote).
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/db/catalog_reads.dart';
import '../../core/db/database.dart';
import '../../core/money.dart';
import '../../core/providers.dart';
import '../../modules/m11_marketing/domain/pricing.dart';
import '../../modules/m01_tenancy/domain/settings_logic.dart';
import '../../modules/m08_pos/application/cart_controller.dart';
import '../../modules/m08_pos/application/providers.dart';

/// Special category filter values.
const kFavorites = '__fav__';

typedef ProductFilter = ({String query, String? categoryId});

final posCategoriesProvider = StreamProvider<List<Category>>((ref) {
  final db = ref.watch(databaseProvider);
  return (db.select(db.categories)
        ..where((c) => c.deletedAt.isNull())
        ..orderBy([(c) => OrderingTerm.asc(c.sortOrder), (c) => OrderingTerm.asc(c.name)]))
      .watch();
});

final posHasFavoritesProvider = StreamProvider<bool>((ref) {
  final db = ref.watch(databaseProvider);
  return CatalogReads(db)
      .watch(where: 'p.deleted_at IS NULL AND p.is_active = 1 AND p.is_favorite = 1', limit: 1)
      .map((l) => l.isNotEmpty);
});

/// Live product grid: filtered by text query and category / favorites.
final posProductsProvider =
    StreamProvider.family<List<Product>, ProductFilter>((ref, f) {
  final db = ref.watch(databaseProvider);
  final q = f.query.trim();
  // v8: SKU of the default variant, live barcodes (E5 G3, CatalogReads)
  final where = ['p.deleted_at IS NULL AND p.is_active = 1'];
  final args = <Object?>[];
  if (f.categoryId == kFavorites) {
    where.add('p.is_favorite = 1');
  } else if (f.categoryId != null) {
    where.add('p.category_id = ?');
    args.add(f.categoryId);
  }
  if (q.isNotEmpty) {
    final like = '%${q.replaceAll('%', '').replaceAll('_', '')}%';
    where.add('(p.name LIKE ? OR ${CatalogSql.sku()} LIKE ? OR ${CatalogSql.hasBarcode()} OR '
        '${CatalogSql.barcodeLike()})');
    args.addAll([like, like, q, '$q%']);
  }
  return CatalogReads(db).watch(
      where: where.join(' AND '), args: args, orderBy: 'p.is_favorite DESC, p.name', limit: q.isEmpty ? 240 : 120);
});

/// Live product rows for the products currently in the cart (stock warnings).
final cartProductsProvider = StreamProvider<Map<String, Product>>((ref) {
  final ids = ref.watch(cartProvider.select((c) => c.lines.map((l) => l.productId).toSet().join(',')));
  final db = ref.watch(databaseProvider);
  if (ids.isEmpty) return Stream.value(const {});
  final set = ids.split(',').toSet();
  return CatalogReads(db)
      .watch(where: 'p.id IN (${List.filled(set.length, '?').join(', ')})', args: [...set])
      .map((l) => {for (final p in l) p.id: p});
});

/// Live attached customer (balances change after sales/payments).
final cartCustomerProvider = StreamProvider<Customer?>((ref) {
  final id = ref.watch(cartProvider.select((c) => c.customerId));
  if (id == null) return Stream.value(null);
  final db = ref.watch(databaseProvider);
  return (db.select(db.customers)..where((c) => c.id.equals(id))).watchSingleOrNull();
});

/// Active staff for the seller (consultant) selector.
final posActiveUsersProvider = StreamProvider<List<User>>((ref) {
  final db = ref.watch(databaseProvider);
  return (db.select(db.users)
        ..where((u) => u.deletedAt.isNull() & u.isActive.equals(true))
        ..orderBy([(u) => OrderingTerm.asc(u.name)]))
      .watch();
});

/// Live price quote of the cart — re-computed only when pricing inputs change.
/// Riverpod discards results of superseded computations, so a slow quote
/// never overwrites a newer one.
final cartQuoteProvider = FutureProvider<PricingResult?>((ref) async {
  ref.watch(cartProvider.select((c) => c.pricingSignature));
  final cart = ref.read(cartProvider);
  if (cart.isEmpty) return null;
  final svc = ref.watch(saleServiceProvider);
  return svc.quote(cart.toRequest(cashierId: ''));
});

/// Whether selling is possible: an open shift exists or shifts are not
/// required. While the shift stream is still loading we assume "yes" to
/// avoid flashing the banner; checkout validates the shift anyway.
final posCanSellProvider = Provider<bool>((ref) {
  final requireShift = ref.watch(settingProvider('require_shift')) != '0';
  if (!requireShift) return true;
  final shift = ref.watch(currentShiftProvider);
  if (shift.isLoading && !shift.hasValue) return true;
  return shift.value != null;
});

/// Quick-tender denominations (minor units): the `pos_banknotes` setting when
/// it holds valid values, otherwise the defaults of the current currency.
List<int> posBanknotes(String? stored) {
  final list = decodeBanknotes(stored).toSet().toList()..sort();
  return list.isNotEmpty ? list : defaultBanknotes(Money.currency);
}

final posBanknotesProvider = Provider<List<int>>(
    (ref) => posBanknotes(ref.watch(settingProvider(SettingKeys.posBanknotes))));

/// Register bound to this device (Settings > Кассы, shared_preferences).
/// Null when nothing is bound or the register was deleted / deactivated.
/// Read at the moment of use, so a change in Settings applies at once.
Future<String?> resolveDeviceRegisterId(AppDatabase db) async {
  String? id;
  try {
    id = (await SharedPreferences.getInstance()).getString(deviceRegisterPrefKey);
  } catch (_) {
    return null;
  }
  if (id == null || id.isEmpty) return null;
  final r = await (db.select(db.registers)
        ..where((t) => t.id.equals(id!) & t.deletedAt.isNull() & t.isActive.equals(true)))
      .getSingleOrNull();
  return r?.id;
}

/// Text typed / scanned while a dialog (sale success) was on top of the POS.
/// The screen puts it into the search field and submits it when [submit].
typedef ScanForward = ({String text, bool submit});

class ScanForwardNotifier extends Notifier<ScanForward?> {
  @override
  ScanForward? build() => null;

  void forward(String text, {required bool submit}) => state = (text: text, submit: submit);
  void consumed() => state = null;
}

final posScanForwardProvider =
    NotifierProvider<ScanForwardNotifier, ScanForward?>(ScanForwardNotifier.new);
