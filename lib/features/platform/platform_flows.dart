// The console's money actions, shared by the store page and the lists
// («Магазины», «Подписки», «Оплаты», «Обзор»): «Записать оплату»,
// «Продлить», «Подтвердить магазин».
//
// «Записать оплату» and «Продлить» write from inside their dialog: it shows
// what the term will become («Оплачено до станет 05.03.2027»), stays open
// with what was typed when the write fails, and names its operation once
// ([newPlatformOpId]) — so «Повторить» after a lost answer never records
// the payment or the extension twice (PlatformApi.changeSubscription
// `opId`).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/money.dart';
import '../../core/platform/platform_providers.dart';
import '../../core/widgets/widgets.dart';
import '../../domain/errors.dart' show BusinessException;
import '../../l10n/l10n.dart';
import '../../l10n/subscription_labels.dart';
import 'platform_approve.dart';
import 'platform_widgets.dart';

/// After a change to a store's subscription: its card, journal, history,
/// the lists and the counts.
void platformSubscriptionChanged(WidgetRef ref, String storeId) {
  ref.invalidate(platformSubscriptionProvider(storeId));
  ref.invalidate(platformPaymentsProvider(storeId));
  ref.invalidate(platformSubscriptionLogProvider(storeId));
  ref.invalidate(platformPageSubscriptionsProvider);
  ref.invalidate(platformSnapshotProvider);
}

/// «1 250 000 UZS».
String platformMoney(int amount, String currency) =>
    '${Money.format(amount, withSymbol: false, c: const CurrencyConfig())} $currency';

/// [months] after today, or after the current paid term when it is later
/// (how «Продлить» and a payment with months extend).
DateTime platformExtended(StoreSubscription s, int months, {DateTime? now}) {
  final n = (now ?? DateTime.now()).toUtc();
  final p = s.paidUntil;
  return addMonths(p != null && p.isAfter(n) ? p : n, months);
}

String _storeName(PlatformStore s, AppLocalizations l) => s.name.trim().isEmpty ? l.platformStoreNoName : s.name;

/// «Записать оплату» for [store] (confirmed: [current] is its subscription).
/// True when the payment was written.
Future<bool> showRecordPayment(BuildContext context, WidgetRef ref, PlatformStore store, StoreSubscription current) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => PlatformPaymentDialog(store: store, current: current),
  );
  if (ok == true) {
    platformSubscriptionChanged(ref, store.id);
    if (context.mounted) showSuccess(context, context.l10n.platformSubPaymentSaved);
  }
  return ok == true;
}

/// «Продлить» the paid term of [store] by whole months. True when written.
Future<bool> showExtendSubscription(
    BuildContext context, WidgetRef ref, PlatformStore store, StoreSubscription current) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => PlatformExtendDialog(store: store, current: current),
  );
  if (ok == true) {
    platformSubscriptionChanged(ref, store.id);
    if (context.mounted) showSuccess(context, context.l10n.platformSubSaved);
  }
  return ok == true;
}

/// «Подтвердить магазин» (the platform owner's control): a trial, a paid
/// term or the free pilot, and the tariff. True when written; a store
/// confirmed meanwhile (another tab or admin) is said as such.
Future<bool> showConfirmStore(BuildContext context, WidgetRef ref, PlatformStore store) async {
  final l = context.l10n;
  final a = await showDialog<PlatformApproval>(
    context: context,
    builder: (_) => PlatformApproveDialog(storeName: store.name),
  );
  if (a == null || !context.mounted) return false;
  final next = a.subscription(DateTime.now().toUtc());
  final summary = subscriptionSummary(l, next, blocked: false, now: DateTime.now());
  final api = ref.read(platformSessionProvider.notifier).api;
  try {
    await api.changeSubscription(store.id,
        action: 'create', summary: l.platformApproveLog(summary), change: (_) => next, createOnly: true, opId: newPlatformOpId());
  } on PlatformSubscriptionExists {
    platformSubscriptionChanged(ref, store.id);
    if (context.mounted) showError(context, BusinessException(l.platformApproveAlready));
    return false;
  } catch (e) {
    if (context.mounted) showError(context, e);
    return false;
  }
  platformSubscriptionChanged(ref, store.id);
  if (context.mounted) showSuccess(context, l.platformApproveSaved);
  return true;
}

