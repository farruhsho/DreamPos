// Platform-plus R3 in the shop's UI: what a store sees of its subscription.
//
//  * A screen of a feature outside the tariff shows «Недоступно в вашем
//    тарифе» with the tariff that has it and who to contact (the menu item
//    stays, with a lock, so the feature can be found).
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
import '../core/widgets/widgets.dart' show showError;
import '../domain/errors.dart';
import '../l10n/l10n.dart';
import '../l10n/subscription_labels.dart';
import '../modules/m22_data/application/subscription_providers.dart';
import 'update_ui.dart' show canOpenUpdateSettings, openUpdateSettings;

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
  if (!ref.read(subscriptionProvider).readOnly) return true;
  showError(context, BusinessException(context.l10n.subscriptionErrReadOnly, code: ErrorCodes.subscriptionReadonly));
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

/// [child], or «Недоступно в вашем тарифе» when [feature] is not in the
/// store's tariff.
class FeatureGate extends ConsumerWidget {
  const FeatureGate({super.key, required this.feature, required this.child});
  final String? feature;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final f = feature;
    if (f == null || subscriptionFeatureOn(ref, f)) return child;
    return FeatureLockedView(feature: f);
  }
}

/// «Недоступно в вашем тарифе»: which tariff has [feature], the store's own
/// tariff, and who to contact.
class FeatureLockedView extends ConsumerWidget {
  const FeatureLockedView({super.key, required this.feature, this.onLock});
  final String feature;

  /// Shows «Заблокировать» (the phone «Склад» gate covers the whole app).
  final VoidCallback? onLock;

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
                  l.subscriptionLockedMessage(
                    featureLabel(l, feature),
                    tariffLabel(l, SubscriptionState.tariffWith(feature)),
                    tariffLabel(l, s.tariff),
                  ),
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
                if (onLock != null) ...[
                  const SizedBox(height: DdSpace.s16),
                  Center(
                    child: OutlinedButton.icon(
                      key: const ValueKey('feature-locked-lock'),
                      onPressed: onLock,
                      icon: const DdIcon(DdIcons.lock, size: DdSizesTokens.iconSm),
                      label: Text(l.appUpdateBlockLock),
                    ),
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

/// The till of an expired store whose selling is switched off (only shown
/// with an empty cart). [onLock] locks the session like the top bar.
class SubscriptionSellingGate extends ConsumerWidget {
  const SubscriptionSellingGate({super.key, required this.onLock});
  final VoidCallback onLock;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final s = ref.watch(subscriptionProvider);
    final canSettings = canOpenUpdateSettings(ref);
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
                variant: DdBannerVariant.danger,
                title: l.subscriptionPosBlockedTitle,
                message: '${l.subscriptionErrSelling}\n${subscriptionContactLine(l, s.subscription)}',
              ),
              const SizedBox(height: DdSpace.s16),
              Wrap(
                spacing: DdSpace.s8,
                runSpacing: DdSpace.s8,
                alignment: WrapAlignment.center,
                children: [
                  if (canSettings)
                    OutlinedButton.icon(
                      key: const ValueKey('subscription-gate-backup'),
                      onPressed: () => openUpdateSettings(context, ref, section: 'backup'),
                      icon: const DdIcon(DdIcons.archive, size: DdSizesTokens.iconSm),
                      label: Text(l.appUpdateBlockBackup),
                    ),
                  OutlinedButton.icon(
                    key: const ValueKey('subscription-gate-lock'),
                    onPressed: onLock,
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
