// Shared pieces of the platform console (D-027, docs/specs/platform-admin.md):
// the reason dialog every destructive action goes through, the text edit
// dialog (plan / notes), the busy guard against double taps, badges, facts
// and the paging footer.
//
// Look: the DREAM DEV Console of the Dream UI artboards (_shell/shell-console,
// adm/ADM-02…ADM-B-31): a page head per tab, list cards (`dd-card` with a
// `dd-filterbar`, `dd-table` rows on a tablet / desktop and `dd-list` rows
// on a phone), `adm-kv` facts and `dd-dialog` chrome on the AlertDialogs.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/platform/platform_providers.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';

/// Widest content column of the console (tables use the whole content
/// width up to `content-max`).
const platformMaxWidth = DdSizesTokens.contentMax;

/// Centers [child] in a column at most [maxWidth] wide.
class PlatformColumn extends StatelessWidget {
  const PlatformColumn({super.key, required this.child, this.maxWidth = platformMaxWidth});
  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: child,
    ),
  );
}

/// A tab or page body: the page gutter around a [PlatformColumn], scrolling.
class PlatformScrollPage extends StatelessWidget {
  const PlatformScrollPage({super.key, required this.children, this.maxWidth = platformMaxWidth});
  final List<Widget> children;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final g = ddPageGutter(context);
    return ColoredBox(
      color: context.dd.colors.canvas,
      child: ListView(
        padding: EdgeInsets.fromLTRB(g, g, g, g + DdSpace.s16),
        children: [
          PlatformColumn(
            maxWidth: maxWidth,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
          ),
        ],
      ),
    );
  }
}

/// Page head inside a console tab (`dd-page-header`): title, one line of
/// facts and the actions on the right (under the title on a phone).
class PlatformHead extends StatelessWidget {
  const PlatformHead({super.key, required this.title, this.subtitle, this.actions = const []});
  final String title;
  final String? subtitle;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final phone = DdLayout.of(context).isPhone;
    final titles = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          header: true,
          child: Text(title, style: (phone ? dd.type.heading2 : dd.type.heading1).copyWith(color: c.textPrimary)),
        ),
        if ((subtitle ?? '').isNotEmpty) ...[
          const SizedBox(height: DdSpace.s4),
          Text(subtitle!, style: dd.type.bodySm.copyWith(color: c.textTertiary)),
        ],
      ],
    );
    // Beside the title the actions keep to the right edge when they wrap
    // (not a ragged left edge under the first one); on a phone they start
    // under the title.
    final bar = Wrap(
      spacing: DdSpace.s8,
      runSpacing: DdSpace.s8,
      alignment: phone ? WrapAlignment.start : WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: actions,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: DdSpace.s16),
      child: phone || actions.isEmpty
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                titles,
                if (actions.isNotEmpty) ...[const SizedBox(height: DdSpace.s12), bar],
              ],
            )
          : LayoutBuilder(
              // The facts line takes the free width; the actions take what
              // they need, at most 55 % of the row (then they wrap).
              builder: (context, box) => Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: titles),
                  const SizedBox(width: DdSpace.s16),
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: box.maxWidth * 0.55),
                    child: Align(alignment: AlignmentDirectional.topEnd, widthFactor: 1, child: bar),
                  ),
                ],
              ),
            ),
    );
  }
}

