// The console's money actions, shared by the store page and the lists
// («Магазины», «Подписки», «Оплаты», «Обзор»): «Записать оплату»,
// «Продлить», «Подтвердить магазин».
//
// «Записать оплату» and «Продлить» write from inside their dialog: it reads
// the store's subscription when it opens and shows what the term will
// become («Оплачено до станет 05.03.2027»), and names its operation once
// ([newPlatformOpId]) — so «Отправить ещё раз» after a lost answer never
// records the payment or the extension twice (PlatformApi.changeSubscription
// `opId`). After a failed attempt the dialog keeps what was sent and locks
// it: only «Отправить ещё раз» (the same operation) and «Отмена» remain.
// «Отмена» then refreshes the store and the lists (the write may have
// landed) and says to check the store's journal before entering it again.
//
// A flow runs once per store at a time (a double tap opens one dialog), and
// refreshes through the provider container taken before it started: a page
// left meanwhile (another menu item, the window resized) never keeps the old
// figures.
import 'dart:async' show unawaited;
import 'dart:math' as math;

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
/// the lists and the counts. Through [container] (taken before the write),
/// so it holds whatever page started it.
void platformSubscriptionChanged(ProviderContainer container, String storeId) {
  container.invalidate(platformSubscriptionProvider(storeId));
  container.invalidate(platformPaymentsProvider(storeId));
  container.invalidate(platformSubscriptionLogProvider(storeId));
  container.invalidate(platformPageSubscriptionsProvider);
  container.invalidate(platformSnapshotProvider);
}

/// «1 250 000 UZS»: grouped with no-break spaces and a no-break space
/// before the currency, so a line never ends in «0» over a lone «UZS».
String platformMoney(int amount, String currency) =>
    '${Money.format(amount, withSymbol: false, c: const CurrencyConfig())}\u00A0$currency';

/// The quick picks of «Записать оплату» (Наличные · Перевод · Карта) in
/// every UI language, keyed by their lower case, to the Russian word's
/// lower case. The method is the text it was written with (a payment
/// recorded from an uz console says «Naqd pul»): the console groups and
/// shows the quick picks as one method in its own language, not «Наличные»
/// and «Cash» as two.
final Map<String, String> _quickMethods = () {
  final ru = L.of('ru');
  final out = <String, String>{};
  for (final lang in supportedLanguageCodes) {
    final l = L.of(lang);
    out[l.platformPayMethodCash.trim().toLowerCase()] = ru.platformPayMethodCash.toLowerCase();
    out[l.platformPayMethodTransfer.trim().toLowerCase()] = ru.platformPayMethodTransfer.toLowerCase();
    out[l.platformPayMethodCard.trim().toLowerCase()] = ru.platformPayMethodCard.toLowerCase();
  }
  return out;
}();

/// The key a payment method is grouped and filtered by: a quick pick in
/// any language is the Russian word's lower case, anything else its own.
String platformMethodKey(String m) {
  final k = m.trim().toLowerCase();
  return _quickMethods[k] ?? k;
}

/// A payment method as the console shows it: a quick pick in the UI
/// language of [l] (whatever language it was written in), anything else as
/// written.
String platformPaymentMethodLabel(AppLocalizations l, String method) {
  final ru = L.of('ru');
  return switch (platformMethodKey(method)) {
    final k when k == ru.platformPayMethodCash.toLowerCase() => l.platformPayMethodCash,
    final k when k == ru.platformPayMethodTransfer.toLowerCase() => l.platformPayMethodTransfer,
    final k when k == ru.platformPayMethodCard.toLowerCase() => l.platformPayMethodCard,
    _ => method.trim(),
  };
}

/// [months] after today, or after the current paid term when it is later
/// (how «Продлить» and a payment with months extend).
DateTime platformExtended(StoreSubscription s, int months, {DateTime? now}) {
  final n = (now ?? DateTime.now()).toUtc();
  final p = s.paidUntil;
  return addMonths(p != null && p.isAfter(n) ? p : n, months);
}

String _storeName(PlatformStore s, AppLocalizations l) => s.name.trim().isEmpty ? l.platformStoreNoName : s.name;

