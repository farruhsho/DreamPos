// Platform console tabs (D-027): «Обзор» (counts), «Магазины», «Пользователи»
// and, for the platform owner only, «Администраторы» (appoint a super admin
// by e-mail, deactivate / reactivate).
//
// Look: DREAM DEV Console (_shell/shell-console, SHELL §4): the console
// topbar with second-level `dd-tabs`; Overview = ADM-02 (page head and
// `dd-stat` grid), Admins = ADM-B-31 (staff table).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/platform/platform_providers.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../settings/sync_widgets.dart' show validateSyncEmail;
import 'platform_stores.dart';
import 'platform_updates.dart';
import 'platform_users.dart';
import 'platform_widgets.dart';

typedef PlatformAppBarBuilder = PreferredSizeWidget Function(PreferredSizeWidget? bottom, List<Widget> actions);

/// Re-reads everything the console shows.
void refreshPlatform(WidgetRef ref) {
  ref.invalidate(platformOverviewProvider);
  ref.invalidate(platformAdminsProvider);
  ref.invalidate(platformStoresPageProvider);
  ref.invalidate(platformStoreDetailProvider);
  ref.invalidate(platformProfilesPageProvider);
  ref.invalidate(platformProfileStoresProvider);
}

class PlatformConsole extends ConsumerWidget {
  const PlatformConsole({super.key, required this.access, required this.appBar});
  final PlatformAccess access;
  final PlatformAppBarBuilder appBar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    final owner = access.isOwner;
    final tabs = [
      (key: 'overview', icon: DdIcons.dashboard, label: l.platformTabOverview),
      (key: 'stores', icon: DdIcons.building, label: l.platformTabStores),
      (key: 'users', icon: DdIcons.users, label: l.platformTabUsers),
      if (owner) (key: 'admins', icon: DdIcons.idCard, label: l.platformTabAdmins),
    ];
    final phone = DdLayout.of(context).isPhone;
    return DefaultTabController(
      length: tabs.length,
      child: Scaffold(
        backgroundColor: c.canvas,
        appBar: appBar(
          // `dd-tabs`. Phone: every tab visible at once (icon over a caption),
          // so the owner-only «Администраторы» is never off-screen. Wider:
          // left-aligned, icon and label side by side.
          PreferredSize(
            preferredSize: Size.fromHeight(phone ? DdSizesTokens.controlPos : DdSizesTokens.controlLg),
            child: Container(
              color: c.surface,
              alignment: AlignmentDirectional.centerStart,
              child: TabBar(
                key: const ValueKey('platform-tabs'),
                isScrollable: !phone,
                tabAlignment: phone ? TabAlignment.fill : TabAlignment.start,
                padding: phone ? EdgeInsets.zero : const EdgeInsets.symmetric(horizontal: DdSpace.s16),
                labelPadding: phone
                    ? const EdgeInsets.symmetric(horizontal: DdSpace.s4)
                    : const EdgeInsets.symmetric(horizontal: DdSpace.s12),
                labelColor: c.textPrimary,
                unselectedLabelColor: c.textSecondary,
                labelStyle: (phone ? dd.type.caption : dd.type.body).copyWith(fontWeight: FontWeight.w500),
                unselectedLabelStyle: (phone ? dd.type.caption : dd.type.body).copyWith(fontWeight: FontWeight.w500),
                indicator: UnderlineTabIndicator(borderSide: BorderSide(color: c.primary, width: 2)),
                indicatorSize: TabBarIndicatorSize.tab,
                dividerColor: Colors.transparent,
                tabs: [
                  for (final t in tabs)
                    phone
                        ? Tab(
                            key: ValueKey('platform-tab-${t.key}'),
                            height: DdSizesTokens.controlPos,
                            icon: DdIcon(t.icon, size: DdSizesTokens.iconMd),
                            iconMargin: const EdgeInsets.only(bottom: DdSpace.s2),
                            child: Text(t.label, maxLines: 1, overflow: TextOverflow.ellipsis),
                          )
                        : Tab(
                            key: ValueKey('platform-tab-${t.key}'),
                            height: DdSizesTokens.controlLg,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                DdIcon(t.icon, size: DdSizesTokens.iconSm),
                                const SizedBox(width: DdSpace.s8),
                                Flexible(child: Text(t.label, maxLines: 1, overflow: TextOverflow.ellipsis)),
                              ],
                            ),
                          ),
                ],
              ),
            ),
          ),
          [
            IconButton(
              key: const ValueKey('platform-refresh'),
              tooltip: l.platformRefresh,
              icon: const DdIcon(DdIcons.refresh),
              onPressed: () => refreshPlatform(ref),
            ),
          ],
        ),
        body: TabBarView(
          children: [
            _OverviewTab(access: access),
            const PlatformStoresTab(),
            const PlatformUsersTab(),
            if (owner) const _AdminsTab(),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- overview

class _OverviewTab extends ConsumerWidget {
  const _OverviewTab({required this.access});
  final PlatformAccess access;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final dd = context.dd;
    final email = ref.watch(platformSessionProvider).session?.email ?? '';
    final overview = ref.watch(platformOverviewProvider);
    void goTab(int i) => DefaultTabController.of(context).animateTo(i);
    Widget grid(List<Widget> Function(double width) cards) => LayoutBuilder(
      builder: (context, box) {
        final cols = box.maxWidth >= 1000 ? 5 : (box.maxWidth >= 700 ? 3 : 2);
        final w = (box.maxWidth - DdSpace.s12 * (cols - 1)) / cols;
        return Wrap(spacing: DdSpace.s12, runSpacing: DdSpace.s12, children: cards(w));
      },
    );
    return PlatformScrollPage(
      key: const ValueKey('platform-overview'),
      children: [
        PlatformHead(
          title: l.platformTabOverview,
          subtitle: access.isOwner ? l.platformSignedInAsOwner(email) : l.platformSignedInAsAdmin(email),
        ),
        switch (overview) {
          AsyncData(:final value) => grid((w) {
            Widget card(String key, String label, int n, DdIconData icon, DdTone tone, int tab) => SizedBox(
              width: w,
              child: _StatTile(
                key: ValueKey('platform-stat-$key'),
                label: label,
                value: '$n',
                icon: icon,
                tone: tone,
                onTap: () => goTab(tab),
              ),
            );
            return [
              card('stores', l.platformStatStores, value.stores, DdIcons.building, DdTone.neutral, 1),
              card(
                'blocked-stores',
                l.platformStatBlockedStores,
                value.blockedStores,
                DdIcons.ban,
                value.blockedStores > 0 ? DdTone.danger : DdTone.neutral,
                1,
              ),
              card('profiles', l.platformStatProfiles, value.profiles, DdIcons.users, DdTone.neutral, 2),
              card(
                'blocked-profiles',
                l.platformStatBlockedProfiles,
                value.blockedProfiles,
                DdIcons.userX,
                value.blockedProfiles > 0 ? DdTone.danger : DdTone.neutral,
                2,
              ),
              card(
                'admins',
                l.platformStatAdmins,
                value.activeAdmins,
                DdIcons.idCard,
                DdTone.neutral,
                access.isOwner ? 3 : 0,
              ),
            ];
          }),
          AsyncError(:final error) => PlatformErrorBox(error, onRetry: () => ref.invalidate(platformOverviewProvider)),
          _ => grid((w) => [for (var i = 0; i < 5; i++) SizedBox(width: w, child: const _StatTile.loading())]),
        },
        const SizedBox(height: DdSpace.s16),
        Text(l.platformOverviewHint, style: dd.type.bodySm.copyWith(color: dd.colors.textTertiary)),
        const SizedBox(height: DdSpace.s16),
        // Platform-plus R2: this device's update channel (pilot / test).
        const PlatformUpdateChannelCard(),
      ],
    );
  }
}

/// `dd-stat`: the label with an icon, then the value (the label is the
/// first Text, the value the second).
class _StatTile extends StatelessWidget {
  const _StatTile({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    this.tone = DdTone.neutral,
    this.onTap,
  }) : loading = false;

  const _StatTile.loading() : label = '', value = '', icon = null, tone = DdTone.neutral, onTap = null, loading = true;

  final String label;
  final String value;
  final DdIconData? icon;
  final DdTone tone;
  final VoidCallback? onTap;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final phone = DdLayout.of(context).isPhone;
    final accent = tone == DdTone.neutral ? null : tone.colors(c).text;
    final labelStyle = dd.type.label.copyWith(color: c.textSecondary);
    final labelBox =
        MediaQuery.textScalerOf(context).scale(labelStyle.fontSize ?? DdSpace.s12) * (labelStyle.height ?? 1.3) * 2;
    return DdCard(
      onTap: onTap,
      semanticLabel: onTap == null ? null : label,
      padding: EdgeInsets.all(phone ? DdSpace.s12 : DdSpace.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: loading
            ? const [
                DdSkeleton.text(width: 120),
                SizedBox(height: DdSpace.s12),
                DdSkeleton.block(width: 64, height: 28),
              ]
            : [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // The label box always takes two lines, so every tile
                    // has the same height and the figures line up.
                    Expanded(
                      child: SizedBox(
                        height: labelBox,
                        child: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis, style: labelStyle),
                      ),
                    ),
                    if (icon != null) ...[
                      const SizedBox(width: DdSpace.s8),
                      DdIcon(icon!, size: DdSizesTokens.iconSm, color: accent ?? c.textTertiary),
                    ],
                  ],
                ),
                const SizedBox(height: DdSpace.s8),
                Text(value, style: (phone ? dd.type.kpiSm : dd.type.kpi).copyWith(color: accent ?? c.textPrimary)),
              ],
      ),
    );
  }
}

