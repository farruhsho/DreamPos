import 'dart:async';

import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/db/database.dart';
import '../../core/providers.dart';
import '../../core/design/design.dart';
import '../../core/widgets/widgets.dart';
import '../reports/tabs/insights_tab.dart' show canOpenRoute;
import '../../modules/m18_notify/application/notification_access.dart';
import '../../modules/m18_notify/application/notification_engine.dart';
import '../../l10n/l10n.dart';
import '../../app/routes.dart' show AppRoutes;

/// Kind metadata for display and navigation ([l] defaults to the UI
/// language): label, Lucide icon, the tone of its disc (`dash-disc`) and the
/// screen it opens.
({String label, DdIconData icon, DdTone tone, String? route}) kindInfo(String kind, [AppLocalizations? l]) =>
    _kindInfo(kind, l ?? L.current);

({String label, DdIconData icon, DdTone tone, String? route}) _kindInfo(String kind, AppLocalizations l) =>
    switch (kind) {
      NotificationKind.lowStock =>
        (label: l.notifKindLowStock, icon: DdIcons.package, tone: DdTone.warning, route: AppRoutes.stockBalances),
      NotificationKind.outOfStock =>
        (label: l.notifKindOutOfStock, icon: DdIcons.packageX, tone: DdTone.danger, route: AppRoutes.stockBalances),
      NotificationKind.debtDue => (label: l.notifKindDebt, icon: DdIcons.wallet, tone: DdTone.danger, route: AppRoutes.customers),
      NotificationKind.birthday =>
        (label: l.notifKindBirthday, icon: DdIcons.gift, tone: DdTone.info, route: AppRoutes.customers),
      NotificationKind.shift => (label: l.notifKindShift, icon: DdIcons.clock, tone: DdTone.warning, route: AppRoutes.salesShifts),
      NotificationKind.catalogGap =>
        (label: l.notifKindCatalog, icon: DdIcons.clipboardList, tone: DdTone.warning, route: AppRoutes.catalogProducts),
      NotificationKind.task => (label: l.notifKindTask, icon: DdIcons.checkCircle, tone: DdTone.primary, route: null),
      _ => (label: l.notifKindSystem, icon: DdIcons.info, tone: DdTone.neutral, route: null),
    };

/// The screen a notification opens: its kind's screen; a catalog gap opens
/// the catalog filtered by that gap («Без себестоимости»).
String? notificationRoute(AppNotification n) {
  final route = kindInfo(n.kind).route;
  if (n.kind == NotificationKind.catalogGap && n.refId != null && route != null) {
    return AppRoutes.catalogMissing(n.refId!);
  }
  return route;
}

final _notificationsProvider = StreamProvider.autoDispose<List<AppNotification>>((ref) {
  final db = ref.watch(databaseProvider);
  return (db.select(db.notifications)
        ..where((n) => n.deletedAt.isNull())
        ..orderBy([(n) => OrderingTerm.desc(n.createdAt)])
        ..limit(500))
      .watch();
});

/// Marks notifications read/unread (reference data: direct drift write + outbox).
Future<void> setNotificationsRead(AppDatabase db, Iterable<String> ids, {required bool read}) async {
  final list = ids.toList();
  if (list.isEmpty) return;
  final now = DateTime.now();
  await db.transaction(() async {
    await (db.update(db.notifications)..where((n) => n.id.isIn(list)))
        .write(NotificationsCompanion(isRead: Value(read), updatedAt: Value(now)));
    for (final id in list) {
      await db.markDirty('notifications', id);
    }
  });
}

/// Soft-deletes (or restores) notifications.
Future<void> softDeleteNotifications(AppDatabase db, Iterable<String> ids,
    {bool restore = false}) async {
  final list = ids.toList();
  if (list.isEmpty) return;
  final now = DateTime.now();
  await db.transaction(() async {
    await (db.update(db.notifications)..where((n) => n.id.isIn(list))).write(
        NotificationsCompanion(deletedAt: Value(restore ? null : now), updatedAt: Value(now)));
    for (final id in list) {
      await db.markDirty('notifications', id, op: restore ? 'upsert' : 'delete');
    }
  });
}

class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  @override
  ConsumerState<NotificationsScreen> createState() => _NotificationsScreenState();
}

