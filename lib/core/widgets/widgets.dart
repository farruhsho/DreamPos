// Shared UI kit. Features should build screens from these so the product
// looks consistent: PageScaffold, EmptyState, ErrorView, AsyncView,
// MoneyField, QtyField, SearchField, StatCard, StatusChip, toasts, dialogs.
//
// Every widget here draws the Dream UI look (lib/core/design, UI §13.3) while
// keeping its old public signature and the Material widget types that tests
// find (Scaffold + AppBar, AlertDialog, Dialog, TextField / TextFormField,
// FilledButton, OutlinedButton, SnackBar).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/errors.dart';
import '../../l10n/l10n.dart';
import '../design/design.dart';
import '../money.dart';
import '../theme.dart';

export 'language_picker.dart';
export 'pin_pad.dart';

bool _isPhone(BuildContext context) =>
    MediaQuery.sizeOf(context).width < DdBreakpoints.tablet;

/// Standard page: Dream UI page header (`heading-1` title, subtitle in
/// `text-secondary`, actions on the right) on the `canvas` background, then
/// the body. Still a [Scaffold] with an [AppBar] (back button, tab bar in
/// [bottom], tests).
class PageScaffold extends StatelessWidget {
  const PageScaffold({
    super.key,
    required this.title,
    required this.body,
    this.actions = const [],
    this.fab,
    this.subtitle,
    this.bottom,
    this.padding = _defaultPadding,
    this.leading,
  });

  static const EdgeInsets _defaultPadding = EdgeInsets.all(DdSpace.s16);

  final String title;
  final String? subtitle;
  final Widget body;
  final List<Widget> actions;
  final Widget? fab;
  final PreferredSizeWidget? bottom;
  final EdgeInsets padding;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final DdTheme dd = context.dd;
    final DdColors c = dd.colors;
    final bool phone = _isPhone(context);
    final double g = ddPageGutter(context);
    final TextStyle titleStyle = (phone ? dd.type.heading2 : dd.type.heading1)
        .copyWith(color: c.textPrimary);
    final double barHeight = phone
        ? 56.0
        : (subtitle == null ? 56.0 : 64.0);
    // The default padding follows the page gutter (16 phone, 24 desktop,
    // 40 wide); an explicit padding is kept as given.
    final EdgeInsets bodyPadding = identical(padding, _defaultPadding) ||
            padding == _defaultPadding
        ? EdgeInsets.fromLTRB(g, DdSpace.s8, g, g)
        : padding;
    // `sh-content`: at desktop density the header starts one gutter below
    // the topbar (32 on wide screens); phones and touch tablets keep the
    // plain bar to save height.
    final double top = phone || dd.density != DdDensity.desktop
        ? 0
        : (g < DdSpace.s32 ? g : DdSpace.s32);
    final PreferredSizeWidget? tabs = bottom == null
        ? null
        : PreferredSize(
            preferredSize: bottom!.preferredSize,
            // `dd-tabs` (and its divider) sit inside the content gutter.
            child: Padding(padding: EdgeInsets.symmetric(horizontal: g), child: bottom),
          );
    final AppBar bar = AppBar(
      leading: leading,
      automaticallyImplyLeading: leading == null,
      backgroundColor: c.canvas,
      toolbarHeight: barHeight,
      titleSpacing: leading == null &&
              !(ModalRoute.of(context)?.impliesAppBarDismissal ?? false)
          ? g
          : DdSpace.s8,
      // `.dd-page-header` has no frame; a tab bar draws its own divider.
      shape: const Border(),
      title: Semantics(
        header: true,
        child: subtitle == null
            ? Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: titleStyle)
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: titleStyle),
                  const SizedBox(height: DdSpace.s2),
                  Text(subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: (phone ? dd.type.bodySm : dd.type.body)
                          .copyWith(color: c.textSecondary)),
                ],
              ),
      ),
      actions: [
        for (var i = 0; i < actions.length; i++) ...[
          if (i > 0) const SizedBox(width: DdSpace.s4),
          actions[i],
        ],
        // actions end on the content's right edge
        SizedBox(width: g),
      ],
      bottom: tabs,
    );
    return Scaffold(
      backgroundColor: c.canvas,
      appBar: top == 0
          ? bar
          : PreferredSize(
              preferredSize: Size.fromHeight(bar.preferredSize.height + top),
              child: Padding(padding: EdgeInsets.only(top: top), child: bar),
            ),
      floatingActionButton: fab,
      body: Padding(padding: bodyPadding, child: body),
    );
  }
}