/// One operation at a time: a second tap while an operation runs is
/// ignored, success / failure is shown as a toast.
mixin PlatformBusy<T extends StatefulWidget> on State<T> {
  bool busy = false;

  /// Runs [op]; returns true on success. Ignored (false) while busy.
  Future<bool> runPlatform(Future<void> Function() op, {String? success}) async {
    if (busy) return false;
    setState(() => busy = true);
    try {
      await op();
      if (mounted && success != null) showSuccess(context, success);
      return true;
    } catch (e) {
      if (mounted) showError(context, e);
      return false;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
}

// ------------------------------------------------------------------ styles

/// `dd-btn--danger` on a [FilledButton] (block, deactivate, confirm a
/// destructive reason).
ButtonStyle platformDangerStyle(BuildContext context) {
  final c = context.dd.colors;
  return FilledButton.styleFrom(
    backgroundColor: c.danger,
    foregroundColor: c.onDanger,
    disabledBackgroundColor: c.surface2,
    disabledForegroundColor: c.textDisabled,
  );
}

/// `dd-btn--danger-secondary` on an [OutlinedButton] / [TextButton]: danger
/// text on the surface.
ButtonStyle platformDangerOutlineStyle(BuildContext context) {
  final c = context.dd.colors;
  return OutlinedButton.styleFrom(foregroundColor: c.dangerText, disabledForegroundColor: c.textDisabled);
}

/// Spinner in a button's icon slot while it works.
class PlatformButtonSpinner extends StatelessWidget {
  const PlatformButtonSpinner({super.key});
  @override
  Widget build(BuildContext context) =>
      const SizedBox.square(dimension: DdSizesTokens.iconSm, child: CircularProgressIndicator(strokeWidth: 2));
}

// ----------------------------------------------------------------- pieces

/// Up to two initials of a name or e-mail (`dd-avatar`).
String platformInitials(String s) {
  // Quotes are not letters: «Магазин «Нур»» → «МН», not «М«».
  final base = (s.contains('@') ? s.split('@').first : s).replaceAll(RegExp("[«»\"“”„'‘’]"), ' ');
  final words = base.split(RegExp(r'[\s._\-]+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return '?';
  if (words.length == 1) {
    final w = words.first;
    return (w.length >= 2 ? w.substring(0, 2) : w).toUpperCase();
  }
  return (words[0][0] + words[1][0]).toUpperCase();
}

/// `dd-avatar`: initials (or an [icon]) on a disc / square.
class PlatformAvatar extends StatelessWidget {
  const PlatformAvatar({
    super.key,
    this.label = '',
    this.icon,
    this.size = DdSizesTokens.avatarMd,
    this.square = false,
    this.tone = DdTone.neutral,
  });
  final String label;
  final DdIconData? icon;
  final double size;
  final bool square;
  final DdTone tone;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final (Color bg, Color fg) = switch (tone) {
      DdTone.neutral => (c.surface3, c.textSecondary),
      _ => (tone.colors(c).subtle, tone.colors(c).text),
    };
    final big = size >= DdSizesTokens.avatarXl;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bg,
        shape: square ? BoxShape.rectangle : BoxShape.circle,
        borderRadius: square ? (big ? DdRadius.borderMd : DdRadius.borderSm) : null,
      ),
      child: icon != null
          ? DdIcon(icon!, size: big ? DdSizesTokens.iconLg : DdSizesTokens.iconSm, color: fg)
          : Text(
              label,
              maxLines: 1,
              style: (big ? dd.type.heading3 : dd.type.caption).copyWith(color: fg, fontWeight: FontWeight.w600),
            ),
    );
  }
}

/// Inline error with an optional retry (`dd-banner--danger`). Keeps the
/// `sync-error` key of the old SyncErrorBox.
class PlatformErrorBox extends StatelessWidget {
  const PlatformErrorBox(this.error, {super.key, this.onRetry});
  final Object error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => DdBanner(
    key: const ValueKey('sync-error'),
    variant: DdBannerVariant.danger,
    message: errorText(error),
    actions: [if (onRetry != null) DdBannerAction(label: context.l10n.commonRetry, onPressed: onRetry)],
  );
}

/// `dd-empty` with a Lucide icon: compact inside cards, roomy on a page.
class PlatformEmpty extends StatelessWidget {
  const PlatformEmpty({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.compact = false,
    this.danger = false,
    this.action,
  });
  final DdIconData icon;
  final String title;
  final String? message;
  final bool compact;
  final bool danger;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: DdSpace.s24, vertical: compact ? DdSpace.s24 : DdSpace.s40),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Semantics(
            container: true,
            liveRegion: danger,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: DdSizesTokens.emptyDisc,
                  height: DdSizesTokens.emptyDisc,
                  decoration: BoxDecoration(color: danger ? c.dangerSubtle : c.surface3, shape: BoxShape.circle),
                  alignment: Alignment.center,
                  child: DdIcon(icon, size: DdSizesTokens.iconLg, color: danger ? c.dangerText : c.textTertiary),
                ),
                const SizedBox(height: DdSpace.s16),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: dd.type.heading3.copyWith(color: c.textPrimary),
                ),
                if ((message ?? '').isNotEmpty) ...[
                  const SizedBox(height: DdSpace.s6),
                  Text(
                    message!,
                    textAlign: TextAlign.center,
                    style: dd.type.bodySm.copyWith(color: c.textSecondary),
                  ),
                ],
                if (action != null) ...[const SizedBox(height: DdSpace.s20), action!],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Skeleton rows of a list card while the first page loads (avatar 32 and
/// two text lines).
class PlatformLoadingRows extends StatelessWidget {
  const PlatformLoadingRows({super.key, this.rows = 6});
  final int rows;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    return Semantics(
      label: MaterialLocalizations.of(context).refreshIndicatorSemanticLabel,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < rows; i++)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s12),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: c.borderSubtle)),
              ),
              child: Row(
                children: [
                  const DdSkeleton.circle(size: DdSizesTokens.avatarMd),
                  const SizedBox(width: DdSpace.s12),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, box) => Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          DdSkeleton.text(width: box.maxWidth * (i.isEven ? 0.62 : 0.48)),
                          const SizedBox(height: DdSpace.s6),
                          DdSkeleton.text(width: box.maxWidth * 0.3),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// A list card (`dd-card`, no padding, clipped): optional [toolbar]
/// (`dd-filterbar`), the [children] rows and an optional [footer].
class PlatformListCard extends StatelessWidget {
  const PlatformListCard({super.key, this.toolbar, required this.children, this.footer});
  final Widget? toolbar;
  final List<Widget> children;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    return DdCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (toolbar != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s12),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: c.borderSubtle)),
              ),
              child: toolbar,
            ),
          ...children,
          ?footer,
        ],
      ),
    );
  }
}

