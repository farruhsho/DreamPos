// Back-office shell (SA §2.6 app/shells/backoffice_shell.dart): sidebar,
// drawer, rail, top bar with the search trigger, and the command palette
// (SYS-04). A part of lib/app/shell.dart, which holds the shared parts
// (AppShell, SessionScope, phone bar, pills, bell, profile, sync).
part of '../shell.dart';

// ---------------------------------------------------------------------------
// Navigation: sidebar, drawer, rail
// ---------------------------------------------------------------------------

/// `nav.dd-sidebar`: brand, store, sections with captions, footer with sync
/// and the PIN session. [touch] = 44 px items (drawer on phones).
class _Sidebar extends ConsumerWidget {
  const _Sidebar({
    required this.items,
    required this.selected,
    required this.onLock,
    this.drawer = false,
  });
  final List<RouteMeta> items;
  final int selected;
  final VoidCallback onLock;
  final bool drawer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.dd.colors;
    final ty = context.dd.type;
    final l = context.l10n;
    final store = ref.watch(settingProvider('store_name')) ?? 'DreamPOS';
    final sub = ref.watch(subscriptionProvider);

    void open(String path) {
      if (drawer) Navigator.pop(context);
      context.go(path);
    }

    final list = <Widget>[];
    int? lastGroup;
    for (var i = 0; i < items.length; i++) {
      final n = items[i];
      if (n.group != lastGroup) {
        list.add(_SectionLabel(navGroupLabel(l, n.group), first: lastGroup == null));
      }
      lastGroup = n.group;
      list.add(
        _NavTile(
          icon: n.icon,
          label: n.labelOf(l),
          active: i == selected,
          touch: drawer,
          kbd: n.id == 'pos' ? 'F1' : null,
          // R3: a feature outside the tariff stays findable, with a lock.
          trailing: n.feature != null && !sub.feature(n.feature!)
              ? DdIcon(DdIcons.lock,
                  key: ValueKey('nav-locked-${n.id}'), size: DdSizesTokens.iconSm, color: c.textTertiary)
              : null,
          onTap: () => open(n.path),
        ),
      );
    }

    return Container(
      width: drawer ? null : DdSizesTokens.sidebarWidth,
      decoration: BoxDecoration(
        color: drawer ? c.surfaceOverlay : c.surface2,
        border: drawer ? null : Border(right: BorderSide(color: c.borderDefault)),
      ),
      padding: const EdgeInsets.fromLTRB(DdSpace.s12, DdSpace.s12, DdSpace.s12, DdSpace.s12),
      child: SafeArea(
        right: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // dd-sidebar__brand: the product mark and the wordmark.
            Container(
              constraints: const BoxConstraints(minHeight: DdSizesTokens.rowHeader),
              padding: const EdgeInsets.symmetric(horizontal: DdSpace.s8),
              margin: const EdgeInsets.only(bottom: DdSpace.s8),
              child: Row(
                children: [
                  const DdBrandMark(key: ValueKey('sidebar-brand-mark'), size: DdSizesTokens.avatarMd),
                  const SizedBox(width: DdSpace.s12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'DreamPOS',
                          maxLines: 1,
                          style: ty.heading2.copyWith(color: c.textPrimary, letterSpacing: -0.18),
                        ),
                        Text(
                          'by Dream Dev',
                          maxLines: 1,
                          style: ty.caption.copyWith(color: c.textTertiary, fontWeight: FontWeight.w500),
                        ),
                      ],
                    ),
                  ),
                  if (drawer)
                    _ShellIconButton(
                      icon: DdIcons.x,
                      tooltip: l.appCloseMenu,
                      box: DdSizesTokens.touchMin,
                      onPressed: () => Navigator.pop(context),
                    ),
                ],
              ),
            ),
            _StoreBlock(name: store),
            const SizedBox(height: DdSpace.s4),
            Expanded(
              child: ListView(
                padding: EdgeInsets.zero,
                children: list,
              ),
            ),
            _SidebarFooter(onLock: onLock, touch: drawer),
          ],
        ),
      ),
    );
  }
}

