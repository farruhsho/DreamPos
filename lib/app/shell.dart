import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/db/database.dart' show Shift;
import '../core/design/design.dart';
import '../core/doc_number.dart';
import '../core/permissions.dart';
import '../core/providers.dart';
import '../modules/m22_data/data/sync_service.dart';
import '../core/widgets/widgets.dart' show formatDate, formatTime, showError;
import '../modules/m18_notify/application/notification_engine.dart';
import '../features/pos/pos_actions.dart' show PosActions;
import '../features/pos/widgets/pos_menu.dart';
import '../features/pos/widgets/pos_ui.dart' show PosIconButton, posIsDesktop;
import '../features/staff/time_tab.dart' show ClockButton;
import '../l10n/l10n.dart';
import '../l10n/status_labels.dart' show syncStateLabel;
import 'background_jobs.dart';
import 'command_palette.dart';
import 'commands.dart';
import 'key_help.dart';
import 'nav.dart';
import 'routes.dart';
import 'shell_kbd.dart';

/// The till content (inside the POS density theme): the till menu and the
/// dialogs its actions open are shown from here.
final GlobalKey _posContentKey = GlobalKey(debugLabel: 'pos-content');

/// Session scope of the signed-in routes (outer ShellRoute around the till
/// and the back office): the background engines live as long as someone is
/// logged in, across switches between the two shells (SA RP‑10).
class SessionScope extends ConsumerWidget {
  const SessionScope({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(sessionProvider) != null) {
      ref.watch(notificationEngineProvider);
      ref.watch(backgroundJobsProvider);
    }
    return child;
  }
}

/// App chrome (SHELL §1–§3, SCR-SYS-01/02). [AppShell.backOffice]: sidebar
/// 248 (desktop ≥ 1024), icon rail 64 (tablet 600–1023), burger + drawer
/// (phone); top bar with page title, shift, sync, notifications and
/// profile. [AppShell.pos] is the till shell (shell-pos, ПР‑203), its own
/// ShellRoute outside the back office: no sidebar or rail, its own till bar
/// with the «Меню» button (Ctrl+K, POS-37) and the POS density (ПР-UI-14).
/// Both bind F1 касса, F2 чеки, Ctrl+L блокировка, Ctrl+/ справка по
/// клавишам (SYS-13); Ctrl+K is the till menu on the till and the command
/// palette (SYS-04) in the back office.
class AppShell extends ConsumerWidget {
  const AppShell.pos({super.key, required this.location, required this.child}) : mode = AppMode.pos;
  const AppShell.backOffice({super.key, required this.location, required this.child})
      : mode = AppMode.backOffice;
  final AppMode mode;
  final String location;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    if (session == null) return const SizedBox.shrink();
    final items = navItems.where((n) => n.allows(session)).toList();
    final meta = metaFor(location);
    final idx = meta == null ? -1 : items.indexWhere((n) => n.id == meta.id);
    final width = MediaQuery.sizeOf(context).width;
    final phone = width < DdBreakpoints.tablet;
    final desktop = width >= DdBreakpoints.desktop;
    final pos = mode == AppMode.pos;
    final l = context.l10n;
    final title = meta == null || !meta.allows(session) ? '' : meta.labelOf(l);

    void lock() => ref.read(sessionProvider.notifier).logout();
    void openKeys() => _openKeyHelp(context, ref, pos: pos);
    void openMenu() => _openPosMenu(context, ref, items: items, onLock: lock, onKeys: openKeys);
    void openPalette() => _openPalette(context, ref, onLock: lock, onKeys: openKeys);

    final shortcuts = <ShortcutActivator, VoidCallback>{
      const SingleActivator(LogicalKeyboardKey.keyL, control: true): lock,
      const SingleActivator(LogicalKeyboardKey.f1): () => context.go(AppRoutes.pos),
      const SingleActivator(LogicalKeyboardKey.f2): () => context.go(AppRoutes.salesReceipts),
      const SingleActivator(LogicalKeyboardKey.keyK, control: true): pos ? openMenu : openPalette,
      const SingleActivator(LogicalKeyboardKey.slash, control: true): openKeys,
      const SingleActivator(LogicalKeyboardKey.numpadDivide, control: true): openKeys,
    };