/// Filter: null = all, '' = unread only, otherwise a kind.
class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  String? _filter;
  bool _checking = false;
  /// Swiped-away items hidden immediately (before the stream catches up), as
  /// Dismissible requires the dismissed child to leave the tree synchronously.
  final _hidden = <String>{};
  late final AppDatabase _db = ref.read(databaseProvider);

  Future<void> _setRead(Iterable<String> ids, bool read) =>
      setNotificationsRead(_db, ids, read: read);

  Future<void> _softDelete(Iterable<String> ids, {bool restore = false}) =>
      softDeleteNotifications(_db, ids, restore: restore);

  /// Soft-deletes one notification and offers "Отменить" in a snackbar.
  Future<void> _deleteWithUndo(AppNotification n) async {
    final messenger = ScaffoldMessenger.of(context);
    final l = context.l10n;
    final db = _db;
    setState(() => _hidden.add(n.id));
    try {
      await _softDelete([n.id]);
    } catch (e) {
      if (mounted) {
        setState(() => _hidden.remove(n.id));
        showError(context, e);
      }
      return;
    }
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(l.notifDeleted),
        action: SnackBarAction(
          label: l.notifUndo,
          onPressed: () async {
            await softDeleteNotifications(db, [n.id], restore: true);
            if (mounted) setState(() => _hidden.remove(n.id));
          },
        ),
      ));
  }

  Future<void> _checkNow() async {
    setState(() => _checking = true);
    try {
      final r = await runNotificationChecksDetailed(_db);
      if (!mounted) return;
      showSuccess(
          context,
          r.created == 0
              ? context.l10n.notifCheckNone
              : context.l10n.notifCheckCreated('${r.created}'));
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _deleteRead(List<AppNotification> all) async {
    final read = all.where((n) => n.isRead).map((n) => n.id).toList();
    if (read.isEmpty) return;
    final l = context.l10n;
    final ok = await confirm(context,
        title: l.notifDeleteReadTitle,
        message: l.notifDeleteReadMessage('${read.length}'),
        ok: l.commonDelete,
        destructive: true);
    if (!ok || !mounted) return;
    await runGuarded(context, () => _softDelete(read), success: l.notifDeleteReadDone);
  }

  void _open(AppNotification n) {
    if (!n.isRead) unawaited(_setRead([n.id], true).catchError((Object _) {}));
    final route = notificationRoute(n);
    if (route == null) return;
    if (!canOpenRoute(ref.read(sessionProvider), route)) {
      showError(context, context.l10n.notifNoAccess);
      return;
    }
    context.go(route);
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(_notificationsProvider);
    // SYS-06 / UR §12.6: only the kinds the user's rights receive; «Прочитать
    // все» and «Удалить прочитанные» act on these only.
    final keys = sessionPermissionKeys(ref.watch(sessionProvider), _db);
    final all = [
      for (final n in data.value ?? const <AppNotification>[])
        if (!_hidden.contains(n.id) && canSeeNotification(n.kind, keys)) n,
    ];
    final unread = all.where((n) => !n.isRead).length;
    final compact = context.isCompact;
    final l = context.l10n;
    final c = context.dd.colors;
    const spinner = SizedBox.square(
        dimension: DdSizesTokens.iconSm, child: CircularProgressIndicator(strokeWidth: 2));
    void readAll() => runGuarded(context, () => _setRead(all.where((n) => !n.isRead).map((n) => n.id), true),
        success: l.notifAllRead);

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.f5): () {
          if (!_checking) _checkNow();
        },
      },
      child: Focus(
        autofocus: true,
        child: PageScaffold(
          title: l.navNotifications,
          subtitle: unread == 0 ? l.notifAllReadShort : l.notifUnreadCount('$unread'),
          padding: EdgeInsets.zero,
          actions: [
            // SYS-06 page actions: «Проверить сейчас F5», «Прочитать все» and
            // «Ещё»; icon-only on a phone.
            if (compact)
              IconButton(
                tooltip: l.notifCheckNowTooltip,
                onPressed: _checking ? null : _checkNow,
                icon: _checking ? spinner : const DdIcon(DdIcons.refresh),
              )
            else
              Tooltip(
                message: l.notifCheckNowTooltip,
                child: OutlinedButton.icon(
                  key: const ValueKey('check-now'),
                  onPressed: _checking ? null : _checkNow,
                  icon: _checking ? spinner : const DdIcon(DdIcons.refresh),
                  label: Text(l.notifCheckNow),
                ),
              ),
            const SizedBox(width: DdSpace.s8),
            if (compact)
              IconButton(
                tooltip: l.notifReadAll,
                onPressed: unread == 0 ? null : readAll,
                icon: const DdIcon(DdIcons.checkCheck),
              )
            else
              Tooltip(
                message: l.notifReadAll,
                excludeFromSemantics: true,
                child: OutlinedButton.icon(
                  onPressed: unread == 0 ? null : readAll,
                  icon: const DdIcon(DdIcons.checkCheck),
                  label: Text(l.notifReadAll),
                ),
              ),
            const SizedBox(width: DdSpace.s4),
            PopupMenuButton<String>(
              tooltip: l.commonMore,
              icon: const DdIcon(DdIcons.moreHorizontal),
              onSelected: (v) {
                if (v == 'delete_read') _deleteRead(all);
              },
              itemBuilder: (_) {
                final enabled = all.any((n) => n.isRead);
                final color = enabled ? c.dangerText : c.textDisabled;
                return [
                  PopupMenuItem(
                    value: 'delete_read',
                    enabled: enabled,
                    child: Row(children: [
                      DdIcon(DdIcons.trash, size: DdSizesTokens.iconSm, color: color),
                      const SizedBox(width: DdSpace.s8),
                      Flexible(child: Text(l.notifDeleteRead, style: TextStyle(color: color))),
                    ]),
                  ),
                ];
              },
            ),
          ],
          body: AsyncView<List<AppNotification>>(
            value: data,
            onRetry: () => ref.invalidate(_notificationsProvider),
            data: (_) => _body(context, all),
          ),
        ),
      ),
    );
  }

  Widget _body(BuildContext context, List<AppNotification> list) {
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    final kinds = <String>{for (final n in list) n.kind}.toList()
      ..sort((a, b) => kindInfo(a, l).label.compareTo(kindInfo(b, l).label));
    final unread = list.where((n) => !n.isRead).length;
    final filtered = list
        .where((n) => _filter == null || (_filter == '' ? !n.isRead : n.kind == _filter))
        .toList();

    if (list.isEmpty) {
      // SYS-05-06 «Нет уведомлений»: centred on the page, no card.
      return SingleChildScrollView(
        child: _NotifEmpty(
          icon: DdIcons.bell,
          title: l.notifEmptyTitle,
          message: l.notifEmptyMessage,
          action: FilledButton.icon(
            onPressed: _checking ? null : _checkNow,
            icon: const DdIcon(DdIcons.refresh),
            label: Text(l.notifCheckNow),
          ),
        ),
      );
    }

    // group by local calendar day
    final groups = <String, List<AppNotification>>{};
    for (final n in filtered) {
      groups.putIfAbsent(_dayLabel(n.createdAt, l), () => []).add(n);
    }

    final g = ddPageGutter(context);
    // SYS-06: one `dd-card` holding the kind filter bar, the day groups and
    // the rows (full-bleed, divided by `border-subtle`).
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: DdSizesTokens.contentMax),
        child: CustomScrollView(slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(g, DdSpace.s8, g, g),
            sliver: DecoratedSliver(
              decoration: BoxDecoration(
                color: c.surface,
                borderRadius: DdRadius.borderLg,
                border: Border.all(color: c.borderDefault),
              ),
              sliver: SliverMainAxisGroup(slivers: [
                SliverToBoxAdapter(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s12),
                    decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.borderSubtle))),
                    child: _filterBar(context, [
                      ChoiceChip(
                        label: Text(l.notifFilterAll('${list.length}')),
                        selected: _filter == null,
                        showCheckmark: false,
                        onSelected: (_) => setState(() => _filter = null),
                      ),
                      ChoiceChip(
                        label: Text(l.notifFilterUnread('$unread')),
                        selected: _filter == '',
                        showCheckmark: false,
                        onSelected: (_) => setState(() => _filter = ''),
                      ),
                      for (final k in kinds)
                        ChoiceChip(
                          avatar: DdIcon(kindInfo(k, l).icon,
                              size: DdSizesTokens.iconSm,
                              color: _filter == k ? c.primaryText : c.textTertiary),
                          label: Text('${kindInfo(k, l).label} (${list.where((n) => n.kind == k).length})'),
                          selected: _filter == k,
                          showCheckmark: false,
                          onSelected: (_) => setState(() => _filter = _filter == k ? null : k),
                        ),
                    ]),
                  ),
                ),
                if (filtered.isEmpty)
                  // SYS-06 «Пусто по фильтру».
                  SliverToBoxAdapter(
                    child: _NotifEmpty(
                      icon: _filter == '' ? DdIcons.checkCheck : DdIcons.searchX,
                      title: _filter == '' ? l.notifAllRead : l.notifNoneOfKind,
                      compact: true,
                      action: TextButton(
                          onPressed: () => setState(() => _filter = null), child: Text(l.commonShowAll)),
                    ),
                  ),
                for (final e in groups.entries) ...[
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(DdSpace.s16, DdSpace.s12, DdSpace.s16, DdSpace.s4),
                      child: Text(e.key, style: dd.type.caption.copyWith(color: c.textTertiary)),
                    ),
                  ),
                  SliverList.builder(
                    itemCount: e.value.length,
                    itemBuilder: (_, i) => _tile(context, e.value[i]),
                  ),
                ],
                const SliverToBoxAdapter(child: SizedBox(height: DdSpace.s8)),
              ]),
            ),
          ),
        ]),
      ),
    );
  }

  /// Filter chips (`ov-kinds`): wrap on wide screens; one horizontally
  /// scrolling line on phones (two rows of chips pushed the list down).
  Widget _filterBar(BuildContext context, List<Widget> chips) {
    if (!context.isCompact) return Wrap(spacing: DdSpace.s6, runSpacing: DdSpace.s6, children: chips);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      child: Row(children: [
        for (var i = 0; i < chips.length; i++) ...[
          if (i > 0) const SizedBox(width: DdSpace.s6),
          chips[i],
        ],
      ]),
    );
  }

  /// One notification (`ov-note`): tone disc, title (600 while unread), body,
  /// time; the unread dot and the row actions on the right.
  Widget _tile(BuildContext context, AppNotification n) {
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    final info = kindInfo(n.kind, l);
    final tone = info.tone.colors(c);
    final hasBody = n.body != null && n.body!.isNotEmpty;
    // Phones: the menu moves to the time line, so the title gets the full
    // width of the row instead of wrapping into 3 short lines.
    final compact = context.isCompact;
    final time = Text(formatTime(n.createdAt),
        style: dd.type.caption.copyWith(color: c.textTertiary, fontFeatures: const [FontFeature.tabularFigures()]));
    final menu = PopupMenuButton<String>(
      tooltip: l.commonActions,
      icon: DdIcon(DdIcons.moreHorizontal, size: DdSizesTokens.iconSm, color: c.textSecondary),
      onSelected: (v) {
        switch (v) {
          case 'read':
            runGuarded(context, () => _setRead([n.id], !n.isRead));
          case 'open':
            _open(n);
          case 'delete':
            _deleteWithUndo(n);
        }
      },
      itemBuilder: (_) => [
        if (info.route != null) PopupMenuItem(value: 'open', child: Text(l.notifGoTo)),
        PopupMenuItem(
            value: 'read',
            child: Text(n.isRead ? l.notifMarkUnread : l.notifMarkRead)),
        PopupMenuItem(value: 'delete', child: Text(l.commonDelete)),
      ],
    );
    final dot = Container(
      width: DdSpace.s8,
      height: DdSpace.s8,
      decoration: BoxDecoration(color: c.primary, shape: BoxShape.circle),
    );
    final title = Text(
      n.title,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: dd.type.bodyStrong
          .copyWith(color: c.textPrimary, fontWeight: n.isRead ? FontWeight.w500 : FontWeight.w600),
    );
    final main = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (compact && !n.isRead)
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(padding: const EdgeInsets.only(top: DdSpace.s6), child: dot),
          const SizedBox(width: DdSpace.s8),
          Expanded(child: title),
        ])
      else
        title,
      // body is capped on its own, so the time line is never cut off
      if (hasBody) ...[
        const SizedBox(height: DdSpace.s2),
        Text(n.body!,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: dd.type.bodySm.copyWith(color: c.textSecondary)),
      ],
      if (compact)
        Row(children: [
          Expanded(child: time),
          SizedBox.square(dimension: DdSizesTokens.touchMin, child: menu),
        ])
      else ...[
        const SizedBox(height: DdSpace.s4),
        time,
      ],
    ]);
    Widget action(DdIconData icon, String tooltip, VoidCallback onPressed) => IconButton(
          tooltip: tooltip,
          onPressed: onPressed,
          iconSize: DdSizesTokens.iconSm,
          style: IconButton.styleFrom(
            fixedSize: const Size.square(DdSizesTokens.controlSm),
            minimumSize: const Size.square(DdSizesTokens.controlSm),
            padding: EdgeInsets.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          icon: DdIcon(icon, color: c.textSecondary),
        );
    return Dismissible(
      key: ValueKey(n.id),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: AlignmentDirectional.centerEnd,
        padding: const EdgeInsetsDirectional.only(end: DdSpace.s24),
        color: c.dangerSubtle,
        child: DdIcon(DdIcons.trash, color: c.dangerText),
      ),
      onDismissed: (_) => _deleteWithUndo(n),
      child: Material(
        key: ValueKey('notification-${n.id}'),
        type: MaterialType.transparency,
        child: InkWell(
          onTap: () => _open(n),
          hoverColor: c.surface3,
          splashFactory: NoSplash.splashFactory,
          child: Container(
            padding: EdgeInsets.fromLTRB(
                DdSpace.s16, DdSpace.s12, compact ? DdSpace.s4 : DdSpace.s12, compact ? 0 : DdSpace.s12),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.borderSubtle))),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: DdSizesTokens.avatarMd,
                height: DdSizesTokens.avatarMd,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: tone.subtle, shape: BoxShape.circle),
                child: DdIcon(info.icon, size: DdSizesTokens.iconSm, color: tone.text),
              ),
              const SizedBox(width: DdSpace.s12),
              Expanded(child: main),
              if (!compact) ...[
                const SizedBox(width: DdSpace.s8),
                SizedBox(
                  width: DdSpace.s8,
                  child: n.isRead ? null : Padding(padding: const EdgeInsets.only(top: DdSpace.s8), child: dot),
                ),
                const SizedBox(width: DdSpace.s8),
                action(n.isRead ? DdIcons.circleDot : DdIcons.check, n.isRead ? l.notifMarkUnread : l.notifMarkRead,
                    () => runGuarded(context, () => _setRead([n.id], !n.isRead))),
                action(DdIcons.trash, l.commonDelete, () => _deleteWithUndo(n)),
                SizedBox.square(dimension: DdSizesTokens.controlSm, child: menu),
              ],
            ]),
          ),
        ),
      ),
    );
  }

  String _dayLabel(DateTime d, AppLocalizations l) {
    final now = DateTime.now();
    final day = DateTime(d.year, d.month, d.day);
    final today = DateTime(now.year, now.month, now.day);
    final diff = today.difference(day).inDays;
    if (diff == 0) return l.commonToday;
    if (diff == 1) return l.commonYesterday;
    return formatDate(d);
  }
}

/// `dd-empty` with a Lucide icon (SYS-05-06 / SYS-06 empty states).
class _NotifEmpty extends StatelessWidget {
  const _NotifEmpty({required this.icon, required this.title, this.message, this.action, this.compact = false});
  final DdIconData icon;
  final String title;
  final String? message;
  final Widget? action;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: DdSpace.s24, vertical: compact ? DdSpace.s32 : DdSpace.s48),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: DdSizesTokens.emptyDisc,
              height: DdSizesTokens.emptyDisc,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: c.surface3, shape: BoxShape.circle),
              child: DdIcon(icon, size: DdSizesTokens.iconLg, color: c.textTertiary),
            ),
            const SizedBox(height: DdSpace.s16),
            Text(title, textAlign: TextAlign.center, style: dd.type.heading3.copyWith(color: c.textPrimary)),
            if (message != null) ...[
              const SizedBox(height: DdSpace.s6),
              Text(message!, textAlign: TextAlign.center, style: dd.type.bodySm.copyWith(color: c.textSecondary)),
            ],
            if (action != null) ...[const SizedBox(height: DdSpace.s20), action!],
          ]),
        ),
      ),
    );
  }
}
