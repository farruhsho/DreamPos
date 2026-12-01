import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database.dart';
import '../../core/design/design.dart';
import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../../modules/m16_staff/domain/staff_logic.dart';
import '../../modules/m03_access/application/providers.dart';
import 'staff_providers.dart';
import 'staff_widgets.dart';
import 'user_form_dialog.dart';
import '../../app/subscription_ui.dart' show ensureStaffLimit;

/// Employees list (STF-01): one table card with the filter bar on top; a
/// table from 840 px, list rows below.
class UsersTab extends ConsumerStatefulWidget {
  const UsersTab({super.key});

  @override
  ConsumerState<UsersTab> createState() => _UsersTabState();
}

/// Columns of the wide employees table.
const _cols = [
  StaffCol(flex: 6),
  StaffCol(flex: 3),
  StaffCol(flex: 3),
  StaffCol(flex: 3),
  StaffCol(width: 96, numeric: true),
  StaffCol(width: 48, center: true),
];

class _UsersTabState extends ConsumerState<UsersTab> {
  String _q = '';
  bool _showInactive = false;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final users = ref.watch(staffUsersProvider);
    final today = todayPeriod();
    final sessions = ref.watch(workSessionsProvider(today)).value ?? const <WorkSession>[];
    final now = DateTime.now();
    final worked = <String, Duration>{};
    final onShift = <String>{};
    for (final s in sessions) {
      worked[s.userId] = (worked[s.userId] ?? Duration.zero) + overlap(s, today.from, today.to, now: now);
      if (s.endedAt == null) onShift.add(s.userId);
    }

