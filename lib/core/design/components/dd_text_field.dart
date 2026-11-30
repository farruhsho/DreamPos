import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../icons/dd_icon.dart';
import '../icons/dd_icons.g.dart';
import '../theme/dd_theme.dart';
import '../tokens/dd_tokens.g.dart';

/// Field frame (`.dd-field`, UI §7.4): [label] above the control (13/18 w500,
/// a red `*` when [required] or when the label ends with ` *`), [helper] or
/// [errorText] below, an optional [counter] at the end of the help row,
/// 6 px gaps.
///
/// [DdTextField] draws its input inside one; use it directly around other
/// controls (a `DropdownButtonFormField`, an `InputDecorator` picker) so they
/// share the label/help/error layout. The visible label is excluded from
/// semantics; with [labelsChild] (default) the [child] is labelled with it
/// instead, so screen readers announce the control by its label.
class DdField extends StatelessWidget {
  const DdField({
    super.key,
    required this.child,
    this.label,
    this.required = false,
    this.helper,
    this.helperMaxLines,
    this.helperColor,
    this.errorText,
    this.errorMaxLines,
    this.counter,
    this.enabled = true,
    this.expand = false,
    this.labelsChild = true,
    this.onLabelTap,
  });

  final Widget child;
  final String? label;
  final bool required;

  /// Help text (`body-sm`, `text-tertiary`); hidden while [errorText] shows.
  final String? helper;
  final int? helperMaxLines;

  /// Overrides the help text colour (e.g. `warning-text` for a soft warning).
  final Color? helperColor;

  /// Error (`danger-text` with an icon), announced as a live region.
  final String? errorText;
  final int? errorMaxLines;

  /// Trailing widget of the help row (a character counter).
  final Widget? counter;

  /// `.dd-field--disabled`: the label turns `text-disabled`.
  final bool enabled;

  /// Fills the parent's height: [child] takes the space left by the label
  /// and help text (a `DdTextField(expands: true)`).
  final bool expand;

  /// Gives [child] the [label] as its semantics label. [DdTextField] labels
  /// its own field and turns this off.
  final bool labelsChild;

  /// Called when the label is tapped (a text field focuses itself).
  final VoidCallback? onLabelTap;

  /// The error line (`.dd-field__error`): `x-circle` icon and `danger-text`
  /// body-sm, announced as a live region.
  static Widget errorRow(BuildContext context, String text, {int? maxLines}) {
    final DdColors c = context.dd.colors;
    final DdType t = context.dd.type;
    return Semantics(
      liveRegion: true,
      container: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: DdIcon(
              DdIcons.xCircle,
              size: DdSizesTokens.iconSm,
              color: c.dangerText,
            ),
          ),
          const SizedBox(width: DdSpace.s6),
          Expanded(
            child: Text(
              text,
              maxLines: maxLines,
              overflow: maxLines == null ? null : TextOverflow.ellipsis,
              style: t.bodySm.copyWith(color: c.dangerText),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    final DdType t = context.dd.type;
    // ARB labels written as "Name *": draw the star in danger-text.
    final bool starred = label != null && label!.endsWith(' *');
    final String? text = starred
        ? label!.substring(0, label!.length - 2)
        : label;
    final bool star = required || starred;
    Widget body = labelsChild && label != null
        ? Semantics(label: label, child: child)
        : child;
    if (expand) body = Expanded(child: body);
    Widget? labelWidget;
    if (text != null) {
      labelWidget = ExcludeSemantics(
        child: Text.rich(
          TextSpan(
            text: text,
            children: <InlineSpan>[
              if (star)
                TextSpan(
                  text: ' *',
                  style: TextStyle(color: c.dangerText),
                ),
            ],
          ),
          style: t.label.copyWith(
            color: enabled ? c.textPrimary : c.textDisabled,
          ),
        ),
      );
      if (onLabelTap != null) {
        labelWidget = GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onLabelTap,
          child: labelWidget,
        );
      }
    }
    Widget? helpRow;
    if (errorText == null && (helper != null || counter != null)) {
      final Widget? help = helper == null
          ? null
          : Text(
              helper!,
              maxLines: helperMaxLines,
              overflow: helperMaxLines == null ? null : TextOverflow.ellipsis,
              style: t.bodySm.copyWith(color: helperColor ?? c.textTertiary),
            );
      helpRow = counter == null
          ? help
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(child: help ?? const SizedBox.shrink()),
                const SizedBox(width: DdSpace.s8),
                counter!,
              ],
            );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      children: <Widget>[
        if (labelWidget != null) ...<Widget>[
          labelWidget,
          const SizedBox(height: DdSpace.s6),
        ],
        body,
        if (errorText != null) ...<Widget>[
          const SizedBox(height: DdSpace.s6),
          errorRow(context, errorText!, maxLines: errorMaxLines),
        ] else if (helpRow != null) ...<Widget>[
          const SizedBox(height: DdSpace.s6),
          helpRow,
        ],
      ],
    );
  }
}

