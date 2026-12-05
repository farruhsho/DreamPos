// «Подписка» of a store in the platform console (platform-plus R3): the
// tariff, the paid / trial terms and the status computed from them, «Сменить
// тариф», «Продлить», «Пробный период», «Записать оплату» (by hand, no
// payment integration), per-store feature switches and limits, whether the
// till may sell after expiry, «Магазин телефонов» (a store switch in no
// tariff), the payment contact shown to the shop, and the
// payments journal and history. Every change is one commit with its history
// entry (the rules require it); nothing is ever deleted.
//
// A store without a subscription document is «Пилот» (everything on, no
// term): the pilot shop keeps working exactly as before until the owner
// sets a tariff here.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/money.dart';
import '../../core/platform/platform_providers.dart';
import '../../core/widgets/widgets.dart';
import '../../domain/errors.dart' show BusinessException;
import '../../l10n/l10n.dart';
import 'platform_approve.dart';
import '../../l10n/subscription_labels.dart';
import 'platform_widgets.dart';

/// After a change: the store's subscription, journal, history and the list.
void platformSubscriptionChanged(WidgetRef ref, String storeId) {
  ref.invalidate(platformSubscriptionProvider(storeId));
  ref.invalidate(platformPaymentsProvider(storeId));
  ref.invalidate(platformSubscriptionLogProvider(storeId));
  ref.invalidate(platformPageSubscriptionsProvider);
}

/// Tone of a status pill.
DdTone subscriptionTone(SubStatus s) => switch (s) {
      SubStatus.pilot => DdTone.neutral,
      SubStatus.trial => DdTone.info,
      SubStatus.active => DdTone.success,
      SubStatus.grace => DdTone.warning,
      SubStatus.expired || SubStatus.blocked => DdTone.danger,
    };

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

/// The status pill of a store's subscription (list rows, store head).
class PlatformSubscriptionPill extends StatelessWidget {
  const PlatformSubscriptionPill({super.key, required this.subscription, required this.blocked, this.now});
  final StoreSubscription? subscription;
  final bool blocked;

  /// For tests; default the current time.
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final t = now ?? DateTime.now();
    final s = subscription ?? StoreSubscription.pilot;
    return DdStatusPill(
      label: subscriptionSummary(context.l10n, subscription, blocked: blocked, now: t),
      tone: subscription == null && !blocked ? DdTone.warning : subscriptionTone(s.statusAt(t, blocked: blocked)),
    );
  }
}

/// True when a store needs attention: grace, expired, or ending within
/// [SubscriptionState.warnDays] days («Истекают / просрочены» filter).
bool subscriptionNeedsAttention(StoreSubscription? sub, DateTime now) {
  if (sub == null) return false;
  final status = sub.statusAt(now);
  if (status == SubStatus.grace || status == SubStatus.expired) return true;
  final days = sub.daysLeftAt(now);
  return (status == SubStatus.active || status == SubStatus.trial) &&
      days != null &&
      days <= SubscriptionState.warnDays;
}

String _money(int amount, String currency) => '${Money.format(amount, withSymbol: false, c: const CurrencyConfig())} $currency';

int? _parseInt(String v, int min, int max) {
  final n = int.tryParse(v.trim());
  if (n == null || n < min || n > max) return null;
  return n;
}

/// The «Подписка» card of the store page.
class PlatformSubscriptionSection extends ConsumerStatefulWidget {
  const PlatformSubscriptionSection({super.key, required this.store});
  final PlatformStore store;

  @override
  ConsumerState<PlatformSubscriptionSection> createState() => _PlatformSubscriptionSectionState();
}

class _PlatformSubscriptionSectionState extends ConsumerState<PlatformSubscriptionSection> with PlatformBusy {
  String get _id => widget.store.id;
  PlatformApi get _api => ref.read(platformSessionProvider.notifier).api;

  Future<void> _change(
    String action,
    String summary,
    StoreSubscription Function(StoreSubscription s) change, {
    PlatformPaymentDraft? payment,
    String? success,
    bool createOnly = false,
  }) async {
    final l = context.l10n;
    final ok = await runPlatform(() async {
      try {
        await _api.changeSubscription(_id,
            action: action, summary: summary, change: change, payment: payment, createOnly: createOnly);
      } on PlatformSubscriptionExists {
        // Confirmed from another tab or by another admin meanwhile: show it.
        platformSubscriptionChanged(ref, _id);
        throw BusinessException(l.platformApproveAlready);
      }
    }, success: success ?? l.platformSubSaved);
    if (ok && mounted) platformSubscriptionChanged(ref, _id);
  }

