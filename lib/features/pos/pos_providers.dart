// Read-side providers of the POS screen (live drift streams + live quote).
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/db/database.dart';
import '../../core/db/text_search.dart';
import '../../core/db/db_location.dart';
import '../../core/money.dart';
import '../../core/providers.dart';
import '../../modules/m11_marketing/domain/pricing.dart';
import '../../modules/m01_tenancy/domain/settings_logic.dart';
import '../../modules/m08_pos/application/cart_controller.dart';
import '../../modules/m08_pos/application/providers.dart';

/// Special category filter values.
const kFavorites = '__fav__';

/// Order of the picker products.
enum PosSort { nameAsc, nameDesc, priceAsc, priceDesc }

/// How the picker shows products (OptomStroy «Сетка / Список / Компакт»).
enum PosPickerView { grid, list, table }

/// One page of the picker (products shown before «load more»).
const kPosPage = 240;

/// One page while a search query is typed.
const kPosSearchPage = 120;

/// Picker filter, a provider family key (records are value-equal).
/// [limit] grows by a page on scroll; [inStock] hides goods that are out.
typedef ProductFilter = ({String query, String? categoryId, bool inStock, PosSort sort, int limit});

/// A filter with the default options for [query] and [categoryId].
ProductFilter posFilter({
  String query = '',
  String? categoryId,
  bool inStock = false,
  PosSort sort = PosSort.nameAsc,
  int? limit,
}) =>
    (
      query: query,
      categoryId: categoryId,
      inStock: inStock,
      sort: sort,
      limit: limit ?? (query.trim().isEmpty ? kPosPage : kPosSearchPage),
    );

final posCategoriesProvider = StreamProvider<List<Category>>((ref) {
  final db = ref.watch(databaseProvider);
  return (db.select(db.categories)
        ..where((c) => c.deletedAt.isNull())
        ..orderBy([(c) => OrderingTerm.asc(c.sortOrder), (c) => OrderingTerm.asc(c.name)]))
      .watch();
});

/// Categories as a tree (built in memory from `parentId`, no schema
/// change). A category whose parent is missing or deleted is a root; a
/// parent cycle is cut at its first member (by sort order and name), so
/// every category is reachable and walks always end.
class PosCategoryTree {
  factory PosCategoryTree(List<Category> all) {
    int cmp(Category a, Category b) {
      final s = a.sortOrder.compareTo(b.sortOrder);
      if (s != 0) return s;
      final n = a.name.toLowerCase().compareTo(b.name.toLowerCase());
      return n != 0 ? n : a.id.compareTo(b.id);
    }

    final sorted = [...all]..sort(cmp);
    final byId = {for (final c in sorted) c.id: c};
    final parent = <String, String?>{
      for (final c in sorted)
        c.id: (c.parentId != null && c.parentId != c.id && byId.containsKey(c.parentId)) ? c.parentId : null,
    };
    // cut cycles: walk up from each node; a node met twice closes a cycle
    final done = <String>{};
    for (final c in sorted) {
      final path = <String>[];
      final onPath = <String>{};
      String? x = c.id;
      while (x != null && !done.contains(x) && onPath.add(x)) {
        path.add(x);
        x = parent[x];
      }
      if (x != null && onPath.contains(x) && !done.contains(x)) {
        final cycle = path.sublist(path.indexOf(x)).map((id) => byId[id]!).toList()..sort(cmp);
        parent[cycle.first.id] = null;
      }
      done.addAll(path);
    }
    final children = <String, List<Category>>{};
    final roots = <Category>[];
    for (final c in sorted) {
      final pid = parent[c.id];
      if (pid == null) {
        roots.add(c);
      } else {
        (children[pid] ??= []).add(c);
      }
    }
    return PosCategoryTree._(List.unmodifiable(roots), children, parent, byId);
  }

  PosCategoryTree._(this.roots, this._children, this._parent, this.byId);

  /// Top-level categories by sort order, then name.
  final List<Category> roots;
  final Map<String, List<Category>> _children;
  final Map<String, String?> _parent;
  final Map<String, Category> byId;