/// «Бизнес · Активна · Осталось 23 дн.» of [sub] for a store that is
/// [blocked] or not, at [now]. A store without a subscription document is
/// «Ожидает подтверждения» (the platform owner's control: its tills do not
/// sell until he confirms it).
String subscriptionSummary(AppLocalizations l, StoreSubscription? sub, {required bool blocked, required DateTime now}) {
  if (sub == null && !blocked) return l.platformSubPending;
  final s = sub ?? StoreSubscription.pilot;
  final status = s.statusAt(now, blocked: blocked);
  final days = s.daysLeftAt(now);
  return [
    tariffLabel(l, s.tariff),
    if (status != SubStatus.pilot) subStatusLabel(l, status),
    if (days != null && !blocked) l.subscriptionDaysLeft('$days'),
  ].join(' · ');
}

// ---------------------------------------------------------------- dialogs

/// A console dialog that writes from inside: busy while it runs, the
/// error under the fields (and the fields kept) when it fails, closed with
/// `true` when written. [run] gets the operation id made when the dialog
/// opened.
class _OpDialogFrame extends StatelessWidget {
  const _OpDialogFrame({
    required this.dialogKey,
    required this.title,
    required this.icon,
    required this.children,
    required this.busy,
    required this.error,
    required this.submitKey,
    required this.submitLabel,
    required this.onSubmit,
  });
  final Key dialogKey;
  final String title;
  final DdIconData icon;
  final List<Widget> children;
  final bool busy;
  final Object? error;
  final Key submitKey;
  final String submitLabel;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final e = error;
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        key: dialogKey,
        titlePadding: platformDialogTitlePadding,
        contentPadding: platformDialogContentPadding,
        actionsPadding: platformDialogActionsPadding,
        title: PlatformDialogTitle(title, icon: icon),
        scrollable: true,
        content: SizedBox(
          width: platformDialogWidth(context, DdSizesTokens.dialogSm + DdSpace.s64),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              ...children,
              if (e != null) ...[
                const SizedBox(height: DdSpace.s12),
                // A write that failed: the same button sends the same
                // operation again (never twice).
                PlatformErrorBox(e, key: const ValueKey('platform-op-error')),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: busy ? null : () => Navigator.pop(context, false), child: Text(l.commonCancel)),
          FilledButton.icon(
            key: submitKey,
            onPressed: busy ? null : onSubmit,
            icon: busy ? const PlatformButtonSpinner() : DdIcon(icon, size: DdSizesTokens.iconSm),
            label: Text(e == null ? submitLabel : l.platformOpRetry),
          ),
        ],
      ),
    );
  }
}

/// The preview line under the fields: what the term becomes.
class _Preview extends StatelessWidget {
  const _Preview(this.text, {this.highlight = true});
  final String text;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    return Container(
      key: const ValueKey('platform-op-preview'),
      padding: const EdgeInsets.symmetric(horizontal: DdSpace.s12, vertical: DdSpace.s8),
      decoration: BoxDecoration(
        color: highlight ? c.primarySubtle : c.surface2,
        borderRadius: DdRadius.borderMd,
      ),
      child: Row(
        children: [
          DdIcon(DdIcons.calendarClock, size: DdSizesTokens.iconSm, color: highlight ? c.primaryText : c.textTertiary),
          const SizedBox(width: DdSpace.s8),
          Expanded(
            child: Text(text,
                style: dd.type.bodySm.copyWith(color: highlight ? c.primaryText : c.textSecondary, fontWeight: FontWeight.w500)),
          ),
        ],
      ),
    );
  }
}

