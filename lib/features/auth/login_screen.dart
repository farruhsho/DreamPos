import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database.dart' show User;
import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../core/registries/error_codes.g.dart';
import '../../modules/m01_tenancy/domain/settings_logic.dart' show SettingKeys, isLoginPinOnly;
import '../../modules/m18_notify/application/notification_engine.dart' show runNotificationChecks;
import '../../modules/m22_data/data/transport.dart';
import '../../core/design/design.dart';
import '../../core/widgets/widgets.dart';
import '../../domain/errors.dart';
import '../../l10n/l10n.dart';
import '../../app/store_profiles_ui.dart';
import '../platform/platform_screen.dart' show openPlatform;
import '../settings/sync_widgets.dart';
import '../../modules/m03_access/application/providers.dart';
import '../../modules/m22_data/application/providers.dart';
import '../../modules/m22_data/application/store_profiles.dart' show storeProfilesProvider;

/// PIN login / lock screen (AUTH-12) in two modes (UR §7.1 ПР-U07, setting
/// `login_pin_only`): employee tiles → PIN of the chosen employee with the
/// per-employee lock (CANON §22 #4), or the quick PIN, where the PIN alone
/// identifies the cashier (device throttle only).
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});
  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  String? _error;
  bool _busy = false;
  late DateTime _now = DateTime.now();
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(
      const Duration(seconds: 20),
      (_) => setState(() => _now = DateTime.now()),
    );
  }

  @override
  void dispose() {
    _clock?.cancel();
    _keys.dispose();
    super.dispose();
  }

  // ---- tile mode (AUTH-12-pin-login): chosen employee, tiles vs PIN step on
  // narrow screens, the pad (Esc clears it on wide screens).
  String? _userId;
  bool _pinStep = false;
  final _pad = GlobalKey<PinPadState>();
  final _keys = FocusNode(debugLabel: 'login-tiles');

  bool _locked(User u) => u.lockedUntil != null && u.lockedUntil!.isAfter(_now);

  void _choose(User u, {bool openPin = true}) {
    _pad.currentState?.clear();
    setState(() {
      _userId = u.id;
      _error = null;
      if (openPin) _pinStep = true;
    });
  }

  void _back() {
    setState(() {
      _pinStep = false;
      _error = null;
    });
    _keys.requestFocus();
  }

  /// ←/→ choose the employee, Enter opens the PIN (narrow), Esc goes back
  /// (narrow) or clears the PIN (wide). CSI line 1227. The focus stays on
  /// this screen's node (the pad's own autofocus loses to it), so digits,
  /// Backspace and Enter are forwarded to the visible pad (W01: the PIN is
  /// typed on the keyboard, as the key hints say).
  KeyEventResult _onKey(List<User> users, bool wide, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    final picking = !wide && !_pinStep;
    if (k == LogicalKeyboardKey.arrowRight || k == LogicalKeyboardKey.arrowLeft) {
      if (!wide && _pinStep) return KeyEventResult.ignored;
      final open = [
        for (final u in users)
          if (!_locked(u)) u,
      ];
      if (open.isEmpty) return KeyEventResult.handled;
      final i = open.indexWhere((u) => u.id == _userId);
      final step = k == LogicalKeyboardKey.arrowRight ? 1 : -1;
      final next = i < 0 ? (step > 0 ? 0 : open.length - 1) : (i + step) % open.length;
      _choose(open[next < 0 ? open.length - 1 : next], openPin: false);
      return KeyEventResult.handled;
    }
    final pad = _pad.currentState;
    if (!picking && pad != null && !pad.hasKeyFocus && pad.handleKey(e)) return KeyEventResult.handled;
    if (picking && (k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter)) {
      final u = users.where((u) => u.id == _userId && !_locked(u)).firstOrNull;
      if (u != null) _choose(u);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.escape) {
      if (!wide && _pinStep) {
        _back();
      } else {
        _pad.currentState?.clear();
        setState(() => _error = null);
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Future<void> _loginAs(String userId, String pin) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final u = await ref.read(authServiceProvider).loginAs(userId, pin);
      ref.read(sessionProvider.notifier).login(u);
    } on BusinessException catch (e) {
      setState(() {
        _error = e.message;
        _now = DateTime.now();
      });
      // A third lock notifies the managers (INV-12, OQ-E0-06) right away,
      // not only on the next background run of the engine.
      if (e.code == ErrorCodes.accountLocked) {
        unawaited(runNotificationChecks(ref.read(databaseProvider)).then((_) {}, onError: (_) {}));
      }
    } catch (e) {
      setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _login(String pin) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final u = await ref.read(authServiceProvider).loginWithPin(pin);
      ref.read(sessionProvider.notifier).login(u);
    } on BusinessException catch (e) {
      setState(() => _error = e.message);
    } catch (e) {
      setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // Layout: the till frame of AUTH-12-pin-quick-offline (POS bar on top, the
  // PIN column in the middle, the key hints at the bottom); the phone frame
  // of AUTH-12-pin-demo-phone. The same screen is the lock (AUTH-14).
  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    final layout = DdLayout.of(context);
    final phone = layout.isPhone;
    final store = ref.watch(settingProvider('store_name')) ?? 'DreamPOS';
    final demo = ref.watch(settingProvider('demo_mode')) == '1';
    final testStore = ref.watch(syncStatusProvider).isTestStore;
    final pinOnly = isLoginPinOnly(ref.watch(settingProvider(SettingKeys.loginPinOnly)));
    final numeric = const [FontFeature.tabularFigures()];

    Widget vsep() => Container(
          width: 1,
          height: DdSizesTokens.iconLg,
          margin: const EdgeInsets.symmetric(horizontal: DdSpace.s12),
          color: c.borderDefault,
        );

    // `sh-pos-bar`: the product mark and the store, then the clock and the
    // language.
    final bar = Container(
      height: phone ? DdSizesTokens.topbarHeight : DdSizesTokens.controlPosLg,
      padding: EdgeInsets.symmetric(horizontal: phone ? DdSpace.s12 : DdSpace.s16),
      decoration: BoxDecoration(color: c.surface, border: Border(bottom: BorderSide(color: c.borderDefault))),
      child: Row(children: [
        if (!phone) ...[
          const DdBrandMark(key: ValueKey('login-brand-mark'), size: DdSizesTokens.avatarLg, semanticLabel: 'DreamPOS'),
          const SizedBox(width: DdSpace.s12),
        ],
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(store,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: dd.type.heading3.copyWith(color: c.textPrimary)),
              // R5b: «Магазин 2 из 3» when this device holds several stores
              // (on a phone in the line of the clock: the bar is 56 px).
              if (!phone) const StorePositionLabel(),
              if (phone)
                Text(
                    [
                      ?storePositionText(l, ref.watch(storeProfilesProvider)),
                      formatTime(_now),
                      formatDate(_now),
                    ].join(' · '),
                    maxLines: 1,
                    style: dd.type.caption.copyWith(color: c.textTertiary, fontFeatures: numeric)),
            ],
          ),
        ),
        if (!phone) ...[
          // `sh-clock`: time over date.
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(formatTime(_now), style: dd.type.heading3.copyWith(color: c.textPrimary, fontFeatures: numeric)),
              Text(formatDate(_now), style: dd.type.caption.copyWith(color: c.textTertiary, fontFeatures: numeric)),
            ],
          ),
          vsep(),
        ] else
          const SizedBox(width: DdSpace.s8),
        const UiLanguageChip(),
      ]),
    );

    final column = ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 360),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const StoreProfileNotice(),
          if (demo || testStore) ...[
            Wrap(
              alignment: WrapAlignment.center,
              spacing: DdSpace.s8,
              runSpacing: DdSpace.s4,
              children: [
                if (demo) DdStatusPill(label: l.authDemoMode, tone: DdTone.warning),
                // Connected to a `test` cloud store (D-025).
                if (testStore) SyncEnvBadge(StoreEnvironment.test, key: const ValueKey('login-test-store')),
              ],
            ),
            SizedBox(height: phone ? DdSpace.s16 : DdSpace.s24),
          ],
          Semantics(
            header: true,
            child: Text(l.authEnterPin,
                textAlign: TextAlign.center, style: dd.type.posHeading.copyWith(color: c.textPrimary)),
          ),
          const SizedBox(height: DdSpace.s6),
          Text(l.authQuickPinLead,
              textAlign: TextAlign.center, style: dd.type.posBody.copyWith(color: c.textSecondary)),
          SizedBox(height: phone ? DdSpace.s16 : DdSpace.s24),
          PinPad(onCompleted: _login, error: _error, busy: _busy),
          const SizedBox(height: DdSpace.s16),
          Text(l.authForgotPin,
              textAlign: TextAlign.center, style: dd.type.posLabel.copyWith(color: c.textTertiary)),
          const SizedBox(height: DdSpace.s12),
          // D-027: the platform console (owner / super admins).
          TextButton.icon(
            key: const ValueKey('login-platform'),
            onPressed: _busy ? null : () => openPlatform(context),
            icon: const DdIcon(DdIcons.shieldCheck, size: DdSizesTokens.iconSm),
            label: Text(l.platformEntryLink),
            style: TextButton.styleFrom(
              foregroundColor: c.textSecondary,
              textStyle: dd.type.bodySm,
              minimumSize: const Size(0, DdSizesTokens.controlSm),
            ),
          ),
          StoreSwitchButton(enabled: !_busy),
        ],
      ),
    );

    return Scaffold(
      backgroundColor: c.canvas,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            bar,
            Expanded(
              child: pinOnly
                  ? LayoutBuilder(
                      builder: (context, box) => SingleChildScrollView(
                        padding: EdgeInsets.symmetric(
                          horizontal: phone ? DdSpace.s16 : DdSpace.s32,
                          vertical: phone ? DdSpace.s16 : DdSpace.s24,
                        ),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: (box.maxHeight - (phone ? 2 * DdSpace.s16 : 2 * DdSpace.s24)).clamp(
                              0,
                              double.infinity,
                            ),
                          ),
                          child: Align(alignment: phone ? Alignment.topCenter : Alignment.center, child: column),
                        ),
                      ),
                    )
                  : _tileMode(context, badges: demo || testStore ? badges(demo, testStore) : null),
            ),
            if (layout.atLeast(DdLayout.desktop)) _KeyHints(tiles: !pinOnly),
          ],
        ),
      ),
    );
  }

  Widget badges(bool demo, bool testStore) => Wrap(
    spacing: DdSpace.s8,
    runSpacing: DdSpace.s4,
    children: [
      if (demo) DdStatusPill(label: context.l10n.authDemoMode, tone: DdTone.warning),
      if (testStore) SyncEnvBadge(StoreEnvironment.test, key: const ValueKey('login-test-store')),
    ],
  );

  Widget _platformLink(BuildContext context) {
    final dd = context.dd;
    return TextButton.icon(
      key: const ValueKey('login-platform'),
      onPressed: _busy ? null : () => openPlatform(context),
      icon: const DdIcon(DdIcons.shieldCheck, size: DdSizesTokens.iconSm),
      label: Text(context.l10n.platformEntryLink),
      style: TextButton.styleFrom(
        foregroundColor: dd.colors.textSecondary,
        textStyle: dd.type.bodySm,
        minimumSize: const Size(0, DdSizesTokens.controlSm),
      ),
    );
  }

  // Tile mode, AUTH-12-pin-login: the employees on the left, the PIN of the
  // chosen one on the right (from 900 px); below that, tiles first and the
  // PIN as a second step (Esc / «Другой сотрудник» go back).
  Widget _tileMode(BuildContext context, {Widget? badges}) {
    final users = ref.watch(loginUsersProvider);
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= DdBreakpoints.posCartSideMin;
        final list = users.value ?? const <User>[];
        // Wide: the last employee who signed in here is chosen first (W01 p.1).
        if (wide && list.isNotEmpty && list.where((u) => u.id == _userId).isEmpty) {
          final open = [
            for (final u in list)
              if (!_locked(u)) u,
          ];
          if (open.isNotEmpty) {
            final last = [...open]
              ..sort((a, b) => (b.lastLoginAt ?? DateTime(0)).compareTo(a.lastLoginAt ?? DateTime(0)));
            _userId = last.first.id;
          }
        }
        final chosen = list.where((u) => u.id == _userId).firstOrNull;
        final staff = _staffPane(context, list, wide: wide, badges: badges);
        final Widget body;
        if (wide) {
          body = Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: staff),
              _pinPane(context, chosen, wide: true),
            ],
          );
        } else {
          body = _pinStep && chosen != null ? _pinPane(context, chosen, wide: false) : staff;
        }
        return Focus(focusNode: _keys, autofocus: true, onKeyEvent: (_, e) => _onKey(list, wide, e), child: body);
      },
    );
  }

  Widget _staffPane(BuildContext context, List<User> users, {required bool wide, Widget? badges}) {
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    final phone = DdLayout.of(context).isPhone;
    final vpad = phone ? DdSpace.s16 : DdSpace.s24;
    // Wide: the list sits in the middle of the column (`margin: auto 0`).
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        padding: EdgeInsets.symmetric(horizontal: phone ? DdSpace.s16 : DdSpace.s32, vertical: vpad),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: wide ? (box.maxHeight - 2 * vpad).clamp(0, double.infinity) : 0),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const StoreProfileNotice(),
                if (badges != null) ...[badges, const SizedBox(height: DdSpace.s16)],
                Semantics(
                  header: true,
                  child: Text(l.authWhoWorks, style: dd.type.posHeading.copyWith(color: c.textPrimary)),
                ),
                const SizedBox(height: DdSpace.s4),
                Text(l.authPickYourself, style: dd.type.posBody.copyWith(color: c.textSecondary)),
                const SizedBox(height: DdSpace.s20),
                Semantics(
                  label: l.authStaffListLabel,
                  container: true,
                  child: LayoutBuilder(
                    builder: (context, box) {
                      final cols = (box.maxWidth / 280).floor().clamp(1, 4);
                      final w = (box.maxWidth - (cols - 1) * DdSpace.s12) / cols;
                      return Wrap(
                        spacing: DdSpace.s12,
                        runSpacing: DdSpace.s12,
                        children: [
                          for (final u in users)
                            SizedBox(
                              width: w,
                              child: _PersonTile(
                                key: ValueKey('login-tile-${u.id}'),
                                user: u,
                                selected: u.id == _userId,
                                lockedUntil: _locked(u) ? u.lockedUntil : null,
                                onTap: _busy ? null : () => _choose(u, openPin: !wide),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),
                const SizedBox(height: DdSpace.s20),
                Text(l.authStaffMissingHint, style: dd.type.posLabel.copyWith(color: c.textTertiary)),
                const SizedBox(height: DdSpace.s12),
                Wrap(
                  spacing: DdSpace.s8,
                  runSpacing: DdSpace.s4,
                  children: [_platformLink(context), StoreSwitchButton(enabled: !_busy)],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _pinPane(BuildContext context, User? u, {required bool wide}) {
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    final locked = u != null && _locked(u);
    final pane = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!wide)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const ValueKey('login-back'),
              onPressed: _busy ? null : _back,
              icon: const DdIcon(DdIcons.arrowLeft, size: DdSizesTokens.iconSm),
              label: Text(l.authOtherEmployee),
            ),
          ),
        if (u != null) ...[
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _Initials(u.name, size: DdSizesTokens.avatarXl, selected: true),
              const SizedBox(width: DdSpace.s12),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      u.name,
                      key: const ValueKey('login-chosen-name'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: dd.type.posBodyStrong.copyWith(color: c.textPrimary),
                    ),
                    Text(
                      locked ? l.authLockedUntil(formatTime(u.lockedUntil!)) : Role.parse(u.role).labelIn(l),
                      style: dd.type.posLabel.copyWith(color: locked ? c.warningText : c.textTertiary),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: DdSpace.s24),
        ],
        Text(l.authEnterPin, style: dd.type.posLabel.copyWith(color: c.textSecondary)),
        const SizedBox(height: DdSpace.s12),
        PinPad(
          key: _pad,
          onCompleted: (pin) async {
            if (u != null) await _loginAs(u.id, pin);
          },
          error: _error,
          busy: _busy || u == null,
        ),
        const SizedBox(height: DdSpace.s16),
        Text(
          l.authForgotPin,
          textAlign: TextAlign.center,
          style: dd.type.posLabel.copyWith(color: c.textTertiary),
        ),
      ],
    );
    if (!wide) {
      return SingleChildScrollView(
        padding: const EdgeInsets.all(DdSpace.s16),
        child: Center(
          child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 360), child: pane),
        ),
      );
    }
    // `au-lock__pin`: the right column on the surface.
    return Container(
      width: 400,
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(left: BorderSide(color: c.borderDefault)),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: DdSpace.s32, vertical: DdSpace.s24),
        child: Center(child: pane),
      ),
    );
  }
}

