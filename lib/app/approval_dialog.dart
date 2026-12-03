// POS-13 «Подтверждение менеджера»: the one approval dialog of the app (the
// till and the sales screen; in lib/app because several features use it,
// SA §2.7). ROADMAP §7.1 rows 1 and 14, CANON §22 #1/#14; canvases
// pos/POS-13-manager-pin.dc.html and pos-m/POS-13-phone-approval.dc.html.
//
// A command that lacks an approval is refused by the service with
// [ApprovalRequiredException] listing every basis (key, values, document).
// [runWithApproval] catches it, shows what is to be approved, lets a manager
// confirm with a PIN (`ApprovalService.verifyOnSite`: one grant per basis)
// and runs the SAME command again with the grant ids in its context, so the
// PIN is checked in the command that uses it. The cashier's session never
// changes.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/db/database.dart' show User;
import '../core/design/design.dart';
import '../core/money.dart';
import '../core/permissions.dart';
import '../core/providers.dart';
import '../core/registries/error_codes.g.dart';
import '../core/registries/permission_catalog.g.dart';
import '../core/widgets/widgets.dart';
import '../l10n/l10n.dart';
import '../modules/m01_tenancy/domain/settings_logic.dart' show SettingKeys, isLoginPinOnly;
import '../modules/m03_access/application/providers.dart';
import '../modules/m03_access/domain/access_rules.dart';
import '../features/pos/widgets/pos_ui.dart';

/// Runs [run] with [approvalIds]; when the command is refused with
/// `approval_required`, shows POS-13 for all its bases and runs it again
/// with the grants the approver's PIN created. The caller keeps the command
/// id across the attempts (plan_engine §7). A command that finds a further
/// basis only after the first one passed (e.g. the debt limit after the
/// discount at checkout) is asked again, at most [maxRounds] times in all.
/// [onGranted] receives the grant ids of each confirmation (a dialog that
/// stays open keeps them for its next attempt). Returns null when the user
/// cancels the dialog (Esc, «Отмена»); any other refusal is thrown to the
/// caller.
Future<T?> runWithApproval<T>(
  BuildContext context,
  WidgetRef ref, {
  required Future<T> Function(List<String> approvalIds) run,
  List<String> approvalIds = const [],
  String? registerId,
  void Function(List<String> granted)? onGranted,
  int maxRounds = 3,
}) async {
  var ids = [...approvalIds];
  for (var round = 1;; round++) {
    try {
      return await run(ids);
    } on ApprovalRequiredException catch (e) {
      if (round > maxRounds || !context.mounted) rethrow;
      final granted = await showApprovalDialog(context, bases: e.bases, reasons: e.reasons, registerId: registerId);
      if (granted == null) return null;
      onGranted?.call(granted);
      ids = [...ids, ...granted];
    }
  }
}

/// POS-13 for [bases] (texts [reasons], one per basis). Returns the ids of
/// the grants (one per basis), or null when cancelled.
Future<List<String>?> showApprovalDialog(
  BuildContext context, {
  required List<ApprovalBasis> bases,
  List<String> reasons = const [],
  String? registerId,
}) =>
    showDialog<List<String>>(
      context: context,
      builder: (_) => ApprovalDialog(bases: bases, reasons: reasons, registerId: registerId),
    );

/// What a basis approves, for the dialog: «Скидки: до 8 % · 1 000 сум».
String approvalBasisValues(ApprovalBasis b, [AppLocalizations? loc]) {
  final l = loc ?? L.current;
  return [
    for (final e in b.values.entries)
      switch (e.key) {
        'max_pct' => l.posApprovalUpToPct(formatLimit(e.key, e.value)),
        'max_decrease_pct' => l.posApprovalDecreasePct(formatLimit(e.key, e.value)),
        'allow_increase' when e.value == true => l.posApprovalIncrease,
        'allow_increase' => '',
        _ => e.value is num ? Money.format((e.value as num).round()) : '${e.value}',
      },
  ].where((s) => s.isNotEmpty).join(' · ');
}

/// What the approval of [key] is called in POS-13 (the operation, not the
/// v7 permission row it belongs to).
String approvalKeyTitle(String key, [AppLocalizations? loc]) {
  final l = loc ?? L.current;
  return switch (key) {
    PermKeys.posDiscountManual => l.posApprovalKeyDiscount,
    PermKeys.posReturnReceipt => l.posApprovalKeyReturn,
    PermKeys.posReturnMethodOverride => l.posApprovalKeyMethod,
    PermKeys.posVoid => l.posApprovalKeyVoid,
    PermKeys.posSellDebt => l.posApprovalKeyDebt,
    PermKeys.posPriceOverride => l.posApprovalKeyPrice,
    _ => permissionDisplayName(key, l),
  };
}

/// Whether [u] (1.x [role]) may be offered as an approver to [actorId] (the
/// service re-checks the key, the limit and the lock when the PIN is entered).
bool canOfferAsApprover(User u, String actorId, Role role) =>
    u.id != actorId && u.isActive && u.deletedAt == null && role.can(Perm.applyDiscount);

