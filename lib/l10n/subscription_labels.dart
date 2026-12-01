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

/// «"Продажа в долг" не входит в ваш тариф. Доступно в тарифе "Бизнес".»
String subscriptionFeatureError(AppLocalizations l, String feature) =>
    l.subscriptionErrFeature(featureLabel(l, feature), tariffLabel(l, SubscriptionState.tariffWith(feature)));
