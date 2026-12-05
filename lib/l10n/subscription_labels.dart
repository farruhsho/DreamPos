// Words of the subscription catalog (platform-plus R3) in the UI language:
// tariffs, features, limits and statuses. Exhaustive switches over the
// catalog in lib/core/platform/subscription.dart.
import '../core/platform/subscription.dart';
import 'gen/app_localizations.dart';

/// «Старт», «Бизнес», «Сеть», «Пилот».
String tariffLabel(AppLocalizations l, Tariff t) => switch (t) {
      Tariff.start => l.subscriptionTariffStart,
      Tariff.business => l.subscriptionTariffBusiness,
      Tariff.network => l.subscriptionTariffNetwork,
      Tariff.pilot => l.subscriptionTariffPilot,
    };

/// The name of a feature id of [SubFeature] (the id itself when unknown).
String featureLabel(AppLocalizations l, String id) => switch (id) {
      SubFeature.mobileStock => l.subscriptionFeatureMobileStock,
      SubFeature.crmLoyalty => l.subscriptionFeatureCrmLoyalty,
      SubFeature.credit => l.subscriptionFeatureCredit,
      SubFeature.reportsAdvanced => l.subscriptionFeatureReportsAdvanced,
      SubFeature.purchasing => l.subscriptionFeaturePurchasing,
      SubFeature.warranty => l.subscriptionFeatureWarranty,
      SubFeature.multiStore => l.subscriptionFeatureMultiStore,
      SubFeature.phoneShop => l.subscriptionFeaturePhoneShop,
      _ => id,
    };

/// The name of a limit id of [SubLimit].
String limitLabel(AppLocalizations l, String id) => switch (id) {
      SubLimit.registers => l.subscriptionLimitRegisters,
      SubLimit.staff => l.subscriptionLimitStaff,
      _ => id,
    };

/// «Активна», «Льготный период»…
String subStatusLabel(AppLocalizations l, SubStatus s) => switch (s) {
      SubStatus.pilot => l.subscriptionStatusPilot,
      SubStatus.trial => l.subscriptionStatusTrial,
      SubStatus.active => l.subscriptionStatusActive,
      SubStatus.grace => l.subscriptionStatusGrace,
      SubStatus.expired => l.subscriptionStatusExpired,
      SubStatus.blocked => l.subscriptionStatusBlocked,
    };

/// «Чтобы подключить, обратитесь: …» with the store's payment contact, or
/// the platform default.
String subscriptionContactLine(AppLocalizations l, StoreSubscription s) =>
    s.contact.trim().isEmpty ? l.subscriptionContactDefault : l.subscriptionContact(s.contact.trim());

/// «"Продажа в долг" не входит в ваш тариф. Доступно в тарифе "Бизнес".»,
/// or, when the store's own tariff has it and the platform owner switched it
/// off for this store ([state]), «… отключено для вашего магазина».
String subscriptionFeatureError(AppLocalizations l, String feature, {SubscriptionState? state}) =>
    state != null && state.disabledForStore(feature)
        ? l.subscriptionErrFeatureDisabled(featureLabel(l, feature))
        : l.subscriptionErrFeature(featureLabel(l, feature), tariffLabel(l, SubscriptionState.tariffWith(feature)));

/// The text of «Недоступно в вашем тарифе» for [feature] in [state]: which
/// tariff has it and the store's own tariff, or — for a feature the platform
/// owner switched off for this store although its tariff includes it —
/// that it was switched off for this store.
String subscriptionLockedText(AppLocalizations l, SubscriptionState state, String feature) =>
    state.disabledForStore(feature)
        ? l.subscriptionDisabledForStore(featureLabel(l, feature))
        : l.subscriptionLockedMessage(
            featureLabel(l, feature), tariffLabel(l, SubscriptionState.tariffWith(feature)), tariffLabel(l, state.tariff));

/// The short reason of a [LicenceIssue] («магазин ожидает подтверждения…»).
String licenceShortReason(AppLocalizations l, LicenceIssue issue) => switch (issue) {
      LicenceIssue.notConnected => l.subscriptionLicenceShortNotConnected,
      LicenceIssue.unchecked => l.subscriptionLicenceShortUnchecked,
      LicenceIssue.pending => l.subscriptionLicenceShortPending,
      LicenceIssue.blocked => l.subscriptionLicenceShortBlocked,
      LicenceIssue.offline => l.subscriptionLicenceShortOffline,
      LicenceIssue.clockBack => l.subscriptionLicenceShortClockBack,
    };

/// «Продажи остановлены: …» (the short reason) of a [LicenceIssue] (the refusals of
/// selling and new documents in a prod build).
String licenceStoppedText(AppLocalizations l, LicenceIssue issue) =>
    l.subscriptionLicenceStripStopped(licenceShortReason(l, issue));
