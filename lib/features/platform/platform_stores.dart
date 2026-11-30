// «Магазины» of the platform console (D-027): every store of the platform
// (paged; search filters the loaded pages by name or id, the server pages by
// id), the store detail (block / unblock with a reason, plan, notes, members
// added by e-mail and removed with a reason, registers, last activity) and
// «Создать магазин для клиента».
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/platform/platform_providers.dart';
import '../../core/sync/transport.dart';
import '../../core/theme.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../settings/settings_widgets.dart' show InfoBanner;
import '../settings/sync_widgets.dart' show SyncEnvBadge, SyncErrorBox, validateSyncEmail;
import 'platform_widgets.dart';

/// After a change to a store: the lists, the detail and the counts.
void platformStoreChanged(WidgetRef ref, String storeId) {
  ref.invalidate(platformStoreDetailProvider(storeId));
  ref.invalidate(platformStoresPageProvider);
  ref.invalidate(platformOverviewProvider);
  ref.invalidate(platformProfileStoresProvider);
}

/// Opens the store detail page.
Future<void> openPlatformStore(BuildContext context, String storeId) => Navigator.of(context)
    .push(MaterialPageRoute<void>(builder: (_) => PlatformStoreDetailPage(storeId: storeId)));

String _storeName(PlatformStore s, AppLocalizations l) => s.name.trim().isEmpty ? l.platformStoreNoName : s.name;

String _memberRole(String role, AppLocalizations l) => switch (role) {
      'owner' => l.platformMemberOwner,
      'admin' => l.platformMemberAdmin,
      _ => role,
    };

class PlatformStoresTab extends ConsumerStatefulWidget {
  const PlatformStoresTab({super.key});

  @override
  ConsumerState<PlatformStoresTab> createState() => _PlatformStoresTabState();
}

class _PlatformStoresTabState extends ConsumerState<PlatformStoresTab> {
  /// Page tokens loaded so far (null = the first page).
  List<String?> _tokens = const [null];
  String _query = '';
  bool _onlyBlocked = false;

  void _reload() {
    ref.invalidate(platformStoresPageProvider);
    setState(() => _tokens = const [null]);
  }

  Future<void> _create() async {
    final api = ref.read(platformSessionProvider.notifier).api;
    final store = await showDialog<PlatformStore>(context: context, builder: (_) => _CreateStoreDialog(api: api));
    if (store == null || !mounted) return;
    ref.invalidate(platformOverviewProvider);
    ref.invalidate(platformProfileStoresProvider);
    _reload();
    showSuccess(context, context.l10n.platformStoreCreated(store.name));
    await openPlatformStore(context, store.id);
  }

  bool _matches(PlatformStore s) {
    if (_onlyBlocked && !s.blocked) return false;
    final q = _query.toLowerCase();
    return q.isEmpty || s.name.toLowerCase().contains(q) || s.id.toLowerCase().contains(q);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final compact = context.isCompact;
    final pages = [for (final t in _tokens) ref.watch(platformStoresPageProvider(t))];
    final first = pages.first;
    final loaded = [for (final p in pages) ...?p.value?.items];
    final shown = loaded.where(_matches).toList();
    final last = pages.last;
    final filtering = _query.isNotEmpty || _onlyBlocked;

    Widget body;
    if (first is AsyncError) {
      body = ErrorView(error: first.error!, onRetry: _reload);
    } else if (!first.hasValue) {
      body = const LoadingView();
    } else if (loaded.isEmpty) {
      body = EmptyState(
        key: const ValueKey('platform-stores-empty'),
        icon: Icons.storefront_outlined,
        title: l.platformStoresEmpty,
        message: l.platformStoresEmptyHint,
      );
    } else {
      body = ListView(
        key: const ValueKey('platform-stores-list'),
        padding: EdgeInsets.fromLTRB(compact ? DdSpace.s12 : DdSpace.s16, 0, compact ? DdSpace.s12 : DdSpace.s16, DdSpace.s16),
        children: [
          PlatformColumn(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (filtering && last.value?.hasMore == true)
                  Padding(
                    padding: const EdgeInsets.only(bottom: DdSpace.s8),
                    child: Text(l.platformSearchLoadedOnly('${loaded.length}'),
                        style: Theme.of(context).textTheme.bodySmall),
                  ),
                if (shown.isEmpty)
                  EmptyState(icon: Icons.search_off, title: l.commonNothingFound)
                else
                  for (final s in shown) _StoreTile(store: s),
                PlatformPageFooter(
                  last: last,
                  onRetry: () => ref.invalidate(platformStoresPageProvider(_tokens.last)),
                  onMore: () {
                    final next = last.value?.nextPageToken;
                    if (next != null && !_tokens.contains(next)) setState(() => _tokens = [..._tokens, next]);
                  },
                ),
              ],
            ),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.all(compact ? DdSpace.s12 : DdSpace.s16),
          child: PlatformColumn(
            child: PlatformToolbar(
              search: SearchField(
                key: const ValueKey('platform-stores-search'),
                hint: l.platformStoresSearch,
                onChanged: (v) => setState(() => _query = v),
              ),
              actions: [
                FilterChip(
                  key: const ValueKey('platform-stores-only-blocked'),
                  label: Text(l.platformOnlyBlocked),
                  selected: _onlyBlocked,
                  onSelected: (v) => setState(() => _onlyBlocked = v),
                ),
                FilledButton.icon(
                  key: const ValueKey('platform-create-store'),
                  onPressed: _create,
                  icon: const Icon(Icons.add_business_outlined),
                  label: Text(l.platformCreateStore),
                ),
              ],
            ),
          ),
        ),
        Expanded(child: body),
      ],
    );
  }
}

