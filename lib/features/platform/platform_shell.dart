// The DREAM DEV Console shell of «Платформа DreamPOS» (_shell/shell-console,
// SHELL §4): an always-dark menu with flat groups instead of the old top
// tabs — a 248 px sidebar from 1024 px, a 64 px rail on a tablet and a
// drawer on a phone. The brand carries the environment pill (PROD / TEST /
// DEV), the footer the signed-in account and its role.
//
// Every section is the root of its own nested Navigator, so a store or an
// account opened from a list keeps the menu next to it; switching sections
// drops what was opened. Android back first closes what was opened, then
// leaves the console ([PlatformConsoleState.handleBack]).
//
// Groups (the real console's sections, named like the design): Обзор ·
// Клиенты: Магазины, Подписки, Пользователи · Деньги: Оплаты, Поступления ·
// Платформа: Администраторы (owner only), Обновления.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/env/app_env.dart';
import '../../core/platform/platform_providers.dart';
import '../../l10n/l10n.dart';
import 'platform_console.dart';
import 'platform_money.dart';
import 'platform_overview.dart';
import 'platform_registry.dart';
import 'platform_subscriptions_page.dart';
import 'platform_updates.dart';
import 'platform_users.dart';
import 'platform_widgets.dart';

// ------------------------------------------------------------- navigation

/// Sections of the console menu, in menu order.
enum PlatformSection {
  overview(null),
  stores(PlatformNavGroup.clients),
  subscriptions(PlatformNavGroup.clients),
  users(PlatformNavGroup.clients),
  payments(PlatformNavGroup.money),
  income(PlatformNavGroup.money),
  admins(PlatformNavGroup.platform),
  updates(PlatformNavGroup.platform);

  const PlatformSection(this.group);
  final PlatformNavGroup? group;

  /// Key of the menu item (`platform-tab-…`, as the old tabs).
  String get key => 'platform-tab-$name';
}

enum PlatformNavGroup { clients, money, platform }

/// Tabs of «Подписки» (what the platform owner chases).
enum PlatformSubsTab { needPayment, endingSoon, trial, pilot, pending, all }

/// Period of «Оплаты».
enum PlatformPaymentsPeriod { thisMonth, lastMonth, days90, year, all }

/// Where the console is: the section and the tab each list page shows (so
/// a tile of «Обзор» opens a list already filtered, and a list keeps its
/// tab when the owner comes back to it).
@immutable
class PlatformNav {
  const PlatformNav({
    this.section = PlatformSection.overview,
    this.storesBucket,
    this.subsTab = PlatformSubsTab.needPayment,
    this.paymentsPeriod = PlatformPaymentsPeriod.thisMonth,
  });

  final PlatformSection section;

  /// Status tab of «Магазины» (null = «Все»).
  final StoreBucket? storesBucket;
  final PlatformSubsTab subsTab;
  final PlatformPaymentsPeriod paymentsPeriod;

  PlatformNav copyWith({
    PlatformSection? section,
    StoreBucket? storesBucket,
    bool allStores = false,
    PlatformSubsTab? subsTab,
    PlatformPaymentsPeriod? paymentsPeriod,
  }) =>
      PlatformNav(
        section: section ?? this.section,
        storesBucket: allStores ? null : (storesBucket ?? this.storesBucket),
        subsTab: subsTab ?? this.subsTab,
        paymentsPeriod: paymentsPeriod ?? this.paymentsPeriod,
      );
}

class PlatformNavNotifier extends Notifier<PlatformNav> {
  @override
  PlatformNav build() => const PlatformNav();

  void open(PlatformSection section) => state = state.copyWith(section: section);

  /// «Магазины» on the tab of [bucket] (null = «Все»).
  void openStores(StoreBucket? bucket) =>
      state = state.copyWith(section: PlatformSection.stores, storesBucket: bucket, allStores: bucket == null);

  void openSubscriptions(PlatformSubsTab tab) =>
      state = state.copyWith(section: PlatformSection.subscriptions, subsTab: tab);

  void openPayments(PlatformPaymentsPeriod period) =>
      state = state.copyWith(section: PlatformSection.payments, paymentsPeriod: period);

  void setStoresBucket(StoreBucket? bucket) => state = state.copyWith(storesBucket: bucket, allStores: bucket == null);

