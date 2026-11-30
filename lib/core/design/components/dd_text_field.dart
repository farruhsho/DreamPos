import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/dd_theme.dart';
import '../tokens/dd_tokens.g.dart';

/// Text field (UI §7.4): label above the field (13/18 w500, `*` when
/// [required]), help text, error with an icon, prefix/suffix affixes.
///
/// Built on [TextFormField] so `Form` validation keeps working. Height
/// follows the density (36 / 44 / 56) unless [height] is given.
class DdTextField extends StatelessWidget {
  const DdTextField({
    super.key,
    this.controller,
    this.initialValue,
    this.label,
    this.hint,
    this.helper,
    this.errorText,
    this.required = false,
    this.prefixText,
    this.suffixText,
    this.prefixIcon,
    this.suffixIcon,
    this.onChanged,
    this.onSubmitted,
    this.validator,
    this.keyboardType,
    this.textInputAction,
    this.inputFormatters,
    this.obscureText = false,
    this.enabled = true,
    this.readOnly = false,
    this.autofocus = false,
    this.focusNode,
    this.maxLines = 1,
    this.maxLength,
    this.textAlign = TextAlign.start,
    this.mono = false,
    this.numeric = false,
    this.height,
    this.semanticLabel,
  });

  final TextEditingController? controller;
  final String? initialValue;

  /// Label above the field.
  final String? label;

  /// Placeholder: an example value, never the label.
  final String? hint;

  /// Help text under the field (`body-sm`, `text-tertiary`).
  final String? helper;

  /// Error under the field (`danger-text` with an icon). Announced live.
  final String? errorText;
  final bool required;
  final String? prefixText;
  final String? suffixText;
  final Widget? prefixIcon;
  final Widget? suffixIcon;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final FormFieldValidator<String>? validator;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final List<TextInputFormatter>? inputFormatters;
  final bool obscureText;
  final bool enabled;
  final bool readOnly;
  final bool autofocus;
  final FocusNode? focusNode;
  final int? maxLines;
  final int? maxLength;
  final TextAlign textAlign;

  /// Codes, barcodes, IMEI: `mono`.
  final bool mono;

  /// Numbers: tabular figures.
  final bool numeric;

  /// Overrides the density height of a single-line field.
  final double? height;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final DdTheme dd = context.dd;
    final DdColors c = dd.colors;
    final DdType t = dd.type;
    final bool pos = dd.sizes.controlDefault >= DdSizesTokens.controlPos;
    // Touch (`--lg`, 44) and pos fields use 16/24 text (UI §5.2).
    final bool large = dd.sizes.controlDefault >= DdSizesTokens.controlLg;
    final TextStyle base = mono ? t.mono : (large ? t.posBody : t.body);
    final TextStyle style = (numeric ? t.numeric.merge(base) : base).copyWith(
      color: enabled ? c.textPrimary : c.textDisabled,
      fontFeatures: numeric || mono
          ? const <FontFeature>[FontFeature.tabularFigures()]
          : null,
    );
    final double h = height ?? dd.sizes.controlDefault;
    final double lineH = (style.fontSize ?? 14) * (style.height ?? 1.43);
    final double vPad = ((h - lineH) / 2 - 1).clamp(4, 24);
    OutlineInputBorder border(Color color, [double w = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(dd.sizes.controlRadius),
          borderSide: BorderSide(color: color, width: w),
        );

    final Widget field = TextFormField(
      controller: controller,
      initialValue: controller == null ? initialValue : null,
      onChanged: onChanged,
      onFieldSubmitted: onSubmitted,
      validator: validator,
      keyboardType: keyboardType,
      textInputAction: textInputAction,
      inputFormatters: inputFormatters,
      obscureText: obscureText,
      enabled: enabled,
      readOnly: readOnly,
      autofocus: autofocus,
      focusNode: focusNode,
      maxLines: obscureText ? 1 : maxLines,
      maxLength: maxLength,
      textAlign: textAlign,
      style: style,
      cursorColor: c.textPrimary,
      decoration: InputDecoration(
        isDense: true,
        filled: true,
        fillColor: enabled ? c.surface : c.surface2,
        hintText: hint,
        hintStyle: style.copyWith(color: c.textTertiary),
        prefixText: prefixText,
        suffixText: suffixText,
        prefixStyle: style.copyWith(color: c.textSecondary),
        suffixStyle: style.copyWith(color: c.textSecondary),
        prefixIcon: prefixIcon,
        suffixIcon: suffixIcon,
        prefixIconColor: c.textTertiary,
        suffixIconColor: c.textTertiary,
        counterText: '',
        contentPadding: EdgeInsets.symmetric(
          horizontal: pos ? DdSpace.s16 : DdSpace.s12,
          vertical: vPad,
        ),
        constraints: maxLines == 1 ? BoxConstraints(minHeight: h) : null,
        border: border(c.borderStrong),
        enabledBorder: border(
          errorText != null ? c.dangerText : c.borderStrong,
        ),
        hoverColor: Colors.transparent,
        focusedBorder: border(
          errorText != null ? c.dangerText : c.focusRing,
          2,
        ),
        disabledBorder: border(c.borderDefault),
        errorBorder: border(c.dangerText),
        focusedErrorBorder: border(c.dangerText, 2),
        errorStyle: t.bodySm.copyWith(color: c.dangerText),
      ),
    );

    return Semantics(
      label: semanticLabel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (label != null) ...<Widget>[
            Text.rich(
              TextSpan(
                text: label,
                children: <InlineSpan>[
                  if (required)
                    TextSpan(
                      text: ' *',
                      style: TextStyle(color: c.dangerText),
                    ),
                ],
              ),
              style: t.label.copyWith(color: c.textPrimary),
            ),
            const SizedBox(height: DdSpace.s6),
          ],
          field,
          if (errorText != null) ...<Widget>[
            const SizedBox(height: DdSpace.s6),
            Semantics(
              liveRegion: true,
              container: true,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Icon(
                      Icons.cancel_outlined,
                      size: DdSizesTokens.iconSm,
                      color: c.dangerText,
                    ),
                  ),
                  const SizedBox(width: DdSpace.s6),
                  Expanded(
                    child: Text(
                      errorText!,
                      style: t.bodySm.copyWith(color: c.dangerText),
                    ),
                  ),
                ],
              ),
            ),
          ] else if (helper != null) ...<Widget>[
            const SizedBox(height: DdSpace.s6),
            Text(helper!, style: t.bodySm.copyWith(color: c.textTertiary)),
          ],
        ],
      ),
    );
  }
}