class ApprovalDialog extends ConsumerStatefulWidget {
  const ApprovalDialog({super.key, required this.bases, this.reasons = const [], this.registerId, this.now});
  final List<ApprovalBasis> bases;
  final List<String> reasons;
  final String? registerId;

  /// Tests: the clock of the lock marks.
  final DateTime? now;

  @override
  ConsumerState<ApprovalDialog> createState() => _ApprovalDialogState();
}

class _ApprovalDialogState extends ConsumerState<ApprovalDialog> {
  String? _error;
  bool _busy = false;
  String? _approverId;
  final _pad = GlobalKey<PinPadState>();

  DateTime get _now => widget.now ?? DateTime.now();

  /// Roles and PIN locks of the users (the access tables, E5 G2a).
  Map<String, StaffAccess> _access = const {};
  DateTime? _lockOf(User u, DateTime at) => _access[u.id]?.approverLockedUntil(at);
  bool _locked(User u) => _lockOf(u, _now) != null;

  /// Rebuilds when the earliest lock of the listed approvers runs out, so
  /// the tile turns tappable again while the dialog stays open (the users
  /// stream does not change when a lock expires).
  Timer? _unlock;
  DateTime? _unlockAt;

  void _watchLocks(List<User> approvers) {
    if (widget.now != null) return; // a fixed test clock never moves
    final now = DateTime.now();
    DateTime? next;
    for (final u in approvers) {
      final t = _lockOf(u, now);
      if (t != null && (next == null || t.isBefore(next))) next = t;
    }
    if (next == _unlockAt) return;
    _unlock?.cancel();
    _unlockAt = next;
    if (next == null) return;
    _unlock = Timer(next.difference(now) + const Duration(milliseconds: 50), () {
      if (mounted) setState(() => _unlockAt = null);
    });
  }

  @override
  void dispose() {
    _unlock?.cancel();
    super.dispose();
  }

  List<User> _approvers(String actorId) => [
        for (final u in ref.watch(loginUsersProvider).value ?? const <User>[])
          if (canOfferAsApprover(u, actorId, _access[u.id]?.role ?? Role.cashier)) u,
      ];

  void _choose(User u) {
    if (_locked(u) || _busy) return;
    _pad.currentState?.clear();
    setState(() {
      _approverId = u.id;
      _error = null;
    });
  }

  void _step(List<User> approvers, int delta) {
    final open = [for (final u in approvers) if (!_locked(u)) u];
    if (open.isEmpty) return;
    final i = open.indexWhere((u) => u.id == _approverId);
    final next = i < 0 ? (delta > 0 ? 0 : open.length - 1) : (i + delta + open.length) % open.length;
    _choose(open[next]);
  }

