// Till shell (SA §2.6 app/shells/pos_shell.dart): the full-screen POS bar
// and the till menu (POS-37, Ctrl+K on the till). A part of
// lib/app/shell.dart, which holds the shared parts and the POS density.
part of '../shell.dart';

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
        _PosUpdateButton(full: _posUpdateLabelled(context, width)),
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

/// The update button of the till bar (the owner, 2026-12-04): «Обновление
/// X», the download progress or «Установить обновление»; nothing while no
/// release waits. The «Доступна новая версия» strip stays off the till, so
/// this is how the till learns about a new version. [full]: with its label.
class _PosUpdateButton extends ConsumerWidget {
  const _PosUpdateButton({required this.full});
  final bool full;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(updateControllerProvider);
    final label = updateButtonLabel(context.l10n, s, ref.read(updateControllerProvider.notifier).platform);
    if (label == null) return const SizedBox.shrink();
    void open() => openUpdateFromTill(context, ref);
    final c = context.dd.colors;
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: DdSpace.s8),
      child: full
          ? DdButton(
              key: const Key('pos-update'),
              ddIcon: DdIcons.download,
              label: label,
              variant: DdButtonVariant.secondary,
              size: DdButtonSize.pos,
              onPressed: open,
            )
          : PosIconButton(
              key: const Key('pos-update'),
              icon: DdIcons.download,
              tooltip: label,
              outline: true,
              // The icon alone tells the steps apart by colour: waiting,
              // downloading (neutral), downloaded («Установить»).
              color: switch (s.phase) {
                UpdatePhase.downloading => c.textTertiary,
                UpdatePhase.verified || UpdatePhase.prepared => c.successText,
                _ => c.primaryText,
              },
              onPressed: open,
            ),
    );
  }
}

/// The till's update button shows its label only where the bar has room
/// for it next to the store and shift, the sync chip, the clock, the
/// cashier and «Меню» (at text ×1.3 not before 1700 px); an icon otherwise.
bool _posUpdateLabelled(BuildContext context, double width) {
  final scale = MediaQuery.textScalerOf(context).scale(100) / 100;
  return width >= 1700 || (width >= 1440 && scale <= 1.15);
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
  final unread = visibleUnreadCount(
      ref.read(unreadNotificationsByKindProvider).value, sessionPermissionKeys(session, ref.read(databaseProvider)));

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