/// Stores a flow of this file runs for: a second call for the same store
/// (a double tap, a second button) is ignored until it ends.
final _running = <String>{};

/// Runs [flow] unless one already runs for [storeId] (then false).
Future<bool> _once(String storeId, Future<bool> Function() flow) async {
  if (!_running.add(storeId)) return false;
  try {
    return await flow();
  } finally {
    _running.remove(storeId);
  }
}

/// How a write dialog ended.
enum _Outcome {
  written,

  /// Closed after a failed attempt: the write may have landed (a lost
  /// answer), or not.
  unsure,
}

/// A write dialog of [store]: refreshes what the console shows of it when
/// it was written or may have been, then says so ([written] / [unsure]).
Future<bool> _writeDialog(
  BuildContext context,
  PlatformStore store,
  Widget dialog, {
  required String title,
  required String written,
  required String unsure,
}) {
  final container = ProviderScope.containerOf(context, listen: false);
  return _once(store.id, () async {
    final r = await showDialog<_Outcome>(context: context, builder: (_) => dialog);
    if (r != null) platformSubscriptionChanged(container, store.id);
    if (!context.mounted) return r == _Outcome.written;
    switch (r) {
      case _Outcome.written:
        showSuccess(context, written);
      case _Outcome.unsure:
        await showDialog<void>(context: context, builder: (_) => _UnsureDialog(title: title, message: unsure));
      case null:
        break;
    }
    return r == _Outcome.written;
  });
}

/// «Записать оплату» for [store] (confirmed: [current] is its subscription
/// as the list knows it; the dialog reads the store's own). True when the
/// payment was written.
Future<bool> showRecordPayment(BuildContext context, PlatformStore store, StoreSubscription current) {
  final l = context.l10n;
  return _writeDialog(context, store, PlatformPaymentDialog(store: store, current: current),
      title: l.platformSubRecordPayment, written: l.platformSubPaymentSaved, unsure: l.platformOpUnsurePayment);
}

/// «Продлить» the paid term of [store] by whole months. True when written.
Future<bool> showExtendSubscription(BuildContext context, PlatformStore store, StoreSubscription current) {
  final l = context.l10n;
  return _writeDialog(context, store, PlatformExtendDialog(store: store, current: current),
      title: l.platformSubExtendTitle, written: l.platformSubSaved, unsure: l.platformOpUnsureExtend);
}

/// «Подтвердить магазин» (the platform owner's control): a trial, a paid
/// term or the free pilot, and the tariff. True when written; a store
/// confirmed meanwhile (another tab or admin) is said as such. While it
/// writes, a progress dialog covers the console (nothing can be tapped
/// twice or left half-way); a second call for the same store is ignored.
Future<bool> showConfirmStore(BuildContext context, PlatformStore store) {
  final container = ProviderScope.containerOf(context, listen: false);
  final l = context.l10n;
  return _once(store.id, () async {
    final a = await showDialog<PlatformApproval>(
      context: context,
      builder: (_) => PlatformApproveDialog(storeName: store.name),
    );
    if (a == null || !context.mounted) return false;
    final next = a.subscription(DateTime.now().toUtc());
    final summary = subscriptionSummary(l, next, blocked: false, now: DateTime.now());
    final api = container.read(platformSessionProvider.notifier).api;
    final nav = Navigator.of(context, rootNavigator: true);
    final progress = DialogRoute<void>(
      context: context,
      barrierDismissible: false,
      themes: InheritedTheme.capture(from: context, to: null),
      builder: (_) => _ProgressDialog(text: l.platformApproveSaving),
    );
    unawaited(nav.push(progress));
    Object? failed;
    try {
      await api.changeSubscription(store.id,
          action: 'create', summary: l.platformApproveLog(summary), change: (_) => next, createOnly: true, opId: newPlatformOpId());
    } on PlatformSubscriptionExists {
      failed = BusinessException(l.platformApproveAlready);
    } catch (e) {
      failed = e;
    } finally {
      if (progress.isActive) nav.removeRoute(progress);
    }
    final error = failed;
    // Written, confirmed meanwhile, or unknown (a lost answer): show what is
    // there now.
    if (error == null || error is BusinessException || platformIsOffline(error)) {
      platformSubscriptionChanged(container, store.id);
    }
    if (!context.mounted) return error == null;
    if (error == null) {
      showSuccess(context, l.platformApproveSaved);
    } else {
      showError(context, error);
    }
    return error == null;
  });
}