/// Empty / error state in the Dream UI look (UI §7.9, `DdEmptyState`): icon
/// in a 48 px `surface-3` disc, `heading-3` title, message in
/// `text-secondary`, then [action].
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.action,
  }) : _error = false;

  const EmptyState._error({
    required this.icon,
    required this.title,
    this.message,
    this.action,
  }) : _error = true;

  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;
  final bool _error;

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    final DdType t = context.dd.type;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: DdSpace.s24, vertical: DdSpace.s32),
          child: Semantics(
            container: true,
            liveRegion: _error,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                width: DdSizesTokens.emptyDisc,
                height: DdSizesTokens.emptyDisc,
                decoration: BoxDecoration(color: c.surface3, shape: BoxShape.circle),
                child: Icon(icon,
                    size: DdSizesTokens.iconLg, color: _error ? c.dangerText : c.textSecondary),
              ),
              const SizedBox(height: DdSpace.s16),
              Text(title,
                  style: t.heading3.copyWith(color: c.textPrimary), textAlign: TextAlign.center),
              if (message != null) ...[
                const SizedBox(height: DdSpace.s6),
                Text(message!,
                    style: t.body.copyWith(color: c.textSecondary), textAlign: TextAlign.center),
              ],
              if (action != null) ...[const SizedBox(height: DdSpace.s20), action!],
            ]),
          ),
        ),
      ),
    );
  }
}

class ErrorView extends StatelessWidget {
  const ErrorView({super.key, required this.error, this.onRetry});
  final Object error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => EmptyState._error(
        icon: DdEmptyKind.error.icon,
        title: context.l10n.commonSomethingWentWrong,
        message: errorText(error),
        action: onRetry == null
            ? null
            : OutlinedButton.icon(
                onPressed: onRetry,
                icon: const DdIcon(DdIcons.refresh),
                label: Text(context.l10n.commonRetry)),
      );
}

/// Loading placeholder (SYS-20): a skeleton list where there is room for
/// one, otherwise a small spinner.
class LoadingView extends StatelessWidget {
  const LoadingView({super.key});

  static const double _row = 40;
  static const double _gap = DdSpace.s12;

  @override
  Widget build(BuildContext context) {
    final String label = context.l10n.commonLoading;
    return LayoutBuilder(builder: (context, box) {
      final bool roomy = box.hasBoundedHeight &&
          box.hasBoundedWidth &&
          box.maxHeight >= 160 &&
          box.maxWidth >= 240;
      if (!roomy) {
        return Center(
          child: Semantics(
            label: label,
            child: SizedBox.square(
              dimension: DdSizesTokens.iconLg,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: context.dd.colors.primary,
              ),
            ),
          ),
        );
      }
      final int rows = ((box.maxHeight - 20 - DdSpace.s16 - DdSpace.s16) / (_row + _gap))
          .floor()
          .clamp(1, 6);
      return Semantics(
        label: label,
        child: Padding(
          padding: const EdgeInsets.only(top: DdSpace.s8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const DdSkeleton.title(width: 180),
              const SizedBox(height: DdSpace.s16),
              for (var i = 0; i < rows; i++) ...[
                if (i > 0) const SizedBox(height: _gap),
                SizedBox(
                  height: _row,
                  child: Row(children: [
                    const DdSkeleton.circle(size: 32),
                    const SizedBox(width: DdSpace.s12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          FractionallySizedBox(
                              widthFactor: i.isEven ? 0.6 : 0.45,
                              child: const DdSkeleton.text()),
                          const SizedBox(height: DdSpace.s8),
                          FractionallySizedBox(
                              widthFactor: i.isEven ? 0.35 : 0.5,
                              child: const DdSkeleton.text()),
                        ],
                      ),
                    ),
                    const SizedBox(width: DdSpace.s16),
                    const DdSkeleton.text(width: 72),
                  ]),
                ),
              ],
            ],
          ),
        ),
      );
    });
  }
}

