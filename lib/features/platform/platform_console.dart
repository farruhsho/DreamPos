// «Администраторы» of the platform console (D-027, platform owner only):
// appoint a super admin by e-mail, deactivate / reactivate; and
// [refreshPlatform] («Обновить»). The shell is platform_shell.dart.
//
// Look: DREAM DEV Console (_shell/shell-console, SHELL §4), Admins =
// ADM-B-31 (staff table).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/platform/platform_providers.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../settings/sync_widgets.dart' show validateSyncEmail;
import 'platform_widgets.dart';

/// Re-reads everything the console shows.
void refreshPlatform(WidgetRef ref) {
  ref.invalidate(platformSnapshotProvider);
  ref.invalidate(platformOverviewProvider);
  ref.invalidate(platformAdminsProvider);
  ref.invalidate(platformStoresPageProvider);
  ref.invalidate(platformStoreDetailProvider);
  ref.invalidate(platformProfilesPageProvider);
  ref.invalidate(platformProfileStoresProvider);
}

// ------------------------------------------------------------------ admins

class PlatformAdminsPage extends ConsumerStatefulWidget {
  const PlatformAdminsPage({super.key});

  @override
  ConsumerState<PlatformAdminsPage> createState() => _AdminsTabState();
}

class _AdminsTabState extends ConsumerState<PlatformAdminsPage> with PlatformBusy {
  void _changed() {
    ref.invalidate(platformAdminsProvider);
    ref.invalidate(platformOverviewProvider);
  }

  Future<void> _appoint() async {
    if (busy) return;
    final api = ref.read(platformSessionProvider.notifier).api;
    final admin = await showDialog<PlatformAdmin>(
      context: context,
      builder: (_) => _AppointDialog(api: api),
    );
    if (admin == null || !mounted) return;
    _changed();
    showSuccess(context, context.l10n.platformAdminAppointed(admin.email));
  }

  /// Deactivating is destructive: it asks for a reason (kept in the record
  /// and shown to the admin). Reactivating only confirms.
  Future<void> _setActive(PlatformAdmin a, bool active) async {
    if (busy) return;
    final l = context.l10n;
    String reason = '';
    if (active) {
      final ok = await confirm(
        context,
        title: l.platformAdminReactivateTitle,
        message: l.platformAdminReactivateMessage(a.email),
        ok: l.platformAdminReactivate,
      );
      if (!ok || !mounted) return;
    } else {
      final r = await askPlatformReason(
        context,
        title: l.platformAdminDeactivateTitle,
        message: l.platformAdminDeactivateMessage(a.email),
        ok: l.platformAdminDeactivate,
      );
      if (r == null || !mounted) return;
      reason = r;
    }
    final api = ref.read(platformSessionProvider.notifier).api;
    final done = await runPlatform(
      () => api.setAdminActive(a.uid, active, reason: reason),
      success: active ? l.platformAdminReactivated(a.email) : l.platformAdminDeactivated(a.email),
    );
    if (done && mounted) _changed();
  }

  Widget _action(PlatformAdmin a) {
    final l = context.l10n;
    const size = Size(0, DdSizesTokens.controlSm);
    return a.active
        ? OutlinedButton.icon(
            key: ValueKey('platform-admin-deactivate-${a.uid}'),
            style: platformDangerOutlineStyle(context).copyWith(minimumSize: const WidgetStatePropertyAll(size)),
            onPressed: busy ? null : () => _setActive(a, false),
            icon: const DdIcon(DdIcons.userX, size: DdSizesTokens.iconSm),
            label: Text(l.platformAdminDeactivate),
          )
        : OutlinedButton.icon(
            key: ValueKey('platform-admin-reactivate-${a.uid}'),
            style: OutlinedButton.styleFrom(minimumSize: size),
            onPressed: busy ? null : () => _setActive(a, true),
            icon: const DdIcon(DdIcons.rotateCcw, size: DdSizesTokens.iconSm),
            label: Text(l.platformAdminReactivate),
          );
  }

  List<String> _statusLines(PlatformAdmin a) {
    final l = context.l10n;
    return [
      if (!a.active) ...[
        l.platformAdminDeactivatedAt(platformDate(a.updatedAt)),
        if ((a.deactivatedReason ?? '').isNotEmpty) l.platformReasonValue(a.deactivatedReason!),
      ],
    ];
  }

  Widget _pill(PlatformAdmin a) {
    final l = context.l10n;
    return DdStatusPill(
      label: a.active ? l.platformAdminActive : l.platformAdminInactive,
      tone: a.active ? DdTone.success : DdTone.neutral,
    );
  }