    final Widget bar;
    if (phone) {
      bar = _PhoneBar(title: title, onLock: lock, onMenu: pos ? openMenu : null);
    } else if (pos) {
      bar = _PosBar(onLock: lock, onMenu: openMenu);
    } else {
      bar = _TopBar(title: title, onLock: lock, onSearch: openPalette, touch: !desktop);
    }

    // ПР-UI-14: the till runs in the POS density (56 px controls), the rest of
    // the app keeps the platform density.
    final content = pos
        ? Theme(
            data: ddTheme(brightness: Theme.of(context).brightness, density: DdDensity.pos),
            child: KeyedSubtree(key: _posContentKey, child: child),
          )
        : child;

    final body = Column(
      children: [
        bar,
        Expanded(child: content),
      ],
    );

    final sidebar = desktop && !pos;
    return CallbackShortcuts(
      bindings: shortcuts,
      child: Scaffold(
        backgroundColor: context.dd.colors.canvas,
        // Phone: the burger opens it; rail: «Развернуть меню» shows the labels.
        // The till has its own menu instead (POS-37).
        drawer: sidebar || pos
            ? null
            : _ShellDrawer(items: items, selected: idx, onLock: lock),
        body: phone || pos
            ? body
            : Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (sidebar)
                    _Sidebar(items: items, selected: idx, onLock: lock)
                  else
                    _Rail(items: items, selected: idx, onLock: lock),
                  Expanded(child: body),
                ],
              ),
      ),
    );
  }
}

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
            // dd-sidebar__brand: wordmark, no logo tile.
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

/// `sh-phone-bar`: burger, title over the shift line, icon-only actions.
/// On the till the burger opens the till menu ([onMenu]) instead of the
/// drawer.
class _PhoneBar extends ConsumerWidget {
  const _PhoneBar({required this.title, required this.onLock, this.onMenu});
  final String title;
  final VoidCallback onLock;
  final VoidCallback? onMenu;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.dd.colors;
    final shift = ref.watch(currentShiftProvider).value;
    final l = context.l10n;
    return _BarFrame(
      height: DdSizesTokens.topbarHeight,
      padding: const EdgeInsets.fromLTRB(DdSpace.s8, 0, DdSpace.s12, 0),
      children: [
        _ShellIconButton(
          icon: DdIcons.menu,
          tooltip: l.appMenu,
          box: DdSizesTokens.touchMin,
          onPressed: onMenu ?? () => Scaffold.of(context).openDrawer(),
        ),
        const SizedBox(width: DdSpace.s4),
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) => InkWell(
              borderRadius: DdRadius.borderSm,
              onTap: () => context.go(AppRoutes.salesShifts),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (title.isNotEmpty)
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      // sh-title (15/22 600 in the artboard)
                      style: context.dd.type.heading3.copyWith(color: c.textPrimary),
                    ),
                  Text(
                    shift == null ? l.appShiftClosed : shiftChipLabel(context, shift, box.maxWidth),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.dd.type.caption.copyWith(
                      color: shift == null ? c.textTertiary : c.successText,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const _SyncIndicator(chip: false),
        const ClockButton(compact: true),
        const _BellButton(box: DdSizesTokens.touchMin),
        _ProfileMenu(onLock: onLock),
      ],
    );
  }
}

/// Width from which the till bar shows the full `shell-pos` layout (shift
/// pill, cashier name and role, labelled «Меню» button); below it the
/// `shell-pos-tablet` layout (shift in the meta line, avatar, icon menu).
const double _kPosBarFull = 1200;

/// `sh-pos-bar` (64 px): register, shift · · · sync | clock, time clock,
/// notifications, cashier, «Меню» (Ctrl K).
class _PosBar extends ConsumerWidget {
  const _PosBar({required this.onLock, required this.onMenu});
  final VoidCallback onLock;
  final VoidCallback onMenu;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.dd.colors;
    final ty = context.dd.type;
    final l = context.l10n;
    final store = ref.watch(settingProvider('store_name')) ?? 'DreamPOS';
    final code = ref.watch(syncStatusProvider.select((s) => s.deviceCode));
    final width = MediaQuery.sizeOf(context).width;
    final full = width >= _kPosBarFull;
    final keys = posIsDesktop;

