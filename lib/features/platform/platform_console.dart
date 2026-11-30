// Platform console tabs (D-027): «Обзор» (counts), «Магазины», «Пользователи»
// and, for the platform owner only, «Администраторы» (appoint a super admin
// by e-mail, deactivate / reactivate).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/platform/platform_providers.dart';
import '../../core/theme.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../settings/settings_widgets.dart' show InfoBanner;
import '../settings/sync_widgets.dart' show SyncErrorBox, validateSyncEmail;
import 'platform_stores.dart';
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
    final owner = access.isOwner;
    final tabs = [
      (key: 'overview', icon: Icons.dashboard_outlined, label: l.platformTabOverview),
      (key: 'stores', icon: Icons.storefront_outlined, label: l.platformTabStores),
      (key: 'users', icon: Icons.people_outline, label: l.platformTabUsers),
      if (owner) (key: 'admins', icon: Icons.admin_panel_settings_outlined, label: l.platformTabAdmins),
    ];
    final compact = context.isCompact;
    return DefaultTabController(
      length: tabs.length,
      child: Scaffold(
        appBar: appBar(
          // Phone: every tab visible at once (icon over a label that
          // scales down to fit), so the owner-only «Администраторы» is never
          // off-screen. Wider: icon and label side by side.
          TabBar(
            key: const ValueKey('platform-tabs'),
            tabAlignment: TabAlignment.fill,
            labelPadding: compact ? const EdgeInsets.symmetric(horizontal: DdSpace.s4) : null,
            tabs: [
              for (final t in tabs)
                compact
                    ? Tab(
                        key: ValueKey('platform-tab-${t.key}'),
                        height: 60,
                        icon: Icon(t.icon, size: 22),
                        iconMargin: const EdgeInsets.only(bottom: 2),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(t.label, maxLines: 1, style: const TextStyle(fontSize: 12)),
                        ),
                      )
                    : Tab(
                        key: ValueKey('platform-tab-${t.key}'),
                        height: 48,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(t.icon, size: 20),
                            const SizedBox(width: DdSpace.s8),
                            Flexible(child: Text(t.label, maxLines: 1, overflow: TextOverflow.ellipsis)),
                          ],
                        ),
                      ),
            ],
          ),
          [
            IconButton(
              key: const ValueKey('platform-refresh'),
              tooltip: l.platformRefresh,
              icon: const Icon(Icons.refresh),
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
    final email = ref.watch(platformSessionProvider).session?.email ?? '';
    final overview = ref.watch(platformOverviewProvider);
    final compact = context.isCompact;
    void goTab(int i) => DefaultTabController.of(context).animateTo(i);
    return ListView(
      key: const ValueKey('platform-overview'),
      padding: EdgeInsets.all(compact ? DdSpace.s12 : DdSpace.s16),
      children: [
        PlatformColumn(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InfoBanner(
                icon: access.isOwner ? Icons.workspace_premium_outlined : Icons.admin_panel_settings_outlined,
                text: access.isOwner ? l.platformSignedInAsOwner(email) : l.platformSignedInAsAdmin(email),
              ),
              const SizedBox(height: DdSpace.s16),
              switch (overview) {
                AsyncData(:final value) => LayoutBuilder(builder: (context, c) {
                    final cols = c.maxWidth >= 900 ? 3 : 2;
                    final w = (c.maxWidth - DdSpace.s12 * (cols - 1)) / cols;
                    Widget card(String key, String label, int n, IconData icon, Color? color, int tab) => SizedBox(
                          width: w,
                          child: StatCard(
                            key: ValueKey('platform-stat-$key'),
                            label: label,
                            value: '$n',
                            icon: icon,
                            color: color,
                            dense: compact,
                            onTap: () => goTab(tab),
                          ),
                        );
                    return Wrap(
                      spacing: DdSpace.s12,
                      runSpacing: DdSpace.s12,
                      children: [
                        card('stores', l.platformStatStores, value.stores, Icons.storefront_outlined, null, 1),
                        card('blocked-stores', l.platformStatBlockedStores, value.blockedStores, Icons.block,
                            value.blockedStores > 0 ? AppColors.danger : AppColors.success, 1),
                        card('profiles', l.platformStatProfiles, value.profiles, Icons.people_outline, AppColors.info, 2),
                        card('blocked-profiles', l.platformStatBlockedProfiles, value.blockedProfiles,
                            Icons.person_off_outlined, value.blockedProfiles > 0 ? AppColors.danger : AppColors.success, 2),
                        card('admins', l.platformStatAdmins, value.activeAdmins, Icons.admin_panel_settings_outlined,
                            AppColors.warning, access.isOwner ? 3 : 0),
                      ],
                    );
                  }),
                AsyncError(:final error) => SyncErrorBox(
                    error,
                    action: TextButton(
                      onPressed: () => ref.invalidate(platformOverviewProvider),
                      child: Text(l.commonRetry),
                    ),
                  ),
                _ => const Padding(padding: EdgeInsets.all(DdSpace.s24), child: Center(child: CircularProgressIndicator())),
              },
              const SizedBox(height: DdSpace.s16),
              Text(
                l.platformOverviewHint,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ],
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
    final admin = await showDialog<PlatformAdmin>(context: context, builder: (_) => _AppointDialog(api: api));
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
    final done = await runPlatform(() => api.setAdminActive(a.uid, active, reason: reason),
        success: active ? l.platformAdminReactivated(a.email) : l.platformAdminDeactivated(a.email));
    if (done && mounted) _changed();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final admins = ref.watch(platformAdminsProvider);
    final email = ref.watch(platformSessionProvider).session?.email ?? '';
    final compact = context.isCompact;
    final t = Theme.of(context);
    return ListView(
      key: const ValueKey('platform-admins'),
      padding: EdgeInsets.all(compact ? DdSpace.s12 : DdSpace.s16),
      children: [
        PlatformColumn(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InfoBanner(text: l.platformAdminsIntro),
              const SizedBox(height: DdSpace.s12),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: FilledButton.icon(
                  key: const ValueKey('platform-appoint'),
                  onPressed: busy ? null : _appoint,
                  icon: const Icon(Icons.person_add_alt_1_outlined),
                  label: Text(l.platformAppoint),
                ),
              ),
              const SizedBox(height: DdSpace.s12),
              PlatformRowCard(
                leading: Icon(Icons.workspace_premium_outlined, color: t.colorScheme.primary),
                content: PlatformItemText(title: email, lines: [l.platformRoleOwnerYou]),
              ),
              switch (admins) {
                AsyncData(:final value) when value.isEmpty => EmptyState(
                    key: const ValueKey('platform-admins-empty'),
                    icon: Icons.admin_panel_settings_outlined,
                    title: l.platformAdminsEmpty,
                    message: l.platformAdminsEmptyHint,
                  ),
                AsyncData(:final value) => Column(
                    children: [
                      for (final a in value)
                        PlatformRowCard(
                          key: ValueKey('platform-admin-${a.uid}'),
                          leading: Icon(Icons.admin_panel_settings_outlined,
                              color: a.active ? t.colorScheme.primary : Colors.grey),
                          content: PlatformItemText(
                            title: a.email,
                            badges: [
                              StatusChip(
                                a.active ? l.platformAdminActive : l.platformAdminInactive,
                                color: a.active ? AppColors.success : Colors.grey,
                              ),
                            ],
                            lines: [
                              [
                                if (a.name.isNotEmpty) a.name,
                                l.platformAppointedAt(platformDate(a.createdAt)),
                              ].join(' · '),
                              if (!a.active) ...[
                                l.platformAdminDeactivatedAt(platformDate(a.updatedAt)),
                                if ((a.deactivatedReason ?? '').isNotEmpty) l.platformReasonValue(a.deactivatedReason!),
                              ],
                            ],
                          ),
                          trailing: a.active
                              ? OutlinedButton.icon(
                                  key: ValueKey('platform-admin-deactivate-${a.uid}'),
                                  style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
                                  onPressed: busy ? null : () => _setActive(a, false),
                                  icon: const Icon(Icons.person_off_outlined),
                                  label: Text(l.platformAdminDeactivate),
                                )
                              : OutlinedButton.icon(
                                  key: ValueKey('platform-admin-reactivate-${a.uid}'),
                                  onPressed: busy ? null : () => _setActive(a, true),
                                  icon: const Icon(Icons.restart_alt),
                                  label: Text(l.platformAdminReactivate),
                                ),
                        ),
                    ],
                  ),
                AsyncError(:final error) => Padding(
                    padding: const EdgeInsets.only(top: DdSpace.s12),
                    child: SyncErrorBox(
                      error,
                      action: TextButton(
                          onPressed: () => ref.invalidate(platformAdminsProvider), child: Text(l.commonRetry)),
                    ),
                  ),
                _ => const Padding(padding: EdgeInsets.all(DdSpace.s24), child: Center(child: CircularProgressIndicator())),
              },
            ],
          ),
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
        title: Text(l.platformAppointTitle),
        scrollable: true,
        content: SizedBox(
          width: 440,
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(l.platformAppointHint),
                const SizedBox(height: DdSpace.s16),
                TextFormField(
                  key: const ValueKey('platform-appoint-email'),
                  controller: _email,
                  enabled: !_busy,
                  autofocus: true,
                  keyboardType: TextInputType.emailAddress,
                  autocorrect: false,
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(labelText: l.syncEmail),
                  validator: (v) => validateSyncEmail(v, l),
                ),
                const SizedBox(height: DdSpace.s12),
                TextFormField(
                  key: const ValueKey('platform-appoint-name'),
                  controller: _name,
                  enabled: !_busy,
                  maxLength: 200,
                  textInputAction: TextInputAction.done,
                  decoration: InputDecoration(labelText: l.platformAdminName),
                  onFieldSubmitted: (_) => _submit(),
                ),
                if (error != null) ...[
                  const SizedBox(height: DdSpace.s8),
                  SyncErrorBox(error),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: Text(l.commonCancel)),
          FilledButton.icon(
            key: const ValueKey('platform-appoint-submit'),
            onPressed: _busy ? null : _submit,
            icon: _busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.person_add_alt_1_outlined),
            label: Text(l.platformAppointSubmit),
          ),
        ],
      ),
    );
  }
}
