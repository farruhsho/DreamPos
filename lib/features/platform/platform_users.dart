// «Пользователи» of the platform console (D-027): cloud accounts (profiles)
// searched by e-mail prefix on the server, paged; the account detail with
// block / unblock (with a reason) and the stores it belongs to.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/platform/platform_providers.dart';
import '../../core/theme.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../settings/settings_widgets.dart' show InfoBanner;
import '../settings/sync_widgets.dart' show SyncEnvBadge, SyncErrorBox;
import 'platform_stores.dart' show openPlatformStore;
import 'platform_widgets.dart';

Future<void> openPlatformProfile(BuildContext context, PlatformProfile p) => Navigator.of(context)
    .push(MaterialPageRoute<void>(builder: (_) => PlatformProfilePage(profile: p)));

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
    final compact = context.isCompact;
    final pages = [
      for (final t in _tokens) ref.watch(platformProfilesPageProvider((emailPrefix: _prefix, pageToken: t))),
    ];
    final first = pages.first;
    final last = pages.last;
    final loaded = [for (final p in pages) ...?p.value?.items];

    Widget body;
    if (first is AsyncError) {
      body = ErrorView(error: first.error!, onRetry: _reload);
    } else if (!first.hasValue) {
      body = const LoadingView();
    } else if (loaded.isEmpty) {
      body = _prefix.isEmpty
          ? EmptyState(
              key: const ValueKey('platform-users-empty'),
              icon: Icons.people_outline,
              title: l.platformUsersEmpty,
              message: l.platformUsersEmptyHint,
            )
          : EmptyState(key: const ValueKey('platform-users-none'), icon: Icons.search_off, title: l.commonNothingFound);
    } else {
      body = ListView(
        key: const ValueKey('platform-users-list'),
        padding: EdgeInsets.fromLTRB(compact ? DdSpace.s12 : DdSpace.s16, 0, compact ? DdSpace.s12 : DdSpace.s16, DdSpace.s16),
        children: [
          PlatformColumn(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final p in loaded) _ProfileTile(profile: p),
                PlatformPageFooter(
                  last: last,
                  onRetry: () => ref.invalidate(
                      platformProfilesPageProvider((emailPrefix: _prefix, pageToken: _tokens.last))),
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
                key: const ValueKey('platform-users-search'),
                hint: l.platformUsersSearch,
                debounce: const Duration(milliseconds: 400),
                onChanged: (v) => setState(() {
                  _prefix = v.toLowerCase();
                  _tokens = const [null];
                }),
              ),
            ),
          ),
        ),
        Expanded(child: body),
      ],
    );
  }
}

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
      leading: Icon(p.blocked ? Icons.person_off_outlined : Icons.person_outline,
          color: p.blocked ? AppColors.danger : Theme.of(context).colorScheme.primary),
      trailing: const Icon(Icons.chevron_right),
      content: PlatformItemText(
        title: p.email.isEmpty ? p.uid : p.email,
        badges: [
          if (p.blocked) const PlatformBlockedBadge(),
          if (!p.emailVerified && p.email.isNotEmpty) const PlatformUnverifiedBadge(),
        ],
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
    final p = _p;
    final self = ref.watch(platformSessionProvider).session?.userId == p.uid;
    final stores = ref.watch(platformProfileStoresProvider(p.uid));
    final compact = context.isCompact;
    return Scaffold(
      appBar: AppBar(
        title: Text(p.email.isEmpty ? p.uid : p.email, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: l.platformRefresh,
            icon: const Icon(Icons.refresh),
            onPressed: () => ref.invalidate(platformProfileStoresProvider(p.uid)),
          ),
          const SizedBox(width: DdSpace.s8),
        ],
      ),
      body: ListView(
        key: const ValueKey('platform-user-detail'),
        padding: EdgeInsets.all(compact ? DdSpace.s12 : DdSpace.s16),
        children: [
          PlatformColumn(
            maxWidth: 960,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SectionCard(
                  title: l.platformAccount,
                  trailing: p.blocked ? const PlatformBlockedBadge() : null,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (p.blocked) ...[
                        PlatformBlockedBanner(text: l.platformUserIsBlocked, reason: p.blockedReason, at: p.blockedAt),
                        const SizedBox(height: DdSpace.s12),
                      ],
                      Wrap(
                        spacing: DdSpace.s24,
                        runSpacing: DdSpace.s12,
                        children: [
                          PlatformFact(l.platformEmail, p.email.isEmpty ? '—' : p.email, selectable: true),
                          PlatformFact(l.platformEmailStatus,
                              p.emailVerified ? l.platformEmailVerified : l.platformEmailUnverified),
                          if ((p.displayName ?? '').isNotEmpty) PlatformFact(l.platformDisplayName, p.displayName!),
                          PlatformFact('UID', p.uid, selectable: true),
                          PlatformFact(l.platformRegisteredAt, platformDate(p.createdAt)),
                          PlatformFact(l.platformLastSeenLabel, platformDate(p.lastSeenAt)),
                        ],
                      ),
                      const SizedBox(height: DdSpace.s16),
                      if (self)
                        InfoBanner(text: l.platformSelfHint)
                      else
                        Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: p.blocked
                              ? FilledButton.icon(
                                  key: const ValueKey('platform-user-unblock'),
                                  onPressed: busy ? null : () => _setBlocked(false),
                                  icon: const Icon(Icons.lock_open),
                                  label: Text(l.platformUnblock),
                                )
                              : FilledButton.icon(
                                  key: const ValueKey('platform-user-block'),
                                  style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
                                  onPressed: busy ? null : () => _setBlocked(true),
                                  icon: const Icon(Icons.block),
                                  label: Text(l.platformBlock),
                                ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: DdSpace.s12),
                SectionCard(
                  title: l.platformUserStores,
                  child: switch (stores) {
                    AsyncData(:final value) when value.isEmpty => Text(l.platformUserStoresEmpty),
                    AsyncData(:final value) => Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final m in value)
                            ListTile(
                              key: ValueKey('platform-user-store-${m.storeId}'),
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(Icons.storefront_outlined),
                              title: Text(m.storeName.isEmpty ? l.platformStoreNoName : m.storeName),
                              subtitle: Padding(
                                padding: const EdgeInsets.only(top: DdSpace.s4),
                                child: Wrap(spacing: DdSpace.s8, runSpacing: DdSpace.s4, children: [
                                  SyncEnvBadge(m.environment),
                                  if (m.role != null)
                                    StatusChip(
                                      m.role == 'owner' ? l.platformMemberOwner : l.platformMemberAdmin,
                                      color: m.role == 'owner' ? AppColors.warning : AppColors.info,
                                    ),
                                  if (m.removed) StatusChip(l.platformMemberRemovedBadge, color: Colors.grey),
                                ]),
                              ),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () => openPlatformStore(context, m.storeId),
                            ),
                        ],
                      ),
                    AsyncError(:final error) => SyncErrorBox(
                        error,
                        action: TextButton(
                          onPressed: () => ref.invalidate(platformProfileStoresProvider(p.uid)),
                          child: Text(l.commonRetry),
                        ),
                      ),
                    _ => const Padding(padding: EdgeInsets.all(DdSpace.s16), child: Center(child: CircularProgressIndicator())),
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