  Future<void> _verify(String pin, {required bool pinOnly, required String actorId}) async {
    if (_busy) return;
    final l = context.l10n;
    if (!pinOnly && _approverId == null) {
      setState(() => _error = l.posApprovalPickApprover);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    String err;
    try {
      final grants = await ref.read(approvalServiceProvider).verifyOnSite(
            pin: pin,
            approverId: pinOnly ? null : _approverId,
            actorId: actorId,
            bases: widget.bases,
            registerId: widget.registerId,
          );
      if (mounted) Navigator.pop(context, [for (final g in grants) g.id]);
      return;
    } on AccessDeniedException catch (e) {
      err = e.code == ErrorCodes.approverSelf ? l.posApproverSelf : e.message;
    } catch (e) {
      err = errorText(e);
    }
    if (!mounted) return;
    setState(() {
      _error = err;
      _busy = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    final t = dd.type;
    final actor = ref.watch(sessionProvider)?.user;
    final actorId = actor?.id ?? '';
    final pinOnly = isLoginPinOnly(ref.watch(settingProvider(SettingKeys.loginPinOnly)));
    _access = ref.watch(staffAccessProvider).value ?? const {};
    final approvers = pinOnly ? const <User>[] : _approvers(actorId);
    _watchLocks(approvers);
    if (!pinOnly && _approverId == null) {
      final first = approvers.where((u) => !_locked(u)).firstOrNull;
      if (first != null) _approverId = first.id;
    }
    final chosen = approvers.where((u) => u.id == _approverId).firstOrNull;
    final wide = !context.isCompact && !pinOnly;

    // ---- what is approved (`pos-approve__what`)
    final what = Container(
      key: const Key('approval-what'),
      padding: const EdgeInsets.all(DdSpace.s16),
      decoration: BoxDecoration(
        color: c.surface2,
        borderRadius: DdRadius.borderLg,
        border: Border.all(color: c.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(l.posApprovalWhat, style: t.label.copyWith(color: c.textSecondary)),
          for (final (i, b) in widget.bases.indexed) ...[
            const SizedBox(height: DdSpace.s8),
            Text(
              [approvalKeyTitle(b.key, l), approvalBasisValues(b, l)].where((s) => s.isNotEmpty).join(': '),
              style: t.bodyStrong.copyWith(color: c.textPrimary),
            ),
            if (i < widget.reasons.length && widget.reasons[i].isNotEmpty)
              Text(widget.reasons[i], style: t.bodySm.copyWith(color: c.textTertiary)),
          ],
        ],
      ),
    );

    // ---- who approves (tile mode, `pos-approve__who`)
    final who = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(l.posApprovalWho, style: t.label.copyWith(color: c.textSecondary)),
        const SizedBox(height: DdSpace.s8),
        if (approvers.isEmpty)
          Text(l.posApprovalNoApprovers, style: t.body.copyWith(color: c.warningText))
        else
          for (final u in approvers) ...[
            _ApproverTile(
              key: Key('approver-${u.id}'),
              user: u,
              role: _access[u.id]?.role ?? Role.cashier,
              selected: u.id == _approverId,
              lockedUntil: _lockOf(u, _now),
              onTap: () => _choose(u),
            ),
            const SizedBox(height: DdSpace.s6),
          ],
      ],
    );

    final pad = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          pinOnly || chosen == null ? l.posApprovalPinAny : l.posApprovalPinOf(chosen.name),
          textAlign: TextAlign.center,
          style: t.bodyStrong.copyWith(color: c.textPrimary),
        ),
        const SizedBox(height: DdSpace.s12),
        PinPad(
          key: _pad,
          onCompleted: (pin) => _verify(pin, pinOnly: pinOnly, actorId: actorId),
          error: _error,
          busy: _busy,
        ),
      ],
    );

    final lead = Text(
      l.posApprovalLead(actor?.name ?? ''),
      style: t.body.copyWith(color: c.textSecondary),
    );
    final note = Text(l.posApprovalNote, style: t.bodySm.copyWith(color: c.textTertiary));

    final Widget body;
    if (wide) {
      body = Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [lead, const SizedBox(height: DdSpace.s16), what, const SizedBox(height: DdSpace.s16), who],
            ),
          ),
          const SizedBox(width: DdSpace.s24),
          pad,
        ],
      );
    } else {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          lead,
          const SizedBox(height: DdSpace.s16),
          what,
          if (!pinOnly) ...[const SizedBox(height: DdSpace.s16), who],
          const SizedBox(height: DdSpace.s20),
          Center(child: pad),
        ],
      );
    }

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowDown): () => _step(approvers, 1),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () => _step(approvers, -1),
      },
      child: PosAlertDialog(
        width: wide ? DdSizesTokens.dialogLg : DdSizesTokens.dialogMd,
        header: PosDialogHeader(
          icon: DdIcons.shieldCheck,
          tone: DdTone.warning,
          title: l.posManagerApproval,
        ),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [body, const SizedBox(height: DdSpace.s16), note],
        ),
        footer: PosDialogFooter(
          hints: [
            if (!context.isCompact && !pinOnly && approvers.length > 1)
              PosKeyHint(keys: const ['↑', '↓'], label: l.posApprovalHintPick), // l10n-ignore: key caps
            if (!context.isCompact) PosKeyHint(keys: const ['Enter'], label: l.posApprovalHintConfirm),
          ],
          actions: [
            DdButton(
              key: const Key('approval-cancel'),
              label: l.commonCancel,
              variant: DdButtonVariant.secondary,
              size: DdButtonSize.pos,
              onPressed: _busy ? null : () => Navigator.pop(context),
            ),
          ],
        ),
      ),
    );
  }
}

/// One approver (initials, name, role); a locked one shows «Заблокирован до
/// HH:MM» and cannot be chosen (UR §7.1, AUTH-12 tiles).
class _ApproverTile extends StatelessWidget {
  const _ApproverTile(
      {super.key, required this.user, required this.role, required this.selected, this.lockedUntil, this.onTap});
  final User user;
  final Role role;
  final bool selected;
  final DateTime? lockedUntil;
  final VoidCallback? onTap;

  static String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    final second = parts.length > 1 ? parts[1].characters.first : '';
    return (parts.first.characters.first + second).toUpperCase();
  }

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
        color: active ? c.primarySubtle : c.surface,
        shape: RoundedRectangleBorder(
          borderRadius: DdRadius.borderLg,
          side: BorderSide(color: active ? c.primary : c.borderDefault, width: active ? 2 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: locked ? null : onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: DdSpace.s12, vertical: DdSpace.s8),
            child: Row(
              children: [
                Container(
                  width: DdSizesTokens.avatarMd,
                  height: DdSizesTokens.avatarMd,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: active ? c.surface : c.surface3, shape: BoxShape.circle),
                  child: Text(
                    _initials(user.name),
                    style: dd.type.label.copyWith(color: locked ? c.textDisabled : c.textSecondary),
                  ),
                ),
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
                        style: dd.type.bodyStrong.copyWith(color: locked ? c.textTertiary : c.textPrimary),
                      ),
                      Text(
                        locked ? l.authLockedUntil(formatTime(lockedUntil!)) : role.labelIn(l),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: dd.type.caption.copyWith(color: locked ? c.warningText : c.textTertiary),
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
