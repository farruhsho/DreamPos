import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database.dart';
import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../core/design/design.dart';
import '../../core/providers.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../../modules/m03_access/application/providers.dart';
import '../../modules/m16_staff/domain/staff_logic.dart';
import 'staff_providers.dart';

/// Create ([user] == null) or edit a staff member. Returns the saved user.
/// [access]: the role and discount limit of [user] (the access tables, E5
/// G2a; `staffAccessProvider`).
Future<User?> showUserFormDialog(BuildContext context, {User? user, StaffAccess? access}) => showFormDialog<User>(
  context,
  title: user == null ? context.l10n.staffNewUser : context.l10n.staffUserTitle(user.name),
  width: DdSizesTokens.dialogMd,
  child: UserForm(user: user, access: access),
);

/// Asks for a new PIN (with confirmation). Returns null if cancelled.
Future<String?> showPinDialog(BuildContext context, {required String title, String? message}) => showFormDialog<String>(
  context,
  title: title,
  width: DdSizesTokens.dialogSm,
  child: _PinForm(message: message),
);

class UserForm extends ConsumerStatefulWidget {
  const UserForm({super.key, this.user, this.access});
  final User? user;

  /// Role and discount limit of [user] when it is edited.
  final StaffAccess? access;

  @override
  ConsumerState<UserForm> createState() => _UserFormState();
}

