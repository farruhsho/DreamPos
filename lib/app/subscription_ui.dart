// Platform-plus R3 in the shop's UI: what a store sees of its subscription.
//
//  * A screen of a feature outside the tariff stays open with a strip «… не
//    входит в ваш тариф: новые записи недоступны» (the tariff that has it,
//    who to contact): existing customers and their debts, warranty claims,
//    purchase orders stay visible and can be finished (debt repayment,
//    closing a claim, receiving an order); only NEW records of the feature
//    are refused ([ensureFeature]). The menu item keeps its lock.
//  * A feature the platform owner switched off for this one store although
//    its tariff has it says so (not «доступно в тарифе …»).
//  * A phone without «Склад на телефоне» shows the lock view instead of the
//    app, but never over an open receipt, and Settings (sync, backup, data,
//    about) stays reachable.
//  * The till of an expired store whose selling the platform owner switched
//    off shows «Продажи приостановлены» (only with an empty cart; lock,
//    backup and the back office stay reachable — never a dead end).
//  * Strips: the subscription ends within 7 days / grace / expired, and the
//    reminder to connect when it could not be checked for 7 days.
//  * New back-office documents of an expired store are refused (the
//    permission guard refuses them too: [SubscriptionGate]).
//
// Existing data is never hidden by an expiry: every list, report, export
// and backup stays available.
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/design/design.dart';
import '../core/permissions.dart';
import '../core/providers.dart';
import '../core/registries/error_codes.g.dart';
import '../core/widgets/widgets.dart' show showError, showSuccess;
import '../domain/errors.dart';
import '../l10n/l10n.dart';
import '../l10n/subscription_labels.dart';
import '../modules/m22_data/application/providers.dart' show syncServiceProvider, syncStatusProvider;
import '../modules/m22_data/application/subscription_providers.dart';
import '../modules/m22_data/data/transport.dart' show SyncErrorKind;
import 'update_ui.dart' show canOpenUpdateSettings, openUpdateSettings;

export '../core/platform/subscription.dart' show SubFeature;

/// The feature [id] is in the store's tariff (always true for «Пилот» and
/// stores without a cloud subscription).
bool subscriptionFeatureOn(WidgetRef ref, String id) => ref.watch(subscriptionProvider).feature(id);

/// The app runs on a phone / tablet OS (the «Склад на телефоне» feature).
/// Widget tests run as Android: they override it.
final mobileOsProvider = Provider<bool>(
    (ref) => !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS));

/// Refuses (with the message) when the store's subscription expired: for
/// buttons that start a NEW back-office document that the permission guard
/// does not cover (a new product, a purchase order). Returns true to go on.
bool ensureNewDocumentsAllowed(BuildContext context, WidgetRef ref) {
  final s = ref.read(subscriptionProvider);
  if (!s.readOnly) return true;
  final l = context.l10n;
  final issue = s.licence;
  showError(
      context,
      BusinessException(issue == null ? l.subscriptionErrReadOnly : licenceStoppedText(l, issue),
          code: ErrorCodes.subscriptionReadonly));
  return false;
}

/// Refuses (with the message) when [feature] is not in the store's tariff:
/// for buttons that create a NEW record of a feature (a customer, a
/// promotion, a purchase order, a warranty claim). Returns true to go on.
bool ensureFeature(BuildContext context, WidgetRef ref, String feature) {
  final s = ref.read(subscriptionProvider);
  if (s.feature(feature)) return true;
  final l = context.l10n;
  showError(
    context,
    BusinessException('${subscriptionLockedText(l, s, feature)} ${subscriptionContactLine(l, s.subscription)}',
        code: ErrorCodes.moduleNotInPlan),
  );
  return false;
}

/// Refuses (with the message) when the tariff has no room for one more
/// active staff account ([active] = active now). Returns true to go on.
bool ensureStaffLimit(BuildContext context, WidgetRef ref, int active) {
  final limit = ref.read(subscriptionProvider).limit(SubLimit.staff);
  if (limit == null || active < limit) return true;
  showError(context, BusinessException(context.l10n.subscriptionStaffLimit('$limit')));
  return false;
}