/// «Бизнес · Активна · Осталось 23 дн.» of [sub] for a store that is
/// [blocked] or not, at [now]. A store without a subscription document
/// «Ждёт подтверждения» (the platform owner's control: its tills do not
/// sell until he confirms it) — the word of the «Магазины» pill — blocked
/// or not: it is not on the pilot. A grace period counts the days the
/// payment is late («просрочено 4 дн.», as «Подписки» and «Обзор» say),
/// not the grace days left, which read as paid time.
String subscriptionSummary(AppLocalizations l, StoreSubscription? sub, {required bool blocked, required DateTime now}) {
  if (sub == null) {
    return [l.platformRegistryStatusPending, if (blocked) subStatusLabel(l, SubStatus.blocked)].join(' · ');
  }
  final s = sub;
  final status = s.statusAt(now, blocked: blocked);
  final end = s.endsAt;
  final String? days = switch (status) {
    _ when blocked => null,
    SubStatus.grace when end != null =>
      l.platformSubsOverdue('${math.max(0, now.toUtc().difference(end.toUtc()).inDays)}'),
    _ => switch (s.daysLeftAt(now)) { null => null, final d => l.subscriptionDaysLeft('$d') },
  };
  return [
    tariffLabel(l, s.tariff),
    if (status != SubStatus.pilot) subStatusLabel(l, status),
    ?days,
  ].join(' · ');
}

// ---------------------------------------------------------------- dialogs

/// «Подтверждаем магазин…» over the console while «Подтвердить» writes:
/// nothing to tap, nothing to close (closed by the flow).
class _ProgressDialog extends StatelessWidget {
  const _ProgressDialog({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    return PopScope(
      canPop: false,
      child: AlertDialog(
        key: const ValueKey('platform-op-progress'),
        contentPadding: const EdgeInsets.all(DdSpace.s24),
        content: SizedBox(
          width: platformDialogWidth(context, DdSizesTokens.dialogSm),
          child: Row(
            children: [
              const SizedBox.square(
                dimension: DdSizesTokens.iconMd,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: DdSpace.s16),
              Expanded(child: Text(text, style: dd.type.body.copyWith(color: dd.colors.textPrimary))),
            ],
          ),
        ),
      ),
    );
  }
}

/// After «Отмена» of a write that failed: it may have landed; the store's
/// journal says.
class _UnsureDialog extends StatelessWidget {
  const _UnsureDialog({required this.title, required this.message});
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    return AlertDialog(
      key: const ValueKey('platform-op-unsure'),
      titlePadding: platformDialogTitlePadding,
      contentPadding: platformDialogContentPadding,
      actionsPadding: platformDialogActionsPadding,
      title: PlatformDialogTitle(title, icon: DdIcons.info, tone: DdTone.warning),
      content: SizedBox(
        width: platformDialogWidth(context, DdSizesTokens.dialogSm + DdSpace.s64),
        child: Text(message, style: dd.type.body.copyWith(color: dd.colors.textSecondary)),
      ),
      actions: [
        FilledButton(
          key: const ValueKey('platform-op-unsure-ok'),
          onPressed: () => Navigator.pop(context),
          child: Text(context.l10n.commonOk),
        ),
      ],
    );
  }
}

