import 'package:dreampos/core/design/format/dd_error_code.dart';
import 'package:dreampos/core/design/format/dd_mask.dart';
import 'package:dreampos/core/design/status/dd_status.dart';
import 'package:dreampos/core/design/status/dd_sync_state.dart';
import 'package:dreampos/core/design/status/dd_tone.dart';
import 'package:dreampos/core/design/tokens/dd_tokens.g.dart';
import 'package:dreampos/l10n/l10n.dart';
import 'package:dreampos/l10n/status_labels.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final _cyrillic = RegExp('[Ѐ-ӿ]');

void main() {
  group('DdTone', () {
    test('every tone resolves in both themes', () {
      for (final c in [DdColors.light, DdColors.dark]) {
        for (final t in DdTone.values) {
          final r = t.colors(c);
          expect(r.subtle, isNot(r.text), reason: '$t');
        }
      }
      final d = DdTone.danger.colors(DdColors.light);
      expect(d.fill, DdColors.light.danger);
      expect(d.onFill, DdColors.light.onDanger);
      expect(d.subtle, DdColors.light.dangerSubtle);
      expect(d.border, DdColors.light.dangerBorder);
      expect(d.text, DdColors.light.dangerText);
      final n = DdTone.neutral.colors(DdColors.dark);
      expect(n.fill, DdColors.dark.surfaceInverse);
      expect(n.subtle, DdColors.dark.surface2);
      expect(n.text, DdColors.dark.textSecondary);
    });
  });

  group('DdStatus', () {
    test('codes are the DATABASE_SCHEMA document enum values', () {
      expect(DdStatus.values.where((s) => s != DdStatus.unknown).map((s) => s.code).toSet(), {
        'draft',
        'pending_approval',
        'rejected',
        'cancelled',
        'posted',
        'reversed',
        'voided',
      });
    });

    test('fromCode round-trips and maps unknown values to unknown', () {
      for (final s in DdStatus.values) {
        expect(DdStatus.fromCode(s.code), s);
      }
      expect(DdStatus.fromCode('held'), DdStatus.unknown);
      expect(DdStatus.fromCode(''), DdStatus.unknown);
      expect(DdStatus.fromCode(null), DdStatus.unknown);
      expect(DdStatus.fromCode('POSTED'), DdStatus.unknown);
    });

    test('specs follow UI §7.10', () {
      expect(DdStatus.posted.spec.tone, DdTone.success);
      expect(DdStatus.pendingApproval.spec.tone, DdTone.warning);
      expect(DdStatus.pendingApproval.spec.lucide, 'hourglass');
      expect(DdStatus.rejected.spec.tone, DdTone.danger);
      expect(DdStatus.reversed.spec.tone, DdTone.danger);
      expect(DdStatus.cancelled.spec.lucide, 'circle-x');
      expect(DdStatus.draft.spec.lucide, 'circle-dashed');
      expect(
        DdStatus.unknown.spec,
        const DdStatusSpec(
          tone: DdTone.neutral,
          mark: DdStatusMark.icon,
          icon: Icons.help_outline,
          lucide: 'circle-help',
        ),
      );
    });
  });

  group('DdSyncState', () {
    test('ten states with specs (ПР-UI-28)', () {
      expect(DdSyncState.values, hasLength(10));
      expect(DdSyncState.values.map((s) => s.code).toSet(), {
        'synced',
        'pending',
        'sending',
        'offline',
        'long_offline',
        'license_grace',
        'license_restricted',
        'error',
        'stopped',
        'conflict',
      });
      expect(DdSyncState.values.map((s) => s.priority).toSet(), hasLength(10));
      expect(DdSyncState.sending.spec.spinning, isTrue);
      expect(DdSyncState.synced.spec.filled, isFalse);
      expect(DdSyncState.longOffline.spec.tone, DdTone.warning);
      expect(DdSyncState.longOffline.spec.bordered, isTrue);
      expect(DdSyncState.error.spec.tone, DdTone.danger);
    });

    test('thresholds and strips', () {
      expect(DdSyncState.offlineStripDelay, const Duration(seconds: 60));
      expect(DdSyncState.longOfflineThreshold, const Duration(hours: 24));
      expect(DdSyncState.offlineFor(const Duration(hours: 23)), DdSyncState.offline);
      expect(DdSyncState.offlineFor(const Duration(hours: 24)), DdSyncState.longOffline);

      final withStrip = DdSyncState.values.where((s) => s.spec.showsPosStrip).toSet();
      expect(withStrip, {
        DdSyncState.offline,
        DdSyncState.longOffline,
        DdSyncState.licenseGrace,
        DdSyncState.licenseRestricted,
      });
      final off = DdSyncState.offline.spec;
      expect(off.showsStripAfter(const Duration(seconds: 59)), isFalse);
      expect(off.showsStripAfter(const Duration(seconds: 60)), isTrue);
      expect(off.stripCollapsible, isTrue);
      expect(DdSyncState.longOffline.spec.stripCollapsible, isFalse);
      expect(DdSyncState.longOffline.spec.showsStripAfter(Duration.zero), isTrue);
      expect(DdSyncState.conflict.spec.showsStripAfter(const Duration(days: 1)), isFalse);
    });

    test('resolve follows the §7.7 priority', () {
      expect(DdSyncState.resolve(const []), DdSyncState.synced);
      expect(DdSyncState.resolve([DdSyncState.pending, DdSyncState.conflict]), DdSyncState.conflict);
      expect(DdSyncState.resolve([DdSyncState.offline, DdSyncState.licenseGrace]), DdSyncState.licenseGrace);
      expect(DdSyncState.resolve(DdSyncState.values), DdSyncState.licenseRestricted);
      final order = [...DdSyncState.values]..sort((a, b) => b.priority.compareTo(a.priority));
      expect(order, [
        DdSyncState.licenseRestricted,
        DdSyncState.stopped,
        DdSyncState.error,
        DdSyncState.licenseGrace,
        DdSyncState.longOffline,
        DdSyncState.offline,
        DdSyncState.conflict,
        DdSyncState.sending,
        DdSyncState.pending,
        DdSyncState.synced,
      ]);
    });
  });

  group('labels', () {
    test('ru texts are the UI ones', () {
      final l = L.of('ru');
      expect(statusLabel(l, DdStatus.draft), 'Черновик');
      expect(statusLabel(l, DdStatus.posted), 'Проведён');
      expect(statusLabel(l, DdStatus.pendingApproval), 'На согласовании');
      expect(statusLabel(l, DdStatus.rejected), 'Отклонён');
      expect(statusLabel(l, DdStatus.cancelled), 'Отменён');
      expect(statusLabel(l, DdStatus.reversed), 'Сторнирован');
      expect(statusLabel(l, DdStatus.voided), 'Аннулирован');
      expect(statusLabel(l, DdStatus.unknown), 'Не определён');

      expect(syncStateLabel(l, DdSyncState.synced), 'Синхронизировано');
      expect(syncStateLabel(l, DdSyncState.pending, count: 3), 'В очереди · 3');
      expect(syncStateLabel(l, DdSyncState.sending, count: 2), 'Отправка · 2');
      expect(syncStateLabel(l, DdSyncState.sending), 'Получение');
      expect(syncStateLabel(l, DdSyncState.offline, count: 14), 'Офлайн · 14 в очереди');
      expect(syncStateLabel(l, DdSyncState.longOffline, count: 412), 'Офлайн · 412 в очереди');
      expect(syncStateLabel(l, DdSyncState.licenseGrace, date: '5 дек. 2026'), 'Лицензия · до 5 дек. 2026');
      expect(syncStateLabel(l, DdSyncState.licenseRestricted), 'Лицензия не подтверждена');
      expect(syncStateLabel(l, DdSyncState.error), 'Ошибка синхронизации');
      expect(syncStateLabel(l, DdSyncState.stopped), 'Синхронизация остановлена');
      expect(syncStateLabel(l, DdSyncState.conflict, count: 2), 'Конфликт: 2');

      expect(syncStripLabel(l, DdSyncStrip.offline, count: 14, time: '13:42'), 'Нет связи с 13:42 · 14 в очереди');
      expect(
        syncStripLabel(l, DdSyncStrip.longOffline, count: 412),
        'Данные не отправлялись больше суток · 412 в очереди',
      );
      expect(syncStripLabel(l, DdSyncStrip.none), isNull);
      expect(syncStripLabel(l, DdSyncStrip.licenseGrace), isNull);
      expect(l.designSyncCheckConnection, 'Проверить подключение');
      expect(l.designSyncReconnected(14), 'Связь восстановлена · отправлено 14');
    });

    test('every status and sync state has a label in all languages', () {
      for (final code in supportedLanguageCodes) {
        final l = L.of(code);
        expect(l.localeName, code);
        final texts = <String>[
          for (final s in DdStatus.values) statusLabel(l, s),
          for (final s in DdSyncState.values) syncStateLabel(l, s, count: 7, date: '05.12.2026'),
          syncStateLabel(l, DdSyncState.sending, count: 0),
        ];
        for (final t in texts) {
          expect(t.trim(), isNotEmpty, reason: code);
          if (code == 'uz' || code == 'en') expect(_cyrillic.hasMatch(t), isFalse, reason: '$code: $t');
        }
        // Document statuses are distinct words in every language.
        expect(DdStatus.values.map((s) => statusLabel(l, s)).toSet(), hasLength(DdStatus.values.length), reason: code);
        expect(syncStateLabel(l, DdSyncState.pending, count: 7), contains('7'), reason: code);
        expect(syncStateLabel(l, DdSyncState.licenseGrace, date: '05.12.2026'), contains('05.12.2026'), reason: code);
      }
    });
  });

  group('PII masks (ST-24)', () {
    test('phone', () {
      expect(ddMaskPhone('+998 90 123-45-67'), '+998 •• ••• •• 67');
      expect(ddMaskPhone('998901234567'), '+998 •• ••• •• 67');
      expect(ddMaskPhone('90 123 45 67'), '•• ••• •• 67');
      expect(ddMaskPhone('+996 555 123 456'), '+996 ••• ••• • 56');
      expect(ddMaskPhone('12345'), '••• 45');
      // ST-24: a 1-digit country code never exposes operator digits.
      expect(ddMaskPhone('+7 916 123 45 67'), '+7 ••• ••• •• 67');
      // Unknown country code: only the last two digits stay visible.
      expect(ddMaskPhone('+44 20 7946 0958'), '••• ••• ••• • 58');
      expect(ddMaskPhone('7'), '••');
      expect(ddMaskPhone(''), '');
      expect(ddMaskPhone('n/a'), '');
    });

    test('email', () {
      expect(ddMaskEmail('aziz@mail.uz'), 'a•••@•••.uz');
      expect(ddMaskEmail('  b.k@shop.example.com '), 'b•••@•••.com');
      expect(ddMaskEmail('x@localhost'), 'x•••@•••');
      expect(ddMaskEmail('no-at-sign'), '•••');
      expect(ddMaskEmail('@mail.uz'), '•••');
      expect(ddMaskEmail(''), '•••');
    });
  });

  group('support line (ST-23)', () {
    test('format', () {
      expect(
        ddSupportLine(codeWord: 'Код', code: 'ERR-M19-202', key: 'license_suspended', time: '27 нояб. 2026, 14:05'),
        'Код ERR-M19-202 · license_suspended · 27 нояб. 2026, 14:05',
      );
      expect(
        ddSupportLine(
          codeWord: 'Код',
          code: 'ERR-M19-202',
          key: 'license_suspended',
          requestWord: 'запрос',
          requestId: 'r-81f2',
          time: '14:05',
        ),
        'Код ERR-M19-202 · license_suspended · запрос r-81f2 · 14:05',
      );
      expect(ddSupportLine(codeWord: 'Code', code: 'ERR-M02-001', requestId: '', key: ''), 'Code ERR-M02-001');
      final l = L.of('ru');
      expect(
        ddSupportLine(
          codeWord: l.designErrCodeWord,
          code: 'ERR-M25-013',
          key: 'marking_offline',
          requestWord: l.designErrRequestWord,
          requestId: 'abc',
        ),
        'Код ERR-M25-013 · marking_offline · запрос abc',
      );
    });

    test('code shape', () {
      expect(ddIsErrorCode('ERR-M19-202'), isTrue);
      expect(ddIsErrorCode('ERR‑M19‑202'), isTrue);
      expect(ddIsErrorCode('REPORT_TIMEOUT'), isFalse);
      expect(ddIsErrorCode('ERR-19-202'), isFalse);
    });
  });
}