/// A titled card section (`dd-card` with a `dd-card__header`) whose body is
/// rows (members, devices, stores of an account).
class PlatformSectionCard extends StatelessWidget {
  const PlatformSectionCard({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    required this.child,
    this.padded = false,
  });
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget child;

  /// Body padding (kv facts); rows run edge to edge.
  final bool padded;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    return DdCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: c.borderSubtle)),
            ),
            child: DdCardHeader(title: title, subtitle: subtitle, trailing: trailing),
          ),
          Padding(
            padding: padded
                ? const EdgeInsets.fromLTRB(DdSpace.s20, DdSpace.s16, DdSpace.s20, DdSpace.s20)
                : EdgeInsets.zero,
            child: child,
          ),
        ],
      ),
    );
  }
}

/// A column of a console table (`dd-table`): flexible ([flex]) or fixed
/// ([width]); [end] right-aligns numbers and actions.
class PlatformCol {
  const PlatformCol(this.label, {this.flex = 0, this.width, this.end = false});
  final String label;
  final int flex;
  final double? width;
  final bool end;
}

List<Widget> _cells(List<PlatformCol> cols, List<Widget> cells) => [
  for (final (i, col) in cols.indexed) ...[
    if (i > 0) const SizedBox(width: DdSpace.s12),
    if (col.flex > 0)
      Expanded(
        flex: col.flex,
        child: Align(
          alignment: col.end ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
          child: i < cells.length ? cells[i] : const SizedBox.shrink(),
        ),
      )
    else
      SizedBox(
        width: col.width,
        child: Align(
          alignment: col.end ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
          child: i < cells.length ? cells[i] : const SizedBox.shrink(),
        ),
      ),
  ],
];

/// Header row of a console table: `surface-2`, 40 high, `table-head` labels
/// (a label longer than its column — ky «Төлөнгөн мөөнөт» over a date —
/// takes a second line instead of an ellipsis).
class PlatformTableHead extends StatelessWidget {
  const PlatformTableHead(this.columns, {super.key});
  final List<PlatformCol> columns;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final style = dd.type.tableHead.copyWith(color: c.textSecondary);
    return Container(
      constraints: const BoxConstraints(minHeight: DdSizesTokens.rowHeader),
      padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16),
      decoration: BoxDecoration(
        color: c.surface2,
        border: Border(bottom: BorderSide(color: c.borderDefault)),
      ),
      child: ExcludeSemantics(
        child: Row(
          children: _cells(columns, [
            for (final col in columns)
              Text(
                col.label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: style,
                textAlign: col.end ? TextAlign.end : TextAlign.start,
              ),
          ]),
        ),
      ),
    );
  }
}

/// A body row of a console table: 56 high, hover `surface-3`, bottom border.
class PlatformTableRow extends StatelessWidget {
  const PlatformTableRow({super.key, required this.columns, required this.cells, this.onTap});
  final List<PlatformCol> columns;
  final List<Widget> cells;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    return _HoverRow(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: DdSizesTokens.rowPos),
        padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s8),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: c.borderSubtle)),
        ),
        child: Row(children: _cells(columns, cells)),
      ),
    );
  }
}

class _HoverRow extends StatelessWidget {
  const _HoverRow({required this.child, this.onTap});
  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        hoverColor: c.surface3,
        highlightColor: c.borderSubtle,
        splashFactory: NoSplash.splashFactory,
        child: child,
      ),
    );
  }
}

/// Text of a table cell: [title] in `body-strong` over a `caption` [sub].
/// [titleLines]: a store name may take two lines rather than lose its end.
class PlatformCellText extends StatelessWidget {
  const PlatformCellText(this.title, {super.key, this.sub, this.mono = false, this.titleLines = 1});
  final String title;
  final String? sub;
  final bool mono;
  final int titleLines;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          maxLines: titleLines,
          overflow: TextOverflow.ellipsis,
          style: dd.type.bodyStrong.copyWith(color: c.textPrimary),
        ),
        if ((sub ?? '').isNotEmpty)
          Text(
            sub!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: (mono ? dd.type.monoSm : dd.type.caption).copyWith(color: c.textTertiary),
          ),
      ],
    );
  }
}

/// A number or date of a table cell (`dd-table__num`, tabular figures).
class PlatformNum extends StatelessWidget {
  const PlatformNum(this.text, {super.key, this.strong = false});
  final String text;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    return Text(
      text,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.fade,
      textAlign: TextAlign.end,
      style: (strong ? dd.type.numericStrong : dd.type.numeric).copyWith(
        color: strong ? dd.colors.textPrimary : dd.colors.textSecondary,
      ),
    );
  }
}

/// The trailing chevron of an openable row.
class PlatformChevron extends StatelessWidget {
  const PlatformChevron({super.key});
  @override
  Widget build(BuildContext context) =>
      DdIcon(DdIcons.chevronRight, size: DdSizesTokens.iconSm, color: context.dd.colors.textTertiary);
}

// ----------------------------------------------------------------- dialogs