/// Renders an AsyncValue with consistent loading/error UI.
class AsyncView<T> extends StatelessWidget {
  const AsyncView({super.key, required this.value, required this.data, this.onRetry});
  final AsyncValue<T> value;
  final Widget Function(T data) data;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => switch (value) {
        AsyncData(:final value) => data(value),
        AsyncError(:final error) => ErrorView(error: error, onRetry: onRetry),
        _ => const LoadingView(),
      };
}

String errorText(Object e) {
  if (e is BusinessException) return e.message;
  final s = e.toString();
  if (s.contains('UNIQUE constraint failed')) {
    final l = L.current;
    if (s.contains('barcode')) return l.coreDuplicateBarcode;
    if (s.contains('card_number')) return l.coreDuplicateCard;
    if (s.contains('code')) return l.coreDuplicateCode;
    return l.coreDuplicateRecord;
  }
  return s.replaceFirst('Exception: ', '');
}

// ------------------------------------------------------------------ toasts

/// Toast-styled [SnackBar] (`.dd-toast`: `surface-raised`, `border-default`,
/// radius 8, 380 wide; the tone shows only in the icon).
SnackBar _toast(BuildContext context, String message, DdTone tone, Duration duration) {
  final DdTheme dd = context.dd;
  final DdColors c = dd.colors;
  final double screenW = MediaQuery.sizeOf(context).width;
  return SnackBar(
    behavior: SnackBarBehavior.floating,
    width: (screenW - 2 * DdSpace.s16).clamp(0.0, 380.0),
    backgroundColor: c.surfaceRaised,
    elevation: 6,
    padding: const EdgeInsetsDirectional.fromSTEB(DdSpace.s16, DdSpace.s12, DdSpace.s12, DdSpace.s12),
    shape: RoundedRectangleBorder(
      borderRadius: DdRadius.borderMd,
      side: BorderSide(color: c.borderDefault),
    ),
    duration: duration,
    content: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      DdIcon(
        switch (tone) {
          DdTone.success => DdIcons.checkCircle,
          DdTone.danger => DdIcons.alertCircle,
          DdTone.warning => DdIcons.alertTriangle,
          _ => DdIcons.info,
        },
        size: DdSizesTokens.iconMd,
        color: tone.colors(c).text,
      ),
      const SizedBox(width: DdSpace.s12),
      Expanded(child: Text(message, style: dd.type.body.copyWith(color: c.textPrimary))),
    ]),
  );
}

void showSuccess(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(_toast(context, message, DdTone.success, const Duration(seconds: 4)));
}

void showError(BuildContext context, Object error) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(_toast(context, errorText(error), DdTone.danger, const Duration(seconds: 5)));
}

/// Runs [action], shows success/error toast. Returns true on success.
Future<bool> runGuarded(BuildContext context, Future<void> Function() action,
    {String? success}) async {
  try {
    await action();
    if (success != null && context.mounted) showSuccess(context, success);
    return true;
  } catch (e) {
    if (context.mounted) showError(context, e);
    return false;
  }
}

/// Confirmation dialog in the `ddConfirm` look (an [AlertDialog]: ghost
/// [TextButton] cancel, then a [FilledButton]; [destructive] adds the danger
/// icon and a danger button). Tapping outside cancels.
Future<bool> confirm(BuildContext context,
    {required String title,
    String? message,
    String? ok,
    String? cancel,
    bool destructive = false}) async {
  final r = await showDialog<String>(
    context: context,
    barrierColor: context.dd.colors.scrim,
    builder: (c) => DdConfirmDialog(
      title: title,
      message: message,
      confirmLabel: ok ?? c.l10n.commonConfirm,
      cancelLabel: cancel ?? c.l10n.commonCancel,
      level: destructive ? DdConfirmLevel.danger : DdConfirmLevel.normal,
    ),
  );
  return r != null;
}