class _UserFormState extends ConsumerState<UserForm> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.user?.name);
  late final _phone = TextEditingController(text: widget.user?.phone);
  final _pin = TextEditingController();
  final _pin2 = TextEditingController();
  late final _discount = TextEditingController(text: _pct(widget.user == null ? 0 : widget.access?.maxDiscountPercent ?? 0));
  late final _commission = TextEditingController(text: _pct(widget.user?.commissionPercent ?? 0));
  late Role _role = widget.user == null ? Role.cashier : widget.access?.role ?? Role.cashier;
  late int _plan = widget.user?.salesPlan ?? 0;
  late bool _changePin = widget.user == null;
  bool _busy = false;

  bool get _creating => widget.user == null;

  static String _pct(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString().replaceAll('.', ',');

  static double? _parsePct(String s) => s.trim().isEmpty ? 0 : double.tryParse(s.trim().replaceAll(',', '.'));

  @override
  void dispose() {
    for (final c in [_name, _phone, _pin, _pin2, _discount, _commission]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    final actor = ref.read(sessionProvider)?.user;
    if (actor == null) return;
    final input = UserInput(
      name: _name.text,
      role: _role,
      phone: _phone.text,
      pin: _changePin ? _pin.text : null,
      maxDiscountPercent: _parsePct(_discount.text) ?? 0,
      commissionPercent: _parsePct(_commission.text) ?? 0,
      salesPlan: _plan,
    );
    final err = input.validate(creating: _creating);
    if (err != null) {
      showError(context, err);
      return;
    }
    final isMe = widget.user?.id == actor.id;
    if (isMe && _role != (widget.access?.role ?? Role.cashier) && !_role.can(Perm.manageStaff)) {
      final l = context.l10n;
      final ok = await confirm(
        context,
        title: l.staffDemoteTitle,
        message: l.staffDemoteMessage(_role.labelIn(l)),
        ok: l.staffDemote,
        destructive: true,
      );
      if (!ok || !mounted) return;
    }
    setState(() => _busy = true);
    final svc = ref.read(staffServiceProvider);
    User? saved;
    final ok = await runGuarded(context, () async {
      saved = _creating
          ? await svc.create(input, actor: actor)
          : await svc.update(widget.user!.id, input, actor: actor);
    }, success: _creating ? context.l10n.staffUserAdded : context.l10n.staffChangesSaved);
    // Editing yourself: keep the live session (name, role, limits) in sync.
    if (mounted && ok && saved != null && saved!.id == ref.read(sessionProvider)?.user.id) {
      ref.read(sessionProvider.notifier).login(saved!);
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) Navigator.pop(context, saved);
  }

  void _onRole(Role r) {
    setState(() {
      final wasFull = _role == Role.owner || _role == Role.admin;
      final isFull = r == Role.owner || r == Role.admin;
      final d = _parsePct(_discount.text) ?? 0;
      // Owner/admin are not limited by default; going back to a limited role
      // drops the 100% default so a cashier does not inherit it by accident.
      if (isFull && !wasFull && d == 0) _discount.text = '100';
      if (!isFull && wasFull && d == 100) _discount.text = '0';
      _role = r;
    });
  }

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final l = context.l10n;
    final actorRole = ref.watch(sessionProvider)?.role ?? Role.cashier;
    final users = ref.watch(staffUsersProvider).value ?? const <User>[];
    final access = ref.watch(staffAccessProvider).value ?? const <String, StaffAccess>{};
    final roles = Role.values.where((r) => canAssignRole(actorRole, r) || r == _role).toList();
    final ownerGuard = widget.user == null
        ? null
        : lastOwnerGuard(users, {for (final e in access.entries) e.key: e.value.role},
            userId: widget.user!.id, newRole: Role.cashier, newActive: widget.user!.isActive);
    final roleLocked =
        widget.user != null && ((!canAssignRole(actorRole, _role) && _role == Role.owner) || ownerGuard != null);

    String? pctValidator(String? v) {
      final p = _parsePct(v ?? '');
      if (p == null) return l.commonEnterNumber;
      if (p < 0 || p > 100) return l.staffFrom0To100;
      return null;
    }

    Widget heading(String text) => Padding(
      padding: const EdgeInsets.only(bottom: DdSpace.s12),
      child: Semantics(
        header: true,
        child: Text(text, style: dd.type.heading3.copyWith(color: dd.colors.textPrimary)),
      ),
    );
    Widget divider() => Padding(
      padding: const EdgeInsets.symmetric(vertical: DdSpace.s20),
      child: Divider(height: 1, thickness: 1, color: dd.colors.borderSubtle),
    );
    // `dd-grid--2`: two columns on dialogs, one on narrow phones.
    Widget pair(Widget a, Widget b) => LayoutBuilder(
      builder: (context, box) => box.maxWidth < 420
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                a,
                const SizedBox(height: DdSpace.s12),
                b,
              ],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: a),
                const SizedBox(width: DdSpace.s16),
                Expanded(child: b),
              ],
            ),
    );

    return Form(
      key: _form,
      child: CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.enter, control: true): _submit},
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(DdSpace.s24, DdSpace.s8, DdSpace.s24, DdSpace.s20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    heading(l.commonEmployee),
                    pair(
                      DdTextField(
                        fieldKey: const ValueKey('user_name'),
                        controller: _name,
                        autofocus: true,
                        textCapitalization: TextCapitalization.words,
                        label: l.staffNameLabel,
                        validator: (v) => (v ?? '').trim().isEmpty ? l.commonEnterName : null,
                        onSubmitted: (_) => _submit(),
                      ),
                      DdTextField(
                        controller: _phone,
                        keyboardType: TextInputType.phone,
                        label: l.commonPhone,
                        hint: '+998 90 123 45 67',
                        validator: (v) {
                          final p = (v ?? '').trim();
                          if (p.isEmpty) return null;
                          return RegExp(r'^\+?[0-9\s\-()]{5,20}$').hasMatch(p) ? null : l.staffErrPhoneFormat;
                        },
                        onSubmitted: (_) => _submit(),
                      ),
                    ),
                    const SizedBox(height: DdSpace.s16),
                    Tooltip(
                      message: roleLocked ? (ownerGuard ?? l.staffOwnerRoleLocked) : '',
                      child: DdField(
                        label: l.staffRoleLabel,
                        helper: roleLocked ? ownerGuard : null,
                        helperMaxLines: 2,
                        enabled: !roleLocked,
                        child: DropdownButtonFormField<Role>(
                          isExpanded: true,
                          key: const ValueKey('user_role'),
                          initialValue: _role,
                          items: [for (final r in roles) DropdownMenuItem(value: r, child: Text(r.labelIn(l)))],
                          onChanged: roleLocked ? null : (r) => _onRole(r ?? _role),
                        ),
                      ),
                    ),
                    divider(),
                    heading(l.staffPinSection),
                    if (!_creating)
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(l.staffResetPin, style: dd.type.bodyStrong.copyWith(color: dd.colors.textPrimary)),
                        subtitle: Text(
                          l.staffResetPinHint,
                          style: dd.type.bodySm.copyWith(color: dd.colors.textTertiary),
                        ),
                        value: _changePin,
                        onChanged: (v) => setState(() => _changePin = v),
                      ),
                    if (_changePin) ...[
                      const SizedBox(height: DdSpace.s8),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: _pinField(_pin, l.staffPinLabel, key: const ValueKey('user_pin'))),
                          const SizedBox(width: DdSpace.s16),
                          Expanded(
                            child: _pinField(
                              _pin2,
                              l.staffPinRepeatLabel,
                              key: const ValueKey('user_pin2'),
                              validator: (v) => v != _pin.text ? l.staffPinMismatch : null,
                            ),
                          ),
                        ],
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: DdSpace.s6),
                        child: Text(l.staffPinHint, style: dd.type.caption.copyWith(color: dd.colors.textTertiary)),
                      ),
                    ],
                    divider(),
                    heading(l.staffLimitsSection),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: DdTextField(
                            controller: _discount,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                            label: l.staffMaxDiscount,
                            suffixText: '%',
                            helper: l.staffMaxDiscountHelper,
                            numeric: true,
                            validator: pctValidator,
                            onSubmitted: (_) => _submit(),
                          ),
                        ),
                        const SizedBox(width: DdSpace.s16),
                        Expanded(
                          child: DdTextField(
                            controller: _commission,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                            label: l.staffCommission,
                            suffixText: '%',
                            helper: l.staffCommissionHelper,
                            numeric: true,
                            validator: pctValidator,
                            onSubmitted: (_) => _submit(),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: DdSpace.s16),
                    MoneyField(
                      label: l.staffSalesPlan,
                      initial: _plan == 0 ? null : _plan,
                      helper: l.staffSalesPlanHelper,
                      onChanged: (v) => _plan = v ?? 0,
                      onSubmitted: (_) => _submit(),
                    ),
                  ],
                ),
              ),
            ),
            // `dd-dialog__footer`: ghost cancel, primary save with its hotkey.
            DecoratedBox(
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: dd.colors.borderSubtle)),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: DdSpace.s24, vertical: DdSpace.s16),
                child: OverflowBar(
                  alignment: MainAxisAlignment.end,
                  overflowAlignment: OverflowBarAlignment.end,
                  spacing: DdSpace.s8,
                  children: [
                    TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: Text(l.commonCancel)),
                    FilledButton(
                      key: const ValueKey('user_save'),
                      onPressed: _busy ? null : _submit,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_busy ? l.staffSaving : (_creating ? l.commonAdd : l.commonSave)),
                          if (!context.isCompact) ...[
                            const SizedBox(width: DdSpace.s8),
                            Text('Ctrl Enter', style: dd.type.caption.copyWith(color: dd.colors.onPrimary)),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _pinField(TextEditingController c, String label, {Key? key, String? Function(String?)? validator}) =>
      DdTextField(
        fieldKey: key,
        controller: c,
        obscureText: true,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(8)],
        label: label,
        counterText: '',
        mono: true,
        validator: (v) {
          if ((v ?? '').isEmpty) return context.l10n.staffEnterPin;
          if ((v ?? '').length < 4) return context.l10n.staffPinMin4;
          return validator?.call(v);
        },
        onSubmitted: (_) => _submit(),
      );
}

