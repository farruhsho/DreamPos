// «Магазины» of the platform console (D-027): every store of the platform
// (paged; search filters the loaded pages by name or id, the server pages by
// id), the store detail (block / unblock with a reason, plan, notes, members
// added by e-mail and removed with a reason, registers, last activity) and
// «Создать магазин для клиента».
//
// Look: ADM-03 (organizations table in a card with a filter bar), ADM-04
// (detail head and `adm-kv` facts), ADM-08 (members), ADM-07 (registers),
// ADM-03-orgs-create (the create dialog).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/design/design.dart';
import '../../core/platform/platform_providers.dart';
import '../../modules/m22_data/data/transport.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../settings/sync_widgets.dart' show SyncEnvBadge, validateSyncEmail;
import 'platform_subscription.dart';
import 'platform_widgets.dart';

/// After a change to a store: the lists, the detail and the counts.
void platformStoreChanged(WidgetRef ref, String storeId) {
  ref.invalidate(platformStoreDetailProvider(storeId));
  ref.invalidate(platformPageSubscriptionsProvider);
  ref.invalidate(platformStoresPageProvider);
  ref.invalidate(platformOverviewProvider);
  ref.invalidate(platformProfileStoresProvider);
  ref.invalidate(platformSnapshotProvider);
}

/// Opens the store detail page (inside the console section it was opened
/// from: the menu stays).
Future<void> openPlatformStore(BuildContext context, String storeId) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PlatformStoreDetailPage(storeId: storeId)));

String _storeName(PlatformStore s, AppLocalizations l) => s.name.trim().isEmpty ? l.platformStoreNoName : s.name;

String _memberRole(String role, AppLocalizations l) => switch (role) {
  'owner' => l.platformMemberOwner,
  'admin' => l.platformMemberAdmin,
  _ => role,
};