/// Asks for a single line of text (e.g. a reason). Returns null if cancelled.
Future<String?> promptText(BuildContext context,
    {required String title, String? label, String? initial, bool required = true}) {
  final ctl = TextEditingController(text: initial);
  final key = GlobalKey<FormState>();
  return showDialog<String>(
    context: context,
    barrierColor: context.dd.colors.scrim,
    builder: (c) {
      final DdTheme dd = c.dd;
      void submit() {
        if (key.currentState!.validate()) Navigator.pop(c, ctl.text.trim());
      }

      return AlertDialog(
        insetPadding: const EdgeInsets.all(DdSpace.s16),
        title: Text(title, style: dd.type.heading2.copyWith(color: dd.colors.textPrimary)),
        content: Form(
          key: key,
          child: SizedBox(
            width: DdSizesTokens.dialogSm - 2 * DdSpace.s24,
            child: TextFormField(
              controller: ctl,
              autofocus: true,
              decoration: InputDecoration(labelText: label),
              validator: (v) => required && (v == null || v.trim().isEmpty) ? c.l10n.commonRequired : null,
              onFieldSubmitted: (_) => submit(),
            ),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c),
              style: TextButton.styleFrom(foregroundColor: dd.colors.textPrimary),
              child: Text(c.l10n.commonCancel)),
          FilledButton(onPressed: submit, child: Text(c.l10n.commonOk)),
        ],
      );
    },
  );
}

// ------------------------------------------------------------------ inputs

const List<FontFeature> _tabular = [FontFeature.tabularFigures()];

/// Money input bound to minor units.
class MoneyField extends StatefulWidget {
  const MoneyField({
    super.key,
    required this.label,
    this.initial,
    this.onChanged,
    this.validator,
    this.required = false,
    this.allowZero = true,
    this.autofocus = false,
    this.controller,
    this.onSubmitted,
    this.helper,
    this.enabled = true,
  });

  final String label;
  final bool enabled;
  final int? initial;
  final ValueChanged<int?>? onChanged;
  final String? Function(int?)? validator;
  final bool required;
  final bool allowZero;
  final bool autofocus;
  final TextEditingController? controller;
  final ValueChanged<int?>? onSubmitted;
  final String? helper;

  @override
  State<MoneyField> createState() => _MoneyFieldState();
}

class _MoneyFieldState extends State<MoneyField> {
  late final TextEditingController _c = widget.controller ??
      TextEditingController(
          text: widget.initial == null ? '' : Money.groupInput(Money.toInput(widget.initial!)));

  @override
  void dispose() {
    if (widget.controller == null) _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    return TextFormField(
      controller: _c,
      enabled: widget.enabled,
      autofocus: widget.autofocus,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp(r'[0-9.,\s]')),
        const MoneyGroupingFormatter(),
      ],
      style: const TextStyle(fontFeatures: _tabular),
      decoration: InputDecoration(
        labelText: widget.label,
        suffixText: Money.currency.symbol,
        suffixStyle: TextStyle(color: c.textSecondary),
        helperText: widget.helper,
      ),
      onChanged: (v) => widget.onChanged?.call(Money.parse(v)),
      onFieldSubmitted: (v) => widget.onSubmitted?.call(Money.parse(v)),
      validator: (v) {
        final parsed = (v == null || v.trim().isEmpty) ? null : Money.parse(v);
        final l = context.l10n;
        if (widget.required && (v == null || v.trim().isEmpty)) return l.commonRequired;
        if (v != null && v.trim().isNotEmpty && parsed == null) return l.commonInvalidAmount;
        if (parsed != null && parsed < 0) return l.commonCannotBeNegative;
        if (!widget.allowZero && parsed == 0) return l.commonAmountMustBePositive;
        return widget.validator?.call(parsed);
      },
    );
  }
}

/// Quantity input (supports decimals for weighted goods).
class QtyField extends StatelessWidget {
  const QtyField({
    super.key,
    required this.controller,
    this.label,
    this.unit,
    this.allowZero = false,
    this.autofocus = false,
    this.onSubmitted,
  });

  final TextEditingController controller;