  void setSubsTab(PlatformSubsTab tab) => state = state.copyWith(subsTab: tab);

  void setPaymentsPeriod(PlatformPaymentsPeriod p) => state = state.copyWith(paymentsPeriod: p);
}

/// Dropped with the console (a new console starts on «Обзор»).
final platformNavProvider = NotifierProvider.autoDispose<PlatformNavNotifier, PlatformNav>(PlatformNavNotifier.new);

String platformSectionLabel(AppLocalizations l, PlatformSection s) => switch (s) {
      PlatformSection.overview => l.platformTabOverview,
      PlatformSection.stores => l.platformTabStores,
      PlatformSection.subscriptions => l.platformNavSubscriptions,
      PlatformSection.users => l.platformTabUsers,
      PlatformSection.payments => l.platformNavPayments,
      PlatformSection.income => l.platformNavIncome,
      PlatformSection.admins => l.platformTabAdmins,
      PlatformSection.updates => l.platformNavUpdates,
    };

String platformGroupLabel(AppLocalizations l, PlatformNavGroup g) => switch (g) {
      PlatformNavGroup.clients => l.platformNavClients,
      PlatformNavGroup.money => l.platformNavMoney,
      PlatformNavGroup.platform => l.platformNavPlatform,
    };

DdIconData platformSectionIcon(PlatformSection s) => switch (s) {
      PlatformSection.overview => DdIcons.dashboard,
      PlatformSection.stores => DdIcons.building,
      PlatformSection.subscriptions => DdIcons.repeat,
      PlatformSection.users => DdIcons.users,
      PlatformSection.payments => DdIcons.fileText,
      PlatformSection.income => DdIcons.trendingUp,
      PlatformSection.admins => DdIcons.idCard,
      PlatformSection.updates => DdIcons.download,
    };

// ------------------------------------------------------------------ shell

class PlatformConsole extends ConsumerStatefulWidget {
  const PlatformConsole({super.key, required this.access, required this.onSignOut, required this.onLeave});
  final PlatformAccess access;
  final VoidCallback onSignOut;
  final VoidCallback onLeave;

  @override
  ConsumerState<PlatformConsole> createState() => PlatformConsoleState();
}

class PlatformConsoleState extends ConsumerState<PlatformConsole> {
  final _scaffold = GlobalKey<ScaffoldState>();
  final _navigators = <PlatformSection, GlobalKey<NavigatorState>>{};

  GlobalKey<NavigatorState> _navigator(PlatformSection s) =>
      _navigators.putIfAbsent(s, () => GlobalKey<NavigatorState>(debugLabel: 'platform-${s.name}'));

  /// Android back / Esc-free back gestures: closes the drawer, then what was
  /// opened in the section. False = nothing to close (leave the console).
  bool handleBack() {
    final scaffold = _scaffold.currentState;
    if (scaffold != null && scaffold.isDrawerOpen) {
      scaffold.closeDrawer();
      return true;
    }
    final nav = _navigators[ref.read(platformNavProvider).section]?.currentState;
    if (nav != null && nav.canPop()) {
      nav.pop();
      return true;
    }
    return false;
  }

  void _select(PlatformSection s) {
    final scaffold = _scaffold.currentState;
    if (scaffold != null && scaffold.isDrawerOpen) scaffold.closeDrawer();
    final current = ref.read(platformNavProvider).section;
    if (s == current) {
      // The section again: back to its list.
      _navigators[s]?.currentState?.popUntil((r) => r.isFirst);
      return;
    }
    // Another section starts from its list next time it is opened.
    _navigators.remove(current);
    ref.read(platformNavProvider.notifier).open(s);
  }

  Widget _page(PlatformSection s) => switch (s) {
        PlatformSection.overview => PlatformOverviewPage(access: widget.access),
        PlatformSection.stores => const PlatformRegistryPage(),
        PlatformSection.subscriptions => const PlatformSubscriptionsPage(),
        PlatformSection.users => const PlatformUsersTab(),
        PlatformSection.payments => const PlatformPaymentsPage(),
        PlatformSection.income => const PlatformIncomePage(),
        PlatformSection.admins => const PlatformAdminsPage(),
        PlatformSection.updates => const PlatformUpdatesPage(),
      };