// ------------------------------------------------------------------ admins

class _AdminsTab extends ConsumerStatefulWidget {
  const _AdminsTab();

  @override
  ConsumerState<_AdminsTab> createState() => _AdminsTabState();
}

class _AdminsTabState extends ConsumerState<_AdminsTab> with PlatformBusy {
  void _changed() {
    ref.invalidate(platformAdminsProvider);
    ref.invalidate(platformOverviewProvider);
  }

  Future<void> _appoint() async {
    if (busy) return;
    final api = ref.read(platformSessionProvider.notifier).api;
    final admin = await showDialog<PlatformAdmin>(
      context: context,
      builder: (_) => _AppointDialog(api: api),
    );
    if (admin == null || !mounted) return;
    _changed();
    showSuccess(context, context.l10n.platformAdminAppointed(admin.email));
  }

  /// Deactivating is destructive: it asks for a reason (kept in the record
  /// and shown to the admin). Reactivating only confirms.
  Future<void> _setActive(PlatformAdmin a, bool active) async {
    if (busy) return;
    final l = context.l10n;
    String reason = '';
    if (active) {
      final ok = await confirm(
        context,
        title: l.platformAdminReactivateTitle,
        message: l.platformAdminReactivateMessage(a.email),
        ok: l.platformAdminReactivate,
      );
      if (!ok || !mounted) return;
    } else {
      final r = await askPlatformReason(
        context,
        title: l.platformAdminDeactivateTitle,
        message: l.platformAdminDeactivateMessage(a.email),
        ok: l.platformAdminDeactivate,
      );
      if (r == null || !mounted) return;
      reason = r;
    }
    final api = ref.read(platformSessionProvider.notifier).api;
    final done = await runPlatform(
      () => api.setAdminActive(a.uid, active, reason: reason),
      success: active ? l.platformAdminReactivated(a.email) : l.platformAdminDeactivated(a.email),
    );
    if (done && mounted) _changed();
  }