/// `dd-dialog` header of the console dialogs: an icon disc and the title.
class PlatformDialogTitle extends StatelessWidget {
  const PlatformDialogTitle(this.title, {super.key, this.icon, this.tone = DdTone.primary});
  final String title;
  final DdIconData? icon;
  final DdTone tone;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final tc = tone.colors(c);
    return Row(
      children: [
        if (icon != null) ...[
          Container(
            width: DdSizesTokens.avatarLg,
            height: DdSizesTokens.avatarLg,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: tc.subtle, shape: BoxShape.circle),
            child: DdIcon(icon!, size: DdSizesTokens.iconMd, color: tc.text),
          ),
          const SizedBox(width: DdSpace.s12),
        ],
        Expanded(
          child: Text(title, style: dd.type.heading3.copyWith(color: c.textPrimary)),
        ),
      ],
    );
  }
}

/// Paddings of the `dd-dialog` chrome on an [AlertDialog].
const platformDialogTitlePadding = EdgeInsets.fromLTRB(DdSpace.s24, DdSpace.s24, DdSpace.s24, DdSpace.s12);
const platformDialogContentPadding = EdgeInsets.fromLTRB(DdSpace.s24, 0, DdSpace.s24, DdSpace.s8);
const platformDialogActionsPadding = EdgeInsets.fromLTRB(DdSpace.s24, DdSpace.s16, DdSpace.s24, DdSpace.s24);

/// The actions of a console dialog: a row on the right on a tablet or a
/// desktop; on a phone one under the other, full width, the main one
/// ([primaryLast]: the last of [actions]) on top. A long label (uz, ky) once
/// pushed «Отмена» alone onto its own right-aligned line over the main
/// button.
List<Widget> platformDialogActions(BuildContext context, List<Widget> actions, {bool primaryLast = true}) =>
    DdLayout.of(context).isPhone && actions.length > 1
        ? [PlatformStackedActions(primaryLast ? actions.reversed.toList() : actions)]
        : actions;

/// Dialog actions one under the other, full width (a phone).
class PlatformStackedActions extends StatelessWidget {
  const PlatformStackedActions(this.actions, {super.key});
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Column(
    key: const ValueKey('platform-dialog-actions-stacked'),
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (i, a) in actions.indexed) ...[
        if (i > 0) const SizedBox(height: DdSpace.s8),
        a,
      ],
    ],
  );
}

/// The console's dialogs on a phone: 16 px from the screen edges, not 40
/// (two segments, «Администратор | Владелец», then fit their words).
ThemeData platformPhoneDialogTheme(ThemeData t) => t.copyWith(
  dialogTheme: t.dialogTheme.copyWith(
    insetPadding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s24),
  ),
);

/// Lead text of a dialog (`body`, secondary).
class PlatformDialogLead extends StatelessWidget {
  const PlatformDialogLead(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) =>
      Text(text, style: context.dd.type.body.copyWith(color: context.dd.colors.textSecondary));
}

/// Label above a control in a dialog (`dd-label`).
class PlatformFieldLabel extends StatelessWidget {
  const PlatformFieldLabel(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: DdSpace.s6),
    child: Text(text, style: context.dd.type.label.copyWith(color: context.dd.colors.textPrimary)),
  );
}

/// Width of a console dialog: [width] on a tablet / desktop, the screen
/// minus the gutters on a phone.
/// (The dialog clamps a wider request to the room it has.)
double platformDialogWidth(BuildContext context, [double width = DdSizesTokens.dialogMd]) => width;

/// Confirmation with a required reason (block, unblock, remove a member…).
/// Returns the trimmed reason, or null when cancelled.
Future<String?> askPlatformReason(
  BuildContext context, {
  required String title,
  required String message,
  required String ok,
  bool destructive = true,
}) => showDialog<String>(
  context: context,
  builder: (_) => _ReasonDialog(title: title, message: message, ok: ok, destructive: destructive),
);

class _ReasonDialog extends StatefulWidget {
  const _ReasonDialog({required this.title, required this.message, required this.ok, required this.destructive});
  final String title;
  final String message;
  final String ok;
  final bool destructive;

  @override
  State<_ReasonDialog> createState() => _ReasonDialogState();
}