  List<Category> childrenOf(String id) => _children[id] ?? const [];

  /// Every category below [id] (not [id] itself).
  Set<String> descendantsOf(String id) {
    final out = <String>{};
    final queue = [...childrenOf(id).map((c) => c.id)];
    while (queue.isNotEmpty) {
      final x = queue.removeLast();
      if (x == id || !out.add(x)) continue;
      queue.addAll(childrenOf(x).map((c) => c.id));
    }
    return out;
  }

  /// The parent shown in the tree (null for a root).
  Category? parentOf(String id) {
    final p = _parent[id];
    return p == null ? null : byId[p];
  }

  /// The root above [id] ([id]'s own category when it is a root).
  Category? rootOf(String id) {
    var c = byId[id];
    final seen = <String>{};
    while (c != null && seen.add(c.id)) {
      final p = parentOf(c.id);
      if (p == null) return c;
      c = p;
    }
    return c;
  }
}

final posCategoryTreeProvider = FutureProvider<PosCategoryTree>((ref) async {
  return PosCategoryTree(await ref.watch(posCategoriesProvider.future));
});

final posHasFavoritesProvider = StreamProvider<bool>((ref) {
  final db = ref.watch(databaseProvider);
  return (db.select(db.products)
        ..where((p) => p.deletedAt.isNull() & p.isActive.equals(true) & p.isFavorite.equals(true))
        ..limit(1))
      .watch()
      .map((l) => l.isNotEmpty);
});

/// Category ids a filter matches: the category and everything below it
/// (OptomStroy «Все товары» of a root), or null for no category filter.
Future<Set<String>?> _categoryIds(Ref ref, String? categoryId) async {
  if (categoryId == null || categoryId == kFavorites) return null;
  final tree = await ref.watch(posCategoryTreeProvider.future);
  return {categoryId, ...tree.descendantsOf(categoryId)};
}

Expression<bool> _productWhere($ProductsTable p, ProductFilter f, Set<String>? cats) {
  var w = p.deletedAt.isNull() & p.isActive.equals(true);
  if (f.categoryId == kFavorites) w = w & p.isFavorite.equals(true);
  if (cats != null) w = w & p.categoryId.isIn(cats);
  if (f.inStock) w = w & (p.trackStock.equals(false) | p.stockQty.isBiggerThanValue(0));
  final q = f.query.trim();
  if (q.isNotEmpty) {
    // name / sku LIKE '%s%' (s without wildcards), barcode = q or LIKE 'q%'
    final s = q.replaceAll('%', '').replaceAll('_', '');
    w = w & (likeContains(p.name, s) | likeContains(p.sku, s) | p.barcode.equals(q) | likePrefix(p.barcode, q));
  }
  return w;
}

/// Live picker products: filtered by text query, category (with its
/// subcategories) / favorites and stock, sorted, at most
/// [ProductFilter.limit] rows.
final posProductsProvider = StreamProvider.autoDispose.family<List<Product>, ProductFilter>((ref, f) async* {
  final db = ref.watch(databaseProvider);
  final cats = await _categoryIds(ref, f.categoryId);
  final sel = db.select(db.products)..where((p) => _productWhere(p, f, cats));
  // A typed search without a category: the name index's order, read by a
  // sort ([nameOrderOfSearch]). With a category SQLite reads the category
  // index and sorts anyway: the query stays as it was.
  final searching = f.query.trim().isNotEmpty && cats == null;
  List<OrderClauseGenerator<$ProductsTable>> byName({required bool desc}) => searching
      ? [for (final t in nameOrderOfSearch('products', descending: desc)) (_) => t]
      : [(p) => desc ? OrderingTerm.desc(p.name) : OrderingTerm.asc(p.name)];
  sel
    ..orderBy(switch (f.sort) {
      PosSort.nameAsc => byName(desc: false),
      PosSort.nameDesc => byName(desc: true),
      PosSort.priceAsc => [(p) => OrderingTerm.asc(p.price), (p) => OrderingTerm.asc(p.name)],
      PosSort.priceDesc => [(p) => OrderingTerm.desc(p.price), (p) => OrderingTerm.asc(p.name)],
    })
    ..limit(f.limit);
  yield* sel.watch();
});