/// [child]; when [feature] is not in the store's tariff, with a strip on
/// top: new records of the feature are not available, existing ones stay
/// (R3: existing data is never hidden — customers with debts, warranty
/// claims, purchase orders in progress). [lock]: «Недоступно в вашем
/// тарифе» instead of [child] — only for views computed from data that stays
/// reachable elsewhere (the advanced report tabs), never for records.
class FeatureGate extends ConsumerWidget {
  const FeatureGate({super.key, required this.feature, required this.child, this.lock = false});
  final String? feature;
  final Widget child;
  final bool lock;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final f = feature;
    if (f == null || subscriptionFeatureOn(ref, f)) return child;
    if (lock) return FeatureLockedView(feature: f);
    final l = context.l10n;
    final s = ref.watch(subscriptionProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DdBanner(
          key: ValueKey('feature-limited-$f'),
          variant: DdBannerVariant.warning,
          message: '${subscriptionLockedText(l, s, f)} ${l.subscriptionLimitedNote} '
              '${subscriptionContactLine(l, s.subscription)}',
          strip: true,
        ),
        Expanded(child: child),
      ],
    );
  }
}

/// «Недоступно в вашем тарифе»: which tariff has [feature], the store's own
/// tariff, and who to contact.
class FeatureLockedView extends ConsumerWidget {
  const FeatureLockedView({super.key, required this.feature, this.onLock, this.settings = false});
  final String feature;

  /// Shows «Заблокировать» (the phone «Склад» gate covers the whole app).
  final VoidCallback? onLock;

