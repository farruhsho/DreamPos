// Settings → «Синхронизация» (D-025, spec §10, §11): status card, «Синхронизировать
// сейчас», connect wizard (sign in, or register the owner account → create a
// cloud store or join an existing one), disconnect, integrity check
// (SyncAggregates.verifyAll) and the list of sync conflicts (`sync_conflicts`).
// Behind Perm.manageSettings (the settings screen checks it).
import 'dart:async';

import 'package:drift/drift.dart' show Variable;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/database.dart';
import '../../../core/doc_number.dart';
import '../../../core/money.dart';
import '../../../core/providers.dart';
import '../../../core/db/aggregates.dart';
import '../../../modules/m22_data/data/conflict_text.dart';
import '../../../modules/m22_data/data/sync_service.dart';
import '../../../modules/m22_data/data/transport.dart';
import '../../../core/design/design.dart';
import '../../../core/widgets/widgets.dart';
import '../../../l10n/l10n.dart';
import '../../platform/platform_screen.dart' show openPlatform;
import '../settings_widgets.dart';
import '../sync_widgets.dart';
import '../../../modules/m22_data/application/conflict_service.dart';
import '../../../modules/m22_data/application/providers.dart';
import '../../../domain/posting/command_context.dart';
import '../../../modules/m03_access/domain/permission_guard.dart';
import '../../../core/registries/conflict_kinds.g.dart';

/// «Синхронизация».
class SyncSection extends ConsumerStatefulWidget {
  const SyncSection({super.key});

  @override
  ConsumerState<SyncSection> createState() => _SyncSectionState();
}

class _SyncSectionState extends ConsumerState<SyncSection> {
  bool _busy = false;

  SyncService get _svc => ref.read(syncServiceProvider);