class _StoreTile extends StatelessWidget {
  const _StoreTile({required this.store});
  final PlatformStore store;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final s = store;
    return PlatformRowCard(
      key: ValueKey('platform-store-${s.id}'),
      onTap: () => openPlatformStore(context, s.id),
      leading: Icon(s.blocked ? Icons.block : Icons.storefront_outlined,
          color: s.blocked ? AppColors.danger : Theme.of(context).colorScheme.primary),
      trailing: const Icon(Icons.chevron_right),
      content: PlatformItemText(
        title: _storeName(s, l),
        badges: [
          SyncEnvBadge(s.environment),
          if (s.blocked) const PlatformBlockedBadge(),
          if ((s.plan ?? '').isNotEmpty) StatusChip(s.plan!, color: AppColors.info),
        ],
        lines: [
          l.platformStoreFacts('${s.deviceCount}', '${s.changeCount}', platformDate(s.createdAt)),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ detail

class PlatformStoreDetailPage extends ConsumerStatefulWidget {
  const PlatformStoreDetailPage({super.key, required this.storeId});
  final String storeId;

  @override
  ConsumerState<PlatformStoreDetailPage> createState() => _PlatformStoreDetailPageState();
}

class _PlatformStoreDetailPageState extends ConsumerState<PlatformStoreDetailPage> with PlatformBusy {
  String get _id => widget.storeId;
  PlatformApi get _api => ref.read(platformSessionProvider.notifier).api;

  Future<void> _mutate(Future<void> Function() op, String success) async {
    if (await runPlatform(op, success: success) && mounted) platformStoreChanged(ref, _id);
  }

  Future<void> _setBlocked(PlatformStore s, bool blocked) async {
    if (busy) return;
    final l = context.l10n;
    final name = _storeName(s, l);
    final reason = await askPlatformReason(
      context,
      title: blocked ? l.platformBlockStoreTitle : l.platformUnblockStoreTitle,
      message: blocked ? l.platformBlockStoreMessage(name) : l.platformUnblockStoreMessage(name),
      ok: blocked ? l.platformBlock : l.platformUnblock,
      destructive: blocked,
    );
    if (reason == null || !mounted) return;
    await _mutate(() => _api.setStoreBlocked(_id, blocked: blocked, reason: reason),
        blocked ? l.platformStoreBlockedToast(name) : l.platformStoreUnblockedToast(name));
  }

  Future<void> _editPlan(PlatformStore s) async {
    if (busy) return;
    final l = context.l10n;
    final v = await askPlatformText(context,
        title: l.platformPlanTitle, label: l.platformPlan, initial: s.plan ?? '', maxLength: PlatformApi.maxPlanLength);
    if (v == null || v == (s.plan ?? '') || !mounted) return;
    await _mutate(() => _api.setStorePlan(_id, v), l.platformSaved);
  }

  Future<void> _editNotes(PlatformStore s) async {
    if (busy) return;
    final l = context.l10n;
    final v = await askPlatformText(context,
        title: l.platformNotesTitle,
        label: l.platformNotes,
        initial: s.notes ?? '',
        maxLength: PlatformApi.maxNotesLength,
        multiline: true);
    if (v == null || v == (s.notes ?? '') || !mounted) return;
    await _mutate(() => _api.setStoreNotes(_id, v), l.platformSaved);
  }

  Future<void> _addMember(PlatformStore s) async {
    if (busy) return;
    final added = await showDialog<({String email, MemberAddResult result})>(
        context: context, builder: (_) => _AddMemberDialog(api: _api, storeId: _id));
    if (added == null || !mounted) return;
    platformStoreChanged(ref, _id);
    final l = context.l10n;
    showSuccess(
        context,
        switch (added.result) {
          MemberAddResult.added => l.platformMemberAdded(added.email),
          MemberAddResult.roleChanged => l.platformMemberRoleChanged(added.email),
          MemberAddResult.unchanged => l.platformMemberAlready(added.email),
        });
  }

  Future<void> _removeMember(PlatformStore s, PlatformMember m) async {
    if (busy) return;
    final l = context.l10n;
    final who = m.email ?? m.uid;
    final reason = await askPlatformReason(
      context,
      title: l.platformRemoveMemberTitle,
      message: l.platformRemoveMemberMessage(who, _storeName(s, l)),
      ok: l.platformRemoveMember,
    );
    if (reason == null || !mounted) return;
    await _mutate(() => _api.removeMember(_id, m.uid, reason: reason), l.platformMemberRemoved(who));
  }

  Future<void> _restoreMember(PlatformMember m) async {
    if (busy) return;
    final l = context.l10n;
    final who = m.email ?? m.uid;
    final ok = await confirm(context,
        title: l.platformRestoreMemberTitle, message: l.platformRestoreMemberMessage(who), ok: l.platformRestoreMember);
    if (!ok || !mounted) return;
    await _mutate(() => _api.addMember(_id, m.uid, role: m.role == 'owner' ? 'owner' : 'admin'), l.platformMemberAdded(who));
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final detail = ref.watch(platformStoreDetailProvider(_id));
    final name = detail.value == null ? l.platformStore : _storeName(detail.value!.store, l);
    return Scaffold(
      appBar: AppBar(
        title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: l.platformRefresh,
            icon: const Icon(Icons.refresh),
            onPressed: () => ref.invalidate(platformStoreDetailProvider(_id)),
          ),
          const SizedBox(width: DdSpace.s8),
        ],
      ),
      body: AsyncView<PlatformStoreDetail>(
        value: detail,
        onRetry: () => ref.invalidate(platformStoreDetailProvider(_id)),
        data: (d) => _body(context, d),
      ),
    );
  }

  Widget _body(BuildContext context, PlatformStoreDetail d) {
    final l = context.l10n;
    final s = d.store;
    final compact = context.isCompact;
    final owner = d.members.where((m) => m.role == 'owner' && !m.removed).map((m) => m.email ?? m.uid).firstOrNull;
    return ListView(
      key: const ValueKey('platform-store-detail'),
      padding: EdgeInsets.all(compact ? DdSpace.s12 : DdSpace.s16),
      children: [
        PlatformColumn(
          maxWidth: 960,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionCard(
                title: _storeName(s, l),
                trailing: Wrap(spacing: DdSpace.s8, runSpacing: DdSpace.s4, children: [
                  SyncEnvBadge(s.environment),
                  if (s.blocked) const PlatformBlockedBadge(),
                ]),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (s.blocked) ...[
                      PlatformBlockedBanner(text: l.platformStoreIsBlocked, reason: s.blockedReason, at: s.blockedAt),
                      const SizedBox(height: DdSpace.s12),
                    ] else if ((s.blockedReason ?? '').isNotEmpty) ...[
                      InfoBanner(
                        icon: Icons.history,
                        text: '${l.platformLastUnblock(platformDate(s.blockedAt))}\n${l.platformReasonValue(s.blockedReason!)}',
                      ),
                      const SizedBox(height: DdSpace.s12),
                    ],
                    Wrap(
                      spacing: DdSpace.s24,
                      runSpacing: DdSpace.s12,
                      children: [
                        PlatformFact(l.platformStoreId, s.id, selectable: true),
                        PlatformFact(l.platformStoreOwner, owner ?? '—'),
                        PlatformFact(l.platformCreatedAt, platformDate(s.createdAt)),
                        PlatformFact(l.platformLastActivity, platformDate(d.lastActivityAt)),
                        PlatformFact(l.platformDevicesCount, '${s.deviceCount}'),
                        PlatformFact(l.platformChangesCount, '${s.changeCount}'),
                        PlatformFact(l.platformPlan, (s.plan ?? '').isEmpty ? '—' : s.plan!),
                      ],
                    ),
                    const SizedBox(height: DdSpace.s12),
                    PlatformFact(l.platformNotes, (s.notes ?? '').isEmpty ? '—' : s.notes!),
                    const SizedBox(height: DdSpace.s16),
                    Wrap(
                      spacing: DdSpace.s8,
                      runSpacing: DdSpace.s8,
                      alignment: WrapAlignment.end,
                      children: [
                        OutlinedButton.icon(
                          key: const ValueKey('platform-store-plan'),
                          onPressed: busy ? null : () => _editPlan(s),
                          icon: const Icon(Icons.sell_outlined),
                          label: Text(l.platformEditPlan),
                        ),
                        OutlinedButton.icon(
                          key: const ValueKey('platform-store-notes'),
                          onPressed: busy ? null : () => _editNotes(s),
                          icon: const Icon(Icons.sticky_note_2_outlined),
                          label: Text(l.platformEditNotes),
                        ),
                        if (s.blocked)
                          FilledButton.icon(
                            key: const ValueKey('platform-store-unblock'),
                            onPressed: busy ? null : () => _setBlocked(s, false),
                            icon: const Icon(Icons.lock_open),
                            label: Text(l.platformUnblock),
                          )
                        else
                          FilledButton.icon(
                            key: const ValueKey('platform-store-block'),
                            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
                            onPressed: busy ? null : () => _setBlocked(s, true),
                            icon: const Icon(Icons.block),
                            label: Text(l.platformBlock),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: DdSpace.s12),
              SectionCard(
                title: l.platformMembers,
                subtitle: l.platformMembersHint,
                trailing: compact
                    ? IconButton.filledTonal(
                        key: const ValueKey('platform-add-member'),
                        tooltip: l.platformAddMember,
                        onPressed: busy ? null : () => _addMember(s),
                        icon: const Icon(Icons.person_add_alt_1_outlined),
                      )
                    : FilledButton.tonalIcon(
                        key: const ValueKey('platform-add-member'),
                        onPressed: busy ? null : () => _addMember(s),
                        icon: const Icon(Icons.person_add_alt_1_outlined),
                        label: Text(l.platformAddMember),
                      ),
                child: d.members.isEmpty
                    ? Text(l.platformMembersEmpty)
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [for (final m in d.members) _memberRow(context, s, m)],
                      ),
              ),
              const SizedBox(height: DdSpace.s12),
              SectionCard(
                title: l.platformDevices,
                child: d.devices.isEmpty
                    ? Text(l.platformDevicesEmpty)
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final dev in d.devices)
                            ListTile(
                              key: ValueKey('platform-device-${dev.id}'),
                              contentPadding: EdgeInsets.zero,
                              leading: CircleAvatar(child: Text(dev.code, style: const TextStyle(fontWeight: FontWeight.w700))),
                              title: Text(dev.name.isEmpty ? l.platformDeviceNoName : dev.name),
                              subtitle: Text(
                                  '${l.platformDeviceLastSeen(platformDate(dev.lastSeenAt))}\n${l.platformDeviceRegistered(platformDate(dev.createdAt))}'),
                              isThreeLine: true,
                            ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _memberRow(BuildContext context, PlatformStore s, PlatformMember m) {
    final l = context.l10n;
    final t = Theme.of(context);
    final lines = <String>[
      if (m.email != null) 'UID: ${m.uid}',
      l.platformMemberAddedAt(platformDate(m.addedAt)),
      if (m.removed) l.platformMemberRemovedInfo(platformDate(m.removedAt), m.removedReason ?? '—'),
    ];
    return Padding(
      key: ValueKey('platform-member-${m.uid}'),
      padding: const EdgeInsets.symmetric(vertical: DdSpace.s4),
      child: Container(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: t.dividerColor.withValues(alpha: 0.4))),
        ),
        padding: const EdgeInsets.only(bottom: DdSpace.s8),
        child: Flex(
          direction: context.isCompact ? Axis.vertical : Axis.horizontal,
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (context.isCompact)
              PlatformItemText(title: m.email ?? m.uid, badges: _memberBadges(m, l), lines: lines)
            else
              Expanded(child: PlatformItemText(title: m.email ?? m.uid, badges: _memberBadges(m, l), lines: lines)),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: m.removed
                  ? TextButton.icon(
                      key: ValueKey('platform-member-restore-${m.uid}'),
                      onPressed: busy ? null : () => _restoreMember(m),
                      icon: const Icon(Icons.undo),
                      label: Text(l.platformRestoreMember),
                    )
                  : TextButton.icon(
                      key: ValueKey('platform-member-remove-${m.uid}'),
                      style: TextButton.styleFrom(foregroundColor: AppColors.danger),
                      onPressed: busy ? null : () => _removeMember(s, m),
                      icon: const Icon(Icons.person_remove_outlined),
                      label: Text(l.platformRemoveMember),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _memberBadges(PlatformMember m, AppLocalizations l) => [
        StatusChip(_memberRole(m.role, l), color: m.role == 'owner' ? AppColors.warning : AppColors.info),
        if (m.removed) StatusChip(l.platformMemberRemovedBadge, color: Colors.grey),
        if (m.accountBlocked) StatusChip(l.platformAccountBlockedBadge, color: AppColors.danger),
      ];
}

// ------------------------------------------------------------ add member

class _AddMemberDialog extends StatefulWidget {
  const _AddMemberDialog({required this.api, required this.storeId});
  final PlatformApi api;
  final String storeId;

  @override
  State<_AddMemberDialog> createState() => _AddMemberDialogState();
}

class _AddMemberDialogState extends State<_AddMemberDialog> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  String _role = 'admin';
  bool _busy = false;
  Object? _error;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !(_form.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final p = await widget.api.findProfileByEmail(_email.text.trim());
      if (p == null) throw SyncException(SyncErrorKind.profileNotFound);
      if (!mounted || !await confirmUnverifiedProfile(context, p)) return;
      final r = await widget.api.addMember(widget.storeId, p.uid, role: _role);
      if (mounted) Navigator.pop(context, (email: p.email, result: r));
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
        key: const ValueKey('platform-add-member-dialog'),
        title: Text(l.platformAddMemberTitle),
        scrollable: true,
        content: SizedBox(
          width: 440,
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(l.platformAddMemberHint),
                const SizedBox(height: DdSpace.s16),
                TextFormField(
                  key: const ValueKey('platform-member-email'),
                  controller: _email,
                  enabled: !_busy,
                  autofocus: true,
                  keyboardType: TextInputType.emailAddress,
                  autocorrect: false,
                  textInputAction: TextInputAction.done,
                  decoration: InputDecoration(labelText: l.syncEmail),
                  validator: (v) => validateSyncEmail(v, l),
                  onFieldSubmitted: (_) => _submit(),
                ),
                const SizedBox(height: DdSpace.s12),
                Text(l.platformMemberRole, style: Theme.of(context).textTheme.labelLarge),
                const SizedBox(height: DdSpace.s4),
                SegmentedButton<String>(
                  key: const ValueKey('platform-member-role'),
                  showSelectedIcon: false,
                  expandedInsets: EdgeInsets.zero,
                  segments: [
                    ButtonSegment(value: 'admin', label: Text(l.platformMemberAdmin), enabled: !_busy),
                    ButtonSegment(value: 'owner', label: Text(l.platformMemberOwner), enabled: !_busy),
                  ],
                  selected: {_role},
                  onSelectionChanged: (v) => setState(() => _role = v.first),
                ),
                if (error != null) ...[
                  const SizedBox(height: DdSpace.s12),
                  SyncErrorBox(error),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: Text(l.commonCancel)),
          FilledButton.icon(
            key: const ValueKey('platform-add-member-submit'),
            onPressed: _busy ? null : _submit,
            icon: _busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.person_add_alt_1_outlined),
            label: Text(l.platformAddMember),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------- create store

class _CreateStoreDialog extends StatefulWidget {
  const _CreateStoreDialog({required this.api});
  final PlatformApi api;

  @override
  State<_CreateStoreDialog> createState() => _CreateStoreDialogState();
}

class _CreateStoreDialogState extends State<_CreateStoreDialog> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _name = TextEditingController();
  final _plan = TextEditingController();
  final _notes = TextEditingController();
  final _nameFocus = FocusNode();

  /// One id per dialog: a retry after a lost answer does not create a
  /// second store.
  final _storeId = const Uuid().v4();
  StoreEnvironment _env = StoreEnvironment.production;
  bool _busy = false;
  Object? _error;

  @override
  void dispose() {
    _email.dispose();
    _name.dispose();
    _plan.dispose();
    _notes.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !(_form.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final p = await widget.api.findProfileByEmail(_email.text.trim());
      if (p == null) throw SyncException(SyncErrorKind.profileNotFound);
      if (!mounted || !await confirmUnverifiedProfile(context, p)) return;
      final s = await widget.api.createStoreForClient(
        clientUid: p.uid,
        name: _name.text.trim(),
        environment: _env,
        plan: _plan.text.trim(),
        notes: _notes.text.trim(),
        storeId: _storeId,
      );
      if (mounted) Navigator.pop(context, s);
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
        key: const ValueKey('platform-create-store-dialog'),
        title: Text(l.platformCreateStoreTitle),
        scrollable: true,
        content: SizedBox(
          width: 480,
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(l.platformCreateStoreHint),
                const SizedBox(height: DdSpace.s16),
                TextFormField(
                  key: const ValueKey('platform-client-email'),
                  controller: _email,
                  enabled: !_busy,
                  autofocus: true,
                  keyboardType: TextInputType.emailAddress,
                  autocorrect: false,
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(labelText: l.platformClientEmail),
                  validator: (v) => validateSyncEmail(v, l),
                  onFieldSubmitted: (_) => _nameFocus.requestFocus(),
                ),
                const SizedBox(height: DdSpace.s12),
                TextFormField(
                  key: const ValueKey('platform-store-name'),
                  controller: _name,
                  focusNode: _nameFocus,
                  enabled: !_busy,
                  maxLength: 200,
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(labelText: l.platformStoreName),
                  validator: (v) => (v ?? '').trim().isEmpty ? l.commonRequired : null,
                ),
                const SizedBox(height: DdSpace.s8),
                Text(l.platformEnvironment, style: Theme.of(context).textTheme.labelLarge),
                const SizedBox(height: DdSpace.s4),
                SegmentedButton<StoreEnvironment>(
                  key: const ValueKey('platform-store-env'),
                  showSelectedIcon: false,
                  expandedInsets: EdgeInsets.zero,
                  segments: [
                    for (final e in StoreEnvironment.values)
                      ButtonSegment(value: e, label: Text(e.labelIn(l), textAlign: TextAlign.center), enabled: !_busy),
                  ],
                  selected: {_env},
                  onSelectionChanged: (v) => setState(() => _env = v.first),
                ),
                const SizedBox(height: DdSpace.s12),
                TextFormField(
                  key: const ValueKey('platform-store-plan-field'),
                  controller: _plan,
                  enabled: !_busy,
                  maxLength: PlatformApi.maxPlanLength,
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(labelText: l.platformPlan),
                ),
                TextFormField(
                  key: const ValueKey('platform-store-notes-field'),
                  controller: _notes,
                  enabled: !_busy,
                  maxLength: PlatformApi.maxNotesLength,
                  minLines: 1,
                  maxLines: 4,
                  decoration: InputDecoration(labelText: l.platformNotes),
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
            key: const ValueKey('platform-create-store-submit'),
            onPressed: _busy ? null : _submit,
            icon: _busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.add_business_outlined),
            label: Text(l.commonCreate),
          ),
        ],
      ),
    );
  }
}