    Widget title(String text) => Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: ty.heading3.copyWith(color: c.textPrimary),
        );
    Widget meta(String text, {Color? color}) => Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: ty.bodySm.copyWith(color: color ?? c.textTertiary),
        );

    final Widget reg;
    if (full) {
      reg = LayoutBuilder(
        builder: (context, box) {
          final regMax = box.maxWidth * 0.45;
          return Row(
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: regMax),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    title(store),
                    if (code != null) meta(l.settingsRegisterDefaultName(code)),
                  ],
                ),
              ),
              const _VSep(gap: DdSpace.s12),
              Flexible(child: _ShiftPill(maxWidth: box.maxWidth - regMax - DdSpace.s24 - 1)),
            ],
          );
        },
      );
    } else {
      // shell-pos-tablet: the shift goes to the meta line (→ /shifts).
      final shift = ref.watch(currentShiftProvider).value;
      reg = LayoutBuilder(
        builder: (context, box) => Align(
          alignment: AlignmentDirectional.centerStart,
          child: InkWell(
            borderRadius: DdRadius.borderSm,
            onTap: () => context.go(AppRoutes.salesShifts),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                title(code == null ? store : '$store · ${l.settingsRegisterDefaultName(code)}'),
                meta(
                  shift == null ? l.appShiftClosed : shiftChipLabel(context, shift, box.maxWidth),
                  color: shift == null ? c.textTertiary : c.successText,
                ),
              ],
            ),
          ),
        ),
      );
    }

    return _BarFrame(
      height: DdSizesTokens.controlPosLg,
      padding: const EdgeInsets.fromLTRB(DdSpace.s16, 0, DdSpace.s12, 0),
      children: [
        // sh-reg
        Container(
          width: DdSizesTokens.avatarLg,
          height: DdSizesTokens.avatarLg,
          decoration: BoxDecoration(color: c.primarySubtle, borderRadius: DdRadius.borderMd),
          alignment: Alignment.center,
          child: DdIcon(DdIcons.cart, size: DdSizesTokens.iconMd, color: c.primaryText),
        ),
        const SizedBox(width: DdSpace.s12),
        Expanded(child: reg),
        const SizedBox(width: DdSpace.s8),
        _SyncIndicator(chip: width >= DdBreakpoints.desktop),
        const _VSep(gap: DdSpace.s8),
        if (width >= DdBreakpoints.desktop) ...[const _Clock(), const SizedBox(width: DdSpace.s8)],
        const ClockButton(compact: true),
        const SizedBox(width: DdSpace.s4),
        const _BellButton(box: DdSizesTokens.touchMin),
        const SizedBox(width: DdSpace.s4),
        _ProfileMenu(onLock: onLock, cashier: full, avatarSize: DdSizesTokens.avatarLg),
        const SizedBox(width: DdSpace.s8),
        if (full)
          DdButton(
            key: const Key('pos-menu'),
            ddIcon: DdIcons.menu,
            label: l.appMenu,
            tooltip: l.posMenuTooltip,
            variant: DdButtonVariant.secondary,
            size: DdButtonSize.pos,
            hotkey: keys ? 'Ctrl K' : null,
            onPressed: onMenu,
          )
        else
          PosIconButton(
            key: const Key('pos-menu'),
            icon: DdIcons.menu,
            tooltip: l.posMenuTooltip,
            outline: true,
            onPressed: onMenu,
          ),
      ],
    );
  }
}

