import 'package:flutter/material.dart';

import '../../core/design/design.dart';
import '../../core/permissions.dart';
import '../../l10n/l10n.dart';
import '../../modules/m16_staff/domain/staff_logic.dart';
import 'staff_widgets.dart';

/// Read-only roles x permissions matrix (STF-06).
class RolesTab extends StatelessWidget {
  const RolesTab({super.key});

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    return ListView(
      children: [
        Text(l.staffRolesHint, style: dd.type.bodySm.copyWith(color: c.textSecondary)),
        const SizedBox(height: DdSpace.s16),
        if (MediaQuery.sizeOf(context).width < 600)
          // Phone (STF-06-roles-phone): a 6-column matrix only shows one role
          // at a time, so list each permission with the roles that have it.
          StaffPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, p) in Perm.values.indexed) ...[
                  if (i > 0) const StaffDivider(),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(permLabel(p, l), style: dd.type.bodyStrong.copyWith(color: c.textPrimary)),
                        const SizedBox(height: DdSpace.s6),
                        Wrap(
                          spacing: DdSpace.s4,
                          runSpacing: DdSpace.s4,
                          children: [
                            for (final r in Role.values)
                              if (r.can(p)) DdBadge(label: r.labelIn(l)),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          )
        else
          // `stf-mx`: the matrix fills the card width.
          StaffPanel(
            child: LayoutBuilder(
              builder: (context, box) => SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: ConstrainedBox(
                  constraints: BoxConstraints(minWidth: box.maxWidth),
                  child: DataTable(
                    headingRowHeight: DdSizesTokens.rowComfortable,
                    dataRowMinHeight: DdSizesTokens.rowCompact,
                    dataRowMaxHeight: DdSizesTokens.rowComfortable,
                    columnSpacing: DdSpace.s24,
                    horizontalMargin: DdSpace.s16,
                    headingRowColor: WidgetStatePropertyAll(c.surface2),
                    headingTextStyle: dd.type.tableHead.copyWith(color: c.textSecondary),
                    dividerThickness: 1,
                    columns: [
                      DataColumn(
                        label: SizedBox(width: DdSizesTokens.sidebarWidth, child: Text(l.staffPermColumn)),
                      ),
                      for (final r in Role.values)
                        DataColumn(
                          headingRowAlignment: MainAxisAlignment.center,
                          label: Text(r.labelIn(l), textAlign: TextAlign.center),
                        ),
                    ],
                    rows: [
                      for (final p in Perm.values)
                        DataRow(
                          cells: [
                            DataCell(Text(permLabel(p, l), style: dd.type.bodyStrong.copyWith(color: c.textPrimary))),
                            for (final r in Role.values)
                              DataCell(
                                Center(
                                  child: r.can(p)
                                      ? DdIcon(DdIcons.check, size: DdSizesTokens.iconSm, color: c.primaryText)
                                      : Text('—', style: dd.type.body.copyWith(color: c.textTertiary)),
                                ),
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