/// A console dialog that writes from inside: busy while it runs, the
/// error under the fields when it fails (the fields locked: [onSubmit]
/// then sends the same operation again), closed with [_Outcome.written]
/// when written. After a failed attempt every way out (Отмена, Esc, the
/// barrier, back) closes it with [_Outcome.unsure].
class _OpDialogFrame extends StatelessWidget {
  const _OpDialogFrame({
    required this.dialogKey,
    required this.title,
    required this.icon,
    required this.children,
    required this.busy,
    required this.failed,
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

  /// An attempt failed (its outcome is unknown).
  final bool failed;
  final Object? error;
  final Key submitKey;
  final String submitLabel;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final e = error;
    return PopScope<_Outcome>(
      canPop: !busy && !failed,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !busy && failed) Navigator.pop(context, _Outcome.unsure);
      },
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
        actions: platformDialogActions(context, [
          TextButton(
            key: const ValueKey('platform-op-cancel'),
            onPressed: busy ? null : () => Navigator.pop(context, failed ? _Outcome.unsure : null),
            child: Text(l.commonCancel),
          ),
          FilledButton.icon(
            key: submitKey,
            onPressed: busy ? null : onSubmit,
            icon: busy ? const PlatformButtonSpinner() : DdIcon(icon, size: DdSizesTokens.iconSm),
            label: Text(failed ? l.platformOpRetry : submitLabel),
          ),
        ]),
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
  const _MonthsStepper(
      {required this.value, required this.onChanged, required this.label, this.hint, this.min = 0, this.enabled = true});
  final int value;
  final int min;
  final ValueChanged<int> onChanged;
  final String label;

  /// A line under the label («0 — не продлевать»): the label stays short
  /// beside the −/+ (it once wrapped to three lines on a phone).
  final String? hint;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    const max = PlatformApi.maxExtendMonths;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label, style: dd.type.body.copyWith(color: c.textPrimary)),
              if (hint != null) Text(hint!, style: dd.type.caption.copyWith(color: c.textTertiary)),
            ],
          ),
        ),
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