class _ReasonDialogState extends State<_ReasonDialog> {
  final _form = GlobalKey<FormState>();
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  void _submit() {
    if (_form.currentState?.validate() ?? false) Navigator.pop(context, _reason.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return AlertDialog(
      key: const ValueKey('platform-reason-dialog'),
      titlePadding: platformDialogTitlePadding,
      contentPadding: platformDialogContentPadding,
      actionsPadding: platformDialogActionsPadding,
      title: PlatformDialogTitle(
        widget.title,
        icon: widget.destructive ? DdIcons.ban : DdIcons.shieldCheck,
        tone: widget.destructive ? DdTone.danger : DdTone.primary,
      ),
      scrollable: true,
      content: SizedBox(
        width: platformDialogWidth(context, DdSizesTokens.dialogSm + DdSpace.s40),
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PlatformDialogLead(widget.message),
              const SizedBox(height: DdSpace.s16),
              DdTextField(
                fieldKey: const ValueKey('platform-reason'),
                controller: _reason,
                autofocus: true,
                maxLength: PlatformApi.maxReasonLength,
                counterText: null,
                minLines: 3,
                maxLines: 5,
                textInputAction: TextInputAction.done,
                // Up to four lines, so the hint is never cut on a phone
                // (uz / ky); the 0/500 counter stays under the field.
                label: l.platformReason,
                helper: l.platformReasonHelp,
                helperMaxLines: 4,
                validator: (v) => (v ?? '').trim().isEmpty ? l.commonRequired : null,
                onSubmitted: (_) => _submit(),
              ),
            ],
          ),
        ),
      ),
      actions: platformDialogActions(context, [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l.commonCancel)),
        FilledButton(
          key: const ValueKey('platform-reason-ok'),
          style: widget.destructive ? platformDangerStyle(context) : null,
          onPressed: _submit,
          child: Text(widget.ok),
        ),
      ]),
    );
  }
}

/// Before a store is handed to the account [p] (add member, store for a
/// client): an account whose e-mail is not verified may belong to anyone who
/// signed up with that address first, so the admin sees the e-mail and the
/// UID and confirms. True to go on (always for a verified e-mail).
Future<bool> confirmUnverifiedProfile(BuildContext context, PlatformProfile p) async {
  if (p.emailVerified) return true;
  final l = context.l10n;
  return confirm(
    context,
    title: l.platformEmailUnverified,
    message: l.platformUnverifiedMessage(p.email, p.uid),
    ok: l.platformUnverifiedOk,
    destructive: true,
  );
}

/// «E-mail не подтверждён» pill.
class PlatformUnverifiedBadge extends StatelessWidget {
  const PlatformUnverifiedBadge({super.key});
  @override
  Widget build(BuildContext context) => DdStatusPill(label: context.l10n.platformEmailUnverified, tone: DdTone.warning);
}

/// Edits one text value (plan, notes). Returns the trimmed text (may be
/// empty: clears the value), or null when cancelled.
Future<String?> askPlatformText(
  BuildContext context, {
  required String title,
  required String label,
  required String initial,
  required int maxLength,
  bool multiline = false,
}) => showDialog<String>(
  context: context,
  builder: (_) => _TextDialog(title: title, label: label, initial: initial, maxLength: maxLength, multiline: multiline),
);

class _TextDialog extends StatefulWidget {
  const _TextDialog({
    required this.title,
    required this.label,
    required this.initial,
    required this.maxLength,
    required this.multiline,
  });
  final String title;
  final String label;
  final String initial;
  final int maxLength;
  final bool multiline;

  @override
  State<_TextDialog> createState() => _TextDialogState();
}

class _TextDialogState extends State<_TextDialog> {
  late final _text = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _submit() => Navigator.pop(context, _text.text.trim());

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return AlertDialog(
      key: const ValueKey('platform-text-dialog'),
      titlePadding: platformDialogTitlePadding,
      contentPadding: platformDialogContentPadding,
      actionsPadding: platformDialogActionsPadding,
      title: PlatformDialogTitle(widget.title, icon: widget.multiline ? DdIcons.stickyNote : DdIcons.tag),
      scrollable: true,
      content: SizedBox(
        width: platformDialogWidth(context, DdSizesTokens.dialogSm + DdSpace.s64),
        child: DdTextField(
          fieldKey: const ValueKey('platform-text'),
          controller: _text,
          autofocus: true,
          maxLength: widget.maxLength,
          counterText: null,
          minLines: widget.multiline ? 4 : 1,
          maxLines: widget.multiline ? 10 : 1,
          keyboardType: widget.multiline ? TextInputType.multiline : TextInputType.text,
          textInputAction: widget.multiline ? TextInputAction.newline : TextInputAction.done,
          label: widget.label,
          onSubmitted: widget.multiline ? null : (_) => _submit(),
        ),
      ),
      actions: platformDialogActions(context, [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l.commonCancel)),
        FilledButton(key: const ValueKey('platform-text-ok'), onPressed: _submit, child: Text(l.commonSave)),
      ]),
    );
  }
}

/// A store name for a sentence: as it is when it carries its own quotes
/// («Магазин «Нур»», “Korzinka” Mini), else in the UI language's quotes
/// («Нур» in ru / ky, “Nur” in uz / en). The sentences have no quotes of
/// their own, so a quoted name is never wrapped in a second pair.
String platformQuotedName(AppLocalizations l, String name) =>
    RegExp('[«»“”„"]').hasMatch(name) ? name : l.platformQuoted(name);

/// «Заблокирован» pill.
class PlatformBlockedBadge extends StatelessWidget {
  const PlatformBlockedBadge({super.key});
  @override
  Widget build(BuildContext context) => DdStatusPill(label: context.l10n.platformBlocked, tone: DdTone.danger);
}