  /// Defaults to «Количество» in the UI language.
  final String? label;
  final String? unit;
  final bool allowZero;
  final bool autofocus;
  final ValueChanged<String>? onSubmitted;

  static double? parse(String s) => double.tryParse(s.replaceAll(',', '.').replaceAll(' ', ''));

  @override
  Widget build(BuildContext context) => TextFormField(
        controller: controller,
        autofocus: autofocus,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
        style: const TextStyle(fontFeatures: _tabular),
        decoration: InputDecoration(
            labelText: label ?? context.l10n.commonQty,
            suffixText: unit == null ? null : Qty.unitLabel(unit!, context.l10n),
            suffixStyle: TextStyle(color: context.dd.colors.textSecondary)),
        onFieldSubmitted: onSubmitted,
        validator: (v) {
          final q = parse(v ?? '');
          final l = context.l10n;
          if (q == null) return l.commonEnterNumber;
          if (q < 0 || (!allowZero && q == 0)) return l.commonMustBePositive;
          if (unit != null && !Qty.isFractional(unit!) && q != q.roundToDouble()) {
            return l.commonIntegerOnly;
          }
          return null;
        },
      );
}

/// Search box with debounce (`.dd-input` with a leading search icon and a
/// clear button).
class SearchField extends StatefulWidget {
  const SearchField({
    super.key,
    required this.onChanged,
    this.hint,
    this.autofocus = false,
    this.controller,
    this.focusNode,
    this.onSubmitted,
    this.debounce = const Duration(milliseconds: 250),
    this.dense = false,
  });

  final ValueChanged<String> onChanged;

  /// Filter-bar size (`dd-filterbar__search`, `--control-sm`): the density's
  /// small control height and `body-sm` text.
  final bool dense;

  /// Defaults to «Поиск» in the UI language.
  final String? hint;
  final bool autofocus;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final ValueChanged<String>? onSubmitted;
  final Duration debounce;

  @override
  State<SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<SearchField> {
  late final TextEditingController _c = widget.controller ?? TextEditingController();
  Timer? _t;

  @override
  void dispose() {
    _t?.cancel();
    if (widget.controller == null) _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final DdTheme dd = context.dd;
    final DdColors c = dd.colors;
    final bool dense = widget.dense;
    return TextField(
      controller: _c,
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      style: dense ? dd.type.bodySm.copyWith(color: c.textPrimary) : null,
      textAlignVertical: dense ? TextAlignVertical.center : null,
      decoration: InputDecoration(
        isDense: dense ? true : null,
        constraints: dense ? BoxConstraints.tightFor(height: dd.sizes.controlSm) : null,
        contentPadding: dense ? const EdgeInsets.symmetric(horizontal: DdSpace.s8) : null,
        hintStyle: dense ? dd.type.bodySm.copyWith(color: c.textTertiary) : null,
        hintText: widget.hint ?? context.l10n.commonSearch,
        prefixIcon: DdIcon(DdIcons.search, size: DdSizesTokens.iconSm, color: c.textTertiary),
        prefixIconConstraints: const BoxConstraints(minWidth: 40, minHeight: 32),
        suffixIcon: ListenableBuilder(
          listenable: _c,
          builder: (_, _) => _c.text.isEmpty
              ? const SizedBox.shrink()
              : IconButton(
                  tooltip: context.l10n.commonClear,
                  iconSize: DdSizesTokens.iconSm,
                  color: c.textTertiary,
                  visualDensity: VisualDensity.compact,
                  icon: const DdIcon(DdIcons.x),
                  onPressed: () {
                    _c.clear();
                    widget.onChanged('');
                  }),
        ),
      ),
      onChanged: (v) {
        _t?.cancel();
        _t = Timer(widget.debounce, () => widget.onChanged(v.trim()));
      },
      onSubmitted: widget.onSubmitted,
    );
  }
}

// ------------------------------------------------------------------ display

/// Nearest Dream UI tone of a legacy status colour (`AppColors.*`,
/// `Colors.*`, scheme colours), by hue: greys are neutral, reds danger,
/// oranges and yellows warning, greens success, cyans and blues info,
/// indigo and violet primary. `null` is primary (the old default).
DdTone toneForColor(Color? color) {
  if (color == null) return DdTone.primary;
  final HSLColor hsl = HSLColor.fromColor(color);
  if (hsl.saturation < 0.15 || hsl.lightness < 0.08 || hsl.lightness > 0.95) {
    return DdTone.neutral;
  }
  final double h = hsl.hue;
  if (h < 18 || h >= 335) return DdTone.danger;
  if (h < 66) return DdTone.warning;
  if (h < 170) return DdTone.success;
  if (h < 232) return DdTone.info;
  return DdTone.primary;
}

/// KPI card in the `DdStatCard` look: label (with an optional icon on the
/// right), value in `kpi` with tabular figures, [hint] as the comparison
/// line. The value stays on one line (scaled down only if it cannot fit).
class StatCard extends StatelessWidget {
  const StatCard({
    super.key,
    required this.label,
    required this.value,
    this.icon,
    this.color,
    this.hint,
    this.onTap,
    this.dense = false,
  });

