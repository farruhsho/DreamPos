// Golden of DdBanner (UI §7.8): variants, title, actions, dismiss, strip,
// light/dark x desktop/touch.
//   flutter test --tags golden [--update-goldens] test/design/golden
@Tags(['golden'])
library;

import 'package:dreampos/core/design/components/dd_banner.dart';
import 'package:dreampos/core/design/theme/dd_density.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/dd_golden_frame.dart';
import '../support/load_dd_fonts.dart';

const messages = {
  DdBannerVariant.info: 'Цены обновлены 5 минут назад.',
  DdBannerVariant.success: 'Смена закрыта, отчёт отправлен.',
  DdBannerVariant.warning: 'Принтер чеков не отвечает.',
  DdBannerVariant.danger: 'Не удалось провести документ.',
  DdBannerVariant.subscription: 'Подписка заканчивается через 3 дня.',
  DdBannerVariant.offline: 'Нет связи. Продажи сохраняются на устройстве.',
};

class DdBannerSheet extends StatelessWidget {
  const DdBannerSheet({super.key});

  @override
  Widget build(BuildContext context) {
    void tap() {}
    return DdSheet(
      width: 760,
      rows: [
        for (final v in DdBannerVariant.values)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: DdBanner(variant: v, message: messages[v]!),
          ),
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: DdBanner(
            variant: DdBannerVariant.warning,
            title: 'Остатки расходятся',
            message: 'По 4 товарам остаток ушёл в минус.',
            actions: [
              DdBannerAction(label: 'Открыть', onPressed: tap),
              DdBannerAction(label: 'Позже', onPressed: tap),
            ],
            onDismiss: tap,
            dismissTooltip: 'Закрыть',
          ),
        ),
        DdBanner(
          variant: DdBannerVariant.offline,
          message: messages[DdBannerVariant.offline]!,
          strip: true,
        ),
      ],
    );
  }
}

void main() {
  setUpAll(loadDdFonts);
  ddGoldenMatrix(
    'banner',
    densities: const [DdDensity.desktop, DdDensity.touch],
    sheet: (_) => const DdBannerSheet(),
    // textContrastGuideline samples rendered pixels; Onest 14/400 strokes are
    // thin, so antialiasing reads as ~2.2:1 on banners whose token pairs are
    // 7-15:1. The pairs are checked exactly in dd_contrast_test.dart.
    contrast: false,
    tapTargets: true,
  );
}