/// One `adm-kv` row: the label (`dt`, tertiary) and the value (`dd`,
/// right-aligned); [wide] puts a long value (notes) under its label.
class PlatformFact extends StatelessWidget {
  const PlatformFact(
    this.label,
    this.value, {
    super.key,
    this.selectable = false,
    this.wide = false,
    this.mono = false,
  });
  final String label;
  final String value;
  final bool selectable;
  final bool wide;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final labelStyle = dd.type.bodySm.copyWith(color: c.textTertiary);
    final style = (mono ? dd.type.monoSm : dd.type.bodySm).copyWith(
      color: c.textPrimary,
      fontWeight: FontWeight.w500,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final align = wide ? TextAlign.start : TextAlign.end;
    final v = selectable
        ? SelectableText(value, style: style, textAlign: align)
        : Text(value, style: style, textAlign: align);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: DdSpace.s4),
      child: wide
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(label, style: labelStyle),
                const SizedBox(height: DdSpace.s4),
                v,
              ],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              // The value box hugs the end even when the label is short.
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                // A long uz/ky label wraps instead of pushing the value out.
                Flexible(child: Text(label, style: labelStyle)),
                const SizedBox(width: DdSpace.s16),
                Expanded(child: v),
              ],
            ),
    );
  }
}

String platformDate(DateTime? d) => d == null ? '—' : formatDateTime(d);

/// Banner of a blocked store or account: reason and date
/// (`dd-banner--danger`; the ban icon is the Material block, which the
/// tests look for).
class PlatformBlockedBanner extends StatelessWidget {
  const PlatformBlockedBanner({super.key, required this.text, this.reason, this.at});
  final String text;
  final String? reason;
  final DateTime? at;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final lines = [
      if ((reason ?? '').isNotEmpty) l.platformReasonValue(reason!),
      if (at != null) l.platformBlockedAt(formatDateTime(at!)),
    ];
    return DdBanner(
      key: const ValueKey('platform-blocked-banner'),
      variant: DdBannerVariant.danger,
      icon: Icons.block,
      title: lines.isEmpty ? null : text,
      message: lines.isEmpty ? text : lines.join('\n'),
    );
  }
}

/// Footer of a paged list (`adm-card-foot`): spinner, error with retry, or
/// «Загрузить ещё».
class PlatformPageFooter extends StatelessWidget {
  const PlatformPageFooter({super.key, required this.last, required this.onMore, required this.onRetry});
  final AsyncValue<PlatformPage<Object?>> last;
  final VoidCallback onMore;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.dd.colors;
    final Widget? child = switch (last) {
      AsyncData(:final value) when value.hasMore => Center(
        child: OutlinedButton.icon(
          key: const ValueKey('platform-load-more'),
          onPressed: onMore,
          icon: const DdIcon(DdIcons.chevronDown),
          label: Text(l.platformLoadMore),
        ),
      ),
      AsyncData() => null,
      AsyncError(:final error) => PlatformErrorBox(error, onRetry: onRetry),
      _ => const Center(
        child: SizedBox.square(dimension: DdSizesTokens.iconMd, child: CircularProgressIndicator(strokeWidth: 2.5)),
      ),
    };
    if (child == null) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: DdSpace.s20, vertical: DdSpace.s12),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: c.borderSubtle)),
      ),
      child: child,
    );
  }
}

/// `dd-filterbar`: the [search] field and [actions] side by side, the
/// actions below the field on a phone or a bar narrower than [stackBelow]
/// (a tablet's narrow pane: the field, the filters and the summary would
/// not fit on one line); [summary] at the end.
class PlatformToolbar extends StatelessWidget {
  const PlatformToolbar({super.key, required this.search, this.actions = const [], this.summary});
  final Widget search;
  final List<Widget> actions;
  final String? summary;

  /// Below this width the bar is stacked as on a phone.
  static const stackBelow = 640.0;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final summaryText = (summary ?? '').isEmpty
        ? null
        : Text(summary!, style: dd.type.bodySm.copyWith(color: dd.colors.textTertiary));
    Widget stacked() => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            search,
            if (actions.isNotEmpty) ...[
              const SizedBox(height: DdSpace.s8),
              Wrap(spacing: DdSpace.s8, runSpacing: DdSpace.s8, children: actions),
            ],
            if (summaryText != null) ...[const SizedBox(height: DdSpace.s8), summaryText],
          ],
        );
    if (DdLayout.of(context).isPhone) return stacked();
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth < stackBelow) return stacked();
        // The search keeps 200–320 px (a third of the bar); the filters wrap
        // onto a second line only when they do not fit next to it.
        // When they do wrap, the search and «Найдено …» stay on the first
        // line with the first chips (they once floated between two rows).
        final searchWidth = (box.maxWidth / 3).clamp(200.0, 320.0);
        final line = context.dd.sizes.controlSm;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: searchWidth, child: search),
            if (actions.isNotEmpty) ...[
              const SizedBox(width: DdSpace.s8),
              Expanded(child: Wrap(spacing: DdSpace.s8, runSpacing: DdSpace.s8, children: actions)),
            ] else
              const Spacer(),
            if (summaryText != null) ...[
              const SizedBox(width: DdSpace.s12),
              SizedBox(height: line, child: Center(child: summaryText)),
            ],
          ],
        );
      },
    );
  }
}

