// The product as screens and services read it (E5 G4).
//
// v8 keeps the product model in `products` and moves the sellable values to
// their own tables (DB §3.3, §3.4): the SKU of the default variant, its
// primary barcode, the retail / wholesale prices of the price register, the
// default supplier, the stock and the average cost of `stock_balances`, the
// minimum of `product_variants`. [Product] is the drift row ([ProductRecord])
// with those values, read by one query (catalog_reads.dart), so every screen
// and text stays as in 1.x. Writes never go through [Product]: the catalog
// writes its rows (products_repo.dart), the stock writes the journal
// (StockService).
import 'package:drift/drift.dart';

/// A product with the values of its default variant (`id = products.id`).

class Product {
  const Product({
    required this.id,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
    required this.name,
    this.sku,
    this.barcode,
    this.categoryId,
    required this.unit,
    required this.price,
    required this.costPrice,
    this.wholesalePrice,
    required this.vatPercent,
    required this.trackStock,
    required this.allowNegativeStock,
    required this.stockQty,
    required this.minStock,
    required this.warrantyMonths,
    required this.isActive,
    required this.isFavorite,
    this.description,
    this.supplierId,
    this.brandId,
    this.type = 'goods',
    this.vatMode = 'standard',
    this.tracking = 'none',
    this.marking = 'none',
    this.markingGroup,
    this.ikpuCode,
    this.isWeighted = false,
    this.ageRestricted = false,
    this.nonReturnable,
    this.imagePath,
  });

  final String id;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;
  final String name;

  /// SKU of the default variant (`product_variants.sku`).
  final String? sku;

  /// Primary live barcode of the default variant (`barcodes`).
  final String? barcode;
  final String? categoryId;
  final String unit;

  /// Current retail price (`price_list_current`, default list; 0 = none).
  final int price;

  /// Average cost of the stock (`stock_balances.avg_cost`; without a balance
  /// row the variant's `last_cost`).
  final int costPrice;

  /// Current wholesale price (null = none).
  final int? wholesalePrice;
  final double vatPercent;
  final bool trackStock;
  final bool allowNegativeStock;

  /// Stock on hand (Σ `stock_balances.qty_on_hand` of the product).
  final double stockQty;

  /// Minimum stock of the default variant (`product_variants.min_stock`).
  final double minStock;
  final int warrantyMonths;
  final bool isActive;
  final bool isFavorite;
  final String? description;

  /// Default supplier (`product_suppliers`).
  final String? supplierId;
  final String? brandId;

  /// goods | service | kit
  final String type;

  /// standard | zero_rated | exempt
  final String vatMode;

  /// none | serial | batch
  final String tracking;

  /// none | datamatrix
  final String marking;
  final String? markingGroup;
  final String? ikpuCode;
  final bool isWeighted;
  final bool ageRestricted;

  /// NULL: as the category.
  final bool? nonReturnable;
  final String? imagePath;

  Product copyWith({
    String? id,
    DateTime? createdAt,
    DateTime? updatedAt,
    Value<DateTime?> deletedAt = const Value.absent(),
    String? name,
    Value<String?> sku = const Value.absent(),
    Value<String?> barcode = const Value.absent(),
    Value<String?> categoryId = const Value.absent(),
    String? unit,
    int? price,
    int? costPrice,
    Value<int?> wholesalePrice = const Value.absent(),
    double? vatPercent,
    bool? trackStock,
    bool? allowNegativeStock,
    double? stockQty,
    double? minStock,
    int? warrantyMonths,
    bool? isActive,
    bool? isFavorite,
    Value<String?> description = const Value.absent(),
    Value<String?> supplierId = const Value.absent(),
    Value<String?> brandId = const Value.absent(),
    String? type,
    String? vatMode,
    String? tracking,
    String? marking,
    Value<String?> markingGroup = const Value.absent(),
    Value<String?> ikpuCode = const Value.absent(),
    bool? isWeighted,
    bool? ageRestricted,
    Value<bool?> nonReturnable = const Value.absent(),
    Value<String?> imagePath = const Value.absent(),
  }) =>
      Product(
        id: id ?? this.id,
        createdAt: createdAt ?? this.createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
        deletedAt: deletedAt.present ? deletedAt.value : this.deletedAt,
        name: name ?? this.name,
        sku: sku.present ? sku.value : this.sku,
        barcode: barcode.present ? barcode.value : this.barcode,
        categoryId: categoryId.present ? categoryId.value : this.categoryId,
        unit: unit ?? this.unit,
        price: price ?? this.price,
        costPrice: costPrice ?? this.costPrice,
        wholesalePrice: wholesalePrice.present ? wholesalePrice.value : this.wholesalePrice,
        vatPercent: vatPercent ?? this.vatPercent,
        trackStock: trackStock ?? this.trackStock,
        allowNegativeStock: allowNegativeStock ?? this.allowNegativeStock,
        stockQty: stockQty ?? this.stockQty,
        minStock: minStock ?? this.minStock,
        warrantyMonths: warrantyMonths ?? this.warrantyMonths,
        isActive: isActive ?? this.isActive,
        isFavorite: isFavorite ?? this.isFavorite,
        description: description.present ? description.value : this.description,
        supplierId: supplierId.present ? supplierId.value : this.supplierId,
        brandId: brandId.present ? brandId.value : this.brandId,
        type: type ?? this.type,
        vatMode: vatMode ?? this.vatMode,
        tracking: tracking ?? this.tracking,
        marking: marking ?? this.marking,
        markingGroup: markingGroup.present ? markingGroup.value : this.markingGroup,
        ikpuCode: ikpuCode.present ? ikpuCode.value : this.ikpuCode,
        isWeighted: isWeighted ?? this.isWeighted,
        ageRestricted: ageRestricted ?? this.ageRestricted,
        nonReturnable: nonReturnable.present ? nonReturnable.value : this.nonReturnable,
        imagePath: imagePath.present ? imagePath.value : this.imagePath,
      );

  List<Object?> get _props => [
        id, createdAt, updatedAt, deletedAt, name, sku, barcode, categoryId, unit, price, costPrice, //
        wholesalePrice, vatPercent, trackStock, allowNegativeStock, stockQty, minStock, warrantyMonths, isActive,
        isFavorite, description, supplierId, brandId, type, vatMode, tracking, marking, markingGroup, ikpuCode,
        isWeighted, ageRestricted, nonReturnable, imagePath,
      ];

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! Product) return false;
    final a = _props, b = other._props;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(_props);

  @override
  String toString() => 'Product(id: $id, name: $name, price: $price, stockQty: $stockQty, costPrice: $costPrice)';
}