/// Opens the till menu (POS-37) with every destination the back-office
/// navigation offers to this session ([items] are already filtered by the
/// nav.dart permissions), notifications and the lock.
Future<void> _openPosMenu(
  BuildContext context,
  WidgetRef ref, {
  required List<RouteMeta> items,
  required VoidCallback onLock,
  required VoidCallback onKeys,
}) async {
  final posContext = _posContentKey.currentContext;
  if (posContext == null) return;
  final l = context.l10n;
  final session = ref.read(sessionProvider);
  if (session == null) return;
  final shift = ref.read(currentShiftProvider).value;
  final code = ref.read(syncStatusProvider).deviceCode;
  final unread = ref.read(unreadNotificationsProvider).value ?? 0;

  PosMenuEntry dest(RouteMeta n, {String? sub}) => PosMenuEntry(
        id: 'nav-${n.id}',
        icon: n.icon,
        label: n.labelOf(l),
        sub: sub,
        onSelected: () => context.go(n.path),
      );

  PosMenuEntry? shifts;
  final sections = <PosMenuSection>[];
  for (final n in items) {
    if (n.id == 'pos') continue;
    if (n.id == 'shifts') {
      shifts = dest(
        n,
        sub: shift == null ? l.appShiftClosed : l.appShiftChipShort(docNo(shift.number, shift.deviceCode)),
      );
      continue;
    }
    final title = navGroupLabel(l, n.group);
    if (sections.isEmpty || sections.last.title != title) {
      sections.add(PosMenuSection(title: title, entries: []));
    }
    sections.last.entries.add(dest(n));
  }
  sections.add(
    PosMenuSection(
      title: l.posMenuOther,
      entries: [
        PosMenuEntry(
          id: 'notifications',
          icon: DdIcons.bell,
          label: l.navNotifications,
          badge: unread,
          onSelected: () => context.go(AppRoutes.notifications),
        ),
        PosMenuEntry(
          id: 'keys',
          icon: DdIcons.keyboard,
          label: l.appKeyHelp,
          hotkey: posIsDesktop ? 'Ctrl /' : null,
          onSelected: onKeys,
        ),
        PosMenuEntry(
          id: 'lock',
          icon: DdIcons.lock,
          label: l.appLockSwitch,
          hotkey: posIsDesktop ? 'Ctrl L' : null,
          onSelected: onLock,
        ),
      ],
    ),
  );

  final subtitle = [
    if (code != null) l.settingsRegisterDefaultName(code),
    if (shift != null) l.appShiftChipShort(docNo(shift.number, shift.deviceCode)),
    session.user.name,
  ].join(' · ');

  await showPosMenu(posContext, ref, subtitle: subtitle, sections: sections, shift: shifts);
}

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

  PaletteEntry command(String id, DdIconData icon, String label, ShellCommand c, String route) => PaletteEntry(
        id: id,
        group: PaletteGroup.actions,
        icon: icon,
        label: label,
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
      command('new-product', DdIcons.packagePlus, l.prodNewProduct, ShellCommand.newProduct, AppRoutes.catalogProducts),
    if (session.can(Perm.editCustomers) && may(AppRoutes.customers))
      command('new-customer', DdIcons.userPlus, l.custNew, ShellCommand.newCustomer, AppRoutes.customers),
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

/// Opens the keyboard help (SYS-13) on the till's or the back office's keys;
/// on the till the scanner field gets the focus back afterwards.
Future<void> _openKeyHelp(BuildContext context, WidgetRef ref, {required bool pos}) async {
  await showKeyHelp(
    context,
    mode: pos ? AppMode.pos : AppMode.backOffice,
    session: ref.read(sessionProvider),
  );
  if (pos) PosActions.scannerRefocus?.call();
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

/// Bar background, bottom border, safe area.
class _BarFrame extends StatelessWidget {
  const _BarFrame({required this.height, required this.padding, required this.children});
  final double height;
  final EdgeInsets padding;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    return Material(
      color: c.surface,
      child: SafeArea(
        bottom: false,
        left: false,
        child: Container(
          height: height,
          padding: padding,
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.borderDefault))),
          child: Row(children: children),
        ),
      ),
    );
  }
}

/// `sh-vsep`: 1×24 separator.
class _VSep extends StatelessWidget {
  const _VSep({this.gap = DdSpace.s4});
  final double gap;

  @override
  Widget build(BuildContext context) => Container(
        width: 1,
        height: DdSpace.s24,
        margin: EdgeInsets.symmetric(horizontal: gap),
        color: context.dd.colors.borderDefault,
      );
}

/// Shift status pill → /shifts: open = success with the shift number,
/// closed = neutral «Смена закрыта» (SHELL §2.2).
class _ShiftPill extends ConsumerWidget {
  const _ShiftPill({required this.maxWidth});
  final double maxWidth;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shift = ref.watch(currentShiftProvider).value;
    final free = maxWidth.clamp(0.0, double.infinity);
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: free),
      child: InkWell(
        borderRadius: DdRadius.borderFull,
        onTap: () => context.go(AppRoutes.salesShifts),
        child: shift == null
            ? DdStatusPill(label: context.l10n.appShiftClosed, tone: DdTone.neutral)
            : DdStatusPill(
                // shiftChipLabel allows 16 px of chrome; the pill also has the
                // dot, its gap, the wider end padding and the border.
                label: shiftChipLabel(context, shift, (free - _pillExtraChrome).clamp(0.0, double.infinity)),
                tone: DdTone.success,
              ),
      ),
    );
  }
}