/// The count key of [f]: the same filter without paging and order.
ProductFilter posCountKey(ProductFilter f) =>
    (query: f.query, categoryId: f.categoryId, inStock: f.inStock, sort: PosSort.nameAsc, limit: 0);

/// Exact number of products matching a filter («Найдено: N»); pass
/// [posCountKey] so paging and sorting do not count again.
final posProductCountProvider = StreamProvider.autoDispose.family<int, ProductFilter>((ref, f) async* {
  final db = ref.watch(databaseProvider);
  final cats = await _categoryIds(ref, f.categoryId);
  final n = countAll();
  final q = db.selectOnly(db.products)
    ..addColumns([n])
    ..where(_productWhere(db.products, f, cats));
  yield* q.map((r) => r.read(n) ?? 0).watchSingle();
});

/// A choice kept on this device (SharedPreferences); reads and writes never
/// throw (no prefs in tests: the default stays).
abstract class PosPrefChoice<T extends Enum> extends Notifier<T> {
  String get prefsKey;
  List<T> get values;
  T get fallback;

  @override
  T build() {
    _load();
    return fallback;
  }

  Future<void> _load() async {
    try {
      final saved = (await SharedPreferences.getInstance()).getString(prefsKey);
      final v = values.where((e) => e.name == saved).firstOrNull;
      if (v != null && ref.mounted && v != state) state = v;
    } catch (_) {/* no prefs: keep the default */}
  }

  Future<void> set(T v) async {
    state = v;
    try {
      await (await SharedPreferences.getInstance()).setString(prefsKey, v.name);
    } catch (_) {}
  }
}

class PosPickerViewNotifier extends PosPrefChoice<PosPickerView> {
  @override
  String get prefsKey => 'pos.picker.view';
  @override
  List<PosPickerView> get values => PosPickerView.values;
  @override
  PosPickerView get fallback => PosPickerView.grid;
}

class PosPickerSortNotifier extends PosPrefChoice<PosSort> {
  @override
  String get prefsKey => 'pos.picker.sort';
  @override
  List<PosSort> get values => PosSort.values;
  @override
  PosSort get fallback => PosSort.nameAsc;
}

/// Whether the category column is collapsed to the rail.
enum PosRail { expanded, collapsed }

class PosPickerRailNotifier extends PosPrefChoice<PosRail> {
  @override
  String get prefsKey => 'pos.picker.rail';
  @override
  List<PosRail> get values => PosRail.values;
  @override
  PosRail get fallback => PosRail.expanded;
}

final posPickerViewProvider = NotifierProvider<PosPickerViewNotifier, PosPickerView>(PosPickerViewNotifier.new);
final posPickerSortProvider = NotifierProvider<PosPickerSortNotifier, PosSort>(PosPickerSortNotifier.new);
final posPickerRailProvider = NotifierProvider<PosPickerRailNotifier, PosRail>(PosPickerRailNotifier.new);

/// Whether the store lets every product go below zero (`allow_negative_stock`
/// = '1'): the global half of the checkout stock rule.
final posNegativeStockAllowedProvider =
    Provider<bool>((ref) => ref.watch(settingProvider(SettingKeys.allowNegativeStock)) == '1');

/// Live product rows for the products currently in the cart (stock warnings).
final cartProductsProvider = StreamProvider<Map<String, Product>>((ref) {
  final ids = ref.watch(cartProvider.select((c) => c.lines.map((l) => l.productId).toSet().join(',')));
  final db = ref.watch(databaseProvider);
  if (ids.isEmpty) return Stream.value(const {});
  final set = ids.split(',').toSet();
  return (db.select(db.products)..where((p) => p.id.isIn(set)))
      .watch()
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
    id = (await SharedPreferences.getInstance()).getString(DbLocation.prefKey(deviceRegisterPrefKey));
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
