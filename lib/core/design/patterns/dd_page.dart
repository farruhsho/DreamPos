import 'package:flutter/material.dart';

import '../theme/dd_layout.dart';
import '../theme/dd_theme.dart';
import '../tokens/dd_tokens.g.dart';

/// Page gutter (UI §2.3, §5.3): 16 on phone, 24 on tablet and desktop, 40
/// from `bp-wide` (1440) up.
double ddPageGutter(BuildContext context) => switch (DdLayout.of(context)) {
  DdLayout.phone => DdSpace.s16,
  DdLayout.tablet || DdLayout.desktop => DdSpace.s24,
  DdLayout.wide => DdSpace.s40,
};

/// Page header (UI §8 page shell): title in `heading-1` naming the subject
/// («Приходы»), optional subtitle and breadcrumbs, actions on the right
/// (one primary, secondary, the rest in «⋯»). On phone the actions wrap
/// under the title.
class DdPageHeader extends StatelessWidget {
  const DdPageHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.breadcrumbs,
    this.leading,
    this.actions = const <Widget>[],
  });

  final String title;
  final String? subtitle;

  /// Only on nested pages.
  final Widget? breadcrumbs;

  /// Back button and the like.
  final Widget? leading;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final DdTheme dd = context.dd;
    final DdColors c = dd.colors;
    final bool phone = MediaQuery.sizeOf(context).width < DdBreakpoints.tablet;
    final Widget titles = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (breadcrumbs != null) ...<Widget>[
          breadcrumbs!,
          const SizedBox(height: DdSpace.s4),
        ],
        Semantics(
          header: true,
          child: Text(
            title,
            style: dd.type.heading1.copyWith(color: c.textPrimary),
          ),
        ),
        if (subtitle != null) ...<Widget>[
          const SizedBox(height: DdSpace.s2),
          Text(subtitle!, style: dd.type.body.copyWith(color: c.textSecondary)),
        ],
      ],
    );
    final Widget actionBar = Wrap(
      spacing: DdSpace.s8,
      runSpacing: DdSpace.s8,
      alignment: phone ? WrapAlignment.start : WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: actions,
    );
    final Widget main = phone || actions.isEmpty
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              titles,
              if (actions.isNotEmpty) ...<Widget>[
                const SizedBox(height: DdSpace.s12),
                actionBar,
              ],
            ],
          )
        // `.dd-page-header`: align-items flex-end, actions at the right edge.
        : Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Expanded(child: titles),
              const SizedBox(width: DdSpace.s16),
              Flexible(
                child: Align(alignment: AlignmentDirectional.bottomEnd, child: actionBar),
              ),
            ],
          );
    if (leading == null) return main;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        leading!,
        const SizedBox(width: DdSpace.s8),
        Expanded(child: main),
      ],
    );
  }
}

/// Page shell (replaces `PageScaffold`): `canvas` background, [header] with
/// the page gutter, then [body]. With [scrollable] the whole page scrolls;
/// otherwise [body] fills the remaining height (tables, lists).
class DdPage extends StatelessWidget {
  const DdPage({
    super.key,
    required this.body,
    this.header,
    this.scrollable = false,
    this.maxWidth = DdSizesTokens.contentMax,
  });

  final Widget body;
  final Widget? header;
  final bool scrollable;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final double g = ddPageGutter(context);
    final Widget? head = header == null
        ? null
        : Padding(
            padding: EdgeInsets.fromLTRB(g, g, g, DdSpace.s16),
            child: header,
          );
    final Widget content = scrollable
        ? SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                ?head,
                Padding(
                  padding: EdgeInsets.fromLTRB(g, head == null ? g : 0, g, g),
                  child: body,
                ),
              ],
            ),
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              ?head,
              Expanded(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(g, head == null ? g : 0, g, g),
                  child: body,
                ),
              ),
            ],
          );
    return Material(
      color: context.dd.colors.canvas,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: content,
        ),
      ),
    );
  }
}

/// Section header inside a page or form: title in `heading-2`, optional
/// subtitle and trailing actions.
class DdSectionHeader extends StatelessWidget {
  const DdSectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final DdTheme dd = context.dd;
    final DdColors c = dd.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: DdSpace.s12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Semantics(
                  header: true,
                  child: Text(
                    title,
                    style: dd.type.heading2.copyWith(color: c.textPrimary),
                  ),
                ),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    style: dd.type.bodySm.copyWith(color: c.textSecondary),
                  ),
              ],
            ),
          ),
          if (trailing != null) ...<Widget>[
            const SizedBox(width: DdSpace.s12),
            trailing!,
          ],
        ],
      ),
    );
  }
}