/// Square store avatar: initials, or the ban mark of a blocked store.
Widget _storeAvatar(PlatformStore s, AppLocalizations l, {double size = DdSizesTokens.avatarMd}) => PlatformAvatar(
  label: platformInitials(_storeName(s, l)),
  icon: s.blocked ? DdIcons.ban : null,
  tone: s.blocked ? DdTone.danger : DdTone.neutral,
  square: true,
  size: size,
);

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

  /// R3: only stores whose subscription ends within 7 days or is overdue.
  bool _onlyExpiring = false;

  /// Only stores waiting for the platform owner's confirmation (no
  /// subscription document; their tills do not sell).
  bool _onlyPending = false;

  void _reload() {
    ref.invalidate(platformStoresPageProvider);
    setState(() => _tokens = const [null]);
  }

  Future<void> _create() async {
    final api = ref.read(platformSessionProvider.notifier).api;
    final store = await showDialog<PlatformStore>(
      context: context,
      builder: (_) => _CreateStoreDialog(api: api),
    );
    if (store == null || !mounted) return;
    ref.invalidate(platformOverviewProvider);
    ref.invalidate(platformProfileStoresProvider);
    _reload();
    showSuccess(context, context.l10n.platformStoreCreated(store.name));
    await openPlatformStore(context, store.id);
  }

  bool _matches(PlatformStore s, Map<String, StoreSubscription?> subs, DateTime now) {
    if (_onlyBlocked && !s.blocked) return false;
    if (_onlyExpiring && !subscriptionNeedsAttention(subs[s.id], now)) return false;
    if (_onlyPending && !(subs.containsKey(s.id) && subs[s.id] == null)) return false;
    final q = _query.toLowerCase();
    return q.isEmpty || s.name.toLowerCase().contains(q) || s.id.toLowerCase().contains(q);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final pages = [for (final t in _tokens) ref.watch(platformStoresPageProvider(t))];
    final first = pages.first;
    final loaded = [for (final p in pages) ...?p.value?.items];
    // R3: subscriptions of the loaded pages (one read per page); a failure
    // (e.g. rules not deployed yet) only leaves the column empty.
    final subs = <String, StoreSubscription?>{
      for (final t in _tokens) ...?ref.watch(platformPageSubscriptionsProvider(t)).value,
    };
    final now = DateTime.now();
    final shown = loaded.where((s) => _matches(s, subs, now)).toList();
    final last = pages.last;
    final filtering = _query.isNotEmpty || _onlyBlocked || _onlyExpiring || _onlyPending;
    final table = !DdLayout.of(context).isPhone;
    final wide = DdLayout.of(context).atLeast(DdLayout.desktop);
    final cols = [
      PlatformCol(l.platformStore, flex: 4),
      PlatformCol(l.platformColStatus, flex: 3),
      PlatformCol(l.platformColTariff, flex: 3),
      PlatformCol(l.platformColDevices, width: 72, end: true),
      PlatformCol(l.platformColChanges, width: 96, end: true),
      if (wide) PlatformCol(l.platformCreatedAt, width: 136, end: true),
      const PlatformCol('', width: DdSizesTokens.iconSm),
    ];

    final List<Widget> rows;
    Widget? footer;
    if (first is AsyncError) {
      rows = [
        PlatformEmpty(
          icon: DdIcons.alertTriangle,
          danger: true,
          compact: true,
          title: l.commonSomethingWentWrong,
          message: errorText(first.error!),
          action: OutlinedButton.icon(
            onPressed: _reload,
            icon: const DdIcon(DdIcons.refresh),
            label: Text(l.commonRetry),
          ),
        ),
      ];
    } else if (!first.hasValue) {
      rows = [const PlatformLoadingRows()];
    } else if (loaded.isEmpty) {
      rows = [
        PlatformEmpty(
          key: const ValueKey('platform-stores-empty'),
          icon: DdIcons.building,
          title: l.platformStoresEmpty,
          message: l.platformStoresEmptyHint,
        ),
      ];
    } else {
      rows = [
        if (table && shown.isNotEmpty) PlatformTableHead(cols),
        if (shown.isEmpty)
          PlatformEmpty(icon: DdIcons.searchX, compact: true, title: l.commonNothingFound)
        else
          Column(
            key: const ValueKey('platform-stores-list'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final s in shown)
                table
                    ? _StoreRow(
                        store: s, columns: cols, subscription: subs[s.id], subscriptionKnown: subs.containsKey(s.id))
                    : _StoreTile(store: s, subscription: subs[s.id], subscriptionKnown: subs.containsKey(s.id)),
            ],
          ),
      ];
      footer = PlatformPageFooter(
        last: last,
        onRetry: () => ref.invalidate(platformStoresPageProvider(_tokens.last)),
        onMore: () {
          final next = last.value?.nextPageToken;
          if (next != null && !_tokens.contains(next)) setState(() => _tokens = [..._tokens, next]);
        },
      );
    }

    return PlatformScrollPage(
      children: [
        PlatformHead(
          title: l.platformTabStores,
          actions: [
            FilledButton.icon(
              key: const ValueKey('platform-create-store'),
              onPressed: _create,
              icon: const DdIcon(DdIcons.plus),
              label: Text(l.platformCreateStore),
            ),
          ],
        ),
        PlatformListCard(
          toolbar: PlatformToolbar(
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
                showCheckmark: false,
                avatar: DdIcon(
                  DdIcons.ban,
                  size: DdSizesTokens.iconSm,
                  color: _onlyBlocked ? context.dd.colors.primaryText : context.dd.colors.textTertiary,
                ),
                onSelected: (v) => setState(() => _onlyBlocked = v),
              ),
              FilterChip(
                key: const ValueKey('platform-stores-only-expiring'),
                label: Text(l.platformSubOnlyExpiring),
                selected: _onlyExpiring,
                showCheckmark: false,
                avatar: DdIcon(
                  DdIcons.clock,
                  size: DdSizesTokens.iconSm,
                  color: _onlyExpiring ? context.dd.colors.primaryText : context.dd.colors.textTertiary,
                ),
                onSelected: (v) => setState(() => _onlyExpiring = v),
              ),
              FilterChip(
                key: const ValueKey('platform-stores-only-pending'),
                label: Text(l.platformSubOnlyPending),
                selected: _onlyPending,
                showCheckmark: false,
                avatar: DdIcon(
                  DdIcons.hourglass,
                  size: DdSizesTokens.iconSm,
                  color: _onlyPending ? context.dd.colors.primaryText : context.dd.colors.textTertiary,
                ),
                onSelected: (v) => setState(() => _onlyPending = v),
              ),
            ],
            summary: filtering && last.value?.hasMore == true ? l.platformSearchLoadedOnly('${loaded.length}') : null,
          ),
          footer: footer,
          children: rows,
        ),
      ],
    );
  }
}

