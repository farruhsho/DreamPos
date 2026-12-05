// «Пользователи» of the platform console (D-027): cloud accounts (profiles)
// searched by e-mail prefix on the server, paged; the account detail with
// block / unblock (with a reason) and the stores it belongs to.
//
// Look: ADM-B-13 (users table in a card with a filter bar); the account page
// is composed from the ADM-04 head, `adm-kv` facts and ADM-B-13 rows.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/platform/platform_providers.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../settings/sync_widgets.dart' show SyncEnvBadge;
import 'platform_stores.dart' show openPlatformStore;
import 'platform_widgets.dart';

Future<void> openPlatformProfile(BuildContext context, PlatformProfile p) => Navigator.of(context)
    .push(MaterialPageRoute<void>(builder: (_) => PlatformProfilePage(profile: p)));

String _title(PlatformProfile p) => p.email.isEmpty ? p.uid : p.email;

List<Widget> _profilePills(PlatformProfile p) => [
      if (p.blocked) const PlatformBlockedBadge(),
      if (!p.emailVerified && p.email.isNotEmpty) const PlatformUnverifiedBadge(),
    ];

Widget _profileAvatar(PlatformProfile p, {double size = DdSizesTokens.avatarMd}) => PlatformAvatar(
      label: platformInitials((p.displayName ?? '').isNotEmpty ? p.displayName! : _title(p)),
      icon: p.blocked ? DdIcons.userX : null,
      tone: p.blocked ? DdTone.danger : DdTone.neutral,
      size: size,
    );

class PlatformUsersTab extends ConsumerStatefulWidget {
  const PlatformUsersTab({super.key});

  @override
  ConsumerState<PlatformUsersTab> createState() => _PlatformUsersTabState();
}

class _PlatformUsersTabState extends ConsumerState<PlatformUsersTab> {
  String _prefix = '';
  List<String?> _tokens = const [null];

  void _reload() {
    ref.invalidate(platformProfilesPageProvider);
    setState(() => _tokens = const [null]);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final pages = [
      for (final t in _tokens) ref.watch(platformProfilesPageProvider((emailPrefix: _prefix, pageToken: t))),
    ];
    final first = pages.first;
    final last = pages.last;
    final loaded = [for (final p in pages) ...?p.value?.items];
    final table = !DdLayout.of(context).isPhone;
    final cols = [
      PlatformCol(l.platformColUser, flex: 4),
      PlatformCol(l.platformLastSeenLabel, flex: 2, end: true),
      PlatformCol(l.platformColStatus, flex: 3),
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
        _prefix.isEmpty
            ? PlatformEmpty(
                key: const ValueKey('platform-users-empty'),
                icon: DdIcons.users,
                title: l.platformUsersEmpty,
                message: l.platformUsersEmptyHint,
              )
            : PlatformEmpty(
                key: const ValueKey('platform-users-none'),
                icon: DdIcons.searchX,
                compact: true,
                title: l.commonNothingFound,
              ),
      ];
    } else {
      rows = [
        if (table) PlatformTableHead(cols),
        Column(
          key: const ValueKey('platform-users-list'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [for (final p in loaded) table ? _ProfileRow(profile: p, columns: cols) : _ProfileTile(profile: p)],
        ),
      ];
      footer = PlatformPageFooter(
        last: last,
        onRetry: () => ref.invalidate(platformProfilesPageProvider((emailPrefix: _prefix, pageToken: _tokens.last))),
        onMore: () {
          final next = last.value?.nextPageToken;
          if (next != null && !_tokens.contains(next)) setState(() => _tokens = [..._tokens, next]);
        },
      );
    }

    return PlatformScrollPage(
      children: [
        PlatformHead(title: l.platformTabUsers),
        PlatformListCard(
          toolbar: PlatformToolbar(
            search: SearchField(
              key: const ValueKey('platform-users-search'),
              hint: l.platformUsersSearch,
              debounce: const Duration(milliseconds: 400),
              onChanged: (v) => setState(() {
                _prefix = v.toLowerCase();
                _tokens = const [null];
              }),
            ),
          ),
          footer: footer,
          children: rows,
        ),
      ],
    );
  }
}

/// An account as a `dd-table` row (tablet / desktop).
class _ProfileRow extends StatelessWidget {
  const _ProfileRow({required this.profile, required this.columns});
  final PlatformProfile profile;
  final List<PlatformCol> columns;