/// A `dd-list` row: [leading], [content] and [trailing] in a row, hover
/// `surface-3`, a bottom border; on a phone the trailing buttons go under
/// the text. [compact] forces either (a list that chose cards for a narrow
/// pane of a tablet puts its buttons under the text too).
class PlatformRowCard extends StatelessWidget {
  const PlatformRowCard({super.key, required this.content, this.leading, this.trailing, this.onTap, this.compact});
  final Widget content;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool? compact;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    // A chevron stays in the row; buttons go under the text.
    final compact = trailing is! PlatformChevron && (this.compact ?? DdLayout.of(context).isPhone);
    final main = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (leading != null) ...[leading!, const SizedBox(width: DdSpace.s12)],
        Expanded(child: content),
        if (!compact && trailing != null) ...[const SizedBox(width: DdSpace.s12), trailing!],
      ],
    );
    return _HoverRow(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: DdSizesTokens.rowPos),
        padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s12),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: c.borderSubtle)),
        ),
        child: compact && trailing != null
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  main,
                  const SizedBox(height: DdSpace.s8),
                  Align(alignment: AlignmentDirectional.centerEnd, child: trailing),
                ],
              )
            : main,
      ),
    );
  }
}

/// Title line with pills, and secondary lines (`dd-list-item__title` /
/// `__meta`).
class PlatformItemText extends StatelessWidget {
  const PlatformItemText({super.key, required this.title, this.badges = const [], this.lines = const []});
  final String title;
  final List<Widget> badges;
  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          spacing: DdSpace.s6,
          runSpacing: DdSpace.s4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(title, style: dd.type.bodyStrong.copyWith(color: c.textPrimary)),
            ...badges,
          ],
        ),
        for (final s in lines)
          if (s.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: DdSpace.s2),
              child: Text(s, style: dd.type.caption.copyWith(color: c.textTertiary)),
            ),
      ],
    );
  }
}

// ------------------------------------------------------------------ app bar

/// What the console's pages need from the shell (lib/features/platform/
/// platform_shell.dart): the signed-in account, sign out / leave, the phone
/// menu, and where the page is (for the crumbs of the top bar).
class PlatformShellScope extends InheritedWidget {
  const PlatformShellScope({
    super.key,
    required this.group,
    required this.section,
    required this.email,
    required this.isOwner,
    required this.onSignOut,
    required this.onLeave,
    required this.openMenu,
    required this.menuVisible,
    required super.child,
  });

  /// Menu group of the open section (null: «Обзор»).
  final String? group;

  /// Label of the open section.
  final String section;
  final String email;
  final bool isOwner;
  final VoidCallback onSignOut;
  final VoidCallback onLeave;

  /// Opens the menu drawer (phone, and the rail's «Развернуть меню»).
  final VoidCallback openMenu;

  /// The sidebar or the rail is on screen (tablet / desktop).
  final bool menuVisible;

  static PlatformShellScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PlatformShellScope>();

  @override
  bool updateShouldNotify(PlatformShellScope old) =>
      group != old.group ||
      section != old.section ||
      email != old.email ||
      isOwner != old.isOwner ||
      menuVisible != old.menuVisible;
}

