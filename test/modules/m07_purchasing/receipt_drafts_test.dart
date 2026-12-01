import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/db/sync_tables.dart';
import 'package:dreampos/core/permissions.dart';
import 'package:dreampos/domain/errors.dart';
import 'package:dreampos/domain/posting/command_context.dart';
import 'package:dreampos/modules/m03_access/domain/access_rules.dart' show AccessDeniedException;
import 'package:dreampos/modules/m03_access/domain/auth_service.dart';
import 'package:dreampos/modules/m07_purchasing/domain/invoice/invoice_duplicates.dart';
import 'package:dreampos/modules/m07_purchasing/domain/invoice/receipt_draft.dart';
import 'package:dreampos/modules/m07_purchasing/domain/invoice/receipt_draft_service.dart';
import 'package:dreampos/modules/m07_purchasing/domain/receipt_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';

void main() {
  late Fixture f;
  late ReceiptDraftService drafts;
  late ReceiptService receipts;
  late InvoiceDuplicateChecker dups;
  var now = DateTime(2026, 11, 20, 10);

  setUp(() async {
    f = await Fixture.create();
    now = DateTime(2026, 11, 20, 10);
    drafts = ReceiptDraftService(f.db, null, () => now);
    receipts = ReceiptService(f.db);
    dups = InvoiceDuplicateChecker(f.db, clock: () => now);
  });
  tearDown(() => f.db.close());

  Future<String> supplier([String name = 'ООО Барака']) async {
    final id = newId();
    await f.db.into(f.db.suppliers).insert(SuppliersCompanion.insert(id: id, name: name));
    return id;
  }

  Future<User> user(Role role) => AuthService(f.db).createUser(name: role.name, role: role, pin: '13${role.index}7');

  ReceiptDraft draft({String? id, String? supplierId, String? no, List<DraftLine>? lines, String? hash}) => ReceiptDraft(
        id: id ?? newId(),
        supplierId: supplierId,
        invoiceNo: no,
        invoiceDate: DateTime(2026, 11, 18),
        imageHash: hash,
        source: DraftSource.invoicePhoto,
        lines: lines ?? const [DraftLine(productId: 'p', rawName: 'Кола', qty: 2, unitCost: 500, newPrice: 900)],
      );

  group('draft codec', () {
    test('JSON roundtrip', () {
      final d = draft(no: '№ 0451', hash: 'abc').copyWith(ocrText: () => 'text', overrideReason: () => 'r');
      final back = ReceiptDraft.decode(d.encode())!;
      expect(back.encode(), d.encode());
      expect(back.invoiceNoNorm, '451');
      expect(back.invoiceDate, DateTime(2026, 11, 18));
      expect(back.lines.single.newPrice, 900);
    });

    test('malformed or unknown versions are skipped', () {
      expect(ReceiptDraft.decode('{'), isNull);
      expect(ReceiptDraft.decode('{"v":2,"id":"x","status":"open"}'), isNull);
      expect(ReceiptDraft.decode('{"v":1,"id":"x","status":"weird"}'), isNull);
      final list = draftsFromSettings({
        'rcpt_draft.a': '{',
        'rcpt_draft.b': draft(id: 'b').encode(),
        'other': 'x',
      });
      expect(list.map((d) => d.id), ['b']);
    });

    test('drafts are synced settings (not a local prefix)', () {
      expect(isLocalSettingKey(receiptDraftKey('x')), isFalse);
      expect(isLocalSettingKey(invoiceAliasKey('s', 'A')), isFalse);
    });

    test('derived receipt ids: stable per device, different between devices', () {
      expect(derivedReceiptId('d1', 'A'), derivedReceiptId('d1', 'A'));
      expect(derivedReceiptId('d1', 'A'), isNot(derivedReceiptId('d1', 'B')));
      expect(derivedReceiptId('d1', null), isNot(derivedReceiptId('d2', null)));
    });
  });

  group('ReceiptDraftService', () {
    test('save: rev, author, device; newPrice kept for the owner', () async {
      final saved = await drafts.save(draft(), userId: f.owner.id, ctx: CommandContext.of(f.owner.id));
      expect(saved.rev, 1);
      expect(saved.createdBy, f.owner.id);
      expect(saved.pricesBy, f.owner.id);
      expect(saved.lines.single.newPrice, 900);
      expect((await drafts.get(saved.id))!.rev, 1);
    });

    test('a cashier is refused', () async {
      final cashier = await user(Role.cashier);
      await expectLater(drafts.save(draft(), userId: cashier.id), throwsA(isA<AccessDeniedException>()));
      expect(await drafts.all(), isEmpty);
    });

    test('newPrice is dropped when the author may not edit prices (G6)', () async {
      final sk = await user(Role.storekeeper);
      final saved = await drafts.save(draft(), userId: sk.id);
      expect(saved.lines.single.newPrice, isNull);
      expect(saved.pricesBy, isNull);
    });

    test('save refused on a stale rev or a posted draft (G2)', () async {
      final a = await drafts.save(draft(), userId: f.owner.id);
      final b = await drafts.save(a, userId: f.owner.id);
      expect(b.rev, 2);
      await expectLater(drafts.save(a, userId: f.owner.id), throwsA(isA<BusinessException>()));
      await drafts.markPosted(b.id, 'r1', userId: f.owner.id);
      await expectLater(drafts.save(b.copyWith(rev: 99), userId: f.owner.id), throwsA(isA<BusinessException>()));
      expect((await drafts.get(b.id))!.status, DraftStatus.posted);
    });

    test('discard leaves a tombstone', () async {
      final a = await drafts.save(draft(hash: 'h1'), userId: f.owner.id);
      await drafts.discard(a.id, userId: f.owner.id);
      final d = (await drafts.get(a.id))!;
      expect(d.status, DraftStatus.discarded);
      expect((await dups.samePhoto('h1')).single.draftId, a.id);
    });

    test('old closed drafts are compacted on save (prune)', () async {
      final a = await drafts.save(draft(), userId: f.owner.id);
      await drafts.discard(a.id, userId: f.owner.id);
      now = now.add(const Duration(days: 401));
      await drafts.save(draft(), userId: f.owner.id);
      final old = (await drafts.get(a.id))!;
      expect(old.lines, isEmpty);
      expect(old.status, DraftStatus.discarded);
    });

    test('pre-post check finds the receipt posted from this draft on another device (G1)', () async {
      final p = await f.product('Кола');
      final d = await drafts.save(draft(lines: [DraftLine(productId: p.id, qty: 1, unitCost: 100)]), userId: f.owner.id);
      expect(await drafts.postedElsewhere(d.id), isNull);
      // Device B posted it (its derived id), synced here.
      final idB = derivedReceiptId(d.id, 'B');
      await receipts.post(
          lines: [ReceiptLineInput(productId: p.id, qty: 1, unitCost: 100)],
          userId: f.owner.id,
          ctx: CommandContext.of(f.owner.id, commandId: idB));
      await f.db.customStatement("UPDATE goods_receipts SET device_code = 'B' WHERE id = '$idB'");
      final hit = (await drafts.postedElsewhere(d.id))!;
      expect(hit.receiptId, idB);
      expect(hit.deviceCode, 'B');
      // A reversed receipt does not block.
      await receipts.reverse(idB, reason: 'ошибка', userId: f.owner.id);
      expect(await drafts.postedElsewhere(d.id), isNull);
    });

    test('aliases learned per device key and merged on read', () async {
      final s = await supplier();
      await drafts.learnAliases(s, {'kola': 'p1'}, userId: f.owner.id);
      await f.db.setSetting(invoiceAliasKey(s, 'Z'), encodeAliases({'fanta': AliasEntry('p2', now.millisecondsSinceEpoch)}));
      expect(await drafts.aliases(s), {'kola': 'p1', 'fanta': 'p2'});
      expect(await drafts.aliases(null), isEmpty);
    });
  });

  group('duplicates', () {
    Future<PostedReceipt> post(String sup, String invoice, {String? override}) async {
      final p = await f.product('P${newId()}');
      return receipts.post(
          lines: [ReceiptLineInput(productId: p.id, qty: 1, unitCost: 1000)],
          supplierId: sup,
          supplierInvoice: invoice,
          userId: f.owner.id,
          duplicateOverride: override);
    }

    test('D1: a posted receipt with the same supplier + № blocks', () async {
      final s = await supplier();
      final r = await post(s, '№ 0451');
      // The receipt is stamped with the real clock: the invoice date is
      // relative to it so the test does not expire (> 180 days → postedLongAgo).
      final hits = await dups.check(
          supplierId: s, invoiceNo: '451', invoiceDate: DateTime.now().subtract(const Duration(days: 13)));
      expect(hits.single.kind, DuplicateKind.posted);
      expect(hits.single.blocking, isTrue);
      expect(hits.single.receiptId, r.id);
    });

    test('D1: reversed is information, another supplier is nothing', () async {
      final s = await supplier();
      final other = await supplier('ООО Другой');
      final r = await post(s, '77');
      await receipts.reverse(r.id, reason: 'ошибка', userId: f.owner.id);
      final hits = await dups.check(supplierId: s, invoiceNo: '77');
      expect(hits.single.kind, DuplicateKind.reversed);
      expect(hits.single.blocking, isFalse);
      expect(await dups.check(supplierId: other, invoiceNo: '77'), isEmpty);
    });

    test('D1: > 180 days apart warns only', () async {
      final s = await supplier();
      await post(s, '5');
      final hits = await dups.check(supplierId: s, invoiceNo: '5', invoiceDate: DateTime.now().add(const Duration(days: 200)));
      expect(hits.single.kind, DuplicateKind.postedLongAgo);
      expect(hits.single.blocking, isFalse);
    });

    test('D1: an open draft with the same № warns; the draft itself is excluded', () async {
      final s = await supplier();
      final d = await drafts.save(draft(supplierId: s, no: 'ФК-112'), userId: f.owner.id);
      expect((await dups.check(supplierId: s, invoiceNo: 'фк 112')).single.kind, DuplicateKind.draft);
      expect(await dups.check(supplierId: s, invoiceNo: 'ФК-112', excludeDraftId: d.id), isEmpty);
    });

    test('D1b: no №, same supplier + total + date', () async {
      final s = await supplier();
      final p = await f.product('X');
      await receipts.post(
          lines: [ReceiptLineInput(productId: p.id, qty: 3, unitCost: 1000)], supplierId: s, userId: f.owner.id);
      final hits = await dups.check(supplierId: s, invoiceNo: null, total: 3000, invoiceDate: DateTime.now());
      expect(hits.single.kind, DuplicateKind.sameAmount);
      expect(await dups.check(supplierId: s, invoiceNo: null, total: 3001, invoiceDate: DateTime.now()), isEmpty);
    });

    test('D2: the same photo hash', () async {
      await drafts.save(draft(hash: 'feed'), userId: f.owner.id);
      expect((await dups.samePhoto('feed')).single.kind, DuplicateKind.samePhoto);
      expect(await dups.samePhoto('beef'), isEmpty);
    });

    test('override reason goes into the receipt.post audit details', () async {
      final s = await supplier();
      await post(s, '9', override: 'вторая партия по той же накладной');
      final audit = await (f.db.select(f.db.auditLog)..where((a) => a.action.equals('receipt.post'))).get();
      expect(audit.single.details, contains('дубль накладной: вторая партия по той же накладной'));
      await post(s, '10');
      final second = await (f.db.select(f.db.auditLog)..where((a) => a.action.equals('receipt.post'))).get();
      expect(second.last.details, isNot(contains('дубль')));
    });

    test('G3: journal duplicates after a sync', () async {
      final s = await supplier();
      final a = await post(s, 'A-1');
      final b = await post(s, 'а 1');
      await post(s, 'A-2');
      expect(await dups.duplicateInvoiceReceiptIds(), {a.id, b.id});
    });

    test('D3: same product, unit and price merge; another price is flagged', () {
      final lines = [
        (k: 'p1', price: 100, qty: 2.0, flagged: false),
        (k: 'p2', price: 50, qty: 1.0, flagged: false),
        (k: 'p1', price: 100, qty: 3.0, flagged: false),
        (k: 'p2', price: 60, qty: 1.0, flagged: false),
      ];
      final flagged = <int>[];
      final r = mergeSameLines(
        lines,
        key: (l) => l.k,
        unitAndPrice: (l) => '${l.price}',
        combine: (a, b) => (k: a.k, price: a.price, qty: a.qty + b.qty, flagged: a.flagged),
        onPriceConflict: (l) => flagged.add(l.price),
      );
      expect(r.merged, 1);
      expect(r.lines.map((l) => l.qty), [5.0, 1.0, 1.0]);
      expect(flagged, containsAll([50, 60]));
    });
  });
}