List<Widget> _storeBadges(PlatformStore s) => [
  if (s.blocked) const PlatformBlockedBadge(),
  SyncEnvBadge(s.environment),
  if ((s.plan ?? '').isNotEmpty) DdBadge(label: s.plan!),
];

/// A store as a `dd-table` row (tablet / desktop).
class _StoreRow extends StatelessWidget {
  const _StoreRow({required this.store, required this.columns, this.subscription, this.subscriptionKnown = false});
  final PlatformStore store;
  final List<PlatformCol> columns;
  final StoreSubscription? subscription;

  /// The subscriptions of the page were read (else the cell stays empty).
  final bool subscriptionKnown;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final s = store;
    return PlatformTableRow(
      key: ValueKey('platform-store-${s.id}'),
      columns: columns,
      onTap: () => openPlatformStore(context, s.id),
      cells: [
        Row(
          children: [
            _storeAvatar(s, l),
            const SizedBox(width: DdSpace.s12),
            Flexible(child: PlatformCellText(_storeName(s, l), sub: s.id, mono: true)),
          ],
        ),
        Wrap(spacing: DdSpace.s6, runSpacing: DdSpace.s4, children: _storeBadges(s)),
        subscriptionKnown
            ? Align(
                alignment: AlignmentDirectional.centerStart,
                child: PlatformSubscriptionPill(
                    key: ValueKey('platform-store-sub-${s.id}'), subscription: subscription, blocked: s.blocked),
              )
            : const SizedBox.shrink(),
        PlatformNum('${s.deviceCount}', strong: true),
        PlatformNum('${s.changeCount}'),
        if (columns.length > 6) PlatformNum(platformDate(s.createdAt)),
        const PlatformChevron(),
      ],
    );
  }
}

