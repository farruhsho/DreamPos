// The tenancy of a new document of this device (DB §1.7 set H; E5 G5):
// branch, warehouse and register of the register bound to this device (the
// main branch's sales floor without one), the base currency and the fixed
// offset of the business dates. One branch, one warehouse in 2.0 (the
// cashier works as in 1.x): every document of this device belongs to them.
import 'catalog_store.dart' show baseCurrencyOf, businessDateOf, tzOffsetOf;
import 'migration/legacy_v7/legacy_sql.dart';
import 'stock_store.dart' show currentStockWarehouse;

/// Branch, warehouse, register, currency and offset of a new document.
final class DocContext {
  const DocContext(
      {required this.branchId,
      required this.warehouseId,
      required this.registerId,
      required this.currency,
      required this.tzOffsetS,
      this.user});

  final String? branchId;
  final String warehouseId;

  /// The register bound to this device (null: a back office device).
  final String? registerId;

  /// Base currency of the organization (documents of 2.0 use it, rate 10⁹).
  final String currency;
  final int tzOffsetS;

  /// The acting user when the file has their row (the FK columns `posted_by`
  /// / `created_by`; a command of an unknown user keeps them NULL, its text
  /// `user_id` as in 1.x).
  final String? user;

  /// `business_date` of [at] (DB §1.5).
  String businessDate(DateTime at) => businessDateOf(at.millisecondsSinceEpoch ~/ 1000, tzOffsetS);
}

/// Rate of a document in the base currency (DB §1.4).
const kBaseRateE9 = 1000000000;

/// The [DocContext] of this device on [db] for a command of [userId].
/// Throws a [StateError] on a file without an organization (every v8 file
/// has one: OrgFactory / M2).
Future<DocContext> docContextOf(LegacySql db, {String? userId}) async {
  final wh = await currentStockWarehouse(db);
  if (wh == null) throw StateError('the file has no organization (no main warehouse)');
  final reg = await db.select("SELECT value FROM device_settings WHERE key = 'register_id' LIMIT 1");
  final registerId = reg.isEmpty ? null : reg.first['value'] as String?;
  final exists = registerId == null
      ? const <Map<String, Object?>>[]
      : await db.select('SELECT 1 FROM registers WHERE id = ?', [registerId]);
  return DocContext(
      branchId: wh.branchId,
      warehouseId: wh.warehouseId,
      registerId: exists.isEmpty ? null : registerId,
      currency: await baseCurrencyOf(db),
      tzOffsetS: await tzOffsetOf(db),
      user: userId == null || (await db.select('SELECT 1 FROM users WHERE id = ?', [userId])).isEmpty ? null : userId);
}
