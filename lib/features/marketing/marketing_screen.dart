import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/commands.dart';

import '../../core/design/design.dart';
import '../../l10n/l10n.dart';
import '../customers/crm_ui.dart';
import 'gift_cards_tab.dart';
import 'loyalty_tab.dart';
import 'mailing_tab.dart';
import 'promotions_tab.dart';

/// Marketing: promotions, gift cards, loyalty overview, customer lists.
/// Page header, then start-aligned `dd-tabs` (SHELL §1.5); every tab draws
/// its own toolbar (the artboards LOY-01, LOY-07, LOY-05 and CRM-15 are
/// separate pages with their own header actions).
class MarketingScreen extends StatelessWidget {
  const MarketingScreen({super.key});

  static List<Tab> _tabs(AppLocalizations l) => [
    Tab(text: l.mktTabPromos),
    Tab(text: l.mktTabGiftCards),
    Tab(text: l.mktTabLoyalty),
    Tab(text: l.mktTabMailing),
  ];

  @override
  Widget build(BuildContext context) {
    final tabs = _tabs(context.l10n);
    final dd = context.dd;
    final g = ddPageGutter(context);
    return DefaultTabController(
      length: tabs.length,
      child: Scaffold(
        backgroundColor: dd.colors.canvas,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(g, g, g, DdSpace.s8),
              child: CrmPageHeader(title: context.l10n.mktTitle),
            ),
            Container(
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: dd.colors.borderDefault)),
              ),
              child: TabBar(
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                dividerHeight: 0,
                padding: EdgeInsets.symmetric(horizontal: g - DdSpace.s12),
                labelPadding: const EdgeInsets.symmetric(horizontal: DdSpace.s12),
                tabs: tabs,
              ),
            ),
            const Expanded(
              child: _NewPromotionTabSwitch(
                child: TabBarView(children: [PromotionsTab(), GiftCardsTab(), LoyaltyTab(), MailingTab()]),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// «Новая акция» from the command palette (SCR-SYS-04) while another tab is
/// open: switches to the promotions tab, whose own listener then opens the
/// editor (the command stays pending for it).
class _NewPromotionTabSwitch extends ConsumerStatefulWidget {
  const _NewPromotionTabSwitch({required this.child});
  final Widget child;
  @override
  ConsumerState<_NewPromotionTabSwitch> createState() => _NewPromotionTabSwitchState();
}

class _NewPromotionTabSwitchState extends ConsumerState<_NewPromotionTabSwitch> {
  @override
  void initState() {
    super.initState();
    ref.listenManual<PendingCommand?>(pendingCommandProvider, (_, next) {
      if (next?.command != ShellCommand.newPromotion) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final tabs = DefaultTabController.maybeOf(context);
        if (tabs != null && tabs.index != 0) tabs.animateTo(0);
      });
    }, fireImmediately: true);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Toolbar at the top of a marketing tab: facts on the left (`body-sm`,
/// `text-tertiary`), secondary actions, then the primary one.
class MktTabToolbar extends StatelessWidget {
  const MktTabToolbar({super.key, this.leading, this.actions = const <Widget>[]});
  final Widget? leading;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    return LayoutBuilder(
      builder: (context, box) {
        final bar = Wrap(
          spacing: DdSpace.s8,
          runSpacing: DdSpace.s8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: actions,
        );
        if (box.maxWidth < 600) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (leading != null) ...[leading!, const SizedBox(height: DdSpace.s8)],
              bar,
            ],
          );
        }
        return Row(
          children: [
            Expanded(
              child: DefaultTextStyle.merge(
                style: dd.type.bodySm.copyWith(color: dd.colors.textTertiary),
                child: Align(alignment: AlignmentDirectional.centerStart, child: leading ?? const SizedBox()),
              ),
            ),
            const SizedBox(width: DdSpace.s16),
            bar,
          ],
        );
      },
    );
  }
}
