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
import '../../core/platform/platform_providers.dart';
import '../../core/widgets/widgets.dart';
import '../../domain/errors.dart' show BusinessException;
import '../../l10n/l10n.dart';
import 'platform_flows.dart';
import '../../l10n/subscription_labels.dart';
import 'platform_widgets.dart';

export 'platform_flows.dart';

/// Tone of a status pill.
DdTone subscriptionTone(SubStatus s) => switch (s) {
      SubStatus.pilot => DdTone.neutral,
      SubStatus.trial => DdTone.info,
      SubStatus.active => DdTone.success,
      SubStatus.grace => DdTone.warning,
      SubStatus.expired || SubStatus.blocked => DdTone.danger,
    };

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

/// The store's feature overrides after switching [id] to [on] (null: back to
/// the tariff; an override equal to the tariff is no override). The platform
/// owner's store switches ([SubFeature.storeSwitches], «Магазин телефонов»)
/// are always written, false included, and never removed: registers keep a
/// switch on until they read an explicit false (a missing key may be a
/// console of 1.1.8 or older that dropped it, `keepStoreSwitches`).
Map<String, bool> platformFeaturesAfter(StoreSubscription s, String id, bool? on) {
  final f = {...s.features};
  if (SubFeature.storeSwitches.contains(id)) {
    f[id] = on ?? false;
  } else if (on == null || on == s.tariffFeature(id)) {
    f.remove(id);
  } else {
    f[id] = on;
  }
  return f;
}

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
    // Taken before the write: the store page may be left meanwhile (the
    // menu stays usable), the console is refreshed all the same.
    final container = ProviderScope.containerOf(context, listen: false);
    final ok = await runPlatform(() async {
      try {
        await _api.changeSubscription(_id,
            action: action, summary: summary, change: change, payment: payment, createOnly: createOnly);
      } on PlatformSubscriptionExists {
        // Confirmed from another tab or by another admin meanwhile: show it.
        platformSubscriptionChanged(container, _id);
        throw BusinessException(l.platformApproveAlready);
      }
    }, success: success ?? l.platformSubSaved);
    if (ok) platformSubscriptionChanged(container, _id);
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
    await showExtendSubscription(context, widget.store, s);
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
    await _change('feature', summary, (c) => c.copyWith(features: platformFeaturesAfter(c, id, on)));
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
    await showRecordPayment(context, widget.store, s);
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
    await showConfirmStore(context, widget.store);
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
                  l.platformSubPaymentLine(
                      formatDate((p.paidAt ?? p.createdAt ?? DateTime.now()).toLocal()), platformPaymentMethodLabel(l, p.method)),
                  if (p.comment.isNotEmpty) p.comment,
                ].join(' — '),
                [platformMoney(p.amount, p.currency), if (p.months > 0) l.platformSubPaymentExtended('${p.months}')].join(' '),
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
