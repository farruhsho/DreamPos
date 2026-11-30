import 'package:flutter/material.dart';

import '../tokens/dd_tokens.g.dart';
import 'dd_button.dart';
import '../theme/dd_theme.dart';

/// Kind of a mandatory data-screen state (UI §8.11, SYS-21..24).
enum DdEmptyKind {
  /// SYS-21 first use / no data for the period.
  empty(Icons.inbox_outlined),

  /// SYS-21 no filter results.
  noResults(Icons.search_off),

  /// SYS-22 load failed / not found.
  error(Icons.error_outline),

  /// SYS-23 offline, data unavailable.
  offline(Icons.cloud_off_outlined),

  /// SYS-24 no access (direct link).
  noAccess(Icons.lock_outline);

  const DdEmptyKind(this.icon);

  /// Default icon (Material stand-in until Lucide is bundled).
  final IconData icon;
}

/// Empty / error / offline / no-access state (UI §7.9 EmptyState).
///
/// Icon 24 in a 48 px `surface-3` disc, title in `heading-3`, message in
/// `text-secondary` (max 420, centred), 1-2 actions. Texts are parameters.
class DdEmptyState extends StatelessWidget {
  const DdEmptyState({
    super.key,
    this.kind = DdEmptyKind.empty,
    required this.title,
    this.message,
    this.icon,
    this.actionLabel,
    this.onAction,
    this.secondaryActionLabel,
    this.onSecondaryAction,
    this.code,
  });

  final DdEmptyKind kind;
  final String title;
  final String? message;

  /// Overrides [DdEmptyKind.icon].
  final IconData? icon;

  /// Main action (e.g. «Повторить», «Новый товар»).
  final String? actionLabel;
  final VoidCallback? onAction;
  final String? secondaryActionLabel;
  final VoidCallback? onSecondaryAction;

  /// Support line under the message (`Код ERR-… · key · …`), `caption`.
  final String? code;

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    final DdType t = context.dd.type;
    final bool isError = kind == DdEmptyKind.error;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: DdSpace.s24,
          vertical: DdSpace.s40,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Semantics(
            liveRegion: isError,
            container: true,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(
                  width: DdSizesTokens.emptyDisc,
                  height: DdSizesTokens.emptyDisc,
                  decoration: BoxDecoration(
                    color: c.surface3,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    icon ?? kind.icon,
                    size: DdSizesTokens.iconLg,
                    color: isError ? c.dangerText : c.textSecondary,
                  ),
                ),
                const SizedBox(height: DdSpace.s16),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: t.heading3.copyWith(color: c.textPrimary),
                ),
                if (message != null) ...<Widget>[
                  const SizedBox(height: DdSpace.s6),
                  Text(
                    message!,
                    textAlign: TextAlign.center,
                    style: t.body.copyWith(color: c.textSecondary),
                  ),
                ],
                if (code != null) ...<Widget>[
                  const SizedBox(height: DdSpace.s8),
                  SelectableText(
                    code!,
                    textAlign: TextAlign.center,
                    style: t.caption.copyWith(color: c.textTertiary),
                  ),
                ],
                if (actionLabel != null || secondaryActionLabel != null) ...[
                  const SizedBox(height: DdSpace.s20),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: DdSpace.s8,
                    runSpacing: DdSpace.s8,
                    children: <Widget>[
                      if (secondaryActionLabel != null)
                        DdButton(
                          label: secondaryActionLabel!,
                          onPressed: onSecondaryAction,
                          variant: DdButtonVariant.secondary,
                        ),
                      if (actionLabel != null)
                        DdButton(
                          label: actionLabel!,
                          onPressed: onAction,
                          variant: kind == DdEmptyKind.empty
                              ? DdButtonVariant.primary
                              : DdButtonVariant.secondary,
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