  void _bad(int min, int max) => showError(context, context.l10n.platformSubInvalidNumber('$min', '$max'));

  Future<void> _tariff(StoreSubscription s) async {
    if (busy) return;
    final l = context.l10n;
    final options = {...Tariff.offered, if (s.tariff == Tariff.pilot) Tariff.pilot};
    final t = await showDialog<Tariff>(
      context: context,
      builder: (c) => SimpleDialog(
        key: const ValueKey('platform-sub-tariff-dialog'),
        title: Text(l.platformSubChangeTariff),
        children: [
          for (final t in options)
            SimpleDialogOption(
              key: ValueKey('platform-sub-tariff-${t.wire}'),
              onPressed: () => Navigator.pop(c, t),
              child: Row(
                children: [
                  DdIcon(t == s.tariff ? DdIcons.check : DdIcons.tag, size: DdSizesTokens.iconSm),
                  const SizedBox(width: DdSpace.s8),
                  Expanded(child: Text(tariffLabel(l, t))),
                ],
              ),
            ),
        ],
      ),
    );
    if (t == null || t == s.tariff || !mounted) return;
    await _change('tariff', l.platformSubLogTariff(tariffLabel(l, t)), (c) => c.copyWith(tariff: t));
  }

  Future<void> _extend(StoreSubscription s) async {
    if (busy) return;
    final l = context.l10n;
    final v = await askPlatformText(context,
        title: l.platformSubExtendTitle, label: l.platformSubMonths, initial: '1', maxLength: 2);
    if (v == null || !mounted) return;
    final months = _parseInt(v, 1, PlatformApi.maxExtendMonths);
    if (months == null) return _bad(1, PlatformApi.maxExtendMonths);
    final until = _extended(s, months);
    await _change('extend', l.platformSubLogExtend('$months', formatDate(until.toLocal())),
        (c) => c.copyWith(paidUntil: _extended(c, months)));
  }

  /// [months] after today, or after the current paid term when it is later.
  static DateTime _extended(StoreSubscription s, int months) {
    final now = DateTime.now().toUtc();
    final p = s.paidUntil;
    return addMonths(p != null && p.isAfter(now) ? p : now, months);
  }

  Future<void> _trial(StoreSubscription s) async {
    if (busy) return;
    final l = context.l10n;
    final v = await askPlatformText(context,
        title: l.platformSubTrial, label: l.platformSubTrialDays, initial: '$defaultTrialDays', maxLength: 3);
    if (v == null || !mounted) return;
    final days = _parseInt(v, 0, 365);
    if (days == null) return _bad(0, 365);
    if (days == 0) {
      await _change('trial', l.platformSubLogTrialEnd, (c) => c.copyWith(clearTrial: true));
      return;
    }
    final until = DateTime.now().toUtc().add(Duration(days: days));
    await _change('trial', l.platformSubLogTrial(formatDate(until.toLocal())), (c) => c.copyWith(trialUntil: until));
  }

  Future<void> _grace(StoreSubscription s) async {
    if (busy) return;
    final l = context.l10n;
    final v = await askPlatformText(context,
        title: l.platformSubGraceDays, label: l.platformSubGraceDays, initial: '${s.graceDays}', maxLength: 2);
    if (v == null || !mounted) return;
    final days = _parseInt(v, 0, maxGraceDays);
    if (days == null) return _bad(0, maxGraceDays);
    if (days == s.graceDays) return;
    await _change('note', l.platformSubLogGrace('$days'), (c) => c.copyWith(graceDays: days));
  }

  Future<void> _contact(StoreSubscription s) async {
    if (busy) return;
    final l = context.l10n;
    final v = await askPlatformText(context,
        title: l.platformSubContact, label: l.platformSubContact, initial: s.contact, maxLength: maxSubContactLength);
    if (v == null || v == s.contact || !mounted) return;
    await _change('note', l.platformSubLogContact(v.isEmpty ? '—' : v), (c) => c.copyWith(contact: v));
  }

