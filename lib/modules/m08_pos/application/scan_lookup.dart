// POS lookup of the v8 catalog (DB §3.3.9, §3.3.10; E5 G3): a scanned or
// typed code -> product (barcodes incl. the 1.x internal codes and scale
// labels, then the SKU) and the POS price from `price_list_current`.
import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../core/db/catalog_reads.dart';
import '../../../core/db/database.dart';

/// A scanned or typed code resolved to a product (DB §3.3.9, R7 §4.4).
final class ScanMatch {
  const ScanMatch(this.product, {this.qtyFactor = 1, this.weightQty});

  final Product product;

  /// Base units one scan adds (`barcodes.qty_factor`; 1 for a unit barcode).
  final double qtyFactor;

  /// Quantity read from a scale label (null: not a scale label).
  final double? weightQty;
}

/// Resolves [code] in the order of DB §3.3.9 «Весовые шаблоны»: an exact
/// live barcode (any kind: manufacturer, the 1.x internal `200…` codes,
/// packages), a scale label of `scale_barcode_templates_json` whose PLU is
/// a variant's `plu_code`, then the SKU of the default variant. Null: not
/// found.
Future<ScanMatch?> lookupScan(AppDatabase db, String code) async {
  final c = code.trim();
  if (c.isEmpty) return null;
  final reads = CatalogReads(db);
  final hit = await db.customSelect(
      'SELECT v.product_id AS pid, b.qty_factor AS f FROM barcodes b JOIN product_variants v ON v.id = b.variant_id '
      'JOIN products p ON p.id = v.product_id WHERE b.code = ? AND b.deleted_at IS NULL AND p.deleted_at IS NULL '
      'ORDER BY b.created_at, b.id LIMIT 1',
      variables: [Variable.withString(c)]).getSingleOrNull();
  if (hit != null) {
    final p = await reads.byId(hit.read<String>('pid'));
    if (p != null) return ScanMatch(p, qtyFactor: (hit.data['f'] as num?)?.toDouble() ?? 1);
  }
  final scale = await _scaleLabel(db, reads, c);
  if (scale != null) return scale;
  final bySku = await reads.bySku(c);
  return bySku == null ? null : ScanMatch(bySku);
}

/// A scale label (EAN-13) by the organization's templates (DB §3.3.9; none
/// by default, as in 1.x).
Future<ScanMatch?> _scaleLabel(AppDatabase db, CatalogReads reads, String code) async {
  if (!RegExp(r'^\d{13}$').hasMatch(code)) return null;
  final raw = await db.getSetting('scale_barcode_templates_json');
  if (raw == null || raw.trim().isEmpty) return null;
  Object? json;
  try {
    json = jsonDecode(raw);
  } on FormatException {
    return null;
  }
  if (json is! List) return null;
  for (final t in json.whereType<Map>()) {
    final prefix = '${t['prefix'] ?? ''}';
    final codeLen = (t['code_len'] as num?)?.toInt() ?? 5;
    final valueLen = (t['value_len'] as num?)?.toInt() ?? 5;
    if (prefix.isEmpty || !code.startsWith(prefix) || prefix.length + codeLen + valueLen > 12) continue;
    if (t['check_digit'] != false && !_ean13Valid(code)) continue;
    final plu = int.parse(code.substring(prefix.length, prefix.length + codeLen));
    final value = int.parse(code.substring(prefix.length + codeLen, prefix.length + codeLen + valueLen));
    final v = await db.customSelect(
        'SELECT v.product_id AS pid FROM product_variants v JOIN products p ON p.id = v.product_id '
        'WHERE v.plu_code = ? AND v.deleted_at IS NULL AND p.deleted_at IS NULL LIMIT 1',
        variables: [Variable.withInt(plu)]).getSingleOrNull();
    if (v == null) continue;
    final p = await reads.byId(v.read<String>('pid'));
    if (p == null) continue;
    final qty = switch ('${t['value']}') {
      'weight_g' || 'weight_kg3' => value / 1000,
      'price' => p.price > 0 ? value / p.price : null,
      _ => null,
    };
    if (qty == null || qty <= 0) continue;
    return ScanMatch(p, weightQty: (qty * 1000).roundToDouble() / 1000);
  }
  return null;
}

bool _ean13Valid(String code) {
  var sum = 0;
  for (var i = 0; i < 12; i++) {
    final d = code.codeUnitAt(i) - 48;
    sum += i.isEven ? d : d * 3;
  }
  return (10 - sum % 10) % 10 == code.codeUnitAt(12) - 48;
}

/// The POS price of [productId] (DB §3.3.10 «Выбор цены строки»): the
/// register's list (`registers.price_list_id` of this device's register),
/// else the default retail list; [wholesale] reads the wholesale list
/// (1.x sells at retail only: no screen asks for it yet). Null: no price.
Future<int?> posPriceOf(AppDatabase db, String productId, {bool wholesale = false}) async {
  final reads = CatalogReads(db);
  if (wholesale) {
    final w = await db.customSelect("SELECT id FROM price_lists WHERE code = 'wholesale' AND deleted_at IS NULL "
        'ORDER BY created_at, id LIMIT 1').getSingleOrNull();
    return w == null ? null : reads.priceIn(w.read<String>('id'), productId);
  }
  final reg = await db.getSetting('register_id');
  final r = reg == null
      ? null
      : await db.customSelect('SELECT price_list_id FROM registers WHERE id = ? AND deleted_at IS NULL',
          variables: [Variable.withString(reg)]).getSingleOrNull();
  final listId = r?.readNullable<String>('price_list_id') ??
      (await db.customSelect('SELECT id FROM price_lists WHERE is_default = 1 AND deleted_at IS NULL '
              'ORDER BY created_at, id LIMIT 1')
          .getSingleOrNull())
          ?.read<String>('id');
  return listId == null ? null : reads.priceIn(listId, productId);
}