/// − N + months (0 … [max]).
class _MonthsStepper extends StatelessWidget {
  const _MonthsStepper({required this.value, required this.onChanged, required this.label, this.min = 0, this.enabled = true});
  final int value;
  final int min;
  final ValueChanged<int> onChanged;
  final String label;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    const max = PlatformApi.maxExtendMonths;
    return Row(
      children: [
        Expanded(child: Text(label, style: dd.type.body.copyWith(color: c.textPrimary))),
        IconButton.outlined(
          key: const ValueKey('platform-op-months-minus'),
          tooltip: '−1',
          onPressed: enabled && value > min ? () => onChanged(value - 1) : null,
          icon: const DdIcon(DdIcons.minus, size: DdSizesTokens.iconSm),
        ),
        SizedBox(
          width: DdSpace.s48,
          child: Text('$value',
              key: const ValueKey('platform-op-months'),
              textAlign: TextAlign.center,
              style: dd.type.heading3.copyWith(color: c.textPrimary, fontFeatures: const [FontFeature.tabularFigures()])),
        ),
        IconButton.outlined(
          key: const ValueKey('platform-op-months-plus'),
          tooltip: '+1',
          onPressed: enabled && value < max ? () => onChanged(value + 1) : null,
          icon: const DdIcon(DdIcons.plus, size: DdSizesTokens.iconSm),
        ),
      ],
    );
  }
}

/// «Записать оплату»: amount, date, method (quick picks), comment, months
/// to extend by, and the resulting «Оплачено до».
class PlatformPaymentDialog extends ConsumerStatefulWidget {
  const PlatformPaymentDialog({super.key, required this.store, required this.current});
  final PlatformStore store;
  final StoreSubscription current;

  @override
  ConsumerState<PlatformPaymentDialog> createState() => _PlatformPaymentDialogState();
}

class _PlatformPaymentDialogState extends ConsumerState<PlatformPaymentDialog> {
  final _op = newPlatformOpId();
  final _amount = TextEditingController();
  final _method = TextEditingController();
  final _comment = TextEditingController();
  int _months = 1;
  DateTime _paidAt = DateTime.now();
  String? _invalid;
  Object? _error;
  bool _busy = false;

  @override
  void dispose() {
    _amount.dispose();
    _method.dispose();
    _comment.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _paidAt,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (d != null && mounted) setState(() => _paidAt = d);
  }

  Future<void> _submit() async {
    final l = context.l10n;
    final amount = Money.parse(_amount.text, c: const CurrencyConfig());
    if (amount == null || amount < 0) return setState(() => _invalid = l.platformSubAmount);
    if (_method.text.trim().isEmpty) return setState(() => _invalid = l.platformSubMethod);
    final draft = PlatformPaymentDraft(
      amount: amount,
      paidAt: DateTime(_paidAt.year, _paidAt.month, _paidAt.day, 12),
      method: _method.text,
      comment: _comment.text,
      months: _months,
    );
    final s = widget.current;
    final summary = [
      l.platformSubLogPayment(platformMoney(draft.amount, draft.currency), draft.method),
      if (draft.months > 0) l.platformSubLogExtend('${draft.months}', formatDate(platformExtended(s, draft.months).toLocal())),
    ].join('; ');
    setState(() {
      _invalid = null;
      _error = null;
      _busy = true;
    });
    try {
      await ref.read(platformSessionProvider.notifier).api.changeSubscription(
            widget.store.id,
            action: 'payment',
            summary: summary,
            change: (c) => draft.months == 0 ? c : c.copyWith(paidUntil: platformExtended(c, draft.months)),
            payment: draft,
            opId: _op,
          );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final dd = context.dd;
    final until = platformExtended(widget.current, _months);
    final methods = [l.platformPayMethodCash, l.platformPayMethodTransfer, l.platformPayMethodCard];
    return _OpDialogFrame(
      dialogKey: const ValueKey('platform-sub-payment-dialog'),
      title: l.platformSubRecordPayment,
      icon: DdIcons.wallet,
      busy: _busy,
      error: _error,
      submitKey: const ValueKey('platform-sub-payment-ok'),
      submitLabel: l.commonSave,
      onSubmit: _submit,
      children: [
        PlatformDialogLead(l.platformPayFor(_storeName(widget.store, l))),
        const SizedBox(height: DdSpace.s4),
        Text(l.platformSubPaymentHint, style: dd.type.bodySm.copyWith(color: dd.colors.textTertiary)),
        const SizedBox(height: DdSpace.s12),
        DdTextField(
          fieldKey: const ValueKey('platform-sub-amount'),
          controller: _amount,
          enabled: !_busy,
          autofocus: true,
          keyboardType: TextInputType.number,
          label: l.platformSubAmount,
          suffixText: const CurrencyConfig().code,
        ),
        const SizedBox(height: DdSpace.s12),
        OutlinedButton.icon(
          key: const ValueKey('platform-sub-paid-at'),
          onPressed: _busy ? null : _pickDate,
          icon: const DdIcon(DdIcons.calendar, size: DdSizesTokens.iconSm),
          label: Text('${l.platformSubPaidAt}: ${formatDate(_paidAt)}'),
        ),
        const SizedBox(height: DdSpace.s12),
        DdTextField(
          fieldKey: const ValueKey('platform-sub-method'),
          controller: _method,
          enabled: !_busy,
          maxLength: PlatformApi.maxMethodLength,
          label: l.platformSubMethod,
          hint: l.platformSubMethodHint,
        ),
        Wrap(
          spacing: DdSpace.s6,
          runSpacing: DdSpace.s6,
          children: [
            for (var i = 0; i < methods.length; i++)
              ActionChip(
                key: ValueKey('platform-pay-method-$i'),
                label: Text(methods[i]),
                onPressed: _busy ? null : () => setState(() => _method.text = methods[i]),
              ),
          ],
        ),
        const SizedBox(height: DdSpace.s12),
        DdTextField(
          fieldKey: const ValueKey('platform-sub-comment'),
          controller: _comment,
          enabled: !_busy,
          maxLength: PlatformApi.maxCommentLength,
          label: l.platformSubComment,
        ),
        const SizedBox(height: DdSpace.s8),
        _MonthsStepper(
          value: _months,
          enabled: !_busy,
          label: l.platformSubPaymentMonths,
          onChanged: (v) => setState(() => _months = v),
        ),
        const SizedBox(height: DdSpace.s8),
        _Preview(
          _months == 0 ? l.platformPayTermUnchanged : l.platformPayTermUntil(formatDate(until.toLocal())),
          highlight: _months > 0,
        ),
        if (_invalid != null) ...[
          const SizedBox(height: DdSpace.s8),
          Text(_invalid!,
              key: const ValueKey('platform-sub-payment-error'),
              style: dd.type.bodySm.copyWith(color: dd.colors.dangerText)),
        ],
      ],
    );
  }
}

/// «Продлить»: whole months, from today or from the end of the paid term
/// when it is later, with the resulting «Оплачено до».
class PlatformExtendDialog extends ConsumerStatefulWidget {
  const PlatformExtendDialog({super.key, required this.store, required this.current});
  final PlatformStore store;
  final StoreSubscription current;