  Future<void> _selling(bool allowed) async {
    final l = context.l10n;
    await _change('selling', l.platformSubLogSelling(allowed ? l.platformSubAllowed : l.platformSubForbidden),
        (c) => c.copyWith(sellWhenExpired: allowed));
  }

  /// [on] null: back to the tariff's value.
  Future<void> _feature(String id, bool? on) async {
    if (busy) return;
    final l = context.l10n;
    final name = featureLabel(l, id);
    final summary = on == null
        ? l.platformSubLogFeatureDefault(name)
        : (on ? l.platformSubLogFeatureOn(name) : l.platformSubLogFeatureOff(name));
    await _change('feature', summary, (c) {
      final f = {...c.features};
      // An override equal to the tariff is no override.
      if (on == null || on == c.tariffFeature(id)) {
        f.remove(id);
      } else {
        f[id] = on;
      }
      return c.copyWith(features: f);
    });
  }

  Future<void> _limit(StoreSubscription s, String id) async {
    if (busy) return;
    final l = context.l10n;
    final v = await askPlatformText(context,
        title: limitLabel(l, id),
        label: '${limitLabel(l, id)} (${l.platformSubLimitHint})',
        initial: s.limits.containsKey(id) ? '${s.limits[id]}' : '',
        maxLength: 4);
    if (v == null || !mounted) return;
    final n = v.isEmpty ? null : _parseInt(v, 0, 9999);
    if (v.isNotEmpty && n == null) return _bad(0, 9999);
    final shown = n == null ? l.platformSubByTariff : '$n';
    await _change('limit', l.platformSubLogLimit(limitLabel(l, id), shown), (c) {
      final m = {...c.limits};
      if (n == null) {
        m.remove(id);
      } else {
        m[id] = n;
      }
      return c.copyWith(limits: m);
    });
  }

