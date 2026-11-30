import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import '../theme/dd_layout.dart';
import '../theme/dd_shadow.dart';
import '../theme/dd_theme.dart';
import '../tokens/dd_tokens.g.dart';
import 'dd_icon_button.dart';

/// Dialog widths (UI §7.8): sm 400, md 560, lg 720.
enum DdDialogWidth {
  sm(DdSizesTokens.dialogSm),
  md(DdSizesTokens.dialogMd),
  lg(DdSizesTokens.dialogLg);

  const DdDialogWidth(this.value);

  final double value;
}

/// Marks a [DdDialog] that is shown as a phone bottom sheet.
class _DdSheetScope extends InheritedWidget {
  const _DdSheetScope({required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_DdSheetScope>() != null;

  @override
  bool updateShouldNotify(_DdSheetScope oldWidget) => false;
}

/// Form dialog (UI §7.8 Dialog): title in `heading-2`, body, footer with a
/// ghost Cancel on the left and the primary action on the right.
///
/// Under [showDdDialog] on a phone it renders as the body of a bottom sheet
/// (top radius 20, 36×4 handle). Ctrl+Enter triggers [onSubmit].
class DdDialog extends StatelessWidget {
  const DdDialog({
    super.key,
    required this.title,
    required this.child,
    this.actions = const <Widget>[],
    this.width = DdDialogWidth.md,
    this.closeTooltip,
    this.onSubmit,
  });

  final String title;
  final Widget child;

  /// Footer buttons, secondary first, primary last.
  final List<Widget> actions;
  final DdDialogWidth width;

  /// Tooltip of the close button; no close button when null.
  final String? closeTooltip;

  /// Ctrl+Enter shortcut target (the primary action).
  final VoidCallback? onSubmit;

  @override
  Widget build(BuildContext context) {
    final DdTheme dd = context.dd;
    final DdColors c = dd.colors;
    final bool sheet = _DdSheetScope.of(context);
    final Widget header = Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        DdSpace.s24,
        sheet ? DdSpace.s8 : DdSpace.s20,
        closeTooltip == null ? DdSpace.s24 : DdSpace.s12,
        DdSpace.s12,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                title,
                style: dd.type.heading2.copyWith(color: c.textPrimary),
              ),
            ),
          ),
          if (closeTooltip != null)
            DdIconButton(
              icon: Icons.close,
              tooltip: closeTooltip!,
              size: DdIconButtonSize.sm,
              onPressed: () => Navigator.of(context).maybePop(),
            ),
        ],
      ),
    );
    final Widget footer = actions.isEmpty
        ? const SizedBox(height: DdSpace.s24)
        // `dd-dialog__footer`: `border-subtle` top rule on `surface-overlay`.
        : Container(
            padding: const EdgeInsets.symmetric(
              horizontal: DdSpace.s24,
              vertical: DdSpace.s16,
            ),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: c.borderSubtle)),
            ),
            child: OverflowBar(
              alignment: MainAxisAlignment.end,
              spacing: DdSpace.s8,
              overflowSpacing: DdSpace.s8,
              overflowAlignment: OverflowBarAlignment.end,
              children: actions,
            ),
          );
    Widget content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        header,
        Flexible(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              DdSpace.s24,
              0,
              DdSpace.s24,
              actions.isEmpty ? 0 : DdSpace.s20,
            ),
            child: child,
          ),
        ),
        footer,
      ],
    );
    if (onSubmit != null) {
      content = CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          const SingleActivator(LogicalKeyboardKey.enter, control: true):
              onSubmit!,
        },
        child: content,
      );
    }
    content = Semantics(
      role: SemanticsRole.dialog,
      namesRoute: true,
      scopesRoute: true,
      explicitChildNodes: true,
      label: title,
      child: content,
    );
    if (sheet) return SafeArea(child: content);
    // The surface, frame and `shadow-overlay` are drawn here: Material's
    // elevation shadow does not follow the token.
    return Dialog(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.all(DdSpace.s16),
      shape: const RoundedRectangleBorder(borderRadius: DdRadius.borderXl),
      child: Container(
        constraints: BoxConstraints(maxWidth: width.value),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: c.surfaceOverlay,
          borderRadius: DdRadius.borderXl,
          border: Border.all(color: c.borderDefault),
          boxShadow: ddOverlayShadows(dd.shadows.overlay),
        ),
        child: Material(type: MaterialType.transparency, child: content),
      ),
    );
  }
}

/// Shows a [DdDialog] (UI §7.8): a centred dialog on tablet and desktop, a
/// bottom sheet on phone (< 600). Click outside closes only when
/// [barrierDismissible] (no unsaved data).
Future<T?> showDdDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = false,
}) {
  final bool phone = MediaQuery.sizeOf(context).width < DdBreakpoints.tablet;
  if (!phone) {
    return showDdModal<T>(
      context: context,
      barrierDismissible: barrierDismissible,
      builder: builder,
    );
  }
  final DdColors c = context.dd.colors;
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    isDismissible: barrierDismissible,
    enableDrag: barrierDismissible,
    useSafeArea: true,
    // A visible handle is draggable even with enableDrag false, so a sheet
    // that must not close (unsaved data) shows none.
    showDragHandle: barrierDismissible,
    backgroundColor: c.surfaceOverlay,
    barrierColor: c.scrim,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(DdRadius.xxl)),
    ),
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
      child: _DdSheetScope(child: Builder(builder: builder)),
    ),
  );
}

/// Opens a centred modal with the Dream UI entrance (UI §2.6): 240 ms
/// ease-out fade plus scale 0.98 → 1 (instant under reduced motion), on the
/// `scrim` barrier. [showDdDialog] and [ddConfirm] use it; call it directly
/// for other dialog widgets.
Future<T?> showDdModal<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = false,
  bool useRootNavigator = true,
}) {
  final DdTheme dd = context.dd;
  final NavigatorState navigator = Navigator.of(
    context,
    rootNavigator: useRootNavigator,
  );
  final CapturedThemes themes = InheritedTheme.capture(
    from: context,
    to: navigator.context,
  );
  final Animatable<double> scale = Tween<double>(begin: 0.98, end: 1);
  return navigator.push<T>(
    RawDialogRoute<T>(
      barrierDismissible: barrierDismissible,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: dd.colors.scrim,
      transitionDuration: dd.motion.slow,
      pageBuilder: (ctx, _, _) =>
          themes.wrap(SafeArea(child: Builder(builder: builder))),
      transitionBuilder: (ctx, animation, _, child) {
        final Animation<double> curved = CurvedAnimation(
          parent: animation,
          curve: dd.motion.enterCurve,
          reverseCurve: dd.motion.exitCurve,
        );
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(scale: scale.animate(curved), child: child),
        );
      },
    ),
  );
}