  @override
  Widget build(BuildContext context) {
    final p = profile;
    return PlatformTableRow(
      key: ValueKey('platform-user-${p.uid}'),
      columns: columns,
      onTap: () => openPlatformProfile(context, p),
      cells: [
        Row(children: [
          _profileAvatar(p),
          const SizedBox(width: DdSpace.s12),
          Flexible(child: PlatformCellText(_title(p), sub: p.displayName)),
        ]),
        PlatformNum(platformDate(p.lastSeenAt)),
        Wrap(spacing: DdSpace.s6, runSpacing: DdSpace.s4, children: _profilePills(p)),
        const PlatformChevron(),
      ],
    );
  }
}

/// An account as a `dd-list` row (phone).
class _ProfileTile extends StatelessWidget {
  const _ProfileTile({required this.profile});
  final PlatformProfile profile;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final p = profile;
    return PlatformRowCard(
      key: ValueKey('platform-user-${p.uid}'),
      onTap: () => openPlatformProfile(context, p),
      leading: _profileAvatar(p),
      trailing: const PlatformChevron(),
      content: PlatformItemText(
        title: _title(p),
        badges: _profilePills(p),
        lines: [
          [
            if ((p.displayName ?? '').isNotEmpty) p.displayName!,
            l.platformLastSeen(platformDate(p.lastSeenAt)),
          ].join(' · '),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ detail

class PlatformProfilePage extends ConsumerStatefulWidget {
  const PlatformProfilePage({super.key, required this.profile});

  /// As listed; the page keeps its own copy updated after block / unblock.
  final PlatformProfile profile;

  @override
  ConsumerState<PlatformProfilePage> createState() => _PlatformProfilePageState();
}

class _PlatformProfilePageState extends ConsumerState<PlatformProfilePage> with PlatformBusy {
  late PlatformProfile _p = widget.profile;

  Future<void> _setBlocked(bool blocked) async {
    if (busy) return;
    final l = context.l10n;
    final p = _p;
    final reason = await askPlatformReason(
      context,
      title: blocked ? l.platformBlockUserTitle : l.platformUnblockUserTitle,
      message: blocked ? l.platformBlockUserMessage(p.email) : l.platformUnblockUserMessage(p.email),
      ok: blocked ? l.platformBlock : l.platformUnblock,
      destructive: blocked,
    );
    if (reason == null || !mounted) return;
    final api = ref.read(platformSessionProvider.notifier).api;
    final ok = await runPlatform(() => api.setProfileBlocked(p.uid, blocked: blocked, reason: reason),
        success: blocked ? l.platformUserBlockedToast(p.email) : l.platformUserUnblockedToast(p.email));
    if (!ok || !mounted) return;
    setState(() => _p = PlatformProfile(
          uid: p.uid,
          email: p.email,
          displayName: p.displayName,
          createdAt: p.createdAt,
          lastSeenAt: p.lastSeenAt,
          blocked: blocked,
          blockedReason: reason,
          blockedBy: ref.read(platformSessionProvider).session?.userId,
          blockedAt: DateTime.now(),
          emailVerified: p.emailVerified,
        ));
    ref.invalidate(platformProfilesPageProvider);
    ref.invalidate(platformOverviewProvider);
    ref.invalidate(platformStoreDetailProvider);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    final p = _p;
    final self = ref.watch(platformSessionProvider).session?.userId == p.uid;
    final stores = ref.watch(platformProfileStoresProvider(p.uid));
    final phone = DdLayout.of(context).isPhone;
    final g = ddPageGutter(context);

    final Widget? action = self
        ? null
        : p.blocked
            ? FilledButton.icon(
                key: const ValueKey('platform-user-unblock'),
                onPressed: busy ? null : () => _setBlocked(false),
                icon: const DdIcon(DdIcons.unlock),
                label: Text(l.platformUnblock),
              )
            : FilledButton.icon(
                key: const ValueKey('platform-user-block'),
                style: platformDangerStyle(context),
                onPressed: busy ? null : () => _setBlocked(true),
                icon: const DdIcon(DdIcons.ban),
                label: Text(l.platformBlock),
              );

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
              child: Text(_title(p),
                  style: (phone ? dd.type.heading2 : dd.type.heading1).copyWith(color: c.textPrimary)),
            ),
            ..._profilePills(p),
          ],
        ),
        if ((p.displayName ?? '').isNotEmpty) ...[
          const SizedBox(height: DdSpace.s4),
          Text(p.displayName!, style: dd.type.bodySm.copyWith(color: c.textSecondary)),
        ],
      ],
    );
    final head = Padding(
      padding: const EdgeInsets.only(bottom: DdSpace.s16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _profileAvatar(p, size: phone ? DdSizesTokens.avatarLg : DdSizesTokens.avatarXl),
          SizedBox(width: phone ? DdSpace.s12 : DdSpace.s16),
          Expanded(child: titles),
          if (action != null && !phone) ...[const SizedBox(width: DdSpace.s16), action],
        ],
      ),
    );

    final account = PlatformSectionCard(
      title: l.platformAccount,
      padded: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PlatformFact(l.platformEmail, p.email.isEmpty ? '—' : p.email, selectable: true),
          PlatformFact(l.platformEmailStatus, p.emailVerified ? l.platformEmailVerified : l.platformRegistryOwnerUnverified),
          if ((p.displayName ?? '').isNotEmpty) PlatformFact(l.platformDisplayName, p.displayName!),
          PlatformFact('UID', p.uid, selectable: true, mono: true),
          PlatformFact(l.platformRegisteredAt, platformDate(p.createdAt)),
          PlatformFact(l.platformLastSeenLabel, platformDate(p.lastSeenAt)),
        ],
      ),
    );

    final storesCard = PlatformSectionCard(
      title: l.platformUserStores,
      child: switch (stores) {
        AsyncData(:final value) when value.isEmpty =>
          PlatformEmpty(icon: DdIcons.building, compact: true, title: l.platformUserStoresEmpty),
        AsyncData(:final value) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final m in value)
                PlatformRowCard(
                  key: ValueKey('platform-user-store-${m.storeId}'),
                  onTap: () => openPlatformStore(context, m.storeId),
                  leading: const PlatformAvatar(icon: DdIcons.store, square: true),
                  trailing: const PlatformChevron(),
                  content: PlatformItemText(
                    title: m.storeName.isEmpty ? l.platformStoreNoName : m.storeName,
                    badges: [
                      if (m.role != null)
                        DdBadge(
                          label: m.role == 'owner' ? l.platformMemberOwner : l.platformMemberAdmin,
                          tone: m.role == 'owner' ? DdTone.primary : DdTone.neutral,
                        ),
                      if (m.removed) DdStatusPill(label: l.platformMemberRemovedBadge, tone: DdTone.neutral),
                      SyncEnvBadge(m.environment),
                    ],
                  ),
                ),
            ],
          ),
        AsyncError(:final error) => Padding(
            padding: const EdgeInsets.all(DdSpace.s16),
            child: PlatformErrorBox(error, onRetry: () => ref.invalidate(platformProfileStoresProvider(p.uid))),
          ),
        _ => const PlatformLoadingRows(rows: 2),
      },
    );

    return Scaffold(
      backgroundColor: c.canvas,
      appBar: platformAppBar(
        context,
        crumb: _title(p),
        actions: [
          IconButton(
            tooltip: l.platformRefresh,
            icon: const DdIcon(DdIcons.refresh),
            onPressed: () => ref.invalidate(platformProfileStoresProvider(p.uid)),
          ),
        ],
      ),
      body: ListView(
        key: const ValueKey('platform-user-detail'),
        padding: EdgeInsets.fromLTRB(g, g, g, g + DdSpace.s16),
        children: [
          PlatformColumn(
            child: LayoutBuilder(builder: (context, box) {
              final twoCols = box.maxWidth >= 960;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  head,
                  if (self) ...[
                    DdBanner(message: l.platformSelfHint),
                    const SizedBox(height: DdSpace.s16),
                  ] else if (action != null && phone) ...[
                    Align(alignment: AlignmentDirectional.centerStart, child: action),
                    const SizedBox(height: DdSpace.s16),
                  ],
                  if (p.blocked) ...[
                    PlatformBlockedBanner(text: l.platformUserIsBlocked, reason: p.blockedReason, at: p.blockedAt),
                    const SizedBox(height: DdSpace.s16),
                  ],
                  if (twoCols)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: storesCard),
                        const SizedBox(width: DdSpace.s16),
                        SizedBox(width: 360, child: account),
                      ],
                    )
                  else ...[
                    account,
                    const SizedBox(height: DdSpace.s16),
                    storesCard,
                  ],
                ],
              );
            }),
          ),
        ],
      ),
    );
  }
}
