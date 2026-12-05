// IMEI commands outside the documents (M06): «Добавить IMEI» for a phone
// already in stock, block / note / number correction (each with an audit
// row `serial.status_change`), the write-off of one phone (audited as a
// stock write-off). Receipts, sales, voids and returns carry their IMEIs
// themselves (imei_postings.dart).
import 'package:drift/drift.dart';

import '../../../../core/db/database.dart';
import '../../../../core/db/imei_state.dart';
import '../../../../core/registries/audit_codes.g.dart';
import '../../../../core/registries/effect_kinds.g.dart' show DocTypes;
import '../../../../core/registries/error_codes.g.dart';
import '../../../../core/registries/permission_catalog.g.dart';
import '../../../../domain/errors.dart';
import '../../../../domain/posting/command_context.dart';
import '../../../../l10n/l10n.dart';
import '../../../m03_access/domain/permission_guard.dart';
import '../stock_service.dart';
import 'imei_ledger.dart';
import 'imei_number.dart';
import 'imei_postings.dart' show imeiRoom;

class ImeiService {
  ImeiService(this.db, {PermissionGuard? guard}) : guard = guard ?? PermissionGuard.forDb(db);
  final AppDatabase db;
  final PermissionGuard guard;

  /// «Добавить IMEI»: records the IMEI of a phone of [productId] that is
  /// already in stock (received before IMEIs were recorded): a unit with an
  /// `inventory` +1 event of doc type `legacy_manual` (no stock movement:
  /// the stock does not change). Needs `stock.receive`; audit
  /// `serial.status_change` (`added`, and `over_count` beyond the phones
  /// without an IMEI). Refused when the number is already in stock
  /// (`serial_duplicate`), was in stock and left (`serial_state`: post a
  /// receipt or a return instead), or when every phone of the product in
  /// stock already has an IMEI (`serial_not_in_stock`; the same rule as at
  /// the till, [imeiRoom]). [unitCost] defaults to the product's cost.
  /// Returns the unit id.
  Future<String> addToStock({
    required String productId,
    required String imei1,
    String? imei2,
    int? unitCost,
    String? userId,
    CommandContext? ctx,
  }) async {
    final c = commandContext(ctx, userId);
    final pair = ImeiNumber.parsePair(imei1, imei2);
    return db.transaction(() async {
      await guard.require(c, PermKeys.stockReceive, docType: DocTypes.legacyManual);
      final p = await (db.select(db.products)..where((t) => t.id.equals(productId))).getSingleOrNull();
      if (p == null || p.deletedAt != null) throw BusinessException(L.current.errProductNotFound);
      final ledger = ImeiLedger(db);
      final u1 = await ledger.unitOf(p.id, [pair.imei1]);
      final u2 = pair.imei2 == null ? null : await ledger.unitOf(p.id, [pair.imei2!]);
      if (u1 != null && u2 != null && u1.id != u2.id) {
        throw BusinessException(L.current.errImeiDuplicate(pair.imei2!), code: ErrorCodes.serialDuplicate);
      }
      final unit = u1 ?? u2;
      if (unit != null && unit.status == ImeiStatus.inStock) {
        throw BusinessException(L.current.errImeiDuplicate(unit.serialNo), code: ErrorCodes.serialDuplicate);
      }
      if (unit != null && unit.status != ImeiStatus.unknown) {
        throw BusinessException(L.current.errImeiLeft(unit.serialNo), code: ErrorCodes.serialState);
      }
      final room = await imeiRoom(db, p);
      if (room.room case final r? when r < 1 - 1e-9) {
        throw BusinessException(L.current.errImeiNoUntracked(p.name, pair.imei1), code: ErrorCodes.serialNotInStock);
      }
      final over = room.room != null && room.strict < 1 - 1e-9;
      final id = unit?.id ?? imeiUnitId(p.id, pair.imei1);
      await ledger.write(ImeiEventSpec(
        serialUnitId: id,
        kind: ImeiEventKind.inventory,
        qty: 1,
        docType: ImeiDocType.legacyManual,
        docId: id,
        docLineId: id,
        effectAt: c.now ?? DateTime.now(),
        userId: userId,
        create: ImeiUnitDraft(productId: p.id, numbers: pair, unitCost: unitCost ?? p.costPrice),
      ));
      await db.audit(AuditCodes.serialStatusChange,
          userId: userId, entity: 'imei_unit', entityId: id, details: 'imei=$pair; added${over ? '; over_count' : ''}');
      return id;
    });
  }

