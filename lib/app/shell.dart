import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/db/database.dart' show Shift;
import '../core/design/design.dart';
import '../core/app_version.g.dart';
import '../core/doc_number.dart';
import '../core/db/web_db.dart';
import '../core/platform/web_runtime.dart';
import '../core/permissions.dart';
import '../core/providers.dart';
import '../core/registries/audit_codes.g.dart';
import '../modules/m22_data/data/sync_service.dart';
import '../core/widgets/widgets.dart' show confirm, formatDate, formatTime, showError;
import '../modules/m18_notify/application/notification_access.dart';
import '../modules/m18_notify/application/notification_engine.dart';
import '../features/pos/pos_actions.dart' show PosActions;
import '../modules/m08_pos/application/cart_controller.dart' show cartProvider;
import '../modules/m08_pos/application/parked_carts.dart' show parkedCartsProvider;
import '../features/pos/widgets/pos_menu.dart';
import '../features/pos/widgets/pos_ui.dart' show PosIconButton, posIsDesktop;
import '../features/staff/time_tab.dart' show ClockButton;
import '../features/stock/stock_phone.dart' show openProductLookup;
import '../core/hardware/camera/camera_scan.dart' show cameraScanSupportProvider;
import '../l10n/l10n.dart';
import '../l10n/status_labels.dart' show syncStateLabel;
import 'app_status_banner.dart';
import 'update_ui.dart' show UpdateRequiredGate, openUpdateFromTill, updateButtonLabel;
import 'subscription_ui.dart';
import '../modules/m22_data/application/subscription_providers.dart';
import '../modules/m22_data/application/update_controller.dart' show UpdatePhase, updateControllerProvider;
import 'background_jobs.dart';
import 'idle_lock.dart';
import 'command_palette.dart';
import 'commands.dart';
import 'key_help.dart';
import 'nav.dart';
import 'routes.dart';
import 'shell_kbd.dart';
import '../modules/m22_data/application/providers.dart';

part 'shells/backoffice_shell.dart';
part 'shells/pos_shell.dart';

/// The till content (inside the POS density theme): the till menu and the
/// dialogs its actions open are shown from here.
final GlobalKey _posContentKey = GlobalKey(debugLabel: 'pos-content');