class _PinForm extends StatefulWidget {
  const _PinForm({this.message});
  final String? message;

  @override
  State<_PinForm> createState() => _PinFormState();
}

class _PinFormState extends State<_PinForm> {
  final _form = GlobalKey<FormState>();
  final _a = TextEditingController();
  final _b = TextEditingController();

  @override
  void dispose() {
    _a.dispose();
    _b.dispose();
    super.dispose();
  }

  void _ok() {
    if (_form.currentState!.validate()) Navigator.pop(context, _a.text);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final dd = context.dd;
    final fmt = [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(8)];
    return Form(
      key: _form,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(DdSpace.s24, DdSpace.s8, DdSpace.s24, DdSpace.s16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.message != null) ...[
              Text(widget.message!, style: dd.type.bodySm.copyWith(color: dd.colors.textSecondary)),
              const SizedBox(height: DdSpace.s16),
            ],
            DdTextField(
              controller: _a,
              autofocus: true,
              obscureText: true,
              keyboardType: TextInputType.number,
              inputFormatters: fmt,
              label: l.staffNewPin,
              counterText: '',
              mono: true,
              validator: (v) => (v ?? '').length < 4 ? l.staffPin4to8 : null,
            ),
            const SizedBox(height: DdSpace.s16),
            DdTextField(
              controller: _b,
              obscureText: true,
              keyboardType: TextInputType.number,
              inputFormatters: fmt,
              label: l.staffRepeatPin,
              counterText: '',
              mono: true,
              validator: (v) => v != _a.text ? l.staffPinMismatch : null,
              onSubmitted: (_) => _ok(),
            ),
            const SizedBox(height: DdSpace.s24),
            OverflowBar(
              alignment: MainAxisAlignment.end,
              overflowAlignment: OverflowBarAlignment.end,
              spacing: DdSpace.s8,
              children: [
                TextButton(onPressed: () => Navigator.pop(context), child: Text(l.commonCancel)),
                FilledButton(onPressed: _ok, child: Text(l.commonOk)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Money formatting shortcut for plan text.
String planText(int plan, [AppLocalizations? l]) => plan <= 0 ? (l ?? L.current).staffNoPlan : Money.format(plan);
