import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import 'audit_tab.dart';
import 'motivation_tab.dart';
import 'roles_tab.dart';
import 'staff_widgets.dart';
import 'time_tab.dart';
import 'users_tab.dart';

/// Staff: users, time tracking, motivation, roles matrix, audit journal.
class StaffScreen extends ConsumerWidget {
  const StaffScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final session = ref.watch(sessionProvider);
    if (session == null || !session.can(Perm.manageStaff)) {
      // STF-15 no-access pattern: an empty state in a card.
      return PageScaffold(
        title: l.staffTitle,
        body: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: DdSizesTokens.formMax),
            child: StaffPanel(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: DdSpace.s40),
                child: DdEmptyState(kind: DdEmptyKind.noAccess, title: l.staffNoAccess, message: l.staffNoAccessHint),
              ),
            ),
          ),
        ),
      );
    }
    final audit = session.can(Perm.viewAudit);
    // `dd-tabs`: text-only underline tabs (the artboards have no tab icons).
    final tabs = <(Tab, Widget)>[
      (Tab(text: l.staffTitle), const UsersTab()),
      (Tab(text: l.staffTabTime), const TimeTab()),
      (Tab(text: l.staffTabMotivation), const MotivationTab()),
      (Tab(text: l.staffTabRoles), const RolesTab()),
      if (audit) (Tab(text: l.staffTabAudit), const AuditTab()),
    ];
    final gutter = ddPageGutter(context);
    return DefaultTabController(
      length: tabs.length,
      child: PageScaffold(
        title: l.staffTitle,
        padding: EdgeInsets.zero,
        // Labelled even on phones: the app bar already has the bare timer icon.
        actions: [ClockButton(short: context.isCompact)],
        bottom: TabBar(
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          // PageScaffold already insets the tab bar by the page gutter.
          padding: EdgeInsets.zero,
          tabs: [for (final t in tabs) t.$1],
        ),
        body: TabBarView(
          children: [
            for (final t in tabs)
              Padding(padding: EdgeInsets.fromLTRB(gutter, DdSpace.s16, gutter, DdSpace.s16), child: t.$2),
          ],
        ),
      ),
    );
  }
}