/// Session scope of the signed-in routes (outer ShellRoute around the till
/// and the back office): the background engines live as long as someone is
/// logged in, across switches between the two shells (SA RP‑10). On desktop
/// it also asks before the app is closed while receipts are parked or the
/// cart has lines (CANON §22 #11, W40).
class SessionScope extends ConsumerStatefulWidget {
  const SessionScope({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<SessionScope> createState() => _SessionScopeState();
}

class _SessionScopeState extends ConsumerState<SessionScope> {
  AppLifecycleListener? _life;
  AppLifecycleListener? _idle;
  IdleLockTimer? _idleTimer;

  /// Web: checks the deployed version ([_checkVersion]).
  Timer? _versionTimer;

  /// Web: a newer version is deployed (shown with «Обновить»).
  String? _newVersion;

  /// Web: the deployed version is checked again when the tab comes back.
  AppLifecycleListener? _webLife;
  DateTime? _versionCheckedAt;

  static bool get _desktop => switch (defaultTargetPlatform) {
        TargetPlatform.windows || TargetPlatform.linux || TargetPlatform.macOS => true,
        _ => false,
      };

  @override
  void initState() {
    super.initState();
    // R3: a receipt opened while selling was allowed can still be paid when
    // the subscription expires before the payment (see SubscriptionGate).
    SubscriptionGate.noteReceipt(ref.read(databaseProvider), open: ref.read(cartProvider).isNotEmpty);
    if (_desktop && !kIsWeb) _life = AppLifecycleListener(onExitRequested: _onExitRequested);
    if (kIsWeb) {
      // Closing or reloading the tab with lines in the cart asks first (the
      // browser shows its own text); parked receipts are kept anyway. With
      // the database only in memory (WebDb.storageLost) it always asks.
      WebRuntime.setLeaveGuard(() => WebDb.storageLost || ref.read(cartProvider).isNotEmpty);
      _versionTimer = Timer.periodic(webVersionCheckEvery, (_) => _checkVersion());
      Timer(const Duration(minutes: 1), _checkVersion);
      // Back to the tab: check again, at most every 15 min.
      _webLife = AppLifecycleListener(onResume: () {
        final last = _versionCheckedAt;
        if (last == null || DateTime.now().difference(last) >= const Duration(minutes: 15)) _checkVersion();
      });
    }
    if (ref.read(idleLockEnabledProvider)) {
      final timer = _idleTimer = IdleLockTimer(
        timeout: ref.read(idleLockTimeoutProvider),
        clock: ref.read(idleLockClockProvider),
      );
      _idle = AppLifecycleListener(
        onHide: timer.backgrounded,
        onPause: timer.backgrounded,
        onResume: _onResume,
      );
    }
  }

  @override
  void dispose() {
    _life?.dispose();
    _idle?.dispose();
    _versionTimer?.cancel();
    _webLife?.dispose();
    if (kIsWeb) WebRuntime.setLeaveGuard(WebDb.storageLost ? () => true : null);
    super.dispose();
  }

  Future<void> _checkVersion() async {
    _versionCheckedAt = DateTime.now();
    final d = await WebRuntime.deployedVersion();
    if (!mounted || d == null) return;
    final v = d.version != kAppVersion || d.build != kAppBuild ? '${d.version} (${d.build})' : null;
    if (v != _newVersion) setState(() => _newVersion = v);
  }

  /// Phone idle lock (G8): back after the timeout in the background, the
  /// session ends (audited) and the router shows the PIN screen. Parked
  /// receipts stay in their file, so nothing is asked.
  Future<void> _onResume() async {
    if (!(_idleTimer?.resumed() ?? false) || !mounted) return;
    final session = ref.read(sessionProvider);
    if (session == null) return;
    try {
      await ref.read(databaseProvider).audit(AuditCodes.authIdleLock, userId: session.user.id);
    } catch (_) {}
    if (!mounted) return;
    ref.read(sessionProvider.notifier).logout();
  }

  Future<AppExitResponse> _onExitRequested() async {
    if (!mounted || ref.read(sessionProvider) == null) return AppExitResponse.exit;
    final ok = await confirmPendingReceipts(context, ref, exit: true);
    return ok ? AppExitResponse.exit : AppExitResponse.cancel;
  }

  @override
  Widget build(BuildContext context) {
    // R3: the permission guard of this database asks the subscription.
    ref.watch(subscriptionGateProvider);
    ref.listen<bool>(cartProvider.select((c) => c.isEmpty),
        (_, empty) => SubscriptionGate.noteReceipt(ref.read(databaseProvider), open: !empty));
    if (ref.watch(sessionProvider) != null) {
      ref.watch(notificationEngineProvider);
      ref.watch(backgroundJobsProvider);
    }
    final v = _newVersion;
    if (v == null) return widget.child;
    final l = context.l10n;
    return Column(
      children: [
        Expanded(child: widget.child),
        Material(
          child: SafeArea(
            top: false,
            child: DdBanner(
              key: const ValueKey('web-new-version'),
              // The one-line strip cuts the version off on a phone: the
              // block variant wraps there.
              strip: MediaQuery.sizeOf(context).width >= 600,
              message: l.webNewVersion(v),
              actions: [DdBannerAction(label: l.webReload, onPressed: WebRuntime.reload)],
              onDismiss: () => setState(() => _newVersion = null),
              dismissTooltip: l.commonClose,
            ),
          ),
        ),
      ],
    );
  }
}

/// Web: how often the deployed version is checked (the owner asked on
/// 2026-12-04 that a new version reach every device the same day).
const webVersionCheckEvery = Duration(hours: 1);

/// Before the till is locked (Ctrl+L, «Заблокировать») or the app is closed:
/// when receipts are parked or the cart has lines, asks to confirm (CANON
/// §22 #11). Returns true to go on. Nothing is lost either way — parked
/// receipts are in their file next to the DB — the question only reminds
/// the cashier of them.
Future<bool> confirmPendingReceipts(BuildContext context, WidgetRef ref, {bool exit = false}) async {
  int parked;
  try {
    parked = (await ref.read(parkedCartsProvider.future).timeout(const Duration(seconds: 2))).length;
  } catch (_) {
    parked = 0;
  }
  final cart = ref.read(cartProvider).isNotEmpty;
  if (parked == 0 && !cart) return true;
  if (!context.mounted) return false;
  final l = context.l10n;
  return confirm(
    context,
    title: exit ? l.appExitPendingTitle : l.appLockPendingTitle,
    message: [
      if (parked > 0) l.appPendingParked('$parked'),
      if (cart) l.appPendingCart,
      if (parked > 0) '\n${l.appPendingKept}',
    ].join('\n'),
    ok: exit ? l.appExitAnyway : l.appLockAnyway,
  );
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

    Future<void> lock() async {
      if (!await confirmPendingReceipts(context, ref)) return;
      ref.read(sessionProvider.notifier).logout();
    }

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

    // Platform-plus R2: a release with `enforce: block` stops selling on an
    // older build, but never over an open receipt (the cart must be empty);
    // the bar, the till menu and the back office stay reachable.
    final emptyCart = ref.watch(cartProvider.select((c) => c.isEmpty));
    final updateBlocks = pos && ref.watch(updateControllerProvider.select((u) => u.blocking)) && emptyCart;
    // R3: an expired store whose selling the platform owner switched off
    // (again never over an open receipt).
    final sub = ref.watch(subscriptionProvider);
    final sellingBlocked = pos && !sub.sellingAllowed && emptyCart;
    // R3: the app on a phone needs «Склад на телефоне» in the tariff — but
    // never over an open receipt (it can still be paid), and Settings (sync,
    // backup, data, about) stay reachable: the device can sync again after
    // the owner changed the tariff, be backed up or disconnected.
    final phoneLockedFeature = ref.watch(mobileOsProvider) && !sub.feature(SubFeature.mobileStock);
    final phoneLocked =
        phoneLockedFeature && (pos ? emptyCart : !location.startsWith(AppRoutes.settings));

    // ПР-UI-14: the till runs in the POS density (56 px controls), the rest of
    // the app keeps the platform density.
    final content = pos
        ? Theme(
            data: ddTheme(brightness: Theme.of(context).brightness, density: DdDensity.pos),
            child: phoneLocked
                ? FeatureLockedView(feature: SubFeature.mobileStock, onLock: lock, settings: true)
                : updateBlocks
                    ? UpdateRequiredGate(onLock: lock)
                    : sellingBlocked
                        ? SubscriptionSellingGate(onLock: lock)
                        : KeyedSubtree(key: _posContentKey, child: child),
          )
        : phoneLocked
            ? FeatureLockedView(feature: SubFeature.mobileStock, onLock: lock, settings: true)
            : child;

    final body = Column(
      children: [
        bar,
        // SYS‑32 «Требуется обновление» / bridge 1.9 «Магазин переведён» /
        // R2 «Доступна новая версия» (not on the till).
        AppStatusBanner(showUpdateInfo: !pos),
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
// Shared bars and parts (phone bar, frames, pills, bell, profile, clock)
// ---------------------------------------------------------------------------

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
    // Back office on a phone with a camera: «Сканировать» opens the product
    // lookup with the camera (stock keepers, managers, owners).
    final session = ref.watch(sessionProvider);
    final scan = onMenu == null &&
        ref.watch(cameraScanSupportProvider) &&
        (session?.can(Perm.viewProducts) ?? false);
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
        if (scan)
          _ShellIconButton(
            key: const ValueKey('phone-scan'),
            icon: DdIcons.scan,
            tooltip: l.appScanProduct,
            box: DdSizesTokens.touchMin,
            onPressed: () => openProductLookup(context, scan: true),
          ),
        if (onMenu != null) const _PhoneUpdateButton(),
        const _SyncIndicator(chip: false),
        const ClockButton(compact: true),
        const _BellButton(box: DdSizesTokens.touchMin),
        _ProfileMenu(onLock: onLock),
      ],
    );
  }
}

/// The till's update button on a phone ([_PosUpdateButton] as an icon).
class _PhoneUpdateButton extends ConsumerWidget {
  const _PhoneUpdateButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(updateControllerProvider);
    final label = updateButtonLabel(context.l10n, s, ref.read(updateControllerProvider.notifier).platform);
    if (label == null) return const SizedBox.shrink();
    final c = context.dd.colors;
    return _ShellIconButton(
      key: const ValueKey('phone-update'),
      icon: DdIcons.download,
      tooltip: label,
      box: DdSizesTokens.touchMin,
      color: switch (s.phase) {
        UpdatePhase.downloading => c.textTertiary,
        UpdatePhase.verified || UpdatePhase.prepared => c.successText,
        _ => c.primaryText,
      },
      onPressed: () => openUpdateFromTill(context, ref),
    );
  }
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
    // SYS-06: only the kinds the signed-in user receives (UR §12.6).
    final unread = visibleUnreadCount(ref.watch(unreadNotificationsByKindProvider).value,
        sessionPermissionKeys(ref.watch(sessionProvider), ref.watch(databaseProvider)));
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
    await ref.read(syncServiceProvider).syncNow(checkSubscription: true);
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