  Widget _action(PlatformAdmin a) {
    final l = context.l10n;
    const size = Size(0, DdSizesTokens.controlSm);
    return a.active
        ? OutlinedButton.icon(
            key: ValueKey('platform-admin-deactivate-${a.uid}'),
            style: platformDangerOutlineStyle(context).copyWith(minimumSize: const WidgetStatePropertyAll(size)),
            onPressed: busy ? null : () => _setActive(a, false),
            icon: const DdIcon(DdIcons.userX, size: DdSizesTokens.iconSm),
            label: Text(l.platformAdminDeactivate),
          )
        : OutlinedButton.icon(
            key: ValueKey('platform-admin-reactivate-${a.uid}'),
            style: OutlinedButton.styleFrom(minimumSize: size),
            onPressed: busy ? null : () => _setActive(a, true),
            icon: const DdIcon(DdIcons.rotateCcw, size: DdSizesTokens.iconSm),
            label: Text(l.platformAdminReactivate),
          );
  }

  List<String> _statusLines(PlatformAdmin a) {
    final l = context.l10n;
    return [
      if (!a.active) ...[
        l.platformAdminDeactivatedAt(platformDate(a.updatedAt)),
        if ((a.deactivatedReason ?? '').isNotEmpty) l.platformReasonValue(a.deactivatedReason!),
      ],
    ];
  }