/// Pill chrome beyond the 16 px [shiftChipLabel] allows: dot 6 + gap 6 +
/// (8 + 12 − 16) padding + 2 border.
const double _pillExtraChrome = 18;

/// Notifications with a primary counter (`sh-count`).
class _BellButton extends ConsumerWidget {
  const _BellButton({required this.box});
  final double box;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.dd.colors;
    final unread = ref.watch(unreadNotificationsProvider).value ?? 0;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        _ShellIconButton(
          icon: DdIcons.bell,
          tooltip: context.l10n.navNotifications,
          box: box,
          onPressed: () => context.go(AppRoutes.notifications),
        ),
        if (unread > 0)
          Positioned(
            top: -DdSpace.s2 + (box - DdSizesTokens.controlMd) / 2,
            right: -DdSpace.s2 + (box - DdSizesTokens.controlMd) / 2,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: DdRadius.borderFull,
                  boxShadow: [BoxShadow(color: c.surface, spreadRadius: 2)],
                ),
                child: DdBadge.count(unread, tone: DdTone.primary),
              ),
            ),
          ),
      ],
    );
  }
}

/// Avatar = profile menu (SYS-09): header with name and role, «Заблокировать /
/// сменить кассира» with the Ctrl L hint. [cashier] = the till switcher
/// (`sh-cashier`: avatar 40, name, role, chevron).
class _ProfileMenu extends ConsumerWidget {
  const _ProfileMenu({required this.onLock, this.cashier = false, this.avatarSize = DdSizesTokens.avatarMd});
  final VoidCallback onLock;
  final bool cashier;

  /// Avatar of the compact (avatar-only) trigger; the till bar uses
  /// `avatar-lg` in a 56 px touch box (`dd-avatar--lg`).
  final double avatarSize;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.dd.colors;
    final ty = context.dd.type;
    final l = context.l10n;
    final session = ref.watch(sessionProvider)!;
    final name = session.user.name;
    final role = session.role.labelIn(l);
    final initials = _initials(name);

    final Widget child;
    if (cashier) {
      child = Container(
        height: DdSizesTokens.touchPos,
        padding: const EdgeInsets.fromLTRB(DdSpace.s6, 0, DdSpace.s12, 0),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _Avatar(initials, size: DdSizesTokens.avatarLg),
            const SizedBox(width: DdSpace.s8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 160),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(name, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: ty.bodyStrong.copyWith(color: c.textPrimary)),
                  Text(role, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: ty.caption.copyWith(color: c.textTertiary)),
                ],
              ),
            ),
            const SizedBox(width: DdSpace.s8),
            DdIcon(DdIcons.chevronDown, size: DdSizesTokens.iconMd, color: c.textTertiary),
          ],
        ),
      );
    } else {
      child = avatarSize > DdSizesTokens.avatarMd
          ? SizedBox.square(
              dimension: DdSizesTokens.touchPos,
              child: Center(child: _Avatar(initials, size: avatarSize)),
            )
          : Padding(
              padding: const EdgeInsets.symmetric(horizontal: DdSpace.s4, vertical: DdSpace.s4),
              child: _Avatar(initials, size: avatarSize),
            );
    }

    return PopupMenuButton<String>(
      tooltip: l.appProfile,
      color: c.surfaceOverlay,
      elevation: 8,
      shadowColor: c.scrim,
      surfaceTintColor: Colors.transparent,
      constraints: const BoxConstraints.tightFor(width: 280),
      position: PopupMenuPosition.under,
      menuPadding: const EdgeInsets.all(DdSpace.s4),
      shape: RoundedRectangleBorder(
        borderRadius: DdRadius.borderLg,
        side: BorderSide(color: c.borderDefault),
      ),
      onSelected: (v) {
        if (v == 'lock') onLock();
      },
      itemBuilder: (_) => [
        PopupMenuItem(
          enabled: false,
          height: DdSizesTokens.rowPos,
          child: Row(
            children: [
              _Avatar(initials, size: DdSizesTokens.avatarLg),
              const SizedBox(width: DdSpace.s12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(name, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: ty.bodyStrong.copyWith(color: c.textPrimary)),
                    Text(role, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: ty.caption.copyWith(color: c.textTertiary)),
                  ],
                ),
              ),
            ],
          ),
        ),
        const PopupMenuDivider(height: DdSpace.s8),
        PopupMenuItem(
          value: 'lock',
          height: DdSizesTokens.controlMd,
          child: Row(
            children: [
              DdIcon(DdIcons.lock, size: DdSizesTokens.iconSm, color: c.textSecondary),
              const SizedBox(width: DdSpace.s8),
              Expanded(
                child: Text(l.appLockSwitch, style: ty.body.copyWith(color: c.textPrimary)),
              ),
              Padding(
                padding: const EdgeInsets.only(left: DdSpace.s16),
                child: Text('Ctrl L', style: ty.caption.copyWith(color: c.textTertiary)),
              ),
            ],
          ),
        ),
      ],
      child: child,
    );
  }
}