  String _sub(PlatformAdmin a) =>
      [if (a.name.isNotEmpty) a.name, context.l10n.platformAppointedAt(platformDate(a.createdAt))].join(' · ');

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    final admins = ref.watch(platformAdminsProvider);
    final email = ref.watch(platformSessionProvider).session?.email ?? '';
    final table = !DdLayout.of(context).isPhone;
    final cols = [
      PlatformCol(l.platformColEmployee, flex: 3),
      PlatformCol(l.platformColStatus, flex: 2),
      const PlatformCol('', width: 168, end: true),
    ];
    const ownerAvatar = PlatformAvatar(icon: DdIcons.award, tone: DdTone.primary);
    final ownerRow = table
        ? PlatformTableRow(
            columns: cols,
            cells: [
              Row(
                children: [
                  ownerAvatar,
                  const SizedBox(width: DdSpace.s12),
                  Flexible(child: PlatformCellText(email, sub: l.platformRoleOwnerYou)),
                ],
              ),
              DdBadge(label: l.platformMemberOwner, tone: DdTone.primary),
              const SizedBox.shrink(),
            ],
          )
        : PlatformRowCard(
            leading: ownerAvatar,
            content: PlatformItemText(title: email, lines: [l.platformRoleOwnerYou]),
          );
    return PlatformScrollPage(
      key: const ValueKey('platform-admins'),
      children: [
        PlatformHead(
          title: l.platformTabAdmins,
          subtitle: l.platformAdminsIntro,
          actions: [
            FilledButton.icon(
              key: const ValueKey('platform-appoint'),
              onPressed: busy ? null : _appoint,
              icon: const DdIcon(DdIcons.userPlus),
              label: Text(l.platformAppoint),
            ),
          ],
        ),
        PlatformListCard(
          children: [
            if (table) PlatformTableHead(cols),
            ownerRow,
            switch (admins) {
              AsyncData(:final value) when value.isEmpty => PlatformEmpty(
                key: const ValueKey('platform-admins-empty'),
                icon: DdIcons.idCard,
                compact: true,
                title: l.platformAdminsEmpty,
                message: l.platformAdminsEmptyHint,
              ),
              AsyncData(:final value) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final a in value)
                    if (table)
                      PlatformTableRow(
                        key: ValueKey('platform-admin-${a.uid}'),
                        columns: cols,
                        cells: [
                          Row(
                            children: [
                              PlatformAvatar(label: platformInitials(a.email)),
                              const SizedBox(width: DdSpace.s12),
                              Flexible(child: PlatformCellText(a.email, sub: _sub(a))),
                            ],
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _pill(a),
                              for (final s in _statusLines(a))
                                Padding(
                                  padding: const EdgeInsets.only(top: DdSpace.s2),
                                  child: Text(s, style: dd.type.caption.copyWith(color: c.textTertiary)),
                                ),
                            ],
                          ),
                          _action(a),
                        ],
                      )
                    else
                      PlatformRowCard(
                        key: ValueKey('platform-admin-${a.uid}'),
                        leading: PlatformAvatar(label: platformInitials(a.email)),
                        content: PlatformItemText(
                          title: a.email,
                          badges: [_pill(a)],
                          lines: [_sub(a), ..._statusLines(a)],
                        ),
                        trailing: _action(a),
                      ),
                ],
              ),
              AsyncError(:final error) => Padding(
                padding: const EdgeInsets.all(DdSpace.s16),
                child: PlatformErrorBox(error, onRetry: () => ref.invalidate(platformAdminsProvider)),
              ),
              _ => const PlatformLoadingRows(rows: 3),
            },
          ],
        ),
      ],
    );
  }
}

class _AppointDialog extends StatefulWidget {
  const _AppointDialog({required this.api});
  final PlatformApi api;

  @override
  State<_AppointDialog> createState() => _AppointDialogState();
}

class _AppointDialogState extends State<_AppointDialog> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _name = TextEditingController();
  bool _busy = false;
  Object? _error;

  @override
  void dispose() {
    _email.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !(_form.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final a = await widget.api.appointAdmin(_email.text.trim(), name: _name.text.trim());
      if (mounted) Navigator.pop(context, a);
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
        key: const ValueKey('platform-appoint-dialog'),
        titlePadding: platformDialogTitlePadding,
        contentPadding: platformDialogContentPadding,
        actionsPadding: platformDialogActionsPadding,
        title: PlatformDialogTitle(l.platformAppointTitle, icon: DdIcons.userPlus),
        scrollable: true,
        content: SizedBox(
          width: platformDialogWidth(context, DdSizesTokens.dialogSm + DdSpace.s40),
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PlatformDialogLead(l.platformAppointHint),
                const SizedBox(height: DdSpace.s16),
                DdTextField(
                  fieldKey: const ValueKey('platform-appoint-email'),
                  controller: _email,
                  enabled: !_busy,
                  autofocus: true,
                  keyboardType: TextInputType.emailAddress,
                  autocorrect: false,
                  textInputAction: TextInputAction.next,
                  label: l.platformEmailField,
                  prefixIcon: const Center(
                    widthFactor: 1,
                    heightFactor: 1,
                    child: DdIcon(DdIcons.mail, size: DdSizesTokens.iconSm),
                  ),
                  validator: (v) => validateSyncEmail(v, l),
                ),
                const SizedBox(height: DdSpace.s16),
                DdTextField(
                  fieldKey: const ValueKey('platform-appoint-name'),
                  controller: _name,
                  enabled: !_busy,
                  maxLength: 200,
                  counterText: null,
                  textInputAction: TextInputAction.done,
                  label: l.platformAdminName,
                  onSubmitted: (_) => _submit(),
                ),
                if (error != null) ...[const SizedBox(height: DdSpace.s8), PlatformErrorBox(error)],
              ],
            ),
          ),
        ),
        actions: platformDialogActions(context, [
          TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: Text(l.commonCancel)),
          FilledButton.icon(
            key: const ValueKey('platform-appoint-submit'),
            onPressed: _busy ? null : _submit,
            icon: _busy ? const PlatformButtonSpinner() : const DdIcon(DdIcons.userPlus),
            label: Text(l.platformAppointSubmit),
          ),
        ]),
      ),
    );
  }
}