  Widget _pill(PlatformAdmin a) {
    final l = context.l10n;
    return DdStatusPill(
      label: a.active ? l.platformAdminActive : l.platformAdminInactive,
      tone: a.active ? DdTone.success : DdTone.neutral,
    );
  }

  String _sub(PlatformAdmin a) =>
      [if (a.name.isNotEmpty) a.name, context.l10n.platformAppointedAt(platformDate(a.createdAt))].join(' · ');

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    final admins = ref.watch(platformAdminsProvider);
    final email = ref.watch(platformSessionProvider).session?.email ?? '';
    final table = !DdLayout.of(context).isPhone;
    final cols = [
      PlatformCol(l.platformColEmployee, flex: 3),
      PlatformCol(l.platformColStatus, flex: 2),
      const PlatformCol('', width: 168, end: true),
    ];
    const ownerAvatar = PlatformAvatar(icon: DdIcons.award, tone: DdTone.primary);
    final ownerRow = table
        ? PlatformTableRow(
            columns: cols,
            cells: [
              Row(
                children: [
                  ownerAvatar,
                  const SizedBox(width: DdSpace.s12),
                  Flexible(child: PlatformCellText(email, sub: l.platformRoleOwnerYou)),
                ],
              ),
              DdBadge(label: l.platformMemberOwner, tone: DdTone.primary),
              const SizedBox.shrink(),
            ],
          )
        : PlatformRowCard(
            leading: ownerAvatar,
            content: PlatformItemText(title: email, lines: [l.platformRoleOwnerYou]),
          );
    return PlatformScrollPage(
      key: const ValueKey('platform-admins'),
      children: [
        PlatformHead(
          title: l.platformTabAdmins,
          subtitle: l.platformAdminsIntro,
          actions: [
            FilledButton.icon(
              key: const ValueKey('platform-appoint'),
              onPressed: busy ? null : _appoint,
              icon: const DdIcon(DdIcons.userPlus),
              label: Text(l.platformAppoint),
            ),
          ],
        ),
        PlatformListCard(
          children: [
            if (table) PlatformTableHead(cols),
            ownerRow,
            switch (admins) {
              AsyncData(:final value) when value.isEmpty => PlatformEmpty(
                key: const ValueKey('platform-admins-empty'),
                icon: DdIcons.idCard,
                compact: true,
                title: l.platformAdminsEmpty,
                message: l.platformAdminsEmptyHint,
              ),
              AsyncData(:final value) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final a in value)
                    if (table)
                      PlatformTableRow(
                        key: ValueKey('platform-admin-${a.uid}'),
                        columns: cols,
                        cells: [
                          Row(
                            children: [
                              PlatformAvatar(label: platformInitials(a.email)),
                              const SizedBox(width: DdSpace.s12),
                              Flexible(child: PlatformCellText(a.email, sub: _sub(a))),
                            ],
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _pill(a),
                              for (final s in _statusLines(a))
                                Padding(
                                  padding: const EdgeInsets.only(top: DdSpace.s2),
                                  child: Text(s, style: dd.type.caption.copyWith(color: c.textTertiary)),
                                ),
                            ],
                          ),
                          _action(a),
                        ],
                      )
                    else
                      PlatformRowCard(
                        key: ValueKey('platform-admin-${a.uid}'),
                        leading: PlatformAvatar(label: platformInitials(a.email)),
                        content: PlatformItemText(
                          title: a.email,
                          badges: [_pill(a)],
                          lines: [_sub(a), ..._statusLines(a)],
                        ),
                        trailing: _action(a),
                      ),
                ],
              ),
              AsyncError(:final error) => Padding(
                padding: const EdgeInsets.all(DdSpace.s16),
                child: PlatformErrorBox(error, onRetry: () => ref.invalidate(platformAdminsProvider)),
              ),
              _ => const PlatformLoadingRows(rows: 3),
            },
          ],
        ),
      ],
    );
  }
}