  /// Writes off one phone (`stock.writeoff`, through the write-off poster):
  /// the product's movement −1 and the unit's `writeoff` event, together.
  Future<void> writeOff(String unitId, {required String reason, String? userId, CommandContext? ctx}) async {
    final u = await ImeiLedger(db).unitById(unitId);
    if (u == null) throw BusinessException(L.current.errImeiUnitNotFound, code: ErrorCodes.serialNotInStock);
    await StockService(db, guard: guard)
        .writeOff(productId: u.productId, qty: 1, reason: reason, userId: userId, imeiUnitId: unitId, ctx: ctx);
  }

  /// Blocks (stolen, disputed…) or unblocks a phone: a blocked phone cannot
  /// be sold. Needs `stock.adjust`; audit `serial.status_change`.
  Future<void> setBlocked(String unitId,
      {required bool blocked, String? reason, String? userId, CommandContext? ctx}) async {
    final c = commandContext(ctx, userId);
    await db.transaction(() async {
      await guard.require(c, PermKeys.stockAdjust, docType: DocTypes.legacyManual, docId: unitId);
      final u = await _unit(unitId);
      if (u.isBlocked == blocked) return;
      await (db.update(db.imeiUnits)..where((t) => t.id.equals(unitId)))
          .write(ImeiUnitsCompanion(isBlocked: Value(blocked), updatedAt: Value(DateTime.now())));
      await db.audit(AuditCodes.serialStatusChange,
          userId: userId,
          entity: 'imei_unit',
          entityId: unitId,
          details: 'imei=${u.serialNo}; blocked=${blocked ? 1 : 0}${_reason(reason)}');
    });
  }

  /// The note of a phone. Needs `stock.adjust`; audit `serial.status_change`.
  Future<void> setNote(String unitId, String? note, {String? userId, CommandContext? ctx}) async {
    final c = commandContext(ctx, userId);
    final text = note == null || note.trim().isEmpty ? null : note.trim();
    await db.transaction(() async {
      await guard.require(c, PermKeys.stockAdjust, docType: DocTypes.legacyManual, docId: unitId);
      final u = await _unit(unitId);
      if (u.note == text) return;
      await (db.update(db.imeiUnits)..where((t) => t.id.equals(unitId)))
          .write(ImeiUnitsCompanion(note: Value(text), updatedAt: Value(DateTime.now())));
      await db.audit(AuditCodes.serialStatusChange,
          userId: userId, entity: 'imei_unit', entityId: unitId, details: 'imei=${u.serialNo}; note');
    });
  }

  /// Corrects a mistyped number: IMEI 1 (and IMEI 2) replaced, the former
  /// IMEI 1 kept in `serial_no_prev` (still found by the lookup). The id
  /// does not change (it was made from the first number). Refused when the
  /// new number belongs to another unit of the product (`serial_duplicate`).
  /// Needs `stock.serials.manage`; audit `serial.status_change`.
  Future<void> correctNumber(String unitId,
      {required String imei1, String? imei2, required String reason, String? userId, CommandContext? ctx}) async {
    final c = commandContext(ctx, userId);
    final pair = ImeiNumber.parsePair(imei1, imei2);
    await db.transaction(() async {
      await guard.require(c, PermKeys.stockSerialsManage, docType: DocTypes.legacyManual, docId: unitId);
      final u = await _unit(unitId);
      final ledger = ImeiLedger(db);
      for (final k in pair.keys) {
        final other = await ledger.unitOf(u.productId, [k]);
        if (other != null && other.id != u.id) {
          throw BusinessException(L.current.errImeiDuplicate(k), code: ErrorCodes.serialDuplicate);
        }
      }
      if (pair.imei1 == u.serialKey && pair.imei2 == u.serialKey2) return;
      final renamed = pair.imei1 != u.serialKey;
      await (db.update(db.imeiUnits)..where((t) => t.id.equals(unitId))).write(ImeiUnitsCompanion(
            serialNo: Value(pair.imei1),
            serialKey: Value(pair.imei1),
            serialNo2: Value(pair.imei2),
            serialKey2: Value(pair.imei2),
            serialNoPrev: renamed ? Value(u.serialNo) : const Value.absent(),
            serialKeyPrev: renamed ? Value(u.serialKey) : const Value.absent(),
            updatedAt: Value(DateTime.now()),
          ));
      await db.audit(AuditCodes.serialStatusChange,
          userId: userId,
          entity: 'imei_unit',
          entityId: unitId,
          details: 'imei=${u.serialNo}${u.serialNo2 == null ? '' : '/${u.serialNo2}'} -> $pair${_reason(reason)}');
    });
  }

  Future<ImeiUnit> _unit(String id) async =>
      await ImeiLedger(db).unitById(id) ??
      (throw BusinessException(L.current.errImeiUnitNotFound, code: ErrorCodes.serialNotInStock));

  static String _reason(String? r) => r == null || r.trim().isEmpty ? '' : '; ${r.trim()}';
}