  Future<void> _payment(StoreSubscription s) async {
    if (busy) return;
    final draft = await showDialog<PlatformPaymentDraft>(context: context, builder: (_) => const _PaymentDialog());
    if (draft == null || !mounted) return;
    final l = context.l10n;
    final summary = [
      l.platformSubLogPayment(_money(draft.amount, draft.currency), draft.method),
      if (draft.months > 0) l.platformSubLogExtend('${draft.months}', formatDate(_extended(s, draft.months).toLocal())),
    ].join('; ');
    await _change(
      'payment',
      summary,
      (c) => draft.months == 0 ? c : c.copyWith(paidUntil: _extended(c, draft.months)),
      payment: draft,
      success: l.platformSubPaymentSaved,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final sub = ref.watch(platformSubscriptionProvider(_id));
    return PlatformSectionCard(
      key: const ValueKey('platform-subscription'),
      title: l.platformSubTitle,
      subtitle: l.platformSubHint,
      padded: true,
      child: switch (sub) {
        AsyncData(:final value) => _body(context, value),
        AsyncError(:final error) =>
          PlatformErrorBox(error, onRetry: () => ref.invalidate(platformSubscriptionProvider(_id))),
        _ => const PlatformLoadingRows(rows: 3),
      },
    );
  }

  /// The platform owner's control: a store without a subscription document
  /// waits for him; confirming writes its first document (a trial of the
  /// days he chooses, a paid term, or the free pilot). Selling stops after
  /// the grace days of an ended term (`sellWhenExpired` off).
  Future<void> _approve() async {
    if (busy) return;
    final l = context.l10n;
    final a = await showDialog<PlatformApproval>(
      context: context,
      builder: (_) => PlatformApproveDialog(storeName: widget.store.name),
    );
    if (a == null || !mounted) return;
    final next = a.subscription(DateTime.now().toUtc());
    final summary = subscriptionSummary(l, next, blocked: false, now: DateTime.now());
    await _change('create', l.platformApproveLog(summary), (_) => next,
        success: l.platformApproveSaved, createOnly: true);
  }

  Widget _pending(BuildContext context) {
    final l = context.l10n;
    final dd = context.dd;
    return Column(
      key: const ValueKey('platform-sub-pending'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PlatformSubscriptionPill(subscription: null, blocked: widget.store.blocked),
        const SizedBox(height: DdSpace.s8),
        Text(l.platformApproveHint, style: dd.type.bodySm.copyWith(color: dd.colors.textSecondary)),
        const SizedBox(height: DdSpace.s12),
        FilledButton.icon(
          key: const ValueKey('platform-sub-approve'),
          onPressed: busy ? null : _approve,
          icon: const DdIcon(DdIcons.check, size: DdSizesTokens.iconSm),
          label: Text(l.platformApprove),
        ),
      ],
    );
  }

  Widget _body(BuildContext context, StoreSubscription? current) {
    if (current == null) return _pending(context);
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    final s = current;
    final now = DateTime.now();
    String date(DateTime? d) => d == null ? l.platformSubNoTerm : formatDate(d.toLocal());
    const small = Size(0, DdSizesTokens.controlSm);

    final actions = Wrap(
      spacing: DdSpace.s8,
      runSpacing: DdSpace.s8,
      children: [
        OutlinedButton.icon(
          key: const ValueKey('platform-sub-tariff'),
          style: OutlinedButton.styleFrom(minimumSize: small),
          onPressed: busy ? null : () => _tariff(s),
          icon: const DdIcon(DdIcons.tag, size: DdSizesTokens.iconSm),
          label: Text(l.platformSubChangeTariff),
        ),
        OutlinedButton.icon(
          key: const ValueKey('platform-sub-extend'),
          style: OutlinedButton.styleFrom(minimumSize: small),
          onPressed: busy ? null : () => _extend(s),
          icon: const DdIcon(DdIcons.calendar, size: DdSizesTokens.iconSm),
          label: Text(l.platformSubExtend),
        ),
        OutlinedButton.icon(
          key: const ValueKey('platform-sub-trial'),
          style: OutlinedButton.styleFrom(minimumSize: small),
          onPressed: busy ? null : () => _trial(s),
          icon: const DdIcon(DdIcons.clock, size: DdSizesTokens.iconSm),
          label: Text(l.platformSubTrial),
        ),
        FilledButton.icon(
          key: const ValueKey('platform-sub-payment'),
          style: FilledButton.styleFrom(minimumSize: small),
          onPressed: busy ? null : () => _payment(s),
          icon: const DdIcon(DdIcons.wallet, size: DdSizesTokens.iconSm),
          label: Text(l.platformSubRecordPayment),
        ),
      ],
    );

    final caption = dd.type.caption.copyWith(color: c.textTertiary);
    Widget sectionLabel(String t) => Padding(
          padding: const EdgeInsets.only(top: DdSpace.s16, bottom: DdSpace.s4),
          child: Text(t, style: dd.type.label.copyWith(color: c.textSecondary)),
        );

    final features = [
      for (final id in SubFeature.all)
        Padding(
          key: ValueKey('platform-sub-feature-$id'),
          padding: const EdgeInsets.symmetric(vertical: DdSpace.s2),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(featureLabel(l, id), style: dd.type.bodySm.copyWith(color: c.textPrimary)),
                    Text(s.features.containsKey(id) ? l.platformSubOverridden : l.platformSubByTariff, style: caption),
                  ],
                ),
              ),
              if (s.features.containsKey(id))
                TextButton(
                  key: ValueKey('platform-sub-feature-reset-$id'),
                  style: TextButton.styleFrom(minimumSize: small),
                  onPressed: busy ? null : () => _feature(id, null),
                  child: Text(l.platformSubByTariff),
                ),
              Switch(
                key: ValueKey('platform-sub-feature-switch-$id'),
                value: s.feature(id),
                onChanged: busy ? null : (v) => _feature(id, v),
              ),
            ],
          ),
        ),
    ];

    final limits = [
      for (final id in SubLimit.all)
        Row(
          key: ValueKey('platform-sub-limit-$id'),
          children: [
            Expanded(child: PlatformFact(limitLabel(l, id), s.limit(id) == null ? l.platformSubUnlimited : '${s.limit(id)}')),
            IconButton(
              key: ValueKey('platform-sub-limit-edit-$id'),
              tooltip: l.platformSubEdit,
              onPressed: busy ? null : () => _limit(s, id),
              icon: const DdIcon(DdIcons.pencil, size: DdSizesTokens.iconSm),
            ),
          ],
        ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: DdSpace.s8,
          runSpacing: DdSpace.s4,
          children: [
            PlatformSubscriptionPill(subscription: current, blocked: widget.store.blocked, now: now),
          ],
        ),
        const SizedBox(height: DdSpace.s8),
        PlatformFact(l.platformSubTariff, tariffLabel(l, s.tariff)),
        PlatformFact(l.platformSubStatus, subStatusLabel(l, s.statusAt(now, blocked: widget.store.blocked))),
        PlatformFact(l.platformSubPaidUntil, date(s.paidUntil)),
        PlatformFact(l.platformSubTrialUntil, s.trialUntil == null ? '—' : date(s.trialUntil)),
        Row(
          children: [
            Expanded(child: PlatformFact(l.platformSubGraceDays, '${s.graceDays}')),
            IconButton(
              key: const ValueKey('platform-sub-grace-edit'),
              tooltip: l.platformSubEdit,
              onPressed: busy ? null : () => _grace(s),
              icon: const DdIcon(DdIcons.pencil, size: DdSizesTokens.iconSm),
            ),
          ],
        ),
        Row(
          children: [
            Expanded(child: PlatformFact(l.platformSubContact, s.contact.isEmpty ? '—' : s.contact)),
            IconButton(
              key: const ValueKey('platform-sub-contact-edit'),
              tooltip: l.platformSubEdit,
              onPressed: busy ? null : () => _contact(s),
              icon: const DdIcon(DdIcons.pencil, size: DdSizesTokens.iconSm),
            ),
          ],
        ),
        SwitchListTile(
          key: const ValueKey('platform-sub-selling'),
          contentPadding: EdgeInsets.zero,
          title: Text(l.platformSubSelling, style: dd.type.bodySm.copyWith(color: c.textPrimary)),
          subtitle: Text(l.platformSubSellingHint, style: caption),
          value: s.sellWhenExpired,
          onChanged: busy ? null : _selling,
        ),
        // «Магазин телефонов»: the platform owner's own switch for this
        // store (in no tariff, so never «По тарифу» and not in «Функции»).
        SwitchListTile(
          key: const ValueKey('platform-sub-phone-shop'),
          contentPadding: EdgeInsets.zero,
          title: Text(featureLabel(l, SubFeature.phoneShop), style: dd.type.bodySm.copyWith(color: c.textPrimary)),
          subtitle: Text(l.platformSubPhoneShopHint, style: caption),
          value: s.feature(SubFeature.phoneShop),
          onChanged: busy ? null : (v) => _feature(SubFeature.phoneShop, v),
        ),
        const SizedBox(height: DdSpace.s8),
        actions,
        sectionLabel(l.platformSubFeatures),
        Text(l.platformSubFeaturesHint, style: caption),
        ...features,
        sectionLabel(l.platformSubLimits),
        ...limits,
        sectionLabel(l.platformSubPayments),
        _PaymentsList(storeId: _id),
        sectionLabel(l.platformSubHistory),
        _HistoryList(storeId: _id),
      ],
    );
  }
}

