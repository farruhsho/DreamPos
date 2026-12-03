// Effects as data, effect keys, reversal ids, the build.posting_ek gate and
// the audit writer (Э4 engine core).
import 'package:dreampos/core/db/database.dart';
import 'package:dreampos/core/ids/effect_key.dart';
import 'package:dreampos/core/registries/audit_codes.g.dart';
import 'package:dreampos/core/registries/error_codes.g.dart';
import 'package:dreampos/domain/errors.dart';
import 'package:dreampos/domain/posting/audit_writer.dart';
import 'package:dreampos/domain/posting/command_context.dart';
import 'package:dreampos/domain/posting/document_poster.dart';
import 'package:dreampos/domain/posting/effects.dart';
import 'package:dreampos/domain/posting/flags.dart';
import 'package:dreampos/domain/posting/posting_guard.dart';
import 'package:dreampos/domain/posting/posting_plan.dart';
import 'package:dreampos/domain/posting/posting_registry.dart';
import 'package:dreampos/domain/posting/reversal.dart';
import 'package:dreampos/modules/m03_access/domain/permission_guard.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers.dart';
import 'posting_fixtures.dart';

Effect _e({String kind = 'stock', Object line = 1, Object? sub, RowIdPolicy id = const RandomRowId(), EffectJournal j = EffectJournal.stock}) =>
    Effect(journal: j, docType: 'sales', docId: 'doc-1', kind: kind, lineRef: line, sub: sub, idPolicy: id);