  @override
  Widget build(BuildContext context) {
    final layout = DdLayout.of(context);
    final c = context.dd.colors;
    final owner = widget.access.isOwner;
    // The snapshot lives as long as the console (read once when it opens,
    // again on «Обновить» and after a change): a phone's drawer menu or a
    // page that does not show it (Пользователи, Обновления) never drops it,
    // so it is never read again just for the menu counters.
    ref.listen(platformSnapshotProvider, (_, _) {});
    var section = ref.watch(platformNavProvider).section;
    // A super admin has no «Администраторы».
    if (section == PlatformSection.admins && !owner) section = PlatformSection.overview;
    final email = ref.watch(platformSessionProvider).session?.email ?? '';
    final sections = [for (final s in PlatformSection.values) if (s != PlatformSection.admins || owner) s];

    final l = context.l10n;
    final content = Navigator(
      key: _navigator(section),
      onGenerateRoute: (settings) => MaterialPageRoute<void>(
        settings: settings,
        builder: (context) => Scaffold(
          key: ValueKey('platform-page-${section.name}'),
          backgroundColor: c.canvas,
          appBar: platformAppBar(
            context,
            crumb: platformSectionLabel(context.l10n, section),
            actions: [
              Consumer(
                builder: (context, ref, _) => IconButton(
                  key: const ValueKey('platform-refresh'),
                  tooltip: context.l10n.platformRefresh,
                  icon: const DdIcon(DdIcons.refresh),
                  onPressed: () => refreshPlatform(ref),
                ),
              ),
            ],
          ),
          body: _page(section),
        ),
      ),
    );

    final menuVisible = !layout.isPhone;
    final menu = PlatformMenu(
      sections: sections,
      selected: section,
      email: email,
      isOwner: owner,
      onSelect: _select,
      onSignOut: widget.onSignOut,
      onLeave: widget.onLeave,
    );

    return PlatformShellScope(
      group: section.group == null ? null : platformGroupLabel(l, section.group!),
      section: platformSectionLabel(l, section),
      email: email,
      isOwner: owner,
      onSignOut: widget.onSignOut,
      onLeave: widget.onLeave,
      openMenu: () => _scaffold.currentState?.openDrawer(),
      menuVisible: menuVisible,
      child: Scaffold(
        key: _scaffold,
        backgroundColor: c.canvas,
        drawer: layout.atLeast(DdLayout.desktop)
            ? null
            : PlatformMenuDrawer(child: menu.copyWith(drawer: true)),
        body: Row(
          key: const ValueKey('platform-console'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (layout.atLeast(DdLayout.desktop))
              menu
            else if (layout.isTablet)
              PlatformRail(sections: sections, selected: section, onSelect: _select),
            Expanded(child: content),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------- menu

/// The always-dark look of the menu (SHELL §4: `data-theme="dark"` on the
/// sidebar itself, in both app themes).
class PlatformDarkMenu extends StatelessWidget {
  const PlatformDarkMenu({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Theme(
        data: ddTheme(brightness: Brightness.dark),
        child: Builder(
          builder: (context) => Material(
            color: context.dd.colors.surface2,
            child: DefaultTextStyle.merge(style: TextStyle(color: context.dd.colors.textPrimary), child: child),
          ),
        ),
      );
}

/// `nav.dd-sidebar` of the console: brand with the environment pill, the
/// groups, the account in the footer. [drawer]: the phone / tablet drawer
/// (touch-size items).
class PlatformMenu extends ConsumerWidget {
  const PlatformMenu({
    super.key,
    required this.sections,
    required this.selected,
    required this.email,
    required this.isOwner,
    required this.onSelect,
    required this.onSignOut,
    required this.onLeave,
    this.drawer = false,
  });

  final List<PlatformSection> sections;
  final PlatformSection selected;
  final String email;
  final bool isOwner;
  final ValueChanged<PlatformSection> onSelect;
  final VoidCallback onSignOut;
  final VoidCallback onLeave;
  final bool drawer;

  PlatformMenu copyWith({bool? drawer}) => PlatformMenu(
        sections: sections,
        selected: selected,
        email: email,
        isOwner: isOwner,
        onSelect: onSelect,
        onSignOut: onSignOut,
        onLeave: onLeave,
        drawer: drawer ?? this.drawer,
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final counts = platformMenuCounts(ref);
    final items = <Widget>[];
    PlatformNavGroup? group;
    var first = true;
    for (final s in sections) {
      if (s.group != null && s.group != group) {
        items.add(PlatformMenuLabel(platformGroupLabel(l, s.group!), first: first));
      }
      group = s.group;
      first = false;
      items.add(PlatformMenuItem(
        key: ValueKey(s.key),
        icon: platformSectionIcon(s),
        label: platformSectionLabel(l, s),
        active: s == selected,
        touch: drawer,
        count: counts[s],
        countLabel: switch (s) {
          PlatformSection.stores => l.platformMenuCountPending(counts[s] ?? 0),
          PlatformSection.subscriptions => l.platformMenuCountNeedPayment(counts[s] ?? 0),
          _ => null,
        },
        onTap: () => onSelect(s),
      ));
    }
    return PlatformDarkMenu(
      child: Builder(builder: (context) {
        final c = context.dd.colors;
        final ty = context.dd.type;
        return Container(
          key: ValueKey(drawer ? 'platform-menu-drawer' : 'platform-sidebar'),
          width: drawer ? null : DdSizesTokens.sidebarWidth,
          decoration: BoxDecoration(
            color: c.surface2,
            border: drawer ? null : Border(right: BorderSide(color: c.borderDefault)),
          ),
          padding: const EdgeInsets.all(DdSpace.s12),
          child: SafeArea(
            right: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // dd-sidebar__brand: «DREAM DEV / Console» and the environment.
                Container(
                  constraints: const BoxConstraints(minHeight: DdSizesTokens.rowHeader),
                  padding: const EdgeInsets.symmetric(horizontal: DdSpace.s8),
                  margin: const EdgeInsets.only(bottom: DdSpace.s8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('DREAM DEV',
                                maxLines: 1,
                                style: ty.heading2.copyWith(color: c.textPrimary, letterSpacing: -0.18)),
                            Text('Console',
                                maxLines: 1,
                                style: ty.caption.copyWith(color: c.textTertiary, fontWeight: FontWeight.w500)),
                          ],
                        ),
                      ),
                      const PlatformEnvPill(),
                      if (drawer) ...[
                        const SizedBox(width: DdSpace.s4),
                        IconButton(
                          key: const ValueKey('platform-menu-close'),
                          tooltip: l.platformMenuClose,
                          icon: DdIcon(DdIcons.x, color: c.textSecondary),
                          onPressed: () => Navigator.of(context).maybePop(),
                        ),
                      ],
                    ],
                  ),
                ),
                Expanded(child: ListView(padding: EdgeInsets.zero, children: items)),
                PlatformMenuFooter(
                  email: email,
                  isOwner: isOwner,
                  touch: drawer,
                  onSignOut: onSignOut,
                  onLeave: onLeave,
                ),
              ],
            ),
          ),
        );
      }),
    );
  }
}

/// Counter badges of the menu: stores waiting for confirmation, stores
/// waiting for money (from the last snapshot; none while it is unknown).
Map<PlatformSection, int> platformMenuCounts(WidgetRef ref) {
  final snap = ref.watch(platformSnapshotProvider).value;
  if (snap == null) return const {};
  final now = DateTime.now();
  final counts = snap.countsAt(now);
  return {
    if ((counts[StoreBucket.pending] ?? 0) > 0) PlatformSection.stores: counts[StoreBucket.pending]!,
    if (snap.needingPayment(now).isNotEmpty) PlatformSection.subscriptions: snap.needingPayment(now).length,
  };
}

/// `dd-sidebar__label`: group caption.
class PlatformMenuLabel extends StatelessWidget {
  const PlatformMenuLabel(this.text, {super.key, required this.first});
  final String text;
  final bool first;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    return Padding(
      padding: EdgeInsets.fromLTRB(DdSpace.s8, first ? DdSpace.s12 : DdSpace.s16, DdSpace.s8, DdSpace.s6),
      child: Text(text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: context.dd.type.caption.copyWith(color: c.textTertiary, fontWeight: FontWeight.w600)),
    );
  }
}

/// `dd-nav-item`: 36 px (44 on touch); active = primary-subtle fill; an
/// optional counter (`dd-nav-item__count`).
class PlatformMenuItem extends StatelessWidget {
  const PlatformMenuItem({
    super.key,
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
    this.touch = false,
    this.count,
    this.countLabel,
  });
  final DdIconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;
  final bool touch;
  final int? count;