class _PaymentsList extends ConsumerWidget {
  const _PaymentsList({required this.storeId});
  final String storeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final dd = context.dd;
    final v = ref.watch(platformPaymentsProvider(storeId));
    return switch (v) {
      AsyncData(:final value) when value.isEmpty =>
        Text(l.platformSubPaymentsEmpty, style: dd.type.bodySm.copyWith(color: dd.colors.textTertiary)),
      AsyncData(:final value) => Column(
          key: const ValueKey('platform-sub-payments'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final p in value)
              PlatformFact(
                [
                  l.platformSubPaymentLine(formatDate((p.paidAt ?? p.createdAt ?? DateTime.now()).toLocal()), p.method),
                  if (p.comment.isNotEmpty) p.comment,
                ].join(' — '),
                [_money(p.amount, p.currency), if (p.months > 0) l.platformSubPaymentExtended('${p.months}')].join(' '),
              ),
          ],
        ),
      AsyncError(:final error) => PlatformErrorBox(error, onRetry: () => ref.invalidate(platformPaymentsProvider(storeId))),
      _ => const PlatformLoadingRows(rows: 2),
    };
  }
}

class _HistoryList extends ConsumerWidget {
  const _HistoryList({required this.storeId});
  final String storeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final dd = context.dd;
    final v = ref.watch(platformSubscriptionLogProvider(storeId));
    return switch (v) {
      AsyncData(:final value) when value.isEmpty =>
        Text(l.platformSubHistoryEmpty, style: dd.type.bodySm.copyWith(color: dd.colors.textTertiary)),
      AsyncData(:final value) => Column(
          key: const ValueKey('platform-sub-history'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final e in value) PlatformFact(platformDate(e.createdAt), e.summary),
          ],
        ),
      AsyncError(:final error) =>
        PlatformErrorBox(error, onRetry: () => ref.invalidate(platformSubscriptionLogProvider(storeId))),
      _ => const PlatformLoadingRows(rows: 2),
    };
  }
}