/// Text field (UI §7.4, `.dd-field` + `.dd-input`): label above the field
/// (13/18 w500, `*` when [required]), help text, error with an icon,
/// prefix/suffix affixes.
///
/// Built on [TextFormField] so `Form` validation keeps working. Without a
/// [validator], [helper], [errorText] and the counter are drawn below the
/// field by [DdField]; with one, they go to the field's decorator next to
/// the validator error, so only one error shows and the help text hides
/// while it does. Tapping the label focuses the field.
/// Height follows the density (36 / 44 / 56; [dense] uses the small control
/// height, 32 on desktop) unless [height] is given.
///
/// Migrating a `TextFormField(decoration: InputDecoration(labelText: …))`:
/// widget parameters map 1:1 (`key:` → [fieldKey], `onFieldSubmitted:` →
/// [onSubmitted]); decoration ones map to [hint], [helper], [errorText],
/// [prefixText], [suffixText], [prefixIcon], [suffixIcon], [prefix],
/// [suffix], [counterText], [helperMaxLines], [errorMaxLines].
/// `alignLabelWithHint` and `floatingLabelBehavior` have no meaning here
/// (the label never floats).
///
/// **Finding it in tests.** The label is drawn above the [TextField], not
/// inside it, so `find.widgetWithText(TextField, label)` no longer matches.
/// Use `ddField(label)` from `test/support/dd_finders.dart` (the
/// [TextField] under the [DdTextField] with that label), or
/// `find.byKey(fieldKey)`; `find.bySemanticsLabel(label)` finds the
/// field's semantics node, which carries the label.
class DdTextField extends StatefulWidget {
  const DdTextField({
    super.key,
    this.fieldKey,
    this.controller,
    this.initialValue,
    this.label,
    this.hint,
    this.hintStyle,
    this.helper,
    this.helperMaxLines,
    this.errorText,
    this.errorMaxLines,
    this.required = false,
    this.prefixText,
    this.suffixText,
    this.prefixIcon,
    this.suffixIcon,
    this.prefix,
    this.suffix,
    this.counterText = '',
    this.onChanged,
    this.onSubmitted,
    this.onEditingComplete,
    this.onTap,
    this.onSaved,
    this.validator,
    this.autovalidateMode,
    this.keyboardType,
    this.textInputAction,
    this.textCapitalization = TextCapitalization.none,
    this.inputFormatters,
    this.autofillHints,
    this.autocorrect = true,
    this.enableSuggestions = true,
    this.obscureText = false,
    this.enabled = true,
    this.readOnly = false,
    this.autofocus = false,
    this.focusNode,
    this.maxLines = 1,
    this.minLines,
    this.expands = false,
    this.maxLength,
    this.textAlign = TextAlign.start,
    this.textAlignVertical,
    this.style,
    this.contentPadding,
    this.scrollPadding = const EdgeInsets.all(20),
    this.mono = false,
    this.numeric = false,
    this.dense = false,
    this.height,
    this.semanticLabel,
    this.helperColor,
  });

  /// Key of the inner [TextFormField] (the old call site's `key:`), so
  /// `find.byKey`, `tester.widget<TextFormField>` and
  /// `GlobalKey<FormFieldState<String>>` keep working after migration.
  final Key? fieldKey;
  final TextEditingController? controller;
  final String? initialValue;

  /// Label above the field; also the field's semantics label.
  final String? label;

  /// Placeholder: an example value, never the label.
  final String? hint;

  /// Merged over the placeholder style (`text-tertiary`).
  final TextStyle? hintStyle;

  /// Help text under the field (`body-sm`, `text-tertiary`).
  final String? helper;
  final int? helperMaxLines;

  /// Error under the field (`danger-text` with an icon). Announced live.
  final String? errorText;

  /// Lines of [errorText] and of validator errors.
  final int? errorMaxLines;
  final bool required;
  final String? prefixText;
  final String? suffixText;
  final Widget? prefixIcon;
  final Widget? suffixIcon;