/// What both write dialogs share: one operation id for the dialog's life,
/// the store's subscription read when it opens (until it arrives, or when
/// it cannot be read, the copy of the list that opened it), busy / error,
/// and the lock after a failed attempt.
mixin _OpDialogState<W extends ConsumerStatefulWidget> on ConsumerState<W> {
  final op = newPlatformOpId();
  StoreSubscription? _fresh;
  Object? error;
  bool busy = false;

  /// An attempt failed: what was sent is kept and locked, so «Отправить ещё
  /// раз» sends exactly that again (an edited value would be dropped by the
  /// operation id).
  bool failed = false;

  PlatformStore get store;
  StoreSubscription get listed;

  /// The store's subscription now (as fresh as the dialog knows).
  StoreSubscription get current => _fresh ?? listed;

  bool get editable => !busy && !failed;

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    try {
      final s = await ref.read(platformSessionProvider.notifier).api.subscription(store.id);
      if (s != null && mounted) setState(() => _fresh = s);
    } catch (_) {
      // Offline: the list's copy stays; the write reads the document anyway.
    }
  }

  /// Sends [write] (named [op]); closes the dialog when it was written.
  Future<void> send(Future<void> Function(PlatformApi api) write) async {
    setState(() {
      error = null;
      busy = true;
    });
    try {
      await write(ref.read(platformSessionProvider.notifier).api);
      if (mounted) Navigator.pop(context, _Outcome.written);
    } catch (e) {
      if (mounted) {
        setState(() {
          error = e;
          failed = true;
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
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

class _PlatformPaymentDialogState extends ConsumerState<PlatformPaymentDialog> with _OpDialogState {
  final _amount = TextEditingController();
  final _method = TextEditingController();
  final _comment = TextEditingController();
  int _months = 1;
  DateTime _paidAt = DateTime.now();
  String? _invalid;

  /// What the first attempt sent (every retry sends it again).
  PlatformPaymentDraft? _sent;

  @override
  PlatformStore get store => widget.store;
  @override
  StoreSubscription get listed => widget.current;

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
    var draft = _sent;
    if (draft == null) {
      final amount = Money.parse(_amount.text, c: const CurrencyConfig());
      if (amount == null || amount < 0) return setState(() => _invalid = l.platformSubAmount);
      if (_method.text.trim().isEmpty) return setState(() => _invalid = l.platformSubMethod);
      draft = PlatformPaymentDraft(
        amount: amount,
        paidAt: DateTime(_paidAt.year, _paidAt.month, _paidAt.day, 12),
        method: _method.text,
        comment: _comment.text,
        months: _months,
      );
      setState(() => _invalid = null);
    }
    final d = draft;
    _sent = d;
    await send((api) => api.changeSubscription(
          widget.store.id,
          action: 'payment',
          // From the document read in the transaction: the date written.
          summaryOf: (_, next) => [
            l.platformSubLogPayment(platformMoney(d.amount, d.currency), d.method),
            if (d.months > 0 && next.paidUntil != null)
              l.platformSubLogExtend('${d.months}', formatDate(next.paidUntil!.toLocal())),
          ].join('; '),
          change: (c) => d.months == 0 ? c : c.copyWith(paidUntil: platformExtended(c, d.months)),
          payment: d,
          opId: op,
        ));
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final dd = context.dd;
    final until = platformExtended(current, _months);
    final methods = [l.platformPayMethodCash, l.platformPayMethodTransfer, l.platformPayMethodCard];
    final edit = editable;
    return _OpDialogFrame(
      dialogKey: const ValueKey('platform-sub-payment-dialog'),
      title: l.platformSubRecordPayment,
      icon: DdIcons.wallet,
      busy: busy,
      failed: failed,
      error: error,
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
          enabled: !busy,
          readOnly: failed,
          autofocus: true,
          keyboardType: TextInputType.number,
          label: l.platformSubAmount,
          suffixText: const CurrencyConfig().code,
        ),
        const SizedBox(height: DdSpace.s12),
        OutlinedButton.icon(
          key: const ValueKey('platform-sub-paid-at'),
          onPressed: edit ? _pickDate : null,
          icon: const DdIcon(DdIcons.calendar, size: DdSizesTokens.iconSm),
          label: Text('${l.platformSubPaidAt}: ${formatDate(_paidAt)}'),
        ),
        const SizedBox(height: DdSpace.s12),
        DdTextField(
          fieldKey: const ValueKey('platform-sub-method'),
          controller: _method,
          enabled: !busy,
          readOnly: failed,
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
                onPressed: edit ? () => setState(() => _method.text = methods[i]) : null,
              ),
          ],
        ),
        const SizedBox(height: DdSpace.s12),
        DdTextField(
          fieldKey: const ValueKey('platform-sub-comment'),
          controller: _comment,
          enabled: !busy,
          readOnly: failed,
          maxLength: PlatformApi.maxCommentLength,
          label: l.platformSubComment,
        ),
        const SizedBox(height: DdSpace.s8),
        _MonthsStepper(
          value: _months,
          enabled: edit,
          label: l.platformSubPaymentMonths,
          hint: l.platformSubPaymentMonthsHint,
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

class _PlatformExtendDialogState extends ConsumerState<PlatformExtendDialog> with _OpDialogState {
  int _months = 1;

  /// The months the first attempt sent (every retry sends them again).
  int? _sent;

  @override
  PlatformStore get store => widget.store;
  @override
  StoreSubscription get listed => widget.current;

  Future<void> _submit() async {
    final l = context.l10n;
    final months = _sent ??= _months;
    await send((api) => api.changeSubscription(
          widget.store.id,
          action: 'extend',
          summaryOf: (_, next) => l.platformSubLogExtend('$months', formatDate(next.paidUntil!.toLocal())),
          change: (c) => c.copyWith(paidUntil: platformExtended(c, months)),
          opId: op,
        ));
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final until = platformExtended(current, _months);
    return _OpDialogFrame(
      dialogKey: const ValueKey('platform-sub-extend-dialog'),
      title: l.platformSubExtendTitle,
      icon: DdIcons.calendar,
      busy: busy,
      failed: failed,
      error: error,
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
          enabled: editable,
          label: l.platformSubMonths,
          onChanged: (v) => setState(() => _months = v),
        ),
        const SizedBox(height: DdSpace.s8),
        _Preview(l.platformPayTermUntil(formatDate(until.toLocal()))),
      ],
    );
  }
}
