import 'package:flutter/material.dart';

import '../tokens/dd_tokens.g.dart';
import 'dd_focus_ring.dart';
import '../theme/dd_theme.dart';

/// Card header: title (heading-3), optional subtitle and trailing action.
class DdCardHeader extends StatelessWidget {
  const DdCardHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    this.padding = const EdgeInsetsDirectional.fromSTEB(
      DdSpace.s20,
      DdSpace.s16,
      DdSpace.s20,
      0,
    ),
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    final DdType t = context.dd.type;
    return Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Semantics(
                  header: true,
                  child: Text(
                    title,
                    style: t.heading3.copyWith(color: c.textPrimary),
                  ),
                ),
                if (subtitle != null) ...<Widget>[
                  const SizedBox(height: DdSpace.s2),
                  Text(
                    subtitle!,
                    style: t.bodySm.copyWith(color: c.textSecondary),
                  ),
                ],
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

/// Dream UI card (UI §7.5): `surface`, `border-default`, radius 12, no
/// shadow. No card inside a card; either the whole card is clickable
/// ([onTap]) or nothing is.
class DdCard extends StatefulWidget {
  const DdCard({
    super.key,
    required this.child,
    this.title,
    this.subtitle,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(
      DdSpace.s20,
      DdSpace.s16,
      DdSpace.s20,
      DdSpace.s20,
    ),
    this.raised = false,
    this.onTap,
    this.semanticLabel,
  });

  final Widget child;

  /// When set, a [DdCardHeader] is drawn above [child].
  final String? title;
  final String? subtitle;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;

  /// `--raised`: adds `shadow-sm`.
  final bool raised;

  /// `--interactive`: the whole card is a button.
  final VoidCallback? onTap;
  final String? semanticLabel;

  @override
  State<DdCard> createState() => _DdCardState();
}

class _DdCardState extends State<DdCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    final DdShadows s = context.dd.shadows;
    final bool interactive = widget.onTap != null;
    final bool lifted = widget.raised || (interactive && _hover);
    Widget body = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (widget.title != null)
          DdCardHeader(
            title: widget.title!,
            subtitle: widget.subtitle,
            trailing: widget.trailing,
          ),
        Padding(padding: widget.padding, child: widget.child),
      ],
    );
    body = AnimatedContainer(
      duration: context.dd.motion.fast,
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: DdRadius.borderLg,
        border: Border.all(
          color: interactive && _hover ? c.borderStrong : c.borderDefault,
        ),
        boxShadow: lifted ? s.sm : const <BoxShadow>[],
      ),
      child: ClipRRect(borderRadius: DdRadius.borderLg, child: body),
    );
    if (!interactive) return body;
    return DdFocusRing(
      radius: DdRadius.borderLg,
      child: Semantics(
        button: true,
        label: widget.semanticLabel,
        child: MouseRegion(
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: widget.onTap,
              borderRadius: DdRadius.borderLg,
              overlayColor: const WidgetStatePropertyAll<Color>(
                Colors.transparent,
              ),
              child: body,
            ),
          ),
        ),
      ),
    );
  }
}