  /// Inline prefix/suffix widgets (`InputDecoration.prefix` / `suffix`).
  final Widget? prefix;
  final Widget? suffix;

  /// Counter under the field when [maxLength] is set; `''` (default) hides
  /// it, `null` shows an `n/max` counter at the end of the help row.
  final String? counterText;
  final ValueChanged<String>? onChanged;

  /// `onFieldSubmitted` of the inner [TextFormField].
  final ValueChanged<String>? onSubmitted;
  final VoidCallback? onEditingComplete;
  final GestureTapCallback? onTap;
  final FormFieldSetter<String>? onSaved;
  final FormFieldValidator<String>? validator;
  final AutovalidateMode? autovalidateMode;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final TextCapitalization textCapitalization;
  final List<TextInputFormatter>? inputFormatters;
  final Iterable<String>? autofillHints;
  final bool autocorrect;
  final bool enableSuggestions;
  final bool obscureText;
  final bool enabled;
  final bool readOnly;
  final bool autofocus;
  final FocusNode? focusNode;
  final int? maxLines;
  final int? minLines;

  /// Fills the parent's height (`maxLines`/`minLines` are then ignored).
  final bool expands;
  final int? maxLength;
  final TextAlign textAlign;
  final TextAlignVertical? textAlignVertical;

  /// Merged over the density text style (e.g. a `numeric` weight).
  final TextStyle? style;

  /// Overrides the density padding.
  final EdgeInsetsGeometry? contentPadding;
  final EdgeInsets scrollPadding;

  /// Codes, barcodes, IMEI: `mono`.
  final bool mono;

  /// Numbers: tabular figures.
  final bool numeric;

  /// `.dd-input--sm`: the density's small control height (32 on desktop)
  /// and 13 px text, for table cells and filter bars.
  final bool dense;

  /// Overrides the density height of a single-line field.
  final double? height;

  /// Semantics label of the field; defaults to [label].
  final String? semanticLabel;

  /// Overrides the help text colour (e.g. `warning-text` for a soft warning).
  final Color? helperColor;

  @override
  State<DdTextField> createState() => _DdTextFieldState();
}

class _DdTextFieldState extends State<DdTextField> {
  FocusNode? _ownFocus;

  /// Characters typed, for the counter (only when it shows).
  late final ValueNotifier<int> _length = ValueNotifier<int>(_currentLength());

  FocusNode get _focus =>
      widget.focusNode ?? (_ownFocus ??= FocusNode(debugLabel: 'DdTextField'));

  int _currentLength() =>
      (widget.controller?.text ?? widget.initialValue ?? '').characters.length;

  void _syncLength() => _length.value = _currentLength();

  @override
  void initState() {
    super.initState();
    widget.controller?.addListener(_syncLength);
  }