class _AppointDialog extends StatefulWidget {
  const _AppointDialog({required this.api});
  final PlatformApi api;

  @override
  State<_AppointDialog> createState() => _AppointDialogState();
}

class _AppointDialogState extends State<_AppointDialog> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _name = TextEditingController();
  bool _busy = false;
  Object? _error;

  @override
  void dispose() {
    _email.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !(_form.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final a = await widget.api.appointAdmin(_email.text.trim(), name: _name.text.trim());
      if (mounted) Navigator.pop(context, a);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final error = _error;
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        key: const ValueKey('platform-appoint-dialog'),
        titlePadding: platformDialogTitlePadding,
        contentPadding: platformDialogContentPadding,
        actionsPadding: platformDialogActionsPadding,
        title: PlatformDialogTitle(l.platformAppointTitle, icon: DdIcons.userPlus),
        scrollable: true,
        content: SizedBox(
          width: platformDialogWidth(context, DdSizesTokens.dialogSm + DdSpace.s40),
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PlatformDialogLead(l.platformAppointHint),
                const SizedBox(height: DdSpace.s16),
                DdTextField(
                  fieldKey: const ValueKey('platform-appoint-email'),
                  controller: _email,
                  enabled: !_busy,
                  autofocus: true,
                  keyboardType: TextInputType.emailAddress,
                  autocorrect: false,
                  textInputAction: TextInputAction.next,
                  label: l.syncEmail,
                  prefixIcon: const Center(
                    widthFactor: 1,
                    heightFactor: 1,
                    child: DdIcon(DdIcons.mail, size: DdSizesTokens.iconSm),
                  ),
                  validator: (v) => validateSyncEmail(v, l),
                ),
                const SizedBox(height: DdSpace.s16),
                DdTextField(
                  fieldKey: const ValueKey('platform-appoint-name'),
                  controller: _name,
                  enabled: !_busy,
                  maxLength: 200,
                  counterText: null,
                  textInputAction: TextInputAction.done,
                  label: l.platformAdminName,
                  onSubmitted: (_) => _submit(),
                ),
                if (error != null) ...[const SizedBox(height: DdSpace.s8), PlatformErrorBox(error)],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: Text(l.commonCancel)),
          FilledButton.icon(
            key: const ValueKey('platform-appoint-submit'),
            onPressed: _busy ? null : _submit,
            icon: _busy ? const PlatformButtonSpinner() : const DdIcon(DdIcons.userPlus),
            label: Text(l.platformAppointSubmit),
          ),
        ],
      ),
    );
  }
}
