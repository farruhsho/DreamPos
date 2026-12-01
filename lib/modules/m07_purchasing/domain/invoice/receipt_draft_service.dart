// Draft goods receipts and learned invoice aliases in synced settings
// (plan_final §5, G1/G2/G4/G5/G6). Every write checks `stock.receive`
// inside its transaction (test/architecture/guarded_commands.json).
import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../../core/db/database.dart';
import '../../../../core/registries/effect_kinds.g.dart';
import '../../../../core/registries/permission_catalog.g.dart';
import '../../../../domain/errors.dart';
import '../../../../domain/posting/command_context.dart';
import '../../../../l10n/l10n.dart';
import '../../../m03_access/domain/permission_guard.dart';
import '../receipt_service.dart' show ReceiptStatus;
import 'receipt_draft.dart';

/// Where a draft was already posted (pre-post check, G1).
class DraftPostedElsewhere {
  const DraftPostedElsewhere(this.receiptId, this.number, this.deviceCode);
  final String receiptId;
  final int number;
  final String? deviceCode;
}

class ReceiptDraftService {
  ReceiptDraftService(this.db, [PermissionGuard? guard, DateTime Function()? clock])
      : guard = guard ?? PermissionGuard.forDb(db),
        _clock = clock ?? DateTime.now;
  final AppDatabase db;
  final PermissionGuard guard;
  final DateTime Function() _clock;

  /// Non-open drafts older than this are compacted on save (lines and OCR
  /// text dropped; the tombstone stays for D1/D2 and the pre-post check).
  static const compactAfter = Duration(days: 400);

  /// One draft, or null (missing or unreadable).
  Future<ReceiptDraft?> get(String id) async {
    final raw = await db.getSetting(receiptDraftKey(id));
    return raw == null ? null : ReceiptDraft.decode(raw);
  }

  /// All readable drafts, newest first. Malformed values are skipped.
  Future<List<ReceiptDraft>> all() async {
    final rows = await (db.select(db.settings)..where((s) => s.key.like('$receiptDraftKeyPrefix%'))).get();
    return draftsFromSettings({for (final r in rows) r.key: r.value});
  }

  /// Saves [draft] as [userId] on this device. Refused when the stored copy
  /// is no longer open or was saved since [draft] was loaded (its rev is
  /// higher, G2). Proposed retail prices are dropped unless the author may
  /// edit prices (G6). Lines over [draftMaxLines] and OCR text over
  /// [draftMaxOcrText] are cut. Returns the stored draft (rev + 1).
  Future<ReceiptDraft> save(ReceiptDraft draft, {required String? userId, CommandContext? ctx}) async {
    final c = commandContext(ctx, userId);
    return db.transaction(() async {
      await guard.require(c, PermKeys.stockReceive, docType: DocTypes.goodsReceipts, docId: draft.id);
      final stored = await get(draft.id);
      if (stored != null) {
        if (stored.status != DraftStatus.open) throw BusinessException(L.current.errDraftClosed);
        if (stored.rev > draft.rev) throw BusinessException(L.current.errDraftChangedElsewhere);
      }
      if (draft.lines.length > draftMaxLines) throw BusinessException(L.current.errDraftTooManyLines('$draftMaxLines'));
      final prices = draft.lines.any((l) => l.newPrice != null) && await guard.allows(c, PermKeys.catalogPriceEdit);
      final now = _clock();
      final device = await db.deviceCode();
      var text = draft.ocrText;
      if (text != null && utf8.encode(text).length > draftMaxOcrText) {
        text = text.substring(0, draftMaxOcrText ~/ 2);
      }
      var out = draft.copyWith(
        rev: (stored?.rev ?? draft.rev) + 1,
        status: DraftStatus.open,
        createdBy: stored?.createdBy ?? draft.createdBy ?? userId,
        createdDevice: stored?.createdDevice ?? draft.createdDevice ?? device ?? '_',
        createdAt: stored?.createdAt ?? draft.createdAt ?? now,
        updatedBy: userId,
        updatedDevice: () => device,
        updatedAt: now,
        ocrText: () => text,
        lines: prices ? draft.lines : [for (final l in draft.lines) l.copyWith(newPrice: () => null)],
        pricesBy: () => prices ? userId : null,
      );
      var encoded = out.encode();
      if (utf8.encode(encoded).length > draftMaxBytes) {
        out = out.copyWith(ocrText: () => null);
        encoded = out.encode();
        if (utf8.encode(encoded).length > draftMaxBytes) throw BusinessException(L.current.errDraftTooLarge);
      }
      await db.setSetting(receiptDraftKey(out.id), encoded);
      await _compactOld(now);
      return out;
    });
  }