  @override
  void didUpdateWidget(DdTextField old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller?.removeListener(_syncLength);
      widget.controller?.addListener(_syncLength);
      _syncLength();
    }
    // A new fieldKey recreates the inner field (this state may be reused
    // for another field of a list): give it a fresh focus node too, as the
    // inner field's own node would have been. The old node is disposed
    // after the frame, once the old field has let go of it.
    if (old.fieldKey != widget.fieldKey) {
      final FocusNode? stale = _ownFocus;
      _ownFocus = null;
      if (stale != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => stale.dispose());
      }
      _syncLength();
    }
  }

  @override
  void dispose() {
    widget.controller?.removeListener(_syncLength);
    _ownFocus?.dispose();
    _length.dispose();
    super.dispose();
  }

  void _changed(String v) {
    if (widget.controller == null) _length.value = v.characters.length;
    widget.onChanged?.call(v);
  }

  void _labelTap() {
    if (!widget.enabled) return;
    _focus.requestFocus();
    if (widget.readOnly) widget.onTap?.call();
  }

  @override
  Widget build(BuildContext context) {
    final DdTextField w = widget;
    final DdTheme dd = context.dd;
    final DdColors c = dd.colors;
    final DdType t = dd.type;
    final bool pos = dd.sizes.controlDefault >= DdSizesTokens.controlPos;
    // Touch (`--lg`, 44) and pos fields use 16/24 text (UI §5.2); `--sm`
    // fields 13 px.
    final bool large = dd.sizes.controlDefault >= DdSizesTokens.controlLg;
    final TextStyle sized = w.mono
        ? t.mono
        : (w.dense && !large ? t.bodySm : (large ? t.posBody : t.body));
    TextStyle base = (w.numeric ? t.numeric.merge(sized) : sized).copyWith(
      color: w.enabled ? c.textPrimary : c.textDisabled,
      fontFeatures: w.numeric || w.mono
          ? const <FontFeature>[FontFeature.tabularFigures()]
          : null,
    );
    if (w.style != null) base = base.merge(w.style);
    final TextStyle textStyle = base;
    final double h =
        w.height ?? (w.dense ? dd.sizes.controlSm : dd.sizes.controlDefault);
    final double lineH =
        (textStyle.fontSize ?? 14) * (textStyle.height ?? 1.43);
    // Same formula as the theme's field padding (dd_component_themes.dart).
    // A hair under half the slack, so float rounding never pushes the field
    // past [h] (the minHeight constraint below makes up the difference).
    final double vPad = ((h - lineH) / 2 - 0.005).clamp(4, 24);
    final bool singleLine = !w.expands && w.maxLines == 1;
    final bool hasError = w.errorText != null;
    // A single-line field with a validator: Flutter's decorator shows the
    // validator error, so the help text, [errorText] and the counter go
    // there too (one error at a time, help hidden while it shows). They are
    // shifted back under the field's edge so they line up with DdField's
    // help row (the decorator indents them by the content padding).
    final bool inDecorator = w.validator != null && singleLine;
    final bool showCounter = w.maxLength != null && w.counterText == null;
    // `.dd-textarea`: min-height 88 (2 x control-md + 16). The outline
    // follows the text box, not the decorator's constraints, so the minimum
    // comes from the line count plus extra bottom padding.
    final bool textarea = !singleLine && !w.expands && !w.obscureText;
    int? minLines = w.minLines;
    double extraBottom = 0;
    if (textarea && w.contentPadding == null) {
      const double minH = DdSizesTokens.controlMd * 2 + DdSpace.s16;
      int fit = ((minH - 2 * vPad) / lineH).floor();
      if (fit < 1) fit = 1;
      if (w.maxLines != null && fit > w.maxLines!) fit = w.maxLines!;
      if (fit > (minLines ?? 1)) minLines = fit;
      final double content = (minLines ?? 1) * lineH + 2 * vPad;
      if (content < minH) extraBottom = minH - content;
    }
    final EdgeInsetsGeometry padding =
        w.contentPadding ??
        EdgeInsets.fromLTRB(
          pos ? DdSpace.s16 : DdSpace.s12,
          vPad,
          pos ? DdSpace.s16 : DdSpace.s12,
          vPad + extraBottom,
        );
    final TextDirection dir = Directionality.of(context);
    final EdgeInsets pad = padding.resolve(dir);
    // The decorator puts its help row at the content padding plus the
    // outline's gap padding; shift it back under the field's edges.
    const double outlineGap = 4;
    final double toStart = dir == TextDirection.ltr
        ? -(pad.left + outlineGap)
        : pad.right + outlineGap;
    final double toEnd = dir == TextDirection.ltr
        ? pad.right + outlineGap
        : -(pad.left + outlineGap);
    Widget subtext(Widget child, double dx) => Padding(
      padding: const EdgeInsets.only(top: DdSpace.s6 - 4),
      child: Transform.translate(offset: Offset(dx, 0), child: child),
    );
    final Widget? counter = showCounter
        ? ValueListenableBuilder<int>(
            valueListenable: _length,
            builder: (context, n, _) => ExcludeSemantics(
              child: Text(
                '$n/${w.maxLength}',
                style: t.bodySm.copyWith(
                  color: c.textTertiary,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
            ),
          )
        : null;
    final BorderRadius radius = BorderRadius.circular(dd.sizes.controlRadius);
    OutlineInputBorder border(Color color, [double bw = 1]) =>
        OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: color, width: bw),
        );

    final Widget field = TextFormField(
      key: w.fieldKey,
      controller: w.controller,
      initialValue: w.controller == null ? w.initialValue : null,
      onChanged: _changed,
      onFieldSubmitted: w.onSubmitted,
      onEditingComplete: w.onEditingComplete,
      onTap: w.onTap,
      onSaved: w.onSaved,
      validator: w.validator,
      errorBuilder: w.validator == null
          ? null
          : (context, error) => subtext(
              DdField.errorRow(context, error, maxLines: w.errorMaxLines),
              toStart,
            ),
      autovalidateMode: w.autovalidateMode,
      keyboardType: w.keyboardType,
      textInputAction: w.textInputAction,
      textCapitalization: w.textCapitalization,
      inputFormatters: w.inputFormatters,
      autofillHints: w.autofillHints,
      autocorrect: w.autocorrect,
      enableSuggestions: w.enableSuggestions,
      obscureText: w.obscureText,
      enabled: w.enabled,
      readOnly: w.readOnly,
      autofocus: w.autofocus,
      focusNode: _focus,
      maxLines: w.expands ? null : (w.obscureText ? 1 : w.maxLines),
      minLines: w.expands || w.obscureText ? null : minLines,
      expands: w.expands,
      maxLength: w.maxLength,
      textAlign: w.textAlign,
      textAlignVertical: w.textAlignVertical,
      scrollPadding: w.scrollPadding,
      style: textStyle,
      // The line box is exactly fontSize x height, so the padding above
      // gives the control height whatever the font's own metrics.
      strutStyle: StrutStyle.fromTextStyle(textStyle, forceStrutHeight: true),
      cursorColor: c.textPrimary,
      decoration: InputDecoration(
        isDense: true,
        filled: true,
        fillColor: w.enabled ? c.surface : c.surface2,
        hintText: w.hint,
        hintStyle: textStyle.copyWith(color: c.textTertiary).merge(w.hintStyle),
        prefixText: w.prefixText,
        suffixText: w.suffixText,
        prefixStyle: textStyle.copyWith(color: c.textSecondary),
        suffixStyle: textStyle.copyWith(color: c.textSecondary),
        prefixIcon: w.prefixIcon,
        suffixIcon: w.suffixIcon,
        prefix: w.prefix,
        suffix: w.suffix,
        prefixIconColor: c.textTertiary,
        suffixIconColor: c.textTertiary,
        // The `n/max` counter: in the decorator's help row ([inDecorator])
        // or in DdField's, next to the help text.
        counter: inDecorator && counter != null
            ? subtext(counter, toEnd)
            : null,
        counterText: inDecorator && counter != null
            ? null
            : (showCounter ? '' : w.counterText),
        semanticCounterText: '',
        helper: inDecorator && w.helper != null
            ? subtext(
                Text(
                  w.helper!,
                  maxLines: w.helperMaxLines,
                  overflow: w.helperMaxLines == null
                      ? null
                      : TextOverflow.ellipsis,
                  style: t.bodySm.copyWith(
                    color: w.helperColor ?? c.textTertiary,
                  ),
                ),
                toStart,
              )
            : null,
        error: inDecorator && hasError
            ? subtext(
                DdField.errorRow(
                  context,
                  w.errorText!,
                  maxLines: w.errorMaxLines,
                ),
                toStart,
              )
            : null,
        contentPadding: padding,
        // `.dd-textarea` keeps min-height 88 (2 x control-md + 16).
        constraints: singleLine ? BoxConstraints(minHeight: h) : null,
        hoverColor: Colors.transparent,
        // `.dd-input` states (UI §7.4): border-strong, hover text-tertiary,
        // focus ring 2 px, error danger-text, disabled border-default.
        border: WidgetStateInputBorder.resolveWith((states) {
          final bool error = hasError || states.contains(WidgetState.error);
          if (states.contains(WidgetState.disabled)) {
            return border(error ? c.dangerText : c.borderDefault);
          }
          if (states.contains(WidgetState.focused)) {
            return border(error ? c.dangerText : c.focusRing, 2);
          }
          if (error) return border(c.dangerText);
          if (states.contains(WidgetState.hovered)) {
            return border(c.textTertiary);
          }
          return border(c.borderStrong);
        }),
        errorStyle: t.bodySm.copyWith(color: c.dangerText),
      ),
    );

    final String? fieldLabel = w.semanticLabel ?? w.label;
    return DdField(
      label: w.label,
      required: w.required,
      helper: inDecorator ? null : w.helper,
      helperMaxLines: w.helperMaxLines,
      helperColor: w.helperColor,
      errorText: inDecorator ? null : w.errorText,
      errorMaxLines: w.errorMaxLines,
      counter: inDecorator ? null : counter,
      enabled: w.enabled,
      expand: w.expands,
      labelsChild: false,
      onLabelTap: w.label == null ? null : _labelTap,
      child: fieldLabel == null
          ? field
          : Semantics(label: fieldLabel, child: field),
    );
  }
}