  /// Shows «Настройки» (sync, backup, data) for those who manage settings:
  /// the phone gate must not be a dead end.
  final bool settings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final dd = context.dd;
    final s = ref.watch(subscriptionProvider);
    return ColoredBox(
      color: dd.colors.canvas,
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(DdSpace.s16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: DdSizesTokens.formMax),
            child: Column(
              key: ValueKey('feature-locked-$feature'),
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(child: DdIcon(DdIcons.lock, size: DdSizesTokens.iconLg, color: dd.colors.textTertiary)),
                const SizedBox(height: DdSpace.s12),
                Text(
                  l.subscriptionLockedTitle,
                  textAlign: TextAlign.center,
                  style: dd.type.heading2.copyWith(color: dd.colors.textPrimary),
                ),
                const SizedBox(height: DdSpace.s8),
                Text(
                  subscriptionLockedText(l, s, feature),
                  textAlign: TextAlign.center,
                  style: dd.type.body.copyWith(color: dd.colors.textSecondary),
                ),
                const SizedBox(height: DdSpace.s8),
                Text(
                  subscriptionContactLine(l, s.subscription),
                  key: const ValueKey('feature-locked-contact'),
                  textAlign: TextAlign.center,
                  style: dd.type.bodySm.copyWith(color: dd.colors.textTertiary),
                ),
                if (onLock != null || (settings && canOpenUpdateSettings(ref))) ...[
                  const SizedBox(height: DdSpace.s16),
                  Wrap(
                    spacing: DdSpace.s8,
                    runSpacing: DdSpace.s8,
                    alignment: WrapAlignment.center,
                    children: [
                      if (settings && canOpenUpdateSettings(ref))
                        OutlinedButton.icon(
                          key: const ValueKey('feature-locked-settings'),
                          onPressed: () => openUpdateSettings(context, ref, section: 'sync'),
                          icon: const DdIcon(DdIcons.settings, size: DdSizesTokens.iconSm),
                          label: Text(l.navSettings),
                        ),
                      if (onLock != null)
                        OutlinedButton.icon(
                          key: const ValueKey('feature-locked-lock'),
                          onPressed: onLock,
                          icon: const DdIcon(DdIcons.lock, size: DdSizesTokens.iconSm),
                          label: Text(l.appUpdateBlockLock),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The till of a store that may not sell (only shown with an empty cart):
/// an expired store whose selling is switched off, or — prod builds — the
/// platform owner's control ([LicenceIssue]: not connected, not checked,
/// waiting for confirmation, blocked, not checked for three days, clock set
/// back). It says why and what to do: «Проверить сейчас» (a sync that reads
/// the store's state at once), «Подключить магазин» (Settings → Облако) for
/// those who manage the store; backup and the lock stay. [onLock] locks the
/// session like the top bar.
class SubscriptionSellingGate extends ConsumerStatefulWidget {
  const SubscriptionSellingGate({super.key, required this.onLock});
  final VoidCallback onLock;

  @override
  ConsumerState<SubscriptionSellingGate> createState() => _SubscriptionSellingGateState();
}

class _SubscriptionSellingGateState extends ConsumerState<SubscriptionSellingGate> {
  bool _checking = false;

  Future<void> _check() async {
    if (_checking) return;
    setState(() => _checking = true);
    try {
      await ref.read(syncServiceProvider).syncNow(checkSubscription: true);
    } catch (e) {
      // A blocked store's pull is refused after its state was read: the
      // screen shows the block; anything else is said.
      if (mounted && ref.read(subscriptionProvider).licence != LicenceIssue.blocked) showError(context, e);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
    if (mounted && ref.read(subscriptionProvider).sellingAllowed) {
      showSuccess(context, context.l10n.subscriptionLicenceChecked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final s = ref.watch(subscriptionProvider);
    final sync = ref.watch(syncStatusProvider);
    final canSettings = canOpenUpdateSettings(ref);
    final issue = s.licence;
    // Not checked (or not for three days) because the account's sign-in
    // expired, not for want of internet: say so, and offer the way in.
    final kind = sync.lastError?.kind;
    final signedOut = (issue == LicenceIssue.offline || issue == LicenceIssue.unchecked) &&
        (!sync.signedIn || kind == SyncErrorKind.notSignedIn || kind == SyncErrorKind.auth);
    final (String title, String message) = signedOut
        ? (
            l.subscriptionLicenceTitleSignIn,
            canSettings ? l.subscriptionLicenceMsgSignIn : l.subscriptionLicenceMsgSignInCashier,
          )
        : switch (issue) {
      LicenceIssue.notConnected => (
          l.subscriptionLicenceTitleNotConnected,
          canSettings ? l.subscriptionLicenceMsgNotConnected : l.subscriptionLicenceMsgNotConnectedCashier,
        ),
      LicenceIssue.unchecked => (l.subscriptionLicenceTitleUnchecked, l.subscriptionLicenceMsgUnchecked),
      LicenceIssue.pending => (
          l.subscriptionLicenceTitlePending,
          l.subscriptionLicenceMsgPending(sync.storeName ?? '', sync.email ?? ''),
        ),
      LicenceIssue.blocked => (
          l.subscriptionLicenceTitleBlocked,
          (s.blockedReason ?? '').trim().isEmpty
              ? l.subscriptionLicenceMsgBlockedNoReason
              : l.subscriptionLicenceMsgBlocked(s.blockedReason!.trim()),
        ),
      LicenceIssue.offline => (
          l.subscriptionLicenceTitleOffline,
          l.subscriptionLicenceMsgOffline('${SubscriptionState.offlineLimit.inDays}'),
        ),
      LicenceIssue.clockBack => (l.subscriptionLicenceTitleClockBack, l.subscriptionLicenceMsgClockBack),
      null => (l.subscriptionPosBlockedTitle, l.subscriptionErrSelling),
    };
    final contact = issue == null ||
            issue == LicenceIssue.blocked ||
            issue == LicenceIssue.pending ||
            issue == LicenceIssue.notConnected
        ? '\n${subscriptionContactLine(l, s.subscription)}'
        : '';
    final connect = (issue == LicenceIssue.notConnected || signedOut) && canSettings;
    final check = issue != LicenceIssue.notConnected && sync.storeId != null;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(DdSpace.s16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: DdSizesTokens.formMax),
          child: Column(
            key: const ValueKey('subscription-selling-gate'),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DdBanner(
                key: ValueKey('subscription-gate-${issue?.name ?? 'expired'}'),
                variant: DdBannerVariant.danger,
                title: title,
                message: '$message$contact',
              ),
              const SizedBox(height: DdSpace.s8),
              Text(
                issue != null && issue.setupAllowed ? l.subscriptionLicenceSetupAllowed : l.subscriptionLicenceStillAllowed,
                textAlign: TextAlign.center,
                style: context.dd.type.bodySm.copyWith(color: context.dd.colors.textSecondary),
              ),
              const SizedBox(height: DdSpace.s16),
              Wrap(
                spacing: DdSpace.s8,
                runSpacing: DdSpace.s8,
                alignment: WrapAlignment.center,
                children: [
                  if (connect)
                    FilledButton.icon(
                      key: const ValueKey('subscription-gate-connect'),
                      onPressed: () => openUpdateSettings(context, ref, section: 'sync'),
                      icon: const DdIcon(DdIcons.cloud, size: DdSizesTokens.iconSm),
                      label: Text(l.subscriptionLicenceConnect),
                    ),
                  if (check)
                    FilledButton.icon(
                      key: const ValueKey('subscription-gate-check'),
                      onPressed: _checking ? null : _check,
                      icon: _checking
                          ? const SizedBox.square(
                              dimension: DdSizesTokens.iconSm,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const DdIcon(DdIcons.refresh, size: DdSizesTokens.iconSm),
                      label: Text(l.subscriptionLicenceCheckNow),
                    ),
                  if (canSettings)
                    OutlinedButton.icon(
                      key: const ValueKey('subscription-gate-backup'),
                      onPressed: () => openUpdateSettings(context, ref, section: 'backup'),
                      icon: const DdIcon(DdIcons.archive, size: DdSizesTokens.iconSm),
                      label: Text(l.appUpdateBlockBackup),
                    ),
                  OutlinedButton.icon(
                    key: const ValueKey('subscription-gate-lock'),
                    onPressed: widget.onLock,
                    icon: const DdIcon(DdIcons.lock, size: DdSizesTokens.iconSm),
                    label: Text(l.appUpdateBlockLock),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The subscription strip of [AppStatusBanner], or null. Expired is shown
/// to everyone (they meet the refusals); the warnings only to those who
/// manage the store (settings permission): cashiers do not see billing.
Widget? subscriptionStrip(BuildContext context, WidgetRef ref) {
  final l = context.l10n;
  final s = ref.watch(subscriptionProvider);
  final manager = ref.watch(sessionProvider)?.can(Perm.manageSettings) ?? false;
  // Prod builds: the platform owner's control, to everyone (they meet the
  // stopped till), and the warning before the offline limit.
  final issue = s.licence;
  if (issue != null) {
    return DdBanner(
      key: const ValueKey('app-banner-licence'),
      variant: DdBannerVariant.danger,
      message: licenceStoppedText(l, issue),
      strip: true,
    );
  }
  final offlineLeft = s.offlineDaysLeft;
  if (offlineLeft != null) {
    return DdBanner(
      key: const ValueKey('app-banner-licence-offline'),
      variant: DdBannerVariant.warning,
      message: l.subscriptionLicenceOfflineWarning('$offlineLeft'),
      strip: true,
    );
  }
  if (s.status == SubStatus.pilot) return null;
  if (s.readOnly) {
    return DdBanner(
      key: const ValueKey('app-banner-subscription-expired'),
      variant: DdBannerVariant.danger,
      message: '${s.sellingAllowed ? l.subscriptionExpired : l.subscriptionExpiredNoSelling} '
          '${subscriptionContactLine(l, s.subscription)}',
      strip: true,
    );
  }
  if (!manager) return null;
  final days = '${s.daysLeft ?? 0}';
  if (s.status == SubStatus.grace) {
    return DdBanner(
      key: const ValueKey('app-banner-subscription-grace'),
      variant: DdBannerVariant.warning,
      message: '${l.subscriptionGrace(days)} ${subscriptionContactLine(l, s.subscription)}',
      strip: true,
    );
  }
  if (s.endingSoon) {
    return DdBanner(
      key: const ValueKey('app-banner-subscription-ending'),
      variant: DdBannerVariant.warning,
      message: s.status == SubStatus.trial ? l.subscriptionTrialEnding(days) : l.subscriptionEndingSoon(days),
      strip: true,
    );
  }
  final stale = s.staleDays;
  if (stale != null) {
    return DdBanner(
      key: const ValueKey('app-banner-subscription-stale'),
      variant: DdBannerVariant.info,
      message: l.subscriptionStale('$stale'),
      strip: true,
    );
  }
  return null;
}