/// `sh-clock`: time 16/24 600 over the date 12/16, ticking every 20 s.
class _Clock extends StatefulWidget {
  const _Clock();

  @override
  State<_Clock> createState() => _ClockState();
}

class _ClockState extends State<_Clock> {
  DateTime _now = DateTime.now();
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    final ty = context.dd.type;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          formatTime(_now),
          style: ty.heading3.copyWith(
            color: c.textPrimary,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        Text(formatDate(_now), style: ty.caption.copyWith(color: c.textTertiary)),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Small pieces
// ---------------------------------------------------------------------------

/// `dd-icon-btn` for a Lucide [DdIconData] (DdIconButton takes IconData).
class _ShellIconButton extends StatelessWidget {
  const _ShellIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.box = DdSizesTokens.controlMd,
    this.selected = false,
    this.color,
  });
  final DdIconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final double box;
  final bool selected;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    final small = box <= DdSizesTokens.controlSm;
    final radius = small ? DdRadius.borderSm : DdRadius.borderMd;
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      isSelected: selected,
      iconSize: small ? DdSizesTokens.iconSm : DdSizesTokens.iconMd,
      icon: DdIcon(icon, color: color),
      style: ButtonStyle(
        fixedSize: WidgetStatePropertyAll(Size.square(box)),
        minimumSize: WidgetStatePropertyAll(Size.square(box)),
        padding: const WidgetStatePropertyAll(EdgeInsets.zero),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: radius)),
        backgroundColor: WidgetStateProperty.resolveWith((s) {
          if (s.contains(WidgetState.selected)) return c.primarySubtle;
          if (s.contains(WidgetState.disabled)) return Colors.transparent;
          if (s.contains(WidgetState.pressed)) return c.borderSubtle;
          if (s.contains(WidgetState.hovered)) return c.surface3;
          return Colors.transparent;
        }),
        foregroundColor: WidgetStateProperty.resolveWith((s) {
          if (s.contains(WidgetState.disabled)) return c.textDisabled;
          if (s.contains(WidgetState.selected)) return c.primaryText;
          if (s.contains(WidgetState.hovered) || s.contains(WidgetState.pressed)) return c.textPrimary;
          return c.textSecondary;
        }),
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
    );
  }
}