/// Console topbar (`_shell/shell-console`). Inside the console shell
/// ([PlatformShellScope]): the menu button on a phone (a page opened from a
/// list gets the back arrow instead), the crumbs «Группа › Раздел › Магазин»,
/// the [actions], the cloud status and the signed-in account with «Выйти».
/// Outside it (sign-in, claim, no access): the DREAM DEV Console brand and
/// [crumb]; [bottom] holds second-level tabs. Without [leading] a pushed
/// page keeps its implied BackButton.
PreferredSizeWidget platformAppBar(
  BuildContext context, {
  Widget? leading,
  required String crumb,
  String? email,
  bool signedIn = false,
  VoidCallback? onSignOut,
  List<Widget> actions = const [],
  PreferredSizeWidget? bottom,
}) {
  final dd = context.dd;
  final c = dd.colors;
  final phone = DdLayout.of(context).isPhone;
  final l = context.l10n;
  final scope = PlatformShellScope.maybeOf(context);
  final route = ModalRoute.of(context);
  final pushed = scope != null && route != null && !route.isFirst;
  if (scope != null) {
    email = scope.email;
    signedIn = true;
    onSignOut = scope.onSignOut;
    if (leading == null && !pushed && phone) {
      leading = IconButton(
        key: const ValueKey('platform-menu'),
        tooltip: l.platformMenuOpen,
        icon: const DdIcon(DdIcons.menu),
        onPressed: scope.openMenu,
      );
    }
  }
  Widget vsep() => Container(
    width: 1,
    height: DdSizesTokens.iconLg,
    margin: const EdgeInsets.symmetric(horizontal: DdSpace.s8),
    color: c.borderDefault,
  );
  final crumbStyle = dd.type.bodySm.copyWith(color: c.textTertiary);
  final parents = scope == null || phone
      ? const <String>[]
      : [?scope.group, if (pushed) scope.section];
  return AppBar(
    toolbarHeight: DdSizesTokens.topbarHeight,
    backgroundColor: c.surface,
    surfaceTintColor: Colors.transparent,
    elevation: 0,
    scrolledUnderElevation: 0,
    shape: Border(bottom: BorderSide(color: c.borderDefault)),
    leading: leading,
    automaticallyImplyLeading: scope == null || pushed,
    titleSpacing: scope != null && leading == null && !pushed ? DdSpace.s24 : DdSpace.s4,
    title: Row(
      children: [
        if (!phone && scope == null) ...[
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'DREAM DEV',
                style: dd.type.heading3.copyWith(color: c.textPrimary, letterSpacing: 0.32, height: 1.1),
              ),
              Text('Console', style: dd.type.caption.copyWith(color: c.textTertiary, height: 1.1)),
            ],
          ),
          vsep(),
        ],
        // dd-breadcrumbs: the parents, then the current place.
        for (final p in parents) ...[
          Flexible(
            flex: 0,
            child: Text(p, maxLines: 1, overflow: TextOverflow.ellipsis, style: crumbStyle),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: DdSpace.s6),
            child: DdIcon(DdIcons.chevronRight, size: DdSizesTokens.iconXs, color: c.textTertiary),
          ),
        ],
        Flexible(
          child: Text(
            crumb,
            key: const ValueKey('platform-crumb'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: dd.type.bodyStrong.copyWith(color: c.textPrimary),
          ),
        ),
      ],
    ),
    actions: [
      if (scope != null && !phone) ...[
        const Flexible(child: PlatformCloudStatus()),
        const SizedBox(width: DdSpace.s8),
      ],
      ...actions,
      if (signedIn) ...[
        if (actions.isNotEmpty) vsep(),
        if (email != null && !phone) ...[
          PlatformAvatar(label: platformInitials(email)),
          const SizedBox(width: DdSpace.s8),
          if (scope == null || !DdLayout.of(context).atLeast(DdLayout.desktop))
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 260),
                child: Text(
                  email,
                  key: const ValueKey('platform-account'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: dd.type.bodySm.copyWith(color: c.textSecondary),
                ),
              ),
            ),
          const SizedBox(width: DdSpace.s4),
        ],
        IconButton(
          key: const ValueKey('platform-sign-out'),
          tooltip: email == null ? l.platformSignOut : '${l.platformSignOut} ($email)',
          icon: const DdIcon(DdIcons.logOut),
          onPressed: onSignOut,
        ),
      ],
      SizedBox(width: phone ? DdSpace.s4 : DdSpace.s12),
    ],
    bottom: bottom,
  );
}

// ---------------------------------------------------------------- top bar

/// «Облако на связи · 14:32» / «Обновление…» / «Нет связи с облаком»: how
/// the last read of the console went (not a server probe: there is none on
/// the Spark plan).
class PlatformCloudStatus extends ConsumerWidget {
  const PlatformCloudStatus({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final c = context.dd.colors;
    final snap = ref.watch(platformSnapshotProvider);
    final at = snap.value?.fetchedAt;
    final (icon, tone, text) = switch (snap) {
      AsyncValue(isLoading: true) => (DdIcons.refresh, DdTone.neutral, l.platformCloudLoading),
      AsyncError(:final error) when platformIsOffline(error) =>
        (DdIcons.cloudOff, DdTone.warning, at == null ? l.platformCloudOffline : l.platformCloudOfflineAt(platformTime(at))),
      AsyncError() => (DdIcons.cloudAlert, DdTone.danger, l.platformCloudError),
      _ => (DdIcons.cloudCheck, DdTone.success, l.platformCloudOnline(platformTime(at ?? DateTime.now()))),
    };
    final tc = tone.colors(c);
    return Semantics(
      liveRegion: true,
      child: Row(
        key: const ValueKey('platform-cloud-status'),
        mainAxisSize: MainAxisSize.min,
        children: [
          DdIcon(icon, size: DdSizesTokens.iconSm, color: tone == DdTone.neutral ? c.textTertiary : tc.text),
          const SizedBox(width: DdSpace.s6),
          Flexible(
            child: Text(text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.dd.type.bodySm.copyWith(color: c.textSecondary)),
          ),
        ],
      ),
    );
  }
}

/// The time of a read: «14:32» today, else «04.12.2026 14:32».
String platformTime(DateTime t) {
  final now = DateTime.now();
  final local = t.toLocal();
  if (local.year == now.year && local.month == now.month && local.day == now.day) {
    return formatDateTime(local).split(' ').last;
  }
  return formatDateTime(local);
}

/// «данные на 14:32» of the last read (the end of a page head's facts),
/// kept on one line: a wrap never leaves «14:32» alone under «данные на».
String platformDataAt(AppLocalizations l, DateTime fetchedAt) =>
    l.platformDataAt(platformTime(fetchedAt)).replaceAll(' ', '\u00A0');