/// «Записать оплату»: amount, date, method, comment, months to extend by.
class _PaymentDialog extends StatefulWidget {
  const _PaymentDialog();

  @override
  State<_PaymentDialog> createState() => _PaymentDialogState();
}

class _PaymentDialogState extends State<_PaymentDialog> {
  final _amount = TextEditingController();
  final _method = TextEditingController();
  final _comment = TextEditingController();
  final _months = TextEditingController(text: '1');
  DateTime _paidAt = DateTime.now();
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    _method.dispose();
    _comment.dispose();
    _months.dispose();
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

  void _submit() {
    final l = context.l10n;
    final amount = Money.parse(_amount.text, c: const CurrencyConfig());
    final months = _parseInt(_months.text.isEmpty ? '0' : _months.text, 0, PlatformApi.maxExtendMonths);
    if (amount == null || amount < 0) return setState(() => _error = l.platformSubAmount);
    if (_method.text.trim().isEmpty) return setState(() => _error = l.platformSubMethod);
    if (months == null) {
      return setState(() => _error = l.platformSubInvalidNumber('0', '${PlatformApi.maxExtendMonths}'));
    }
    Navigator.pop(
      context,
      PlatformPaymentDraft(
        amount: amount,
        paidAt: DateTime(_paidAt.year, _paidAt.month, _paidAt.day, 12),
        method: _method.text,
        comment: _comment.text,
        months: months,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final dd = context.dd;
    return AlertDialog(
      key: const ValueKey('platform-sub-payment-dialog'),
      titlePadding: platformDialogTitlePadding,
      contentPadding: platformDialogContentPadding,
      actionsPadding: platformDialogActionsPadding,
      title: PlatformDialogTitle(l.platformSubRecordPayment, icon: DdIcons.wallet),
      scrollable: true,
      content: SizedBox(
        width: platformDialogWidth(context, DdSizesTokens.dialogSm + DdSpace.s64),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            PlatformDialogLead(l.platformSubPaymentHint),
            const SizedBox(height: DdSpace.s12),
            DdTextField(
              fieldKey: const ValueKey('platform-sub-amount'),
              controller: _amount,
              autofocus: true,
              keyboardType: TextInputType.number,
              label: l.platformSubAmount,
              suffixText: const CurrencyConfig().code,
            ),
            const SizedBox(height: DdSpace.s12),
            OutlinedButton.icon(
              key: const ValueKey('platform-sub-paid-at'),
              onPressed: _pickDate,
              icon: const DdIcon(DdIcons.calendar, size: DdSizesTokens.iconSm),
              label: Text('${l.platformSubPaidAt}: ${formatDate(_paidAt)}'),
            ),
            const SizedBox(height: DdSpace.s12),
            DdTextField(
              fieldKey: const ValueKey('platform-sub-method'),
              controller: _method,
              maxLength: PlatformApi.maxMethodLength,
              label: l.platformSubMethod,
              hint: l.platformSubMethodHint,
            ),
            const SizedBox(height: DdSpace.s12),
            DdTextField(
              fieldKey: const ValueKey('platform-sub-comment'),
              controller: _comment,
              maxLength: PlatformApi.maxCommentLength,
              label: l.platformSubComment,
            ),
            const SizedBox(height: DdSpace.s12),
            DdTextField(
              fieldKey: const ValueKey('platform-sub-months'),
              controller: _months,
              keyboardType: TextInputType.number,
              maxLength: 2,
              label: l.platformSubPaymentMonths,
            ),
            if (_error != null) ...[
              const SizedBox(height: DdSpace.s8),
              Text(_error!, key: const ValueKey('platform-sub-payment-error'), style: dd.type.bodySm.copyWith(color: dd.colors.dangerText)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l.commonCancel)),
        FilledButton(key: const ValueKey('platform-sub-payment-ok'), onPressed: _submit, child: Text(l.commonSave)),
      ],
    );
  }
}