  /// Marks an open draft discarded (a tombstone: D1/D2 still see it).
  Future<void> discard(String id, {required String? userId, CommandContext? ctx}) async {
    final c = commandContext(ctx, userId);
    await db.transaction(() async {
      await guard.require(c, PermKeys.stockReceive, docType: DocTypes.goodsReceipts, docId: id);
      final d = await get(id);
      if (d == null || d.status != DraftStatus.open) return;
      final now = _clock();
      await db.setSetting(
          receiptDraftKey(id),
          d
              .copyWith(
                  rev: d.rev + 1,
                  status: DraftStatus.discarded,
                  updatedBy: userId,
                  updatedDevice: () => null,
                  updatedAt: now)
              .encode());
    });
  }

  /// Marks the draft posted as [receiptId] (after `ReceiptService.post`).
  Future<void> markPosted(String id, String receiptId,
      {required String? userId, String? overrideReason, CommandContext? ctx}) async {
    final c = commandContext(ctx, userId);
    await db.transaction(() async {
      await guard.require(c, PermKeys.stockReceive, docType: DocTypes.goodsReceipts, docId: id);
      final d = await get(id);
      if (d == null) return;
      final now = _clock();
      final device = await db.deviceCode();
      await db.setSetting(
          receiptDraftKey(id),
          d
              .copyWith(
                rev: d.rev + 1,
                status: DraftStatus.posted,
                postedReceiptId: receiptId,
                postedDevice: () => device,
                postedAt: now,
                overrideReason: () => overrideReason ?? d.overrideReason,
                updatedBy: userId,
                updatedDevice: () => device,
                updatedAt: now,
              )
              .encode());
    });
  }

  /// Pre-post check (G1): a non-reversed receipt this draft already became
  /// on any device (ids derived from the draft id and each known register
  /// code), or null.
  Future<DraftPostedElsewhere?> postedElsewhere(String draftId) async {
    final codes = <String?>{null, await db.deviceCode()};
    final rows = await db.customSelect('SELECT DISTINCT device_code AS c FROM goods_receipts').get();
    for (final r in rows) {
      codes.add(r.readNullable<String>('c'));
    }
    final d = await get(draftId);
    final ids = {for (final c in codes) derivedReceiptId(draftId, c), ?d?.postedReceiptId};
    final hits = await (db.select(db.goodsReceipts)
          ..where((r) => r.id.isIn(ids) & r.deletedAt.isNull() & r.status.equals(ReceiptStatus.posted)))
        .get();
    if (hits.isEmpty) return null;
    final h = hits.first;
    return DraftPostedElsewhere(h.id, h.number, h.deviceCode);
  }

  /// Learns [names] (normalized invoice name → product id) of
  /// [supplierId] in this device's alias key (G4).
  Future<void> learnAliases(String? supplierId, Map<String, String> names,
      {required String? userId, CommandContext? ctx}) async {
    if (names.isEmpty) return;
    final c = commandContext(ctx, userId);
    await db.transaction(() async {
      await guard.require(c, PermKeys.stockReceive, docType: DocTypes.goodsReceipts);
      final key = invoiceAliasKey(supplierId, await db.deviceCode());
      final m = decodeAliases(await db.getSetting(key));
      final ts = _clock().millisecondsSinceEpoch;
      names.forEach((name, productId) {
        if (name.isNotEmpty) m[name] = AliasEntry(productId, ts);
      });
      await db.setSetting(key, encodeAliases(m));
    });
  }

  /// Aliases of [supplierId] (or the general ones for null) from every
  /// device, newest per name.
  Future<Map<String, String>> aliases(String? supplierId) async {
    final prefix = '$invoiceAliasKeyPrefix${supplierId ?? '_'}.';
    final rows = await (db.select(db.settings)..where((s) => s.key.like('$prefix%'))).get();
    return mergeAliases(rows.map((r) => r.value));
  }

  /// Compacts posted/discarded drafts older than [compactAfter].
  Future<void> _compactOld(DateTime now) async {
    for (final d in await all()) {
      if (d.status == DraftStatus.open || d.lines.isEmpty && d.ocrText == null) continue;
      final at = d.updatedAt ?? d.createdAt;
      if (at == null || now.difference(at) < compactAfter) continue;
      await db.setSetting(receiptDraftKey(d.id), d.copyWith(lines: const [], ocrText: () => null).encode());
    }
  }
}

/// Drafts in a settings map (key → JSON), newest first; malformed values
/// skipped.
List<ReceiptDraft> draftsFromSettings(Map<String, String> settings) {
  final out = <ReceiptDraft>[];
  settings.forEach((k, v) {
    if (!k.startsWith(receiptDraftKeyPrefix)) return;
    final d = ReceiptDraft.decode(v);
    if (d != null) out.add(d);
  });
  out.sort((a, b) => (b.updatedAt ?? b.createdAt ?? DateTime(0)).compareTo(a.updatedAt ?? a.createdAt ?? DateTime(0)));
  return out;
}
