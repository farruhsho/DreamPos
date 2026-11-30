// X/Z report widgets: on-screen view, print menu, dialog.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/doc_number.dart';
import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../core/design/design.dart';
import '../../core/widgets/widgets.dart';
import '../../core/db/database.dart';
import '../../domain/errors.dart';
import '../../l10n/l10n.dart';
import '../../modules/m14_shifts/domain/report_data.dart';
import 'shift_providers.dart';
import 'shift_widgets.dart';

export '../../modules/m14_shifts/domain/report_data.dart';

/// Prints an X/Z report (roll or A4). Installed by [ShiftsScreen] with the
/// PDF implementation from z_report_pdf.dart; kept as a hook so the screen
/// body does not depend on the PDF stack (and stays testable headless).
typedef ZReportPrintFn = Future<void> Function(AppDatabase db, String shiftId, {required bool a4, bool showProfit});

ZReportPrintFn? zReportPrinter;

/// Print menu (80mm roll / A4).
class PrintReportButton extends ConsumerWidget {
  const PrintReportButton({super.key, required this.shiftId, this.filled = false});
  final String shiftId;
  final bool filled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watch(databaseProvider);
    final l = context.l10n;
    final profit = ref.watch(sessionProvider)?.can(Perm.viewCost) ?? false;
    Future<void> go(bool a4) => runGuarded(context, () async {
      final p = zReportPrinter;
      if (p == null) throw BusinessException(l.shiftPrintUnavailable);
      await p(db, shiftId, a4: a4, showProfit: profit);
    });
    return MenuAnchor(
      menuChildren: [
        MenuItemButton(
          leadingIcon: const DdIcon(DdIcons.receiptText, size: DdSizesTokens.iconMd),
          onPressed: () => go(false),
          child: Text(l.shiftRoll80),
        ),
        MenuItemButton(
          leadingIcon: const DdIcon(DdIcons.fileText, size: DdSizesTokens.iconMd),
          onPressed: () => go(true),
          child: Text(l.shiftSheetA4),
        ),
      ],
      builder: (context, c, _) {
        void toggle() => c.isOpen ? c.close() : c.open();
        return ShiftButton(
          variant: filled ? ShiftButtonVariant.primary : ShiftButtonVariant.secondary,
          size: filled ? null : DdButtonSize.sm,
          icon: DdIcons.printer,
          label: l.commonPrint,
          onPressed: toggle,
        );
      },
    );
  }
}

/// On-screen report (X live view and Z dialog): each section is a title
/// and `pm-kv` rows (label, right-aligned tabular value, bottom rule).
class ReportSectionsView extends StatelessWidget {
  const ReportSectionsView({super.key, required this.data});
  final ZReportData data;

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    final DdType t = context.dd.type;
    final loc = context.l10n;
    final diff = data.figures.difference;
    final sections = data.sections(loc);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, sec) in sections.indexed) ...[
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : DdSpace.s16, bottom: DdSpace.s4),
            child: Text(sec.title, style: t.bodyStrong.copyWith(color: c.textPrimary)),
          ),
          for (final line in sec.lines)
            ShiftKv(
              line.label,
              line.value,
              sub: line.indent,
              strong: line.bold,
              color: (line.label == loc.shiftShortage && diff != null)
                  ? c.dangerText
                  : line.label == loc.shiftSurplus
                  ? c.warningText
                  : null,
            ),
        ],
      ],
    );
  }
}

/// Loads and shows a closed shift's Z-report with print actions.
class ZReportPanel extends ConsumerWidget {
  const ZReportPanel({super.key, required this.shiftId, this.scrollable = true});
  final String shiftId;
  final bool scrollable;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fig = ref.watch(shiftFiguresProvider(shiftId));
    final users = ref.watch(shiftUsersProvider).value ?? const {};
    final settings = ref.watch(settingsProvider).value ?? const {};
    final profit = ref.watch(sessionProvider)?.can(Perm.viewCost) ?? false;
    return AsyncView(
      value: fig,
      onRetry: () => ref.invalidate(shiftFiguresProvider(shiftId)),
      data: (f) {
        final d = ZReportData(
          figures: f,
          settings: settings,
          openedByName: users[f.shift.openedBy]?.name ?? '—',
          closedByName: f.shift.closedBy == null ? null : users[f.shift.closedBy]?.name ?? '—',
          showProfit: profit,
        );
        final content = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Wrap(
                    spacing: DdSpace.s8,
                    runSpacing: DdSpace.s4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        context.l10n.shiftReportHeader(d.titleIn(context.l10n), docNo(f.shift.number, f.shift.deviceCode)),
                        style: context.dd.type.heading3.copyWith(color: context.dd.colors.textPrimary),
                      ),
                      DdStatusPill(
                        label: f.shift.status == 'open' ? context.l10n.shiftStatusOpen : context.l10n.shiftClosed,
                        tone: f.shift.status == 'open' ? DdTone.success : DdTone.neutral,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: DdSpace.s8),
                PrintReportButton(shiftId: shiftId),
              ],
            ),
            const SizedBox(height: DdSpace.s16),
            ReportSectionsView(data: d),
          ],
        );
        return scrollable ? SingleChildScrollView(child: content) : content;
      },
    );
  }
}

Future<void> showZReportDialog(BuildContext context, String shiftId, {String? title}) {
  return showFormDialog<void>(
    context,
    title: title ?? context.l10n.shiftReportTitle,
    width: DdSizesTokens.dialogLg,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(DdSpace.s24, DdSpace.s8, DdSpace.s24, DdSpace.s24),
      child: ZReportPanel(shiftId: shiftId),
    ),
  );
}