/// `dd-avatar`: initials in a circle (primary-subtle when chosen).
class _Initials extends StatelessWidget {
  const _Initials(this.name, {required this.size, this.selected = false, this.muted = false});
  final String name;
  final double size;
  final bool selected;
  final bool muted;

  static String of(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    final second = parts.length > 1 ? parts[1].characters.first : '';
    return (parts.first.characters.first + second).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: selected ? c.primarySubtle : c.surface3, shape: BoxShape.circle),
      child: Text(
        of(name),
        style: dd.type.bodyStrong.copyWith(
          color: muted ? c.textDisabled : (selected ? c.primaryText : c.textSecondary),
        ),
      ),
    );
  }
}

/// `au-person`: one employee tile (initials, name, role); a locked employee
/// shows «Заблокирован до HH:MM» and cannot be chosen.
class _PersonTile extends StatelessWidget {
  const _PersonTile({super.key, required this.user, required this.selected, this.lockedUntil, this.onTap});
  final User user;
  final bool selected;
  final DateTime? lockedUntil;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    final locked = lockedUntil != null;
    final active = selected && !locked;
    return Semantics(
      button: true,
      selected: active,
      enabled: !locked,
      child: Material(
        color: c.surface,
        shape: RoundedRectangleBorder(
          borderRadius: DdRadius.borderLg,
          side: BorderSide(color: active ? c.primary : c.borderDefault, width: active ? 2 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: locked ? null : onTap,
          child: Padding(
            padding: const EdgeInsets.all(DdSpace.s12),
            child: Row(
              children: [
                _Initials(user.name, size: DdSizesTokens.avatarLg, selected: active, muted: locked),
                const SizedBox(width: DdSpace.s12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        user.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: dd.type.posBodyStrong.copyWith(color: locked ? c.textTertiary : c.textPrimary),
                      ),
                      Text(
                        locked ? l.authLockedUntil(formatTime(lockedUntil!)) : Role.parse(user.role).labelIn(l),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: dd.type.posLabel.copyWith(color: locked ? c.warningText : c.textTertiary),
                      ),
                    ],
                  ),
                ),
                if (locked)
                  DdIcon(DdIcons.lock, size: DdSizesTokens.iconSm, color: c.warningText)
                else if (active)
                  DdIcon(DdIcons.check, size: DdSizesTokens.iconSm, color: c.primaryText),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// `sh-hints`: the keys of the PIN pad; with [tiles] also ←/→ (choose the
/// employee) and Esc (clear the PIN; the hints show on wide screens only).
class _KeyHints extends StatelessWidget {
  const _KeyHints({this.tiles = false});
  final bool tiles;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    final text = dd.type.bodySm.copyWith(color: c.textSecondary);
    Widget kbd(String k) => Container(
          padding: const EdgeInsets.symmetric(horizontal: DdSpace.s4),
          decoration: BoxDecoration(
            color: c.surface,
            border: Border.all(color: c.borderDefault),
            borderRadius: DdRadius.borderXs,
          ),
          child: Text(k, style: dd.type.monoSm.copyWith(color: c.textSecondary)),
        );
    Widget item(List<Widget> keys, String label) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (i, k) in keys.indexed) ...[if (i > 0) const SizedBox(width: DdSpace.s4), k],
            const SizedBox(width: DdSpace.s6),
            Text(label, style: text),
          ],
        );
    return ExcludeSemantics(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s8),
        decoration: BoxDecoration(color: c.surface2, border: Border(top: BorderSide(color: c.borderDefault))),
        child: Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: DdSpace.s24,
          runSpacing: DdSpace.s4,
          children: [
            if (tiles) item([kbd('←'), kbd('→')], l.authHintPickStaff),
            item([kbd('0'), Text('–', style: text), kbd('9')], l.authHintDigits),
            item([kbd('Enter')], l.authHintEnter),
            item([kbd('Backspace')], l.authHintErase),
            if (tiles) item([kbd('Esc')], l.authHintResetPin),
          ],
        ),
      ),
    );
  }
}