  /// What the counter means, for screen readers.
  final String? countLabel;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    final ty = context.dd.type;
    final fg = active ? c.primaryText : c.textSecondary;
    final n = count;
    return Padding(
      padding: const EdgeInsets.only(bottom: DdSpace.s2),
      child: Semantics(
        selected: active,
        button: true,
        label: n == null || countLabel == null ? null : '$label, $countLabel',
        excludeSemantics: n != null && countLabel != null,
        child: Material(
          color: active ? c.primarySubtle : Colors.transparent,
          borderRadius: DdRadius.borderMd,
          child: InkWell(
            borderRadius: DdRadius.borderMd,
            hoverColor: active ? Colors.transparent : c.surface3,
            onTap: onTap,
            child: SizedBox(
              height: touch ? DdSizesTokens.touchMin : DdSizesTokens.controlMd,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: DdSpace.s8),
                child: Row(
                  children: [
                    DdIcon(icon, size: DdSizesTokens.iconMd, color: fg),
                    const SizedBox(width: DdSpace.s12),
                    Expanded(
                      child: Text(label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: (active ? ty.bodyStrong : ty.body).copyWith(color: active ? c.primaryText : c.textSecondary)),
                    ),
                    if (n != null)
                      Text('$n',
                          style: ty.caption.copyWith(
                            color: active ? c.primaryText : c.textTertiary,
                            fontWeight: FontWeight.w600,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          )),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The account in the menu footer: initials, e-mail, role, «Выйти из
/// консоли» and «Выйти» (from the account).
class PlatformMenuFooter extends StatelessWidget {
  const PlatformMenuFooter({
    super.key,
    required this.email,
    required this.isOwner,
    required this.onSignOut,
    required this.onLeave,
    this.touch = false,
  });
  final String email;
  final bool isOwner;
  final VoidCallback onSignOut;
  final VoidCallback onLeave;
  final bool touch;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.dd.colors;
    final ty = context.dd.type;
    return Container(
      margin: const EdgeInsets.only(top: DdSpace.s8),
      padding: const EdgeInsets.only(top: DdSpace.s8),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: c.borderSubtle))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PlatformMenuItem(
            key: const ValueKey('platform-leave'),
            icon: DdIcons.arrowLeft,
            label: l.platformLeave,
            active: false,
            touch: touch,
            onTap: onLeave,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(DdSpace.s8, DdSpace.s6, DdSpace.s8, DdSpace.s4),
            child: Row(
              children: [
                PlatformAvatar(label: platformInitials(email)),
                const SizedBox(width: DdSpace.s8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(email,
                          key: const ValueKey('platform-menu-account'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ty.bodySm.copyWith(color: c.textPrimary, fontWeight: FontWeight.w500)),
                      Text(isOwner ? l.platformRoleOwner : l.platformRoleSuperAdmin,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ty.caption.copyWith(color: c.textTertiary)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The phone / tablet drawer holding the menu (`sh-drawer-left`).
class PlatformMenuDrawer extends StatelessWidget {
  const PlatformMenuDrawer({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    return Drawer(
      width: (w - DdSpace.s48).clamp(0.0, 320.0),
      shape: const RoundedRectangleBorder(),
      child: child,
    );
  }
}

/// `dd-sidebar--rail` of the console: 64 px, dark, icons with the label as
/// tooltip, «Развернуть меню» opens the drawer with the labels.
class PlatformRail extends ConsumerWidget {
  const PlatformRail({super.key, required this.sections, required this.selected, required this.onSelect});
  final List<PlatformSection> sections;
  final PlatformSection selected;
  final ValueChanged<PlatformSection> onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final counts = platformMenuCounts(ref);
    final scope = PlatformShellScope.maybeOf(context);
    return PlatformDarkMenu(
      child: Builder(builder: (context) {
        final c = context.dd.colors;
        final list = <Widget>[];
        PlatformNavGroup? group;
        for (final s in sections) {
          if (s.group != group && list.isNotEmpty) {
            list.add(Padding(
              padding: const EdgeInsets.symmetric(vertical: DdSpace.s6, horizontal: DdSpace.s12),
              child: Divider(height: 1, thickness: 1, color: c.borderSubtle),
            ));
          }
          group = s.group;
          final active = s == selected;
          final n = counts[s];
          list.add(Padding(
            padding: const EdgeInsets.only(bottom: DdSpace.s2),
            child: Center(
              child: Tooltip(
                message: n == null ? platformSectionLabel(l, s) : '${platformSectionLabel(l, s)} · $n',
                child: Material(
                  color: active ? c.primarySubtle : Colors.transparent,
                  borderRadius: DdRadius.borderMd,
                  child: InkWell(
                    key: ValueKey(s.key),
                    borderRadius: DdRadius.borderMd,
                    onTap: () => onSelect(s),
                    child: SizedBox.square(
                      dimension: DdSizesTokens.touchMin,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          DdIcon(platformSectionIcon(s),
                              size: DdSizesTokens.iconMd, color: active ? c.primaryText : c.textSecondary),
                          if (n != null)
                            PositionedDirectional(
                              top: DdSpace.s6,
                              end: DdSpace.s6,
                              child: Container(
                                width: DdSpace.s8,
                                height: DdSpace.s8,
                                decoration: BoxDecoration(color: c.primary, shape: BoxShape.circle),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ));
        }
        return Container(
          key: const ValueKey('platform-rail'),
          width: DdSizesTokens.railWidth,
          decoration: BoxDecoration(color: c.surface2, border: Border(right: BorderSide(color: c.borderDefault))),
          padding: const EdgeInsets.symmetric(vertical: DdSpace.s12),
          child: SafeArea(
            right: false,
            child: Column(
              children: [
                Tooltip(
                  message: 'DREAM DEV Console',
                  child: Text('DD', style: context.dd.type.heading3.copyWith(color: c.textPrimary)),
                ),
                const SizedBox(height: DdSpace.s8),
                IconButton(
                  key: const ValueKey('platform-rail-expand'),
                  tooltip: l.platformMenuOpen,
                  icon: DdIcon(DdIcons.panelLeftOpen, color: c.textSecondary),
                  onPressed: scope?.openMenu,
                ),
                const SizedBox(height: DdSpace.s8),
                Expanded(child: ListView(padding: EdgeInsets.zero, children: list)),
                const PlatformEnvPill(compact: true),
              ],
            ),
          ),
        );
      }),
    );
  }
}

/// The environment pill (PROD red, TEST amber, DEV neutral) of this build;
/// the tooltip names the Firebase project of the signed-in console.
class PlatformEnvPill extends ConsumerWidget {
  const PlatformEnvPill({super.key, this.compact = false, this.large = false});
  final bool compact;
  final bool large;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final env = ref.watch(appEnvProvider).environment;
    final project = ref.watch(platformSessionProvider).api?.endpoint.projectId ?? ref.watch(appEnvProvider).firebaseProjectId;
    final (label, tone, hint) = switch (env) {
      AppEnvironment.prod => ('PROD', DdTone.danger, l.platformEnvProdHint),
      AppEnvironment.test => ('TEST', DdTone.warning, l.platformEnvTestHint),
      AppEnvironment.dev => ('DEV', DdTone.neutral, l.platformEnvDevHint),
    };
    final tip = project.isEmpty ? hint : '$hint\nFirebase: $project';
    final c = context.dd.colors;
    final tc = tone.colors(c);
    final style = (large ? context.dd.type.bodyStrong : context.dd.type.caption)
        .copyWith(color: tc.text, fontWeight: FontWeight.w600, letterSpacing: 0.4);
    return Tooltip(
      message: tip,
      child: Semantics(
        label: '$label. $hint',
        excludeSemantics: true,
        child: Container(
          key: const ValueKey('platform-env-pill'),
          padding: EdgeInsets.symmetric(horizontal: compact ? DdSpace.s4 : DdSpace.s8, vertical: DdSpace.s2),
          decoration: BoxDecoration(
            color: tc.subtle,
            border: Border.all(color: tc.border),
            borderRadius: DdRadius.borderFull,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!compact) ...[
                Container(
                  width: DdSpace.s6,
                  height: DdSpace.s6,
                  decoration: BoxDecoration(color: tc.text, shape: BoxShape.circle),
                ),
                const SizedBox(width: DdSpace.s6),
              ],
              Text(label, style: style),
            ],
          ),
        ),
      ),
    );
  }
}