  /// Compact tile for phone grids: no icon, smaller paddings and value.
  final bool dense;
  final String label;
  final String value;
  final IconData? icon;
  final Color? color;
  final String? hint;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    final DdType t = context.dd.type;
    final DdTone tone = color == null ? DdTone.neutral : toneForColor(color);
    final Color iconColor = tone == DdTone.neutral ? c.textTertiary : tone.colors(c).text;
    final bool showIcon = icon != null && !dense;
    // `kpi-sm` (20/28, tabular): these cards sit in detail panes and strips,
    // where the full 28 px `kpi` would push the content below out of view.
    final TextStyle valueStyle = t.kpiSm.copyWith(color: c.textPrimary);
    return DdCard(
      onTap: onTap,
      semanticLabel: onTap == null ? null : label,
      padding: EdgeInsets.all(dense ? DdSpace.s12 : DdSpace.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Text(label,
                  style: t.label.copyWith(color: c.textSecondary),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis),
            ),
            if (showIcon) ...[
              const SizedBox(width: DdSpace.s8),
              Icon(icon, size: DdSizesTokens.iconSm, color: iconColor),
            ],
          ]),
          const SizedBox(height: DdSpace.s2),
          // One line, scaled down only when it does not fit: narrow detail
          // panes (360 px phone, 2 columns) would otherwise wrap money
          // values and push the sections below out of view.
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(value, style: valueStyle, maxLines: 1),
          ),
          if (hint != null) ...[
            Text(hint!,
                style: t.caption.copyWith(color: c.textTertiary),
                maxLines: 1,
                overflow: TextOverflow.ellipsis),
          ],
        ],
      ),
    );
  }
}

/// Status word in the `DdStatusPill` look: `*-subtle` ground, `*-border`
/// frame, dot and word in `*-text`, full radius. [color] picks the nearest
/// tone ([toneForColor]). Horizontal overhead stays within the 16 px chip
/// padding plus the 12 px slack that `shiftChipLabel` assumes.
class StatusChip extends StatelessWidget {
  const StatusChip(this.label, {super.key, this.color});
  final String label;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final DdToneColors tc = toneForColor(color).colors(context.dd.colors);
    return Container(
      constraints: const BoxConstraints(minHeight: 22),
      padding: const EdgeInsetsDirectional.fromSTEB(DdSpace.s8, DdSpace.s2, DdSpace.s8, DdSpace.s2),
      decoration: BoxDecoration(
        color: tc.subtle,
        border: Border.all(color: tc.border),
        borderRadius: DdRadius.borderFull,
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(color: tc.text, shape: BoxShape.circle),
        ),
        const SizedBox(width: DdSpace.s4),
        Flexible(
          child: Text(label,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: context.dd.type.caption.copyWith(color: tc.text)),
        ),
      ]),
    );
  }
}

