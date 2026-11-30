// Golden of DdEmptyState (UI §7.9): every kind, with actions and the
// support code line, light/dark x desktop/touch.
//   flutter test --tags golden [--update-goldens] test/design/golden
@Tags(['golden'])
library;

import 'package:dreampos/core/design/components/dd_empty_state.dart';
import 'package:dreampos/core/design/theme/dd_density.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/dd_golden_frame.dart';
import '../support/load_dd_fonts.dart';

class DdEmptyStateSheet extends StatelessWidget {
  const DdEmptyStateSheet({super.key});

  @override
  Widget build(BuildContext context) {
    void tap() {}
    Widget cell(Widget child) => SizedBox(width: 380, child: child);
    return SizedBox(
      width: 1180,
      child: Wrap(
        spacing: 16,
        runSpacing: 24,
        children: [
          cell(DdEmptyState(
            title: 'Товаров пока нет',
            message: 'Добавьте первый товар или импортируйте каталог.',
            actionLabel: 'Новый товар',
            onAction: tap,
            secondaryActionLabel: 'Импорт',
            onSecondaryAction: tap,
          )),
          cell(const DdEmptyState(
            kind: DdEmptyKind.noResults,
            title: 'Ничего не найдено',
            message: 'Измените запрос или сбросьте фильтры.',
          )),
          cell(DdEmptyState(
            kind: DdEmptyKind.error,
            title: 'Не удалось загрузить',
            message: 'Проверьте соединение и попробуйте ещё раз.',
            actionLabel: 'Повторить',
            onAction: tap,
            code: 'Код ERR-SYNC-504 · 7f3a',
          )),
          cell(const DdEmptyState(
            kind: DdEmptyKind.offline,
            title: 'Нет связи',
            message: 'Данные появятся, когда связь восстановится.',
          )),
          cell(const DdEmptyState(
            kind: DdEmptyKind.noAccess,
            title: 'Нет доступа',
            message: 'Обратитесь к владельцу магазина.',
          )),
        ],
      ),
    );
  }
}

void main() {
  setUpAll(loadDdFonts);
  ddGoldenMatrix(
    'empty_state',
    densities: const [DdDensity.desktop, DdDensity.touch],
    sheet: (_) => const DdEmptyStateSheet(),
    tapTargets: true,
  );
}