    final filters = LayoutBuilder(
      builder: (context, c) {
        final search = SearchField(hint: l.staffSearchHint, onChanged: (v) => setState(() => _q = v));
        final inactive = FilterChip(
          label: Text(l.staffInactiveFilter),
          tooltip: l.staffInactiveFilterTip,
          selected: _showInactive,
          onSelected: (v) => setState(() => _showInactive = v),
        );
        final compact = c.maxWidth < 600;
        final add = FilledButton.icon(
          key: const ValueKey('add_user'),
          onPressed: () {
            // R3: the tariff's limit of active staff accounts.
            final active = (users.value ?? const <User>[]).where((u) => u.isActive).length;
            if (!ensureStaffLimit(context, ref, active)) return;
            showUserFormDialog(context);
          },
          icon: const DdIcon(DdIcons.userPlus, size: DdSizesTokens.iconSm),
          label: Text(compact ? l.commonAdd : l.staffAddUser),
        );
        if (compact) {
          // Phone: full-width search, then filter + primary action on one row.
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              search,
              const SizedBox(height: DdSpace.s8),
              Row(
                children: [
                  inactive,
                  const SizedBox(width: DdSpace.s8),
                  Expanded(child: add),
                ],
              ),
            ],
          );
        }
        return Row(
          children: [
            // Fixed width: a loose Flexible next to the Spacer would leave half
            // the free space unused and pull «Добавить» off the right edge.
            SizedBox(width: 280, child: search),
            const SizedBox(width: DdSpace.s12),
            inactive,
            const Spacer(),
            const SizedBox(width: DdSpace.s12),
            add,
          ],
        );
      },
    );

    return StaffPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StaffFilterBar(child: filters),
          Expanded(
            child: AsyncView(
              value: users,
              onRetry: () => ref.invalidate(staffUsersProvider),
              data: (list) {
                final q = _q.toLowerCase();
                final filtered = list
                    .where((u) => _showInactive || u.isActive)
                    .where((u) => q.isEmpty || u.name.toLowerCase().contains(q) || (u.phone ?? '').contains(q))
                    .toList();
                if (filtered.isEmpty) {
                  return FillScroll(
                    child: Center(
                      child: list.isEmpty
                          ? DdEmptyState(kind: DdEmptyKind.empty, title: l.staffEmpty, message: l.staffEmptyHint)
                          : DdEmptyState(kind: DdEmptyKind.noResults, title: l.staffNobodyFound),
                    ),
                  );
                }
                return LayoutBuilder(
                  builder: (context, c) {
                    final table = c.maxWidth >= staffTableMinWidth;
                    final rows = ListView.separated(
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) => const StaffDivider(),
                      itemBuilder: (context, i) => _UserRow(
                        user: filtered[i],
                        worked: worked[filtered[i].id] ?? Duration.zero,
                        onShift: onShift.contains(filtered[i].id),
                        table: table,
                      ),
                    );
                    if (!table) return rows;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        StaffTableRow(
                          header: true,
                          cols: _cols,
                          cells: [
                            StaffHeadText(l.commonEmployee),
                            StaffHeadText(l.staffColRole),
                            StaffHeadText(l.staffColNow),
                            StaffHeadText(l.staffColLastLogin),
                            StaffHeadText(l.commonToday, align: TextAlign.end),
                            const SizedBox.shrink(),
                          ],
                        ),
                        const StaffDivider(),
                        Expanded(child: rows),
                      ],
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _UserRow extends ConsumerWidget {
  const _UserRow({required this.user, required this.worked, required this.onShift, required this.table});
  final User user;
  final Duration worked;
  final bool onShift;
  final bool table;

  Future<void> _toggleActive(BuildContext context, WidgetRef ref) async {
    final actor = ref.read(sessionProvider)?.user;
    if (actor == null) return;
    final l = context.l10n;
    final svc = ref.read(staffServiceProvider);
    if (user.isActive) {
      final ok = await confirm(
        context,
        title: l.staffDeactivateTitle(user.name),
        message: l.staffDeactivateMessage,
        ok: l.staffDeactivate,
        destructive: true,
      );
      if (!ok || !context.mounted) return;
      await runGuarded(
        context,
        () => svc.setActive(user.id, false, actor: actor),
        success: l.staffDeactivated(user.name),
      );
    } else {
      // R3: turning an employee back on counts against the tariff's limit
      // of active staff accounts, like adding one.
      final active = (ref.read(staffUsersProvider).value ?? const <User>[]).where((u) => u.isActive).length;
      if (!ensureStaffLimit(context, ref, active)) return;
      final pin = await showPinDialog(context, title: l.staffActivateTitle(user.name), message: l.staffActivateMessage);
      if (pin == null || !context.mounted) return;
      await runGuarded(
        context,
        () => svc.setActive(user.id, true, actor: actor, newPin: pin),
        success: l.staffReactivated(user.name),
      );
    }
  }

  /// Lifts the PIN lock (INV-12, `staff.manage`).
  Future<void> _unlock(BuildContext context, WidgetRef ref) async {
    final actor = ref.read(sessionProvider)?.user;
    if (actor == null) return;
    await runGuarded(
      context,
      () => ref.read(authServiceProvider).unlock(user.id, actorId: actor.id),
      success: context.l10n.staffUnlocked(user.name),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    final role = Role.parse(user.role);
    final session = ref.watch(sessionProvider);
    final actorRole = session?.role ?? Role.cashier;
    final editable = canEditUserWithRole(actorRole, role);
    final isMe = session?.user.id == user.id;
    final active = user.isActive;
    final lockedUntil = user.lockedUntil != null && user.lockedUntil!.isAfter(DateTime.now()) ? user.lockedUntil : null;
    final canUnlock = lockedUntil != null && (session?.can(Perm.manageStaff) ?? false);
    final phone = (user.phone ?? '').trim();
    final lastLogin = user.lastLoginAt == null ? l.staffNeverLoggedIn : formatDateTime(user.lastLoginAt!);
    const tabular = [FontFeature.tabularFigures()];

    final menu = PopupMenuButton<String>(
      tooltip: editable ? l.commonActions : l.staffErrOwnerEditOnlyOwner,
      enabled: editable,
      icon: const DdIcon(DdIcons.moreHorizontal),
      onSelected: (v) {
        if (v == 'edit') showUserFormDialog(context, user: user);
        if (v == 'toggle') _toggleActive(context, ref);
        if (v == 'unlock') _unlock(context, ref);
      },
      itemBuilder: (_) => [
        PopupMenuItem(value: 'edit', child: StaffMenuRow(DdIcons.pencil, l.staffEditAction)),
        if (canUnlock)
          PopupMenuItem(
              key: const ValueKey('staff-unlock'), value: 'unlock', child: StaffMenuRow(DdIcons.unlock, l.staffUnlock)),
        const PopupMenuDivider(),
        PopupMenuItem(
          value: 'toggle',
          enabled: !isMe,
          child: active
              ? StaffMenuRow(DdIcons.userX, l.staffDeactivate, danger: true)
              : StaffMenuRow(DdIcons.userCheck, l.staffActivate),
        ),
      ],
    );

    final name = Text(
      user.name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: dd.type.bodyStrong.copyWith(
        color: active ? c.textPrimary : c.textTertiary,
        decoration: active ? null : TextDecoration.lineThrough,
      ),
    );
    final title = Row(
      children: [
        Flexible(child: name),
        if (isMe) ...[const SizedBox(width: DdSpace.s8), DdBadge(label: l.staffYou, tone: DdTone.primary)],
      ],
    );
    final status = !active
        ? DdStatusPill(label: l.staffInactiveChip, tone: DdTone.neutral)
        : lockedUntil != null
        ? DdStatusPill(
            key: const ValueKey('staff-locked'),
            label: l.staffLockedUntil(formatTime(lockedUntil)),
            tone: DdTone.warning,
          )
        : onShift
        ? DdStatusPill(label: l.staffAtWork, tone: DdTone.success)
        : null;
    final caption = dd.type.caption.copyWith(color: c.textTertiary);
    final onTap = editable ? () => showUserFormDialog(context, user: user) : null;

    if (table) {
      return StaffTableRow(
        cols: _cols,
        minHeight: DdSizesTokens.rowPos,
        onTap: onTap,
        cells: [
          // `stf-person`: avatar, name (+ «Вы»), phone.
          Row(
            children: [
              StaffAvatar(user.name, muted: !active),
              const SizedBox(width: DdSpace.s12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    title,
                    if (phone.isNotEmpty) Text(phone, style: caption.copyWith(fontFeatures: tabular)),
                  ],
                ),
              ),
            ],
          ),
          DdBadge(label: role.labelIn(l)),
          status ?? Text('—', style: dd.type.body.copyWith(color: c.textTertiary)),
          Text(
            lastLogin,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: dd.type.bodySm.copyWith(color: c.textSecondary, fontFeatures: tabular),
          ),
          Text(
            worked > Duration.zero ? formatDuration(worked) : '—',
            style: dd.type.numeric.copyWith(color: worked > Duration.zero ? c.textPrimary : c.textTertiary),
          ),
          menu,
        ],
      );
    }

    // Phone / narrow: `dd-list-item`.
    final meta = [role.labelIn(l), if (phone.isNotEmpty) phone].join(' · ');
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: DdSizesTokens.rowPos),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(DdSpace.s16, DdSpace.s8, DdSpace.s4, DdSpace.s8),
          child: Row(
            children: [
              StaffAvatar(user.name, muted: !active),
              const SizedBox(width: DdSpace.s12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    title,
                    const SizedBox(height: DdSpace.s2),
                    Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: caption),
                  ],
                ),
              ),
              const SizedBox(width: DdSpace.s8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  ?status,
                  if (worked > Duration.zero)
                    Text(formatDuration(worked), style: dd.type.numeric.copyWith(color: c.textPrimary))
                  else if (status == null)
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 120),
                      child: Text(
                        lastLogin,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: caption.copyWith(fontFeatures: tabular),
                      ),
                    ),
                ],
              ),
              menu,
            ],
          ),
        ),
      ),
    );
  }
}