/// Section with a title inside a card (`DdCard` with a header).
class SectionCard extends StatelessWidget {
  const SectionCard(
      {super.key, required this.title, required this.child, this.trailing, this.subtitle});
  final String title;
  final String? subtitle;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final double h = _isPhone(context) ? DdSpace.s16 : DdSpace.s20;
    return DdCard(
      padding: EdgeInsets.fromLTRB(h, DdSpace.s12, h, h),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 36),
          child: Padding(
            padding: const EdgeInsets.only(top: DdSpace.s4),
            child: DdCardHeader(
              title: title,
              subtitle: subtitle,
              trailing: trailing,
              padding: EdgeInsets.zero,
            ),
          ),
        ),
        const SizedBox(height: DdSpace.s12),
        child,
      ]),
    );
  }
}

/// Responsive helper.
extension ResponsiveContext on BuildContext {
  double get width => MediaQuery.sizeOf(this).width;
  bool get isCompact => width < Breakpoints.compact;
  bool get isWide => width >= Breakpoints.medium;
}

/// Dialog wrapper with a constrained width for forms (`DdDialog` look:
/// `surface-overlay`, radius 16, `shadow-overlay`, `heading-2` title and a
/// close button). Still a Material [Dialog].
Future<T?> showFormDialog<T>(BuildContext context,
    {required String title, required Widget child, double width = 520}) {
  return showDialog<T>(
    context: context,
    barrierColor: context.dd.colors.scrim,
    builder: (c) {
      final DdTheme dd = c.dd;
      final DdColors col = dd.colors;
      return Dialog(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.all(DdSpace.s16),
        shape: const RoundedRectangleBorder(borderRadius: DdRadius.borderXl),
        child: Container(
          constraints: BoxConstraints(maxWidth: width, maxHeight: MediaQuery.sizeOf(c).height * 0.9),
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: col.surfaceOverlay,
            borderRadius: DdRadius.borderXl,
            border: Border.all(color: col.borderDefault),
            boxShadow: dd.shadows.overlay,
          ),
          child: Material(
            type: MaterialType.transparency,
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(
                        DdSpace.s24, DdSpace.s16, DdSpace.s12, DdSpace.s4),
                    child: Row(children: [
                      Expanded(
                        child: Semantics(
                          header: true,
                          child: Text(title, style: dd.type.heading2.copyWith(color: col.textPrimary)),
                        ),
                      ),
                      IconButton(
                          onPressed: () => Navigator.pop(c),
                          iconSize: DdSizesTokens.iconMd,
                          color: col.textSecondary,
                          icon: const DdIcon(DdIcons.x),
                          tooltip: c.l10n.commonClose),
                    ]),
                  ),
                  Flexible(child: child),
                ]),
          ),
        ),
      );
    },
  );
}

/// Groups digits of a money input as the user types ("1234567" -> "1 234 567").
class MoneyGroupingFormatter extends TextInputFormatter {
  const MoneyGroupingFormatter();

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final grouped = Money.groupInput(newValue.text);
    if (grouped == newValue.text) return newValue;
    // keep the caret after the same number of digits/separators
    final before = newValue.selection.end.clamp(0, newValue.text.length);
    final significant =
        newValue.text.substring(0, before).replaceAll(RegExp(r'[\s ]'), '').length;
    var pos = 0, seen = 0;
    while (pos < grouped.length && seen < significant) {
      if (grouped[pos] != ' ') seen++;
      pos++;
    }
    return TextEditingValue(text: grouped, selection: TextSelection.collapsed(offset: pos));
  }
}

/// Russian plural: pluralRu(5, 'товар', 'товара', 'товаров') -> 'товаров'.
///
/// Deprecated for UI text: use ICU plural keys instead, e.g.
/// `context.l10n.commonReceiptsCount(n)` (-> «5 чеков» / «5 ta chek» / «5 receipts»).
/// Kept for existing callers and tests until every module is migrated.
String pluralRu(int n, String one, String few, String many) {
  final m10 = n.abs() % 10, m100 = n.abs() % 100;
  if (m10 == 1 && m100 != 11) return one;
  if (m10 >= 2 && m10 <= 4 && (m100 < 12 || m100 > 14)) return few;
  return many;
}

String formatDate(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';
String formatDateTime(DateTime d) =>
    '${formatDate(d)} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
String formatTime(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