/// `dd-avatar`: initials on primary-subtle (round) or surface-3 (square, the
/// store).
class _Avatar extends StatelessWidget {
  const _Avatar(this.text, {required this.size, this.square = false});
  final String text;
  final double size;
  final bool square;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    final ty = context.dd.type;
    final style = size >= DdSizesTokens.avatarLg ? ty.bodyStrong : ty.caption;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: square ? c.surface3 : c.primarySubtle,
        borderRadius: square ? DdRadius.borderSm : DdRadius.borderFull,
      ),
      child: Text(
        text,
        maxLines: 1,
        style: style.copyWith(
          color: square ? c.textSecondary : c.primaryText,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// Up to two initials: «Азиз Каримов» → «АК», «Baraka» → «B».
String _initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  final a = parts.first.characters.first.toUpperCase();
  if (parts.length == 1) return a;
  return a + parts[1].characters.first.toUpperCase();
}

/// Shift chip text that fits [maxWidth]: «Смена №A-3 · с 09:00», else
/// «Смена №A-3», else «№A-3» (phones with the sync icon), so the number with
/// its register code stays readable (D-025). Measured in the pill's text
/// style (caption 12/16) with 16 px of horizontal padding; callers subtract
/// any further chrome.
String shiftChipLabel(BuildContext context, Shift shift, double maxWidth) {
  final l = context.l10n;
  final no = docNo(shift.number, shift.deviceCode);
  final scaler = MediaQuery.textScalerOf(context);
  final style = DdType.standard.caption;
  bool fits(String s) {
    final tp = TextPainter(
      text: TextSpan(text: s, style: style),
      textDirection: Directionality.of(context),
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final ok = tp.width + 16 <= maxWidth; // pill horizontal padding
    tp.dispose();
    return ok;
  }

  final full = l.appShiftChip(no, formatTime(shift.openedAt));
  if (fits(full)) return full;
  final short = l.appShiftChipShort(no);
  return fits(short) ? short : l.appShiftChipNumber(no);
}

// ---------------------------------------------------------------------------
// Sync
// ---------------------------------------------------------------------------

/// [SyncPhase] → the Dream UI sync state (UI §7.7): idle with a queue =
/// pending.
DdSyncState _syncState(SyncStatus s) => switch (s.phase) {
      SyncPhase.syncing => DdSyncState.sending,
      SyncPhase.offline => DdSyncState.offline,
      SyncPhase.error => DdSyncState.error,
      SyncPhase.idle || SyncPhase.off => s.pending > 0 ? DdSyncState.pending : DdSyncState.synced,
    };

DdIconData _syncIcon(DdSyncState s) =>
    DdIcons.byName[s.spec.lucide] ??
    switch (s) {
      DdSyncState.pending || DdSyncState.sending => DdIcons.refresh,
      DdSyncState.error => DdIcons.cloudAlert,
      DdSyncState.conflict || DdSyncState.longOffline => DdIcons.alertTriangle,
      DdSyncState.stopped => DdIcons.pauseCircle,
      _ => DdIcons.cloud,
    };

Future<void> _syncNow(BuildContext context, WidgetRef ref) async {
  try {
    await ref.read(syncServiceProvider).syncNow();
  } catch (e) {
    if (context.mounted) showError(context, e);
  }
}

/// Sync state in the top bar (D-025, spec §11, `dd-sync`): words + icon in
/// the state's tone on desktop ([chip]), icon only on tablet and phone; the
/// tooltip has the phase and queue, tap = «Синхронизировать сейчас». Shown
/// only when sync is configured. Also tells the engine when the app goes to
/// the background (the periodic sync only runs in the foreground).
class _SyncIndicator extends ConsumerStatefulWidget {
  const _SyncIndicator({required this.chip});
  final bool chip;

  @override
  ConsumerState<_SyncIndicator> createState() => _SyncIndicatorState();
}

class _SyncIndicatorState extends ConsumerState<_SyncIndicator> {
  late final AppLifecycleListener _life;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(
      onStateChange: (s) {
        if (!mounted) return;
        ref.read(syncServiceProvider).setForeground(s == AppLifecycleState.resumed);
      },
    );
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  Future<void> _sync() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await _syncNow(context, ref);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(syncStatusProvider);
    if (!s.configured) return const SizedBox.shrink();
    final l = context.l10n;
    final c = context.dd.colors;
    final syncing = _busy || s.phase == SyncPhase.syncing;
    final state = syncing ? DdSyncState.sending : _syncState(s);
    final tooltip = l.syncIndicatorTooltip(s.phase.labelIn(l), '${s.pending}');
    final tone = state.spec.tone.colors(c);
    if (widget.chip) {
      return Tooltip(
        key: const ValueKey('shell-sync'),
        message: tooltip,
        child: DdSyncChip.state(
          state,
          label: syncStateLabel(l, state, count: s.pending),
          onTap: syncing ? null : _sync,
        ),
      );
    }
    const box = DdSizesTokens.touchMin;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        _ShellIconButton(
          key: const ValueKey('shell-sync'),
          icon: _syncIcon(state),
          tooltip: tooltip,
          box: box,
          color: tone.text,
          onPressed: syncing ? null : _sync,
        ),
        if (s.pending > 0 && !syncing)
          Positioned(
            top: box * 0.2,
            right: box * 0.2,
            child: IgnorePointer(
              child: Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: c.warning,
                  shape: BoxShape.circle,
                  border: Border.all(color: c.surface, width: 1.5),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