  @override
  ConsumerState<PlatformExtendDialog> createState() => _PlatformExtendDialogState();
}

class _PlatformExtendDialogState extends ConsumerState<PlatformExtendDialog> {
  final _op = newPlatformOpId();
  int _months = 1;
  Object? _error;
  bool _busy = false;

  Future<void> _submit() async {
    final l = context.l10n;
    final months = _months;
    final until = platformExtended(widget.current, months);
    setState(() {
      _error = null;
      _busy = true;
    });
    try {
      await ref.read(platformSessionProvider.notifier).api.changeSubscription(
            widget.store.id,
            action: 'extend',
            summary: l.platformSubLogExtend('$months', formatDate(until.toLocal())),
            change: (c) => c.copyWith(paidUntil: platformExtended(c, months)),
            opId: _op,
          );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final until = platformExtended(widget.current, _months);
    return _OpDialogFrame(
      dialogKey: const ValueKey('platform-sub-extend-dialog'),
      title: l.platformSubExtendTitle,
      icon: DdIcons.calendar,
      busy: _busy,
      error: _error,
      submitKey: const ValueKey('platform-sub-extend-ok'),
      submitLabel: l.platformSubExtend,
      onSubmit: _submit,
      children: [
        PlatformDialogLead(l.platformPayFor(_storeName(widget.store, l))),
        const SizedBox(height: DdSpace.s4),
        Text(l.platformSubExtendHint, style: context.dd.type.bodySm.copyWith(color: context.dd.colors.textTertiary)),
        const SizedBox(height: DdSpace.s12),
        _MonthsStepper(
          value: _months,
          min: 1,
          enabled: !_busy,
          label: l.platformSubMonths,
          onChanged: (v) => setState(() => _months = v),
        ),
        const SizedBox(height: DdSpace.s8),
        _Preview(l.platformPayTermUntil(formatDate(until.toLocal()))),
      ],
    );
  }
}