/// A store as a `dd-list` row (phone).
class _StoreTile extends StatelessWidget {
  const _StoreTile({required this.store, this.subscription, this.subscriptionKnown = false});
  final PlatformStore store;
  final StoreSubscription? subscription;
  final bool subscriptionKnown;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final s = store;
    return PlatformRowCard(
      key: ValueKey('platform-store-${s.id}'),
      onTap: () => openPlatformStore(context, s.id),
      leading: _storeAvatar(s, l),
      trailing: const PlatformChevron(),
      content: PlatformItemText(
        title: _storeName(s, l),
        badges: [
          ..._storeBadges(s),
          if (subscriptionKnown)
            PlatformSubscriptionPill(
                key: ValueKey('platform-store-sub-${s.id}'), subscription: subscription, blocked: s.blocked),
        ],
        lines: [l.platformStoreFacts('${s.deviceCount}', '${s.changeCount}', platformDate(s.createdAt))],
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
    await _mutate(
      () => _api.setStoreBlocked(_id, blocked: blocked, reason: reason),
      blocked ? l.platformStoreBlockedToast(name) : l.platformStoreUnblockedToast(name),
    );
  }

  Future<void> _editPlan(PlatformStore s) async {
    if (busy) return;
    final l = context.l10n;
    final v = await askPlatformText(
      context,
      title: l.platformPlanTitle,
      label: l.platformPlan,
      initial: s.plan ?? '',
      maxLength: PlatformApi.maxPlanLength,
    );
    if (v == null || v == (s.plan ?? '') || !mounted) return;
    await _mutate(() => _api.setStorePlan(_id, v), l.platformSaved);
  }

  Future<void> _editNotes(PlatformStore s) async {
    if (busy) return;
    final l = context.l10n;
    final v = await askPlatformText(
      context,
      title: l.platformNotesTitle,
      label: l.platformNotes,
      initial: s.notes ?? '',
      maxLength: PlatformApi.maxNotesLength,
      multiline: true,
    );
    if (v == null || v == (s.notes ?? '') || !mounted) return;
    await _mutate(() => _api.setStoreNotes(_id, v), l.platformSaved);
  }

  Future<void> _addMember(PlatformStore s) async {
    if (busy) return;
    final added = await showDialog<({String email, MemberAddResult result})>(
      context: context,
      builder: (_) => _AddMemberDialog(api: _api, storeId: _id),
    );
    if (added == null || !mounted) return;
    platformStoreChanged(ref, _id);
    final l = context.l10n;
    showSuccess(context, switch (added.result) {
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
    final ok = await confirm(
      context,
      title: l.platformRestoreMemberTitle,
      message: l.platformRestoreMemberMessage(who),
      ok: l.platformRestoreMember,
    );
    if (!ok || !mounted) return;
    await _mutate(
      () => _api.addMember(_id, m.uid, role: m.role == 'owner' ? 'owner' : 'admin'),
      l.platformMemberAdded(who),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final detail = ref.watch(platformStoreDetailProvider(_id));
    final name = detail.value == null ? l.platformStore : _storeName(detail.value!.store, l);
    return Scaffold(
      backgroundColor: context.dd.colors.canvas,
      appBar: platformAppBar(
        context,
        crumb: name,
        actions: [
          IconButton(
            tooltip: l.platformRefresh,
            icon: const DdIcon(DdIcons.refresh),
            onPressed: () => ref.invalidate(platformStoreDetailProvider(_id)),
          ),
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
    final dd = context.dd;
    final c = dd.colors;
    final s = d.store;
    final phone = DdLayout.of(context).isPhone;
    final owner = d.members.where((m) => m.role == 'owner' && !m.removed).map((m) => m.email ?? m.uid).firstOrNull;
    final g = ddPageGutter(context);

    final actions = <Widget>[
      OutlinedButton.icon(
        key: const ValueKey('platform-store-plan'),
        onPressed: busy ? null : () => _editPlan(s),
        icon: const DdIcon(DdIcons.tag),
        label: Text(l.platformEditPlan),
      ),
      OutlinedButton.icon(
        key: const ValueKey('platform-store-notes'),
        onPressed: busy ? null : () => _editNotes(s),
        icon: const DdIcon(DdIcons.stickyNote),
        label: Text(l.platformEditNotes),
      ),
      if (s.blocked)
        FilledButton.icon(
          key: const ValueKey('platform-store-unblock'),
          onPressed: busy ? null : () => _setBlocked(s, false),
          icon: const DdIcon(DdIcons.unlock),
          label: Text(l.platformUnblock),
        )
      else
        FilledButton.icon(
          key: const ValueKey('platform-store-block'),
          style: platformDangerStyle(context),
          onPressed: busy ? null : () => _setBlocked(s, true),
          icon: const DdIcon(DdIcons.ban),
          label: Text(l.platformBlock),
        ),
    ];

    // ADM-04 head: avatar, name with pills, a facts line, the actions.
    final titles = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          spacing: DdSpace.s8,
          runSpacing: DdSpace.s4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Semantics(
              header: true,
              child: Text(
                _storeName(s, l),
                style: (phone ? dd.type.heading2 : dd.type.heading1).copyWith(color: c.textPrimary),
              ),
            ),
            ..._storeBadges(s),
          ],
        ),
        const SizedBox(height: DdSpace.s4),
        Wrap(
          spacing: DdSpace.s12,
          runSpacing: DdSpace.s4,
          children: [
            _metaItem(
              context,
              DdIcons.monitor,
              l.platformStoreFacts('${s.deviceCount}', '${s.changeCount}', platformDate(s.createdAt)),
            ),
            _metaItem(context, DdIcons.clock, '${l.platformLastActivity}: ${platformDate(d.lastActivityAt)}'),
          ],
        ),
      ],
    );
    final head = Padding(
      padding: const EdgeInsets.only(bottom: DdSpace.s16),
      child: phone
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _storeAvatar(s, l, size: DdSizesTokens.avatarLg),
                    const SizedBox(width: DdSpace.s12),
                    Expanded(child: titles),
                  ],
                ),
                const SizedBox(height: DdSpace.s12),
                Wrap(spacing: DdSpace.s8, runSpacing: DdSpace.s8, children: actions),
              ],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _storeAvatar(s, l, size: DdSizesTokens.avatarXl),
                const SizedBox(width: DdSpace.s16),
                Expanded(child: titles),
                const SizedBox(width: DdSpace.s16),
                Flexible(
                  child: Align(
                    alignment: AlignmentDirectional.topEnd,
                    child: Wrap(
                      spacing: DdSpace.s8,
                      runSpacing: DdSpace.s8,
                      alignment: WrapAlignment.end,
                      children: actions,
                    ),
                  ),
                ),
              ],
            ),
    );

    final banners = <Widget>[
      if (s.blocked) ...[
        PlatformBlockedBanner(text: l.platformStoreIsBlocked, reason: s.blockedReason, at: s.blockedAt),
        const SizedBox(height: DdSpace.s16),
      ] else if ((s.blockedReason ?? '').isNotEmpty) ...[
        DdBanner(
          title: l.platformLastUnblock(platformDate(s.blockedAt)),
          message: l.platformReasonValue(s.blockedReason!),
        ),
        const SizedBox(height: DdSpace.s16),
      ],
    ];

    final facts = PlatformSectionCard(
      title: l.platformFacts,
      padded: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PlatformFact(l.platformStoreId, s.id, selectable: true, mono: true),
          PlatformFact(l.platformStoreOwner, owner ?? '—'),
          PlatformFact(l.platformCreatedAt, platformDate(s.createdAt)),
          PlatformFact(l.platformLastActivity, platformDate(d.lastActivityAt)),
          PlatformFact(l.platformDevicesCount, '${s.deviceCount}'),
          PlatformFact(l.platformChangesCount, '${s.changeCount}'),
          PlatformFact(l.platformPlan, (s.plan ?? '').isEmpty ? '—' : s.plan!),
          Divider(height: DdSpace.s16, color: c.borderSubtle),
          PlatformFact(l.platformNotes, (s.notes ?? '').isEmpty ? '—' : s.notes!, wide: true),
        ],
      ),
    );

    final members = PlatformSectionCard(
      title: l.platformMembers,
      subtitle: l.platformMembersHint,
      trailing: phone
          ? IconButton(
              key: const ValueKey('platform-add-member'),
              tooltip: l.platformAddMember,
              onPressed: busy ? null : () => _addMember(s),
              icon: const DdIcon(DdIcons.userPlus),
            )
          : OutlinedButton.icon(
              key: const ValueKey('platform-add-member'),
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, DdSizesTokens.controlSm)),
              onPressed: busy ? null : () => _addMember(s),
              icon: const DdIcon(DdIcons.userPlus, size: DdSizesTokens.iconSm),
              label: Text(l.platformAddMember),
            ),
      child: d.members.isEmpty
          ? PlatformEmpty(icon: DdIcons.users, compact: true, title: l.platformMembersEmpty)
          : _membersTable(context, s, d.members),
    );

    // R3: tariff, terms, payments, features.
    final subscription = PlatformSubscriptionSection(store: s);

    final devices = PlatformSectionCard(
      title: l.platformDevices,
      child: d.devices.isEmpty
          ? PlatformEmpty(icon: DdIcons.monitor, compact: true, title: l.platformDevicesEmpty)
          : _devicesTable(context, d.devices),
    );

    return ColoredBox(
      color: c.canvas,
      child: ListView(
        key: const ValueKey('platform-store-detail'),
        padding: EdgeInsets.fromLTRB(g, g, g, g + DdSpace.s16),
        children: [
          PlatformColumn(
            child: LayoutBuilder(
              builder: (context, box) {
                final twoCols = box.maxWidth >= 960;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    head,
                    ...banners,
                    if (twoCols)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                members,
                                const SizedBox(height: DdSpace.s16),
                                devices,
                              ],
                            ),
                          ),
                          const SizedBox(width: DdSpace.s16),
                          SizedBox(
                            width: 400,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [facts, const SizedBox(height: DdSpace.s16), subscription],
                            ),
                          ),
                        ],
                      )
                    else ...[
                      facts,
                      const SizedBox(height: DdSpace.s16),
                      subscription,
                      const SizedBox(height: DdSpace.s16),
                      members,
                      const SizedBox(height: DdSpace.s16),
                      devices,
                    ],
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _metaItem(BuildContext context, DdIconData icon, String text) {
    final dd = context.dd;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        DdIcon(icon, size: DdSizesTokens.iconXs, color: dd.colors.textTertiary),
        const SizedBox(width: DdSpace.s6),
        Flexible(
          child: Text(text, style: dd.type.bodySm.copyWith(color: dd.colors.textSecondary)),
        ),
      ],
    );
  }

  List<String> _memberLines(PlatformMember m, AppLocalizations l) => [
    if (m.email != null) 'UID: ${m.uid}',
    l.platformMemberAddedAt(platformDate(m.addedAt)),
  ];

  List<Widget> _memberStatus(PlatformMember m, AppLocalizations l) => [
    if (m.removed) DdStatusPill(label: l.platformMemberRemovedBadge, tone: DdTone.neutral),
    if (m.accountBlocked) DdStatusPill(label: l.platformAccountBlockedBadge, tone: DdTone.danger),
  ];

  Widget _memberAction(PlatformStore s, PlatformMember m, AppLocalizations l) {
    const size = Size(0, DdSizesTokens.controlSm);
    return m.removed
        ? OutlinedButton.icon(
            key: ValueKey('platform-member-restore-${m.uid}'),
            style: OutlinedButton.styleFrom(minimumSize: size),
            onPressed: busy ? null : () => _restoreMember(m),
            icon: const DdIcon(DdIcons.undo, size: DdSizesTokens.iconSm),
            label: Text(l.platformRestoreMember),
          )
        : TextButton.icon(
            key: ValueKey('platform-member-remove-${m.uid}'),
            style: TextButton.styleFrom(foregroundColor: context.dd.colors.dangerText, minimumSize: size),
            onPressed: busy ? null : () => _removeMember(s, m),
            icon: const DdIcon(DdIcons.userX, size: DdSizesTokens.iconSm),
            label: Text(l.platformRemoveMember),
          );
  }

  Widget _roleBadge(PlatformMember m, AppLocalizations l) =>
      DdBadge(label: _memberRole(m.role, l), tone: m.role == 'owner' ? DdTone.primary : DdTone.neutral);

  /// ADM-08 members: a table on a tablet / desktop, list rows on a phone.
  Widget _membersTable(BuildContext context, PlatformStore s, List<PlatformMember> members) {
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    if (DdLayout.of(context).isPhone) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final m in members)
            PlatformRowCard(
              key: ValueKey('platform-member-${m.uid}'),
              leading: PlatformAvatar(label: platformInitials(m.email ?? m.uid)),
              content: PlatformItemText(
                title: m.email ?? m.uid,
                badges: [_roleBadge(m, l), ..._memberStatus(m, l)],
                lines: [
                  ..._memberLines(m, l),
                  if (m.removed) l.platformMemberRemovedInfo(platformDate(m.removedAt), m.removedReason ?? '—'),
                ],
              ),
              trailing: _memberAction(s, m, l),
            ),
        ],
      );
    }
    final cols = [
      PlatformCol(l.platformColMember, flex: 4),
      PlatformCol(l.platformColRole, width: 132),
      PlatformCol(l.platformColStatus, flex: 3),
      const PlatformCol('', width: 168, end: true),
    ];
    final caption = dd.type.caption.copyWith(color: c.textTertiary);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PlatformTableHead(cols),
        for (final m in members)
          PlatformTableRow(
            key: ValueKey('platform-member-${m.uid}'),
            columns: cols,
            cells: [
              Row(
                children: [
                  PlatformAvatar(label: platformInitials(m.email ?? m.uid)),
                  const SizedBox(width: DdSpace.s12),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          m.email ?? m.uid,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: dd.type.bodyStrong.copyWith(color: c.textPrimary),
                        ),
                        for (final line in _memberLines(m, l))
                          Text(line, maxLines: 1, overflow: TextOverflow.ellipsis, style: caption),
                      ],
                    ),
                  ),
                ],
              ),
              _roleBadge(m, l),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Wrap(spacing: DdSpace.s6, runSpacing: DdSpace.s4, children: _memberStatus(m, l)),
                  if (m.removed)
                    Padding(
                      padding: const EdgeInsets.only(top: DdSpace.s2),
                      child: Text(
                        l.platformMemberRemovedInfo(platformDate(m.removedAt), m.removedReason ?? '—'),
                        style: caption,
                      ),
                    ),
                ],
              ),
              _memberAction(s, m, l),
            ],
          ),
      ],
    );
  }

  /// ADM-07 registers: a table on a tablet / desktop, list rows on a phone.
  Widget _devicesTable(BuildContext context, List<PlatformDevice> devices) {
    final l = context.l10n;
    String name(PlatformDevice dev) => dev.name.isEmpty ? l.platformDeviceNoName : dev.name;
    Widget avatar(PlatformDevice dev) => PlatformAvatar(label: dev.code, square: true);
    if (DdLayout.of(context).isPhone) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final dev in devices)
            PlatformRowCard(
              key: ValueKey('platform-device-${dev.id}'),
              leading: avatar(dev),
              content: PlatformItemText(
                title: name(dev),
                lines: [
                  l.platformDeviceLastSeen(platformDate(dev.lastSeenAt)),
                  l.platformDeviceRegistered(platformDate(dev.createdAt)),
                ],
              ),
            ),
        ],
      );
    }
    final cols = [
      PlatformCol(l.platformColDevice, flex: 3),
      PlatformCol(l.platformLastActivity, flex: 2, end: true),
      PlatformCol(l.platformColRegistered, flex: 2, end: true),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PlatformTableHead(cols),
        for (final dev in devices)
          PlatformTableRow(
            key: ValueKey('platform-device-${dev.id}'),
            columns: cols,
            cells: [
              Row(
                children: [
                  avatar(dev),
                  const SizedBox(width: DdSpace.s12),
                  Flexible(child: PlatformCellText(name(dev))),
                ],
              ),
              PlatformNum(platformDate(dev.lastSeenAt)),
              PlatformNum(platformDate(dev.createdAt)),
            ],
          ),
      ],
    );
  }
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
        titlePadding: platformDialogTitlePadding,
        contentPadding: platformDialogContentPadding,
        actionsPadding: platformDialogActionsPadding,
        title: PlatformDialogTitle(l.platformAddMemberTitle, icon: DdIcons.userPlus),
        scrollable: true,
        content: SizedBox(
          width: platformDialogWidth(context, DdSizesTokens.dialogSm + DdSpace.s40),
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PlatformDialogLead(l.platformAddMemberHint),
                const SizedBox(height: DdSpace.s16),
                DdTextField(
                  fieldKey: const ValueKey('platform-member-email'),
                  controller: _email,
                  enabled: !_busy,
                  autofocus: true,
                  keyboardType: TextInputType.emailAddress,
                  autocorrect: false,
                  textInputAction: TextInputAction.done,
                  label: l.syncEmail,
                  prefixIcon: const Center(
                    widthFactor: 1,
                    heightFactor: 1,
                    child: DdIcon(DdIcons.mail, size: DdSizesTokens.iconSm),
                  ),
                  validator: (v) => validateSyncEmail(v, l),
                  onSubmitted: (_) => _submit(),
                ),
                const SizedBox(height: DdSpace.s16),
                PlatformFieldLabel(l.platformMemberRole),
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
                if (error != null) ...[const SizedBox(height: DdSpace.s12), PlatformErrorBox(error)],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: Text(l.commonCancel)),
          FilledButton.icon(
            key: const ValueKey('platform-add-member-submit'),
            onPressed: _busy ? null : _submit,
            icon: _busy ? const PlatformButtonSpinner() : const DdIcon(DdIcons.userPlus),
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
    // ADM-03-orgs-create: two fields per row when the dialog is wide.
    final twoCols = MediaQuery.sizeOf(context).width >= 800;
    final email = DdTextField(
      fieldKey: const ValueKey('platform-client-email'),
      controller: _email,
      enabled: !_busy,
      autofocus: true,
      keyboardType: TextInputType.emailAddress,
      autocorrect: false,
      textInputAction: TextInputAction.next,
      label: l.platformClientEmail,
      prefixIcon: const Center(
        widthFactor: 1,
        heightFactor: 1,
        child: DdIcon(DdIcons.mail, size: DdSizesTokens.iconSm),
      ),
      validator: (v) => validateSyncEmail(v, l),
      onSubmitted: (_) => _nameFocus.requestFocus(),
    );
    final name = DdTextField(
      fieldKey: const ValueKey('platform-store-name'),
      controller: _name,
      focusNode: _nameFocus,
      enabled: !_busy,
      maxLength: 200,
      counterText: null,
      textInputAction: TextInputAction.next,
      label: l.platformStoreName,
      validator: (v) => (v ?? '').trim().isEmpty ? l.commonRequired : null,
    );
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        key: const ValueKey('platform-create-store-dialog'),
        titlePadding: platformDialogTitlePadding,
        contentPadding: platformDialogContentPadding,
        actionsPadding: platformDialogActionsPadding,
        title: PlatformDialogTitle(l.platformCreateStoreTitle, icon: DdIcons.building),
        scrollable: true,
        content: SizedBox(
          width: platformDialogWidth(context, twoCols ? DdSizesTokens.dialogLg : DdSizesTokens.dialogMd),
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PlatformDialogLead(l.platformCreateStoreHint),
                const SizedBox(height: DdSpace.s20),
                if (twoCols)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: email),
                      const SizedBox(width: DdSpace.s16),
                      Expanded(child: name),
                    ],
                  )
                else ...[
                  email,
                  const SizedBox(height: DdSpace.s16),
                  name,
                ],
                const SizedBox(height: DdSpace.s8),
                PlatformFieldLabel(l.platformEnvironment),
                SegmentedButton<StoreEnvironment>(
                  key: const ValueKey('platform-store-env'),
                  showSelectedIcon: false,
                  expandedInsets: EdgeInsets.zero,
                  segments: [
                    for (final e in StoreEnvironment.values)
                      ButtonSegment(
                        value: e,
                        label: Text(e.labelIn(l), textAlign: TextAlign.center),
                        enabled: !_busy,
                      ),
                  ],
                  selected: {_env},
                  onSelectionChanged: (v) => setState(() => _env = v.first),
                ),
                const SizedBox(height: DdSpace.s20),
                DdTextField(
                  fieldKey: const ValueKey('platform-store-plan-field'),
                  controller: _plan,
                  enabled: !_busy,
                  maxLength: PlatformApi.maxPlanLength,
                  counterText: null,
                  textInputAction: TextInputAction.next,
                  label: l.platformPlan,
                ),
                const SizedBox(height: DdSpace.s8),
                DdTextField(
                  fieldKey: const ValueKey('platform-store-notes-field'),
                  controller: _notes,
                  enabled: !_busy,
                  maxLength: PlatformApi.maxNotesLength,
                  counterText: null,
                  minLines: 2,
                  maxLines: 4,
                  label: l.platformNotes,
                ),
                if (error != null) ...[const SizedBox(height: DdSpace.s8), PlatformErrorBox(error)],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: Text(l.commonCancel)),
          FilledButton.icon(
            key: const ValueKey('platform-create-store-submit'),
            onPressed: _busy ? null : _submit,
            icon: _busy ? const PlatformButtonSpinner() : const DdIcon(DdIcons.plus),
            label: Text(l.commonCreate),
          ),
        ],
      ),
    );
  }
}
