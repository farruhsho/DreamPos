import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/doc_number.dart';
import '../../core/providers.dart';
import '../../core/design/design.dart';
import '../../l10n/l10n.dart';
import 'current_shift_view.dart';
import 'shift_history_view.dart';

/// The shifts page itself (no direct PDF dependency).
class ShiftsView extends ConsumerWidget {
  const ShiftsView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final DdColors c = context.dd.colors;
    final DdType t = context.dd.type;
    final shift = ref.watch(currentShiftProvider).value;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: c.canvas,
        body: DdPage(
          header: DdPageHeader(
            title: l.commonShift,
            subtitle: shift == null ? l.shiftClosed : l.shiftNumberOpen(docNo(shift.number, shift.deviceCode)),
          ),
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // `dd-tabs`: text-only tabs over a full-width bottom rule
              DecoratedBox(
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.borderDefault))),
                child: TabBar(
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  dividerHeight: 0,
                  labelStyle: t.bodyStrong,
                  unselectedLabelStyle: t.bodyStrong,
                  labelColor: c.textPrimary,
                  unselectedLabelColor: c.textSecondary,
                  indicatorColor: c.primary,
                  indicatorSize: TabBarIndicatorSize.label,
                  tabs: [
                    Tab(text: l.shiftTabCurrent),
                    Tab(text: l.shiftTabHistory),
                  ],
                ),
              ),
              const SizedBox(height: DdSpace.s16),
              const Expanded(
                child: TabBarView(
                  children: [
                    CurrentShiftView(),
                    ShiftHistoryView(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