void main() {
  group('effect keys', () {
    test('are deterministic and separate every key part', () {
      expect(_e().key, _e().key);
      final keys = {
        _e().key,
        _e(line: 2).key,
        _e(sub: 0).key,
        _e(sub: 1).key,
        _e(kind: 'count').key,
        _e().mirror().key,
        Effect(journal: EffectJournal.stock, docType: 'returns', docId: 'doc-1', kind: 'stock', lineRef: 1).key,
      };
      expect(keys, hasLength(7));
      expect(_e().key, effectKey('sales', 'doc-1', 'stock', 1));
    });

    test('never equal a legacy effect id', () {
      for (final k in LegacyEffectKinds.all) {
        expect(effectKey('sales', 'x', 'stock', 0), isNot(legacyEffectId(k, 'x')));
      }
    });

    test('mirror: void.<kind>, same line and sub; a mirror has no mirror', () {
      final m = _e(sub: 3).mirror();
      expect(m.kind, 'void.stock');
      expect(m.isMirror, isTrue);
      expect((m.docType, m.docId, m.lineRef, m.sub, m.journal), ('sales', 'doc-1', 1, 3, EffectJournal.stock));
      expect(() => m.mirror(), throwsArgumentError);
    });
  });

  group('reversal', () {
    test('antipode id is deterministic per original', () {
      final a = antipodeId('goods_receipts', 'r1', originalReversalOf: null);
      expect(a, antipodeId('goods_receipts', 'r1', originalReversalOf: null));
      expect(a, reversalId('goods_receipts', 'r1'));
      expect(a, isNot(antipodeId('goods_receipts', 'r2', originalReversalOf: null)));
    });

    test('a reversal cannot be reversed (reverse_blocked)', () {
      expect(() => antipodeId('goods_receipts', 'rev', originalReversalOf: 'r1'),
          throwsA(isA<BusinessException>().having((e) => e.code, 'code', ErrorCodes.reverseBlocked)));
      expect(() => mirrorEffects([_e(), _e(line: 2).mirror()]),
          throwsA(isA<BusinessException>().having((e) => e.code, 'code', ErrorCodes.reverseBlocked)));
    });

    test('mirrorEffects keeps order and key parts', () {
      final m = mirrorEffects([_e(line: 1), _e(line: 2, j: EffectJournal.customer, kind: 'debt_sale')],
          data: (e) => {'neg': e.lineRef});
      expect(m.map((e) => '${e.journal.name}:${e.kind}:${e.lineRef}:${e.data}'),
          ['stock:void.stock:1:{neg: 1}', 'customer:void.debt_sale:2:{neg: 2}']);
    });

    test('already_posted has its code', () {
      expect(alreadyPostedByOther().code, ErrorCodes.alreadyPosted);
    });
  });

  group('row id policies (schema v8, E5 G1b)', () {
    late AppDatabase db;
    late PostingRun run;
    setUp(() async {
      db = memoryDb();
      await seedUsersAndShift(db);
      // Capture a PostingRun through a poster that stores it.
      final grab = _GrabRun();
      final reg = PostingRegistry(guards: GuardChain(permission: PermissionGuard.forDb(db)));
      await PostingEngine(db, registry: reg).post(grab, null, CommandContext.of(ownerId, commandId: 'cmd-1'));
      run = grab.run!;
    });
    tearDown(() => db.close());

    test('random, legacy, command', () {
      expect(run.rowIdOf(_e()), isNot(run.rowIdOf(_e())));
      expect(run.rowIdOf(_e(id: const LegacyRowId('inventory_count', 'item-1'))), effectId('inventory_count', 'item-1'));
      expect(run.rowIdOf(_e(id: const CommandRowId())), 'cmd-1');
    });

    // E5 G1b: the flag is on with v8 (was: effect-key ids refuse a v7
    // database; a v7 database cannot be opened by this build any more).
    test('effect-key ids are the effect key on v8 with build.posting_ek', () {
      final e = _e(id: const EffectKeyRowId());
      expect(run.rowIdOf(e), e.key);
    });

    test('a plan with v8 effects is refused without the flag', () {
      expect(() => PostingPlan(steps: [EffectStep(_e(j: EffectJournal.money, kind: 'sale.pay'))]).checkSchema(postingEk: false),
          throwsStateError);
      expect(() => PostingPlan(steps: [EffectStep(_e(id: const EffectKeyRowId()))]).checkSchema(postingEk: false),
          throwsStateError);
      PostingPlan(steps: [EffectStep(_e())]).checkSchema(postingEk: false);
    });

    // E5 G1b (was: the engine refuses build.posting_ek on schema v7; the
    // refusal itself is the `gate` test below).
    test('the engine accepts build.posting_ek on schema v8', () {
      expect(db.schemaVersion, kPostingEkMinSchema);
      PostingEngine(db, registry: PostingRegistry(guards: GuardChain(permission: PermissionGuard.forDb(db)), postingEk: true));
    });
  });

  group('build.posting_ek', () {
    test('is on in this build (schema v8, E5 G1b)', () => expect(kPostingEk, isTrue));
    test('gate', () {
      expect(() => assertPostingEkSupported(7, enabled: true), throwsStateError);
      assertPostingEkSupported(8, enabled: true);
      assertPostingEkSupported(7, enabled: false);
      // E5 G1b: the flag is on by default, so the default refuses v7
      expect(() => assertPostingEkSupported(7), throwsStateError);
      assertPostingEkSupported(8);
    });
  });

  group('audit writer', () {
    late AppDatabase db;
    setUp(() => db = memoryDb());
    tearDown(() => db.close());

    test('writes the v7 row with the registry code', () async {
      await AuditWriter(db).record(const AuditRecord(AuditCodes.shiftOpen, userId: 'u', entity: 'shift', entityId: 's', details: 'opening=1'));
      final row = (await db.select(db.auditLog).get()).single;
      expect((row.action, row.userId, row.entity, row.entityId, row.details), ('shift.open', 'u', 'shift', 's', 'opening=1'));
    });

    test('refuses an unknown code; legacy written codes pass', () async {
      expect(() => AuditWriter(db).record(const AuditRecord('made.up')), throwsArgumentError);
      expect(isWritableAuditCode('discount.override'), isTrue);
      expect(isWritableAuditCode('sale.create'), isFalse);
    });

    test('rows written in a failed transaction disappear', () async {
      await expectLater(
          db.transaction(() async {
            await AuditWriter(db).record(const AuditRecord(AuditCodes.shiftOpen));
            throw BusinessException('x');
          }),
          throwsA(isA<BusinessException>()));
      expect(await db.select(db.auditLog).get(), isEmpty);
    });
  });

  test('CommandContext keeps the command id across withActor', () {
    final c = CommandContext.of('u1', commandId: 'c1');
    expect(c.withActor(const Actor.user('u2')).commandId, 'c1');
    expect(c.withCommandId('c2').commandId, 'c2');
    expect(c.withCommandId('c2').actor.userId, 'u1');
  });
}

final class _GrabRun extends DocumentPoster<Object?, Object?, String> {
  PostingRun? run;
  @override
  String get docType => 'sales';
  @override
  Future<GuardRequirement> requirement(Object? cmd, PostingRun run) async => GuardRequirement(docType: docType);
  @override
  Future<Object?> load(Object? cmd, PostingRun run) async => null;
  @override
  PostingPlan plan(Object? cmd, Object? state, Map<String, int> numbers, PostingRun run) {
    this.run = run;
    return PostingPlan();
  }

  @override
  Future<void> writeRow(RowWrite row, PostingRun run) async {}
  @override
  Future<String> result(Object? cmd, Object? state, PostingPlan plan, PostingRun run) async => 'ok';
}