/// `dd-sidebar__label`: section caption (12/16 600, tertiary).
class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text, {required this.first});
  final String text;
  final bool first;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    return Padding(
      padding: EdgeInsets.fromLTRB(DdSpace.s8, first ? DdSpace.s12 : DdSpace.s16, DdSpace.s8, DdSpace.s6),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: context.dd.type.caption.copyWith(color: c.textTertiary, fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// `dd-nav-item`: 36 px row (44 on touch), icon 20 + label; active =
/// primary-subtle fill and primary-text.
class _NavTile extends StatelessWidget {
  const _NavTile({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
    this.touch = false,
    this.kbd,
    this.trailing,
    this.iconColor,
    this.height,
  });
  final DdIconData icon;
  final String label;
  final bool active;
  final VoidCallback? onTap;
  final bool touch;
  final String? kbd;
  final Widget? trailing;
  final Color? iconColor;
  final double? height;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    final ty = context.dd.type;
    final fg = active ? c.primaryText : c.textSecondary;
    return Padding(
      padding: const EdgeInsets.only(bottom: DdSpace.s2),
      child: Semantics(
        selected: active,
        child: Material(
          color: active ? c.primarySubtle : Colors.transparent,
          borderRadius: DdRadius.borderMd,
          child: InkWell(
            borderRadius: DdRadius.borderMd,
            hoverColor: active ? Colors.transparent : c.surface3,
            onTap: onTap,
            child: SizedBox(
              height: height ?? (touch ? DdSizesTokens.touchMin : DdSizesTokens.controlMd),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: DdSpace.s8),
                child: Row(
                  children: [
                    DdIcon(icon, size: DdSizesTokens.iconMd, color: iconColor ?? fg),
                    const SizedBox(width: DdSpace.s8),
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: (active ? ty.bodyStrong : ty.body).copyWith(color: fg),
                      ),
                    ),
                    if (kbd != null) _Kbd(kbd!),
                    ?trailing,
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

/// `dd-kbd`: key cap hint (mono 12, border-default, radius xs).
class _Kbd extends StatelessWidget {
  const _Kbd(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: DdSpace.s4),
      decoration: BoxDecoration(
        border: Border.all(color: c.borderDefault),
        borderRadius: DdRadius.borderXs,
      ),
      child: Text(text, style: context.dd.type.monoSm.copyWith(color: c.textTertiary)),
    );
  }
}

/// The store this register works for (`sh-org` look, not a switcher: there
/// is one organization per database).
class _StoreBlock extends StatelessWidget {
  const _StoreBlock({required this.name});
  final String name;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    final ty = context.dd.type;
    return Container(
      constraints: const BoxConstraints(minHeight: DdSizesTokens.touchMin),
      padding: const EdgeInsets.fromLTRB(DdSpace.s6, DdSpace.s4, DdSpace.s8, DdSpace.s4),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: DdRadius.borderMd,
        border: Border.all(color: c.borderDefault),
        boxShadow: context.dd.shadows.xs,
      ),
      child: Row(
        children: [
          _Avatar(_initials(name), size: DdSizesTokens.avatarSm, square: true),
          const SizedBox(width: DdSpace.s8),
          Expanded(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ty.bodyStrong.copyWith(color: c.textPrimary),
            ),
          ),
        ],
      ),
    );
  }
}

/// `dd-sidebar__footer`: sync row (passive twin of the top bar chip, no key)
/// and the PIN session with «Заблокировать».
class _SidebarFooter extends ConsumerWidget {
  const _SidebarFooter({required this.onLock, required this.touch});
  final VoidCallback onLock;
  final bool touch;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.dd.colors;
    final ty = context.dd.type;
    final l = context.l10n;
    final session = ref.watch(sessionProvider)!;
    final s = ref.watch(syncStatusProvider);
    final state = _syncState(s);
    final last = s.lastSyncAt;
    return Container(
      margin: const EdgeInsets.only(top: DdSpace.s8),
      padding: const EdgeInsets.only(top: DdSpace.s8),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: c.borderSubtle))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (s.configured)
            Tooltip(
              message: l.syncIndicatorTooltip(s.phase.labelIn(l), '${s.pending}'),
              child: _NavTile(
                icon: _syncIcon(state),
                iconColor: state.spec.tone.colors(c).text,
                label: l.settingsSecSync,
                active: false,
                height: touch ? DdSizesTokens.touchMin : DdSizesTokens.controlSm,
                onTap: s.phase == SyncPhase.syncing ? null : () => _syncNow(context, ref),
                trailing: Text(
                  s.pending > 0 ? '${s.pending}' : (last == null ? '' : formatTime(last)),
                  style: ty.caption.copyWith(
                    color: c.textTertiary,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(DdSpace.s8, DdSpace.s4, DdSpace.s4, 0),
            child: Row(
              children: [
                _Avatar(_initials(session.user.name), size: DdSizesTokens.avatarMd),
                const SizedBox(width: DdSpace.s8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        session.user.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ty.bodySm.copyWith(color: c.textPrimary, fontWeight: FontWeight.w500),
                      ),
                      Text(
                        session.role.labelIn(l),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ty.caption.copyWith(color: c.textTertiary),
                      ),
                    ],
                  ),
                ),
                _ShellIconButton(
                  icon: DdIcons.lock,
                  tooltip: l.appLockSwitch,
                  box: touch ? DdSizesTokens.touchMin : DdSizesTokens.controlSm,
                  onPressed: onLock,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Phone drawer (`sh-drawer-left`): the sidebar at touch size. On the rail it
/// is «Развернуть меню», the same menu with labels.
class _ShellDrawer extends StatelessWidget {
  const _ShellDrawer({required this.items, required this.selected, required this.onLock});
  final List<RouteMeta> items;
  final int selected;
  final VoidCallback onLock;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    final w = MediaQuery.sizeOf(context).width;
    return Drawer(
      width: (w - DdSpace.s48).clamp(0.0, 360.0),
      backgroundColor: c.surfaceOverlay,
      shape: Border(right: BorderSide(color: c.borderDefault)),
      child: _Sidebar(items: items, selected: selected, onLock: onLock, drawer: true),
    );
  }
}

/// `dd-sidebar--rail`: 64 px, 44×44 icon items with the label as tooltip.
class _Rail extends StatelessWidget {
  const _Rail({required this.items, required this.selected, required this.onLock});
  final List<RouteMeta> items;
  final int selected;
  final VoidCallback onLock;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    final l = context.l10n;
    final list = <Widget>[];
    int? lastGroup;
    for (var i = 0; i < items.length; i++) {
      final n = items[i];
      if (lastGroup != null && n.group != lastGroup) {
        list.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: DdSpace.s6, horizontal: DdSpace.s12),
            child: Divider(height: 1, thickness: 1, color: c.borderSubtle),
          ),
        );
      }
      lastGroup = n.group;
      list.add(
        Padding(
          padding: const EdgeInsets.only(bottom: DdSpace.s2),
          child: Center(
            child: _ShellIconButton(
              icon: n.icon,
              tooltip: n.labelOf(l),
              box: DdSizesTokens.touchMin,
              selected: i == selected,
              onPressed: () => context.go(n.path),
            ),
          ),
        ),
      );
    }
    return Container(
      width: DdSizesTokens.railWidth,
      decoration: BoxDecoration(
        color: c.surface2,
        border: Border(right: BorderSide(color: c.borderDefault)),
      ),
      padding: const EdgeInsets.symmetric(vertical: DdSpace.s12),
      child: SafeArea(
        right: false,
        child: Column(
          children: [
            const DdBrandMark(key: ValueKey('rail-brand-mark'), size: DdSizesTokens.avatarMd, semanticLabel: 'DreamPOS'),
            const SizedBox(height: DdSpace.s12),
            Builder(
              builder: (context) => _ShellIconButton(
                icon: DdIcons.panelLeftOpen,
                tooltip: l.appExpandMenu,
                box: DdSizesTokens.touchMin,
                onPressed: () => Scaffold.of(context).openDrawer(),
              ),
            ),
            const SizedBox(height: DdSpace.s8),
            Expanded(child: ListView(padding: EdgeInsets.zero, children: list)),
            Container(
              margin: const EdgeInsets.only(top: DdSpace.s8),
              padding: const EdgeInsets.only(top: DdSpace.s8),
              decoration: BoxDecoration(border: Border(top: BorderSide(color: c.borderSubtle))),
              child: _ShellIconButton(
                icon: DdIcons.lock,
                tooltip: l.appLockSwitch,
                box: DdSizesTokens.touchMin,
                onPressed: onLock,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Top bars
// ---------------------------------------------------------------------------

/// `dd-topbar` (back office): page title · shift · · · sync, clock |
/// notifications, profile. [touch] = 44 px targets (tablet).
class _TopBar extends ConsumerWidget {
  const _TopBar({required this.title, required this.onLock, required this.onSearch, required this.touch});
  final String title;
  final VoidCallback onLock;

  /// «Поиск и команды» (SYS-04).
  final VoidCallback onSearch;
  final bool touch;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.dd.colors;
    final ty = context.dd.type;
    final wide = MediaQuery.sizeOf(context).width >= DdBreakpoints.wide;
    return _BarFrame(
      height: DdSizesTokens.topbarHeight,
      padding: EdgeInsets.symmetric(horizontal: wide ? DdSpace.s24 : DdSpace.s16),
      children: [
        // Title and shift take what the right cluster leaves; the pill is
        // capped to the free width and ellipsized (long uz/ky labels).
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) {
              final titleMax = box.maxWidth * 0.45;
              return Row(
                children: [
                  if (title.isNotEmpty) ...[
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: titleMax),
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ty.bodyStrong.copyWith(color: c.textPrimary),
                      ),
                    ),
                    const SizedBox(width: DdSpace.s12),
                  ],
                  Flexible(child: _ShiftPill(maxWidth: box.maxWidth - (title.isEmpty ? 0 : titleMax + DdSpace.s12))),
                ],
              );
            },
          ),
        ),
        const SizedBox(width: DdSpace.s8),
        _SearchTrigger(onTap: onSearch, touch: touch),
        const SizedBox(width: DdSpace.s8),
        _SyncIndicator(chip: !touch),
        const SizedBox(width: DdSpace.s4),
        const ClockButton(compact: true),
        const _VSep(),
        _BellButton(box: touch ? DdSizesTokens.touchMin : DdSizesTokens.controlMd),
        const SizedBox(width: DdSpace.s4),
        _ProfileMenu(onLock: onLock),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Command palette (SYS-04) and its top bar trigger
// ---------------------------------------------------------------------------

/// Opens the command palette (SYS-04) with what this session may open and
/// do: the destinations of the menu plus notifications, and the actions
/// that exist in the app (open the till, new product / customer / promotion
/// through the screens' own handlers, keyboard help, lock).
Future<void> _openPalette(
  BuildContext context,
  WidgetRef ref, {
  required VoidCallback onLock,
  required VoidCallback onKeys,
}) async {
  final session = ref.read(sessionProvider);
  if (session == null) return;
  final l = context.l10n;
  final router = GoRouter.of(context);
  final commands = ref.read(pendingCommandProvider.notifier);
  bool may(String route) => routeAllowed(session, route);

  // [hotkey]: the screen's own shortcut for the same action (Ctrl+N on the
  // products and customers screens), shown as a hint like on SYS-04.
  PaletteEntry command(String id, DdIconData icon, String label, ShellCommand c, String route, {String? hotkey}) =>
      PaletteEntry(
        id: id,
        group: PaletteGroup.actions,
        icon: icon,
        label: label,
        hotkey: hotkey,
        run: () {
          commands.post(c);
          router.go(route);
        },
      );

  final entries = <PaletteEntry>[
    for (final m in routeMetas)
      if ((m.showInNav || m.id == 'notifications') && m.id != 'pos' && m.allows(session))
        PaletteEntry(
          id: 'nav-${m.id}',
          group: PaletteGroup.sections,
          icon: m.icon,
          label: m.labelOf(l),
          hotkey: m.id == 'sales' ? 'F2' : null,
          run: () => router.go(m.path),
        ),
    if (may(AppRoutes.pos))
      PaletteEntry(
        id: 'open-pos',
        group: PaletteGroup.actions,
        icon: DdIcons.cart,
        label: l.appOpenPos,
        hotkey: 'F1',
        run: () => router.go(AppRoutes.pos),
      ),
    if (session.can(Perm.editProducts) && may(AppRoutes.catalogProducts))
      command('new-product', DdIcons.packagePlus, l.prodNewProduct, ShellCommand.newProduct, AppRoutes.catalogProducts,
          hotkey: kIsWeb ? 'Alt N' : 'Ctrl N'),
    if (session.can(Perm.editCustomers) && may(AppRoutes.customers))
      command('new-customer', DdIcons.userPlus, l.custNew, ShellCommand.newCustomer, AppRoutes.customers,
          hotkey: kIsWeb ? 'Alt N' : 'Ctrl N'),
    if (session.can(Perm.managePromotions) && may(AppRoutes.promotions))
      command('new-promotion', DdIcons.megaphone, l.mktNewPromo, ShellCommand.newPromotion, AppRoutes.promotions),
    PaletteEntry(
      id: 'keys',
      group: PaletteGroup.actions,
      icon: DdIcons.keyboard,
      label: l.appKeyHelp,
      hotkey: 'Ctrl /',
      run: onKeys,
    ),
    PaletteEntry(
      id: 'lock',
      group: PaletteGroup.actions,
      icon: DdIcons.lock,
      label: l.appLockSwitch,
      hotkey: 'Ctrl L',
      run: onLock,
    ),
  ];
  await showCommandPalette(context, ref, entries: entries);
}

/// `dd-search-trigger` «Поиск и команды» in the top bar (SHELL §1.4): opens
/// the palette; the Ctrl K caps on desktop only (SHELL §1.3).
class _SearchTrigger extends StatefulWidget {
  const _SearchTrigger({required this.onTap, required this.touch});
  final VoidCallback onTap;
  final bool touch;

  @override
  State<_SearchTrigger> createState() => _SearchTriggerState();
}

class _SearchTriggerState extends State<_SearchTrigger> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    final l = context.l10n;
    return Tooltip(
      message: widget.touch ? l.appPaletteTitle : '${l.appPaletteTitle} (Ctrl+K)',
      child: Material(
        key: const Key('shell-search'),
        color: c.surface2,
        shape: RoundedRectangleBorder(
          borderRadius: DdRadius.borderMd,
          side: BorderSide(color: _hover ? c.borderStrong : c.borderDefault),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: widget.onTap,
          onHover: (v) => setState(() => _hover = v),
          hoverColor: Colors.transparent,
          child: Container(
            width: widget.touch ? _kSearchTouchWidth : _kSearchWidth,
            height: widget.touch ? DdSizesTokens.touchMin : DdSizesTokens.controlMd,
            padding: const EdgeInsets.fromLTRB(DdSpace.s12, 0, DdSpace.s6, 0),
            child: Row(
              children: [
                DdIcon(DdIcons.search, size: DdSizesTokens.iconSm, color: c.textTertiary),
                const SizedBox(width: DdSpace.s8),
                Expanded(
                  child: Text(
                    l.appPaletteTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.dd.type.body.copyWith(color: c.textTertiary),
                  ),
                ),
                if (!widget.touch) ...[
                  const SizedBox(width: DdSpace.s8),
                  const ShellKeys(['Ctrl', 'K']),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Width of the top bar search trigger: desktop (with the Ctrl K caps) and
/// tablet. Fixed, so the page title and the shift pill keep the rest.
const double _kSearchWidth = 280;
const double _kSearchTouchWidth = 200;