  @override
  void initState() {
    super.initState();
    // Fresh pending count / state when the section opens.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_svc.refreshStatus().then((_) {}, onError: (_) {}));
    });
  }

  Future<void> _syncNow() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final r = await _svc.syncNow();
      if (mounted) showSuccess(context, context.l10n.syncDoneToast('${r.pushed}', '${r.pulled}'));
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _connect() async {
    if (_busy) return;
    final out = await showSyncConnectDialog(context);
    if (!mounted || out == null) return;
    final store = out.store;
    if (store != null) {
      final code = ref.read(syncStatusProvider).deviceCode ?? '';
      showSuccess(context, context.l10n.syncConnectedToast(store.name, code));
    } else if (out.error != null) {
      showError(context, out.error!);
    }
    ref.invalidate(syncHasBusinessDataProvider);
  }

  Future<void> _signInAgain() async {
    if (_busy) return;
    final out = await showSyncConnectDialog(context, reauthOnly: true);
    if (!mounted || out == null) return;
    await _syncNow();
  }

  Future<void> _disconnect(SyncStatus s) async {
    if (_busy) return;
    final l = context.l10n;
    final ok = await confirm(
      context,
      title: l.syncDisconnectTitle,
      message: l.syncDisconnectMessage(s.storeName ?? ''),
      ok: l.syncDisconnect,
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    await runGuarded(context, _svc.disconnect, success: context.l10n.syncDisconnectedToast);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final status = ref.watch(syncStatusProvider);
    final available = ref.watch(syncTransportFactoryProvider) != null;
    final dd = context.dd;
    return SectionView(
      title: l.settingsSecSync,
      description: l.syncSectionDesc,
      children: [
        if (!available && !status.configured) InfoBanner(tone: DdTone.warning, text: l.syncUnavailable),
        _StatusCard(
          status: status,
          busy: _busy,
          canConnect: available,
          onConnect: _connect,
          onSyncNow: _syncNow,
          onSignInAgain: _signInAgain,
          onDisconnect: () => _disconnect(status),
        ),
        const _IntegrityCard(),
        const _ConflictsCard(),
        // D-027: the platform console (owner / super admins of DreamPOS).
        SettingsCard(
          child: ListTile(
            key: const ValueKey('sync-platform-link'),
            contentPadding: const EdgeInsets.symmetric(horizontal: DdSpace.s20, vertical: DdSpace.s4),
            leading: const SettingsIcon(DdIcons.shield),
            title: Text(l.platformEntryLink, style: dd.type.bodyStrong.copyWith(color: dd.colors.textPrimary)),
            subtitle: Text(l.platformEntryHint, style: dd.type.bodySm.copyWith(color: dd.colors.textTertiary)),
            trailing: DdIcon(DdIcons.externalLink, size: DdSizesTokens.iconSm, color: dd.colors.textTertiary),
            onTap: () => openPlatform(context),
          ),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ status

class _StatusCard extends StatelessWidget {
  const _StatusCard({
    required this.status,
    required this.busy,
    required this.canConnect,
    required this.onConnect,
    required this.onSyncNow,
    required this.onSignInAgain,
    required this.onDisconnect,
  });

  final SyncStatus status;
  final bool busy;
  final bool canConnect;
  final VoidCallback onConnect;
  final VoidCallback onSyncNow;
  final VoidCallback onSignInAgain;
  final VoidCallback onDisconnect;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    final s = status;
    final title = s.configured ? s.phase.labelIn(l) : l.syncOffTitle;
    final err = s.lastError;
    final needsSignIn = err != null && (err.kind == SyncErrorKind.auth || err.kind == SyncErrorKind.notSignedIn);
    final syncing = busy || s.phase == SyncPhase.syncing;
    final code = s.deviceCode;
    const iconSm = DdSizesTokens.iconSm;

    final facts = <Widget>[
      if (s.configured) _Fact(l.syncStoreLabel, s.storeName ?? '—'),
      if (code != null) _Fact(l.syncDeviceCode, code, hint: l.syncDeviceCodeExample(docNo(15, code))),
      if (s.configured) ...[
        _Fact(l.syncPending, '${s.pending}', key: const ValueKey('sync-pending')),
        _Fact(l.syncLastSync, s.lastSyncAt == null ? l.syncNever : formatDateTime(s.lastSyncAt!)),
      ],
      if (s.email != null && s.configured) _Fact(l.syncAccount, s.email!),
    ];

    return SettingsCard(
      key: const ValueKey('sync-status-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // SET-32 hero: phase tile, title and environment badge.
          Padding(
            padding: const EdgeInsets.all(DdSpace.s20),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SettingsIcon(
                  syncPhaseIcon(s.configured ? s.phase : SyncPhase.off),
                  tone: syncPhaseTone(s.configured ? s.phase : SyncPhase.off),
                  size: DdSizesTokens.rowPos,
                ),
                const SizedBox(width: DdSpace.s16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: DdSpace.s12,
                        runSpacing: DdSpace.s4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(title, style: dd.type.heading2.copyWith(color: c.textPrimary)),
                          if (s.configured && s.environment != null) SyncEnvBadge(s.environment!),
                        ],
                      ),
                      if (!s.configured) ...[
                        const SizedBox(height: DdSpace.s4),
                        Text(l.syncOffMessage, style: dd.type.body.copyWith(color: c.textSecondary)),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (facts.isNotEmpty) _FactsStrip(facts),
          // E5 (DB §4.7 п. 5, Р-4): the file was migrated to v8 while
          // connected; the exchange waits for the move to the new cloud.
          if (s.configured && s.v8Pending)
            Padding(
              padding: const EdgeInsets.fromLTRB(DdSpace.s20, 0, DdSpace.s20, DdSpace.s16),
              child: InfoBanner(
                key: const ValueKey('sync-v8-pending'),
                lucide: DdIcons.cloudOff,
                tone: DdTone.warning,
                text: l.syncV8Pending,
              ),
            ),
          if (s.configured && err != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(DdSpace.s20, 0, DdSpace.s20, DdSpace.s16),
              child: InfoBanner(
                key: const ValueKey('sync-last-error'),
                lucide: err.kind == SyncErrorKind.blocked
                    ? DdIcons.ban
                    : s.phase == SyncPhase.offline
                    ? DdIcons.cloudOff
                    : DdIcons.alertCircle,
                tone: s.phase == SyncPhase.offline ? DdTone.warning : DdTone.danger,
                text: s.nextRetryAt == null
                    ? err.messageIn(l)
                    : '${err.messageIn(l)}\n${l.syncNextRetry(formatTime(s.nextRetryAt!))}',
              ),
            ),
          // CANON §22.12: the register clock differs from the server's.
          if (s.configured && s.clockSkewed)
            Padding(
              padding: const EdgeInsets.fromLTRB(DdSpace.s20, 0, DdSpace.s20, DdSpace.s16),
              child: InfoBanner(
                key: const ValueKey('sync-clock-skew'),
                lucide: DdIcons.clock,
                tone: DdTone.warning,
                text: l.syncClockSkew(clockSkewMinutes(s.clockSkew!)),
              ),
            ),
          // Card foot: actions aligned to the end.
          DecoratedBox(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: c.borderSubtle)),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: DdSpace.s20, vertical: DdSpace.s16),
              child: Wrap(
                spacing: DdSpace.s8,
                runSpacing: DdSpace.s8,
                alignment: WrapAlignment.end,
                children: [
                  if (!s.configured)
                    FilledButton.icon(
                      key: const ValueKey('sync-connect'),
                      onPressed: busy || !canConnect ? null : onConnect,
                      icon: const DdIcon(DdIcons.upload, size: iconSm),
                      label: Text(l.syncConnect),
                    ),
                  if (s.configured) ...[
                    OutlinedButton.icon(
                      key: const ValueKey('sync-disconnect'),
                      style: OutlinedButton.styleFrom(foregroundColor: c.dangerText),
                      onPressed: busy ? null : onDisconnect,
                      icon: const DdIcon(DdIcons.unlink, size: iconSm),
                      label: Text(l.syncDisconnect),
                    ),
                    if (needsSignIn)
                      OutlinedButton.icon(
                        key: const ValueKey('sync-sign-in-again'),
                        onPressed: busy ? null : onSignInAgain,
                        icon: const DdIcon(DdIcons.logIn, size: iconSm),
                        label: Text(l.syncSignInAgain),
                      ),
                    FilledButton.icon(
                      key: const ValueKey('sync-now'),
                      onPressed: syncing ? null : onSyncNow,
                      icon: syncing
                          ? const SizedBox.square(dimension: iconSm, child: CircularProgressIndicator(strokeWidth: 2))
                          : const DdIcon(DdIcons.refresh, size: iconSm),
                      label: Text(l.syncSyncNow),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Tone of a sync phase (status tile in the settings card).
DdTone syncPhaseTone(SyncPhase p) => switch (p) {
  SyncPhase.off => DdTone.neutral,
  SyncPhase.idle => DdTone.success,
  SyncPhase.syncing => DdTone.info,
  SyncPhase.offline => DdTone.warning,
  SyncPhase.error => DdTone.danger,
};

/// Lucide icon of a sync phase.
DdIconData syncPhaseIcon(SyncPhase p) => switch (p) {
  SyncPhase.off => DdIcons.cloudOff,
  SyncPhase.idle => DdIcons.cloudCheck,
  SyncPhase.syncing => DdIcons.refresh,
  SyncPhase.offline => DdIcons.cloudOff,
  SyncPhase.error => DdIcons.cloudAlert,
};

/// `set-facts`: facts in a grid with hairline separators (3 or 4 columns on
/// wide cards, 2 on phones).
class _FactsStrip extends StatelessWidget {
  const _FactsStrip(this.facts);
  final List<Widget> facts;

  @override
  Widget build(BuildContext context) {
    final line = BorderSide(color: context.dd.colors.borderSubtle);
    return LayoutBuilder(
      builder: (context, box) {
        final n = facts.length;
        final cols = box.maxWidth >= 720 ? (n <= 4 ? n : 3) : (box.maxWidth >= 300 ? 2 : 1);
        final rows = <Widget>[];
        for (var i = 0; i < n; i += cols) {
          final cells = facts.sublist(i, (i + cols).clamp(0, n));
          rows.add(
            DecoratedBox(
              decoration: BoxDecoration(border: Border(top: line)),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var j = 0; j < cols; j++)
                      Expanded(
                        child: DecoratedBox(
                          decoration: BoxDecoration(border: j == 0 ? null : Border(left: line)),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: DdSpace.s20, vertical: DdSpace.s12),
                            child: j < cells.length ? cells[j] : const SizedBox.shrink(),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows);
      },
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact(this.label, this.value, {super.key, this.hint});
  final String label;
  final String value;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: dd.type.caption.copyWith(color: c.textTertiary)),
        const SizedBox(height: DdSpace.s2),
        Text(
          value,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: dd.type.bodyStrong.copyWith(color: c.textPrimary, fontFeatures: const [FontFeature.tabularFigures()]),
        ),
        if (hint != null) Text(hint!, style: dd.type.caption.copyWith(color: c.textTertiary)),
      ],
    );
  }
}

// --------------------------------------------------------------- integrity

/// A cache mismatch ready for display.
class SyncMismatchView {
  const SyncMismatchView({required this.label, required this.subject, required this.cached, required this.derived});
  final String label;
  final String subject;
  final String cached;
  final String derived;
}

const _moneyColumns = {'debt_balance', 'bonus_balance', 'balance', 'paid', 'refunded_total', 'value'};
const _qtyColumns = {'qty_on_hand', 'received_qty', 'returned_qty'};

String _cacheLabel(AggregateMismatch m, AppLocalizations l) => switch ((m.table, m.column)) {
  ('stock_balances', 'qty_on_hand' || 'value') => l.syncCacheStock,
  ('customers', 'debt_balance') => l.syncCacheDebt,
  ('customers', 'bonus_balance') => l.syncCacheBonus,
  ('suppliers', 'balance') => l.syncCacheSupplierBalance,
  ('gift_cards', 'balance') => l.syncCacheGiftBalance,
  ('gift_cards', 'status') => l.syncCacheGiftStatus,
  ('purchase_orders', 'paid') => l.syncCachePoPaid,
  ('purchase_order_items', 'received_qty') => l.syncCachePoReceived,
  ('sales', 'refunded_total') => l.syncCacheSaleRefunded,
  ('sales', 'status') => l.syncCacheSaleStatus,
  ('sale_items', 'returned_qty') => l.syncCacheReturnedQty,
  _ => '${m.table}.${m.column}',
};

String _value(String column, Object? v) {
  if (v == null) return '—';
  if (_moneyColumns.contains(column) && v is num) return Money.format(v.toInt());
  if (_qtyColumns.contains(column) && v is num) return Qty.format(v.toDouble());
  return '$v';
}

/// Resolves names / document numbers of the mismatched rows.
Future<List<SyncMismatchView>> describeMismatches(
  AppDatabase db,
  List<AggregateMismatch> list,
  AppLocalizations l,
) async {
  Future<String?> one(String sql, String id, String Function(QueryRowLike r) f) async {
    final r = await db.customSelect(sql, variables: [Variable<String>(id)]).getSingleOrNull();
    return r == null ? null : f(QueryRowLike(r.data));
  }

  final out = <SyncMismatchView>[];
  for (final m in list) {
    String? subject;
    try {
      subject = switch (m.table) {
        'products' ||
        'customers' ||
        'suppliers' => await one('SELECT name FROM ${m.table} WHERE id = ?', m.id, (r) => r.str('name')),
        'gift_cards' => await one('SELECT code FROM gift_cards WHERE id = ?', m.id, (r) => r.str('code')),
        // key <warehouse>|<variant>|<batch> (E5 G4)
        'stock_balances' => await one(
            'SELECT name FROM products WHERE id = ?', m.id.split('|').elementAtOrNull(1) ?? m.id, (r) => r.str('name')),
        'sales' => await one(
          'SELECT number, device_code FROM sales WHERE id = ?',
          m.id,
          (r) => l.syncSubjectReceipt(docNo(r.integer('number'), r.strOrNull('device_code'))),
        ),
        'purchase_orders' => await one(
          'SELECT number, device_code FROM purchase_orders WHERE id = ?',
          m.id,
          (r) => l.syncSubjectOrder(docNo(r.integer('number'), r.strOrNull('device_code'))),
        ),
        'sale_items' => await one(
          'SELECT s.number, s.device_code, i.product_name AS name FROM sale_items i '
          'JOIN sales s ON s.id = i.sale_id WHERE i.id = ?',
          m.id,
          (r) => '${l.syncSubjectReceipt(docNo(r.integer('number'), r.strOrNull('device_code')))} · ${r.str('name')}',
        ),
        'purchase_order_items' => await one(
          'SELECT o.number, o.device_code, p.name FROM purchase_order_items i '
          'JOIN purchase_orders o ON o.id = i.order_id JOIN products p ON p.id = i.product_id WHERE i.id = ?',
          m.id,
          (r) => '${l.syncSubjectOrder(docNo(r.integer('number'), r.strOrNull('device_code')))} · ${r.str('name')}',
        ),
        _ => null,
      };
    } catch (_) {
      subject = null;
    }
    out.add(
      SyncMismatchView(
        label: _cacheLabel(m, l),
        subject: subject ?? m.id,
        cached: _value(m.column, m.cached),
        derived: _value(m.column, m.derived),
      ),
    );
  }
  return out;
}

/// Minimal typed reader over a raw row map.
class QueryRowLike {
  const QueryRowLike(this.data);
  final Map<String, Object?> data;
  String str(String k) => '${data[k] ?? ''}';
  String? strOrNull(String k) => data[k] as String?;
  int integer(String k) => (data[k] as num?)?.toInt() ?? 0;
}

class _IntegrityCard extends ConsumerStatefulWidget {
  const _IntegrityCard();

  @override
  ConsumerState<_IntegrityCard> createState() => _IntegrityCardState();
}

class _IntegrityCardState extends ConsumerState<_IntegrityCard> {
  bool _running = false;
  List<SyncMismatchView>? _result;
  Object? _error;

  Future<void> _run() async {
    if (_running) return;
    final l = context.l10n;
    setState(() {
      _running = true;
      _error = null;
    });
    try {
      final db = ref.read(databaseProvider);
      final list = await SyncAggregates.verifyAll(db);
      final views = await describeMismatches(db, list, l);
      if (mounted) setState(() => _result = views);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    final r = _result;
    final run = OutlinedButton.icon(
      key: const ValueKey('sync-integrity-run'),
      onPressed: _running ? null : _run,
      icon: _running
          ? const SizedBox.square(dimension: DdSizesTokens.iconSm, child: CircularProgressIndicator(strokeWidth: 2))
          : const DdIcon(DdIcons.clipboardCheck, size: DdSizesTokens.iconSm),
      label: Text(l.syncIntegrityRun),
    );
    final (DdIconData icon, DdTone tone, String text) = r == null
        ? (DdIcons.scan, DdTone.neutral, l.syncIntegrityNotRun)
        : r.isEmpty
        ? (DdIcons.checkCircle, DdTone.success, l.syncIntegrityOk)
        : (DdIcons.alertTriangle, DdTone.warning, l.syncIntegrityFound('${r.length}'));
    return SettingsGroup(
      key: const ValueKey('sync-integrity'),
      title: l.syncIntegrityTitle,
      description: l.syncIntegrityDesc,
      child: SettingsCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_error != null)
              Padding(
                padding: const EdgeInsets.all(DdSpace.s16),
                child: SyncErrorBox(
                  _error!,
                  action: TextButton(onPressed: _run, child: Text(l.commonRetry)),
                ),
              )
            else if (_running && r == null)
              SettingRow(
                leading: const SizedBox.square(
                  dimension: DdSizesTokens.iconMd,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                title: l.syncIntegrityRun,
                control: run,
              )
            else
              SettingRow(
                leading: SettingsIcon(icon, tone: tone),
                title: text,
                control: run,
              ),
            if (r != null)
              for (final m in r.take(100)) ...[
                Divider(height: 1, thickness: 1, color: c.borderSubtle),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: DdSpace.s20, vertical: DdSpace.s12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      DdIcon(DdIcons.gitCompare, size: DdSizesTokens.iconSm, color: c.warningText),
                      const SizedBox(width: DdSpace.s12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${m.label}: ${m.subject}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: dd.type.bodyStrong.copyWith(color: c.textPrimary),
                            ),
                            Text(
                              l.syncIntegrityValues(m.cached, m.derived),
                              style: dd.type.bodySm.copyWith(
                                color: c.textTertiary,
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
          ],
        ),
      ),
    );
  }
}

// --------------------------------------------------------------- conflicts

String syncConflictKindLabel(String kind, AppLocalizations l) => ConflictText.kindLabel(l, kind);

DdIconData _conflictIcon(String kind) => switch (kind) {
  SyncConflictKind.uniqueBarcode || SyncConflictKind.uniqueSku || SyncConflictKind.uniquePlu => DdIcons.barcode,
  SyncConflictKind.uniqueCard => DdIcons.idCard,
  SyncConflictKind.uniqueGiftCode => DdIcons.gift,
  SyncConflictKind.negativeStock => DdIcons.package,
  SyncConflictKind.negativeGiftBalance => DdIcons.gift,
  SyncConflictKind.negativeBonus => DdIcons.award,
  SyncConflictKind.uniqueNumber => DdIcons.hash,
  SyncConflictKind.voidReturn || SyncConflictKind.overReturn => DdIcons.undo2,
  SyncConflictKind.identity => DdIcons.copy,
  SyncConflictKind.doubleVoid || SyncConflictKind.voidRedeem => DdIcons.gift,
  SyncConflictKind.rejected => DdIcons.ban,
  ConflictKinds.normalize => DdIcons.sliders,
  _ => DdIcons.alertTriangle,
};

/// Duplicates are the serious kind (danger); the rest are warnings.
DdTone _conflictTone(String kind) => switch (kind) {
  SyncConflictKind.uniqueBarcode ||
  SyncConflictKind.uniqueSku ||
  SyncConflictKind.uniquePlu ||
  SyncConflictKind.uniqueCard ||
  SyncConflictKind.uniqueGiftCode ||
  SyncConflictKind.uniqueNumber ||
  SyncConflictKind.identity => DdTone.danger,
  _ => DdTone.warning,
};

class _ConflictsCard extends ConsumerStatefulWidget {
  const _ConflictsCard();

  @override
  ConsumerState<_ConflictsCard> createState() => _ConflictsCardState();
}

class _ConflictsCardState extends ConsumerState<_ConflictsCard> {
  bool _showResolved = false;

  Future<void> _mark(Iterable<String> ids) async {
    final list = ids.toList();
    if (list.isEmpty) return;
    final db = ref.read(databaseProvider);
    await runGuarded(context, () async {
      await ConflictService(db, PermissionGuard.forDb(db)).resolve(CommandContext.of(currentUserId(ref)), list);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final dd = context.dd;
    final cs = dd.colors;
    final all = ref.watch(syncConflictsProvider);
    final open = all.value?.where((c) => c.isActive).toList() ?? const <SyncConflict>[];
    return SettingsGroup(
      key: const ValueKey('sync-conflicts'),
      title: l.syncConflictsTitle,
      description: l.syncConflictsSubtitle,
      trailing: open.isEmpty
          ? null
          : IconButton(
              key: const ValueKey('sync-conflicts-mark-all'),
              tooltip: l.syncConflictsMarkAll,
              onPressed: () => _mark(open.map((c) => c.id)),
              icon: const DdIcon(DdIcons.checkCheck),
            ),
      child: SettingsCard(
        child: AsyncView(
          value: all,
          onRetry: () => ref.invalidate(syncConflictsProvider),
          data: (list) {
            final shown = _showResolved ? list : open;
            final hasResolved = list.length > open.length;
            final rows = <Widget>[
              if (shown.isEmpty)
                SettingRow(
                  leading: const SettingsIcon(DdIcons.checkCircle, tone: DdTone.success),
                  title: l.syncConflictsEmpty,
                ),
              for (final (c, body) in [for (final c in shown) (c, ConflictText.body(l, c))])
                ListTile(
                  key: ValueKey('sync-conflict-${c.id}'),
                  contentPadding: const EdgeInsets.fromLTRB(DdSpace.s20, DdSpace.s8, DdSpace.s8, DdSpace.s8),
                  leading: SettingsIcon(
                    !c.isActive ? DdIcons.checkCircle : _conflictIcon(c.kind),
                    tone: !c.isActive ? DdTone.neutral : _conflictTone(c.kind),
                    size: DdSizesTokens.avatarMd,
                  ),
                  title: Text(
                    syncConflictKindLabel(c.kind, l),
                    style: dd.type.heading3.copyWith(color: !c.isActive ? cs.textSecondary : cs.textPrimary),
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (body != null && body.isNotEmpty)
                        Text(
                          body,
                          maxLines: 5,
                          overflow: TextOverflow.ellipsis,
                          style: dd.type.body.copyWith(color: cs.textSecondary),
                        ),
                      Text(formatDateTime(c.at), style: dd.type.bodySm.copyWith(color: cs.textTertiary)),
                    ],
                  ),
                  isThreeLine: body != null && body.isNotEmpty,
                  trailing: !c.isActive
                      ? null
                      : IconButton(
                          tooltip: l.syncConflictMarkRead,
                          onPressed: () => _mark([c.id]),
                          icon: const DdIcon(DdIcons.check),
                        ),
                ),
              if (hasResolved)
                SettingsSwitchTile(
                  title: l.syncConflictsShowResolved,
                  value: _showResolved,
                  onChanged: (v) => setState(() => _showResolved = v),
                ),
            ];
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, w) in rows.indexed) ...[
                  if (i > 0) Divider(height: 1, thickness: 1, color: cs.borderSubtle),
                  w,
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

// ---------------------------------------------------------- connect dialog

/// Result of the connect dialog: [store] on success; [error] when the
/// database got connected but the first sync failed (the status shows it).
class SyncConnectOutcome {
  const SyncConnectOutcome({this.store, this.error});
  final StoreInfo? store;
  final Object? error;
}

/// Sign in → create a cloud store or join an existing one. With
/// [reauthOnly] (connected database, session expired) only the sign-in step
/// is shown and the endpoint is fixed. Returns null when cancelled.
Future<SyncConnectOutcome?> showSyncConnectDialog(BuildContext context, {bool reauthOnly = false}) =>
    showDialog<SyncConnectOutcome>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ConnectDialog(reauthOnly: reauthOnly),
    );

enum _Mode { create, join }

class _ConnectDialog extends ConsumerStatefulWidget {
  const _ConnectDialog({required this.reauthOnly});
  final bool reauthOnly;

  @override
  ConsumerState<_ConnectDialog> createState() => _ConnectDialogState();
}

class _ConnectDialogState extends ConsumerState<_ConnectDialog> {
  final _createForm = GlobalKey<FormState>();
  final _name = TextEditingController();
  int _step = 0;
  String? _email;

  /// The account was just registered here (it has no stores yet).
  bool _newAccount = false;
  _Mode _mode = _Mode.create;
  StoreEnvironment _env = StoreEnvironment.test;

  /// Why production cannot be chosen (demo database / test data), or null.
  String? _prodBlock;
  String? _joinBlock;

  /// The store this disconnected database may rejoin despite its data.
  ({String id, String? name})? _rejoin;
  AsyncValue<List<StoreInfo>> _stores = const AsyncLoading();
  String? _storeId;
  bool _busy = false;
  Object? _error;

  /// The sign-in form is signing in or registering: the dialog must not be
  /// closed then (a slow `accounts:signUp` would create and store the
  /// account behind a closed dialog).
  bool _authBusy = false;

  /// The sign-in form shows «Создать аккаунт владельца» (its own banner
  /// replaces the sign-in intro).
  bool _registerMode = false;

  SyncService get _svc => ref.read(syncServiceProvider);

  bool get _canClose => !_busy && !_authBusy;

  @override
  void initState() {
    super.initState();
    _name.text = ref.read(settingProvider('store_name')) ?? '';
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _signIn(SyncEndpoint endpoint, String email, String password) async {
    final session = await _svc.signIn(endpoint: endpoint, email: email, password: password);
    await _signedIn(session);
  }

  /// «Создать аккаунт владельца»: then the same next step as after sign-in,
  /// with «Создать магазин в облаке» preselected (a new account has no stores).
  Future<void> _signUp(SyncEndpoint endpoint, String email, String password) async {
    final session = await _svc.signUp(endpoint: endpoint, email: email, password: password);
    await _signedIn(session, newAccount: true);
  }

  Future<void> _signedIn(SyncSession session, {bool newAccount = false}) async {
    if (!mounted) return;
    if (widget.reauthOnly) {
      Navigator.of(context).pop(const SyncConnectOutcome());
      return;
    }
    final block = await _svc.joinBlockReason();
    final rejoin = block == null ? null : await _svc.previousStore();
    final demo = await ref.read(databaseProvider).getSetting('demo_mode') == '1';
    final testData = await _svc.wasOnTestStore();
    if (!mounted) return;
    final l = context.l10n;
    setState(() {
      _email = session.email;
      _newAccount = newAccount;
      // Reconnecting to the store this register was disconnected from is
      // allowed with data (only that store is offered then).
      _rejoin = rejoin != null && block == SyncException(SyncErrorKind.notEmpty).message ? rejoin : null;
      _joinBlock = _rejoin == null ? block : null;
      _prodBlock = demo ? l.syncEnvProductionDemo : (testData ? l.syncErrTestData : null);
      _mode = _joinBlock == null && !newAccount ? _Mode.join : _Mode.create;
      _step = 1;
    });
    unawaited(_loadStores());
  }

  Future<void> _loadStores() async {
    setState(() => _stores = const AsyncLoading());
    try {
      var list = await _svc.listStores();
      final rejoin = _rejoin;
      if (rejoin != null) {
        list = [
          for (final s in list)
            if (s.id == rejoin.id) s,
        ];
      }
      if (!mounted) return;
      setState(() {
        _stores = AsyncData(list);
        if (list.length == 1) _storeId = list.first.id;
      });
    } catch (e, st) {
      if (mounted) setState(() => _stores = AsyncError(e, st));
    }
  }

  /// Creating / joining a cloud store is off until the v8 cloud (E6, Р-20).
  bool get _setupEnabled => ref.read(syncStoreSetupEnabledProvider);

  bool get _canSubmit =>
      _setupEnabled &&
      !_busy &&
      (_mode == _Mode.create || (_joinBlock == null && _storeId != null && _stores.hasValue));

  Future<void> _submit() async {
    if (!_canSubmit) return;
    if (_mode == _Mode.create && !(_createForm.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final info = _mode == _Mode.create
          ? await _svc.createStoreAndUpload(name: _name.text.trim(), environment: _env)
          : await _svc.joinStore(_storeId!);
      if (mounted) Navigator.of(context).pop(SyncConnectOutcome(store: info));
    } catch (e) {
      // Connected but the first sync failed: close, the status shows it.
      final connected = await _svc.isConnected().catchError((_) => false);
      if (!mounted) return;
      if (connected) {
        Navigator.of(context).pop(SyncConnectOutcome(error: e));
        return;
      }
      setState(() {
        _busy = false;
        _error = e;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final dd = context.dd;
    final prefill = ref.watch(syncPrefillProvider);
    return PopScope(
      canPop: _canClose,
      child: Dialog(
        insetPadding: const EdgeInsets.all(DdSpace.s16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: DdSizesTokens.dialogMd),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(DdSpace.s24, DdSpace.s20, DdSpace.s12, DdSpace.s4),
                child: Row(
                  children: [
                    const SettingsIcon(DdIcons.cloud, tone: DdTone.primary, size: DdSizesTokens.avatarMd),
                    const SizedBox(width: DdSpace.s12),
                    Expanded(
                      child: Text(
                        widget.reauthOnly ? l.syncSignInAgain : l.syncConnectTitle,
                        style: dd.type.heading2.copyWith(color: dd.colors.textPrimary),
                      ),
                    ),
                    IconButton(
                      key: const ValueKey('sync-connect-close'),
                      tooltip: l.commonClose,
                      onPressed: _canClose ? () => Navigator.of(context).pop() : null,
                      icon: const DdIcon(DdIcons.x),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(DdSpace.s24, DdSpace.s16, DdSpace.s24, DdSpace.s24),
                  child: _step == 0
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // Register mode has its own banner with the same content.
                            if (!_registerMode) ...[
                              InfoBanner(key: const ValueKey('sync-sign-in-intro'), text: l.syncSignInIntro),
                              const SizedBox(height: DdSpace.s20),
                            ],
                            switch (prefill) {
                              AsyncData(:final value) => SyncSignInForm(
                                prefill: value,
                                lockEndpoint: widget.reauthOnly && value.projectId != null,
                                onSignIn: _signIn,
                                // Re-sign-in keeps the store's account.
                                onSignUp: widget.reauthOnly ? null : _signUp,
                                onBusyChanged: _onAuthBusy,
                                onRegisterChanged: _onRegisterMode,
                              ),
                              AsyncError() => SyncSignInForm(
                                onSignIn: _signIn,
                                onSignUp: widget.reauthOnly ? null : _signUp,
                                onBusyChanged: _onAuthBusy,
                                onRegisterChanged: _onRegisterMode,
                              ),
                              _ => const Center(child: CircularProgressIndicator()),
                            },
                          ],
                        )
                      : _chooseStep(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _onAuthBusy(bool v) {
    if (mounted && v != _authBusy) setState(() => _authBusy = v);
  }

  void _onRegisterMode(bool v) {
    if (mounted && v != _registerMode) setState(() => _registerMode = v);
  }

  Widget _chooseStep(BuildContext context) {
    final l = context.l10n;
    final dd = context.dd;
    final sectionStyle = dd.type.label.copyWith(color: dd.colors.textSecondary);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            DdIcon(DdIcons.checkCircle, color: dd.colors.successText, size: DdSizesTokens.iconSm),
            const SizedBox(width: DdSpace.s8),
            Expanded(
              child: Text(
                _newAccount ? l.syncAccountCreated(_email ?? '') : l.syncSignedInAs(_email ?? ''),
                key: const ValueKey('sync-signed-in-as'),
                style: dd.type.bodySm.copyWith(color: dd.colors.textPrimary),
              ),
            ),
          ],
        ),
        if (_newAccount) ...[
          const SizedBox(height: DdSpace.s12),
          InfoBanner(
            key: const ValueKey('sync-sign-up-disable-hint'),
            lucide: DdIcons.lock,
            tone: DdTone.warning,
            text: l.syncSignUpDisableHint,
          ),
        ],
        const SizedBox(height: DdSpace.s20),
        Text(l.syncChooseAction, style: sectionStyle),
        const SizedBox(height: DdSpace.s8),
        RadioGroup<_Mode>(
          groupValue: _mode,
          onChanged: (v) {
            if (!_busy && v != null) setState(() => _mode = v);
          },
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SyncChoiceBox(
                selected: _mode == _Mode.join,
                child: RadioListTile<_Mode>(
                  key: const ValueKey('sync-mode-join'),
                  value: _Mode.join,
                  enabled: !_busy && _joinBlock == null,
                  contentPadding: syncChoicePadding,
                  title: Text(l.syncJoinStore),
                  subtitle: Text(
                    _joinBlock ?? (_rejoin == null ? l.syncJoinStoreHint : l.syncJoinRejoinHint(_rejoin!.name ?? '')),
                    style: _joinBlock == null ? null : TextStyle(color: dd.colors.warningText),
                  ),
                ),
              ),
              const SizedBox(height: DdSpace.s8),
              SyncChoiceBox(
                selected: _mode == _Mode.create,
                child: RadioListTile<_Mode>(
                  key: const ValueKey('sync-mode-create'),
                  value: _Mode.create,
                  enabled: !_busy,
                  contentPadding: syncChoicePadding,
                  title: Text(l.syncCreateStore),
                  subtitle: Text(l.syncCreateStoreHint),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: DdSpace.s20),
        if (_mode == _Mode.create)
          Form(
            key: _createForm,
            autovalidateMode: AutovalidateMode.onUserInteraction,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                DdTextField(
                  fieldKey: const ValueKey('sync-store-name'),
                  controller: _name,
                  enabled: !_busy,
                  label: l.syncStoreName,
                  validator: (v) => (v ?? '').trim().isEmpty ? l.commonRequired : null,
                ),
                const SizedBox(height: DdSpace.s16),
                Text(l.syncEnvironment, style: sectionStyle),
                const SizedBox(height: DdSpace.s8),
                RadioGroup<StoreEnvironment>(
                  groupValue: _env,
                  onChanged: (v) {
                    if (!_busy && v != null) setState(() => _env = v);
                  },
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SyncChoiceBox(
                        selected: _env == StoreEnvironment.test,
                        child: RadioListTile<StoreEnvironment>(
                          key: const ValueKey('sync-env-test'),
                          value: StoreEnvironment.test,
                          enabled: !_busy,
                          contentPadding: syncChoicePadding,
                          title: Text(l.syncEnvTest),
                          subtitle: Text(l.syncEnvTestHint),
                        ),
                      ),
                      const SizedBox(height: DdSpace.s8),
                      SyncChoiceBox(
                        selected: _env == StoreEnvironment.production,
                        child: RadioListTile<StoreEnvironment>(
                          key: const ValueKey('sync-env-production'),
                          value: StoreEnvironment.production,
                          enabled: !_busy && _prodBlock == null,
                          contentPadding: syncChoicePadding,
                          title: Text(l.syncEnvProduction),
                          subtitle: Text(_prodBlock ?? l.syncEnvProductionHint),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          )
        else ...[
          Text(l.syncChooseStore, style: sectionStyle),
          const SizedBox(height: DdSpace.s8),
          SyncStorePicker(
            stores: _stores,
            selected: _storeId,
            enabled: !_busy,
            onSelected: (id) => setState(() => _storeId = id),
            onRetry: _loadStores,
          ),
        ],
        if (_busy) SyncProgress(_mode == _Mode.create ? l.syncUploading : l.syncDownloading),
        if (!_setupEnabled) ...[
          const SizedBox(height: DdSpace.s12),
          InfoBanner(key: const ValueKey('sync-cloud-v8'), tone: DdTone.info, text: l.syncErrCloudV8Unavailable),
        ],
        if (_error != null) ...[const SizedBox(height: DdSpace.s12), SyncErrorBox(_error!)],
        const SizedBox(height: DdSpace.s24),
        Wrap(
          alignment: WrapAlignment.end,
          spacing: DdSpace.s8,
          runSpacing: DdSpace.s8,
          children: [
            TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(), child: Text(l.commonCancel)),
            FilledButton.icon(
              key: const ValueKey('sync-submit'),
              onPressed: _canSubmit ? _submit : null,
              icon: DdIcon(_mode == _Mode.create ? DdIcons.upload : DdIcons.download, size: DdSizesTokens.iconSm),
              label: Text(_mode == _Mode.create ? l.syncCreateAndUpload : l.syncConnect),
            ),
          ],
        ),
      ],
    );
  }
}
