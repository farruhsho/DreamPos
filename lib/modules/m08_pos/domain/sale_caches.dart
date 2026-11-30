// Writer of the document caches of a sale (MM §5.1 step 4 «кэши документов»,
// journal `docCache`; D-005): `sale_items.returned_qty` and
// `sales.refunded_total`/`status`, written by a return (M09) through the
// owner of the tables, M08. lib/core/db/aggregates.dart recomputes the same
// values after sync.

import '../../../core/db/database.dart';
import '../../../domain/posting/document_poster.dart';
import '../../../domain/posting/effects.dart';
import '../../../domain/posting/posting_registry.dart';

/// Builds sale cache effects for posters (data contract of [SaleCachesWriter]).
abstract final class SaleCacheEffects {
  /// `sale_items` row [saleItemId] gets [values] (returned quantity).
  static Effect saleItem({
    required String docType,
    required String docId,
    required String saleItemId,
    required SaleItemsCompanion values,
  }) =>
      _cache(docType, docId, 'sale_items', saleItemId, values);

  /// `sales` row [saleId] gets [values] (refunded total, status).
  static Effect sale({
    required String docType,
    required String docId,
    required String saleId,
    required SalesCompanion values,
  }) =>
      _cache(docType, docId, 'sales', saleId, values);

  static Effect _cache(String docType, String docId, String table, String id, Object values) => Effect(
        journal: EffectJournal.docCache,
        docType: docType,
        docId: docId,
        kind: cacheKind,
        lineRef: 0,
        data: {'table': table, 'id': id, 'values': values},
      );
}

final class SaleCachesWriter implements EffectWriter {
  const SaleCachesWriter();

  @override
  EffectJournal get journal => EffectJournal.docCache;

  @override
  Future<void> apply(Effect e, PostingRun run) async {
    final db = run.db;
    final id = e.data['id']! as String;
    switch (e.data['table']) {
      case 'sale_items':
        await (db.update(db.saleItems)..where((t) => t.id.equals(id))).write(e.data['values']! as SaleItemsCompanion);
      case 'sales':
        await (db.update(db.sales)..where((t) => t.id.equals(id))).write(e.data['values']! as SalesCompanion);
      default:
        throw StateError('$e: not a sale cache');
    }
  }
}
