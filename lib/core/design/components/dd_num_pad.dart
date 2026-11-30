import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/dd_theme.dart';
import '../tokens/dd_tokens.g.dart';

/// NumPad modes (UI §9 NumPad).
enum DdNumPadMode {
  /// PIN: digits shown as dots that grow with input (4-8 digits, approver
  /// at least 6, PRM-19). No fixed 4 cells.
  pin,

  /// Amount / quantity: digits shown as text with an optional unit.
  number,
}

/// On-screen numeric keypad of 72 px keys (UI §9.7 NumPad). The physical
/// keyboard works in parallel (digits, Backspace, Enter, comma, Esc).
///
/// Every visible string is a parameter: [doneLabel] («Готово»),
/// [eraseTooltip], [hint] (e.g. «PIN подтверждающего — 6–8 цифр»).
class DdNumPad extends StatefulWidget {
  const DdNumPad({
    super.key,
    required this.doneLabel,
    required this.eraseTooltip,
    required this.onSubmitted,
    this.mode = DdNumPadMode.pin,
    int? minLength,
    int? maxLength,
    this.onChanged,
    this.onCancel,
    this.hint,
    this.errorText,
    this.unit,
    this.allowDecimal = false,
    this.enabled = true,
    this.autofocus = true,
  }) : minLength = minLength ?? (mode == DdNumPadMode.pin ? 4 : 1),
       maxLength = maxLength ?? (mode == DdNumPadMode.pin ? 8 : 15),
       assert(minLength == null || minLength >= 1),
       assert(maxLength == null || maxLength >= (minLength ?? 1));

  /// Approver PIN (PRM-19): at least 6 digits, up to 8.
  const DdNumPad.approver({
    super.key,
    required this.doneLabel,
    required this.eraseTooltip,
    required this.onSubmitted,
    this.onChanged,
    this.onCancel,
    this.hint,
    this.errorText,
    this.enabled = true,
    this.autofocus = true,
  }) : mode = DdNumPadMode.pin,
       minLength = 6,
       maxLength = 8,
       unit = null,
       allowDecimal = false;

  final String doneLabel;
  final String eraseTooltip;
  final ValueChanged<String> onSubmitted;
  final ValueChanged<String>? onChanged;
  final DdNumPadMode mode;

  /// «Готово» enables once the value has at least this many characters.
  /// Defaults: 4 for [DdNumPadMode.pin], 1 for [DdNumPadMode.number].
  final int minLength;

  /// Input stops at this many characters. Defaults: 8 for PIN, 15 for
  /// numbers (amounts in сум easily exceed 8 digits).
  final int maxLength;

  /// Esc on the physical keyboard. `null`: Esc clears the input.
  final VoidCallback? onCancel;
  final String? hint;
  final String? errorText;

  /// Unit after the number in [DdNumPadMode.number] («кг», «сум»).
  final String? unit;

  /// Number mode: the bottom-left key is «,» instead of «00».
  final bool allowDecimal;
  final bool enabled;
  final bool autofocus;

  @override
  State<DdNumPad> createState() => DdNumPadState();
}

class DdNumPadState extends State<DdNumPad> {
  String _value = '';

  /// Current input.
  String get value => _value;

  /// Clears the input (e.g. after a wrong PIN).
  void clear() => _set('');

  void _set(String v) {
    if (v == _value) return;
    setState(() => _value = v);
    widget.onChanged?.call(v);
  }

  void _append(String s) {
    if (!widget.enabled) return;
    String next;
    if (s == ',') {
      if (_value.contains(',')) return;
      // The display shows «0» for an empty value: «,» continues it.
      next = _value.isEmpty ? '0,' : '$_value,';
    } else if (widget.mode == DdNumPadMode.number &&
        (_value.isEmpty || _value == '0')) {
      // No leading zeros in numbers: «00» on an empty value gives «0».
      next = s.startsWith('0') ? '0' : s;
    } else {
      next = _value + s;
    }
    if (next.length > widget.maxLength) return;
    _set(next);
  }

  void _erase() {
    if (!widget.enabled || _value.isEmpty) return;
    _set(_value.substring(0, _value.length - 1));
  }

  bool get _ready => widget.enabled && _value.length >= widget.minLength;

  void _submit() {
    if (_ready) widget.onSubmitted(_value);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final String? ch = e.character;
    if (ch != null && RegExp(r'^[0-9]$').hasMatch(ch)) {
      _append(ch);
      return KeyEventResult.handled;
    }
    if (widget.mode == DdNumPadMode.number &&
        widget.allowDecimal &&
        (ch == ',' || ch == '.')) {
      _append(',');
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.backspace) {
      _erase();
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.escape) {
      if (widget.onCancel != null) {
        widget.onCancel!();
      } else {
        clear();
      }
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.enter ||
        e.logicalKey == LogicalKeyboardKey.numpadEnter) {
      _submit();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final DdTheme dd = context.dd;
    final DdColors c = dd.colors;
    final String? leftKey = widget.mode == DdNumPadMode.pin
        ? null
        : (widget.allowDecimal ? ',' : '00');
    final List<List<String?>> rows = <List<String?>>[
      <String>['7', '8', '9'],
      <String>['4', '5', '6'],
      <String>['1', '2', '3'],
      <String?>[leftKey, '0', null],
    ];
    return Focus(
      autofocus: widget.autofocus,
      onKeyEvent: _onKey,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 3 * 96 + 2 * DdSpace.s8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _display(dd),
            if (widget.errorText != null || widget.hint != null)
              Padding(
                padding: const EdgeInsets.only(top: DdSpace.s8),
                child: Semantics(
                  liveRegion: widget.errorText != null,
                  child: Text(
                    widget.errorText ?? widget.hint!,
                    textAlign: TextAlign.center,
                    style: dd.type.bodySm.copyWith(
                      color: widget.errorText != null
                          ? c.dangerText
                          : c.textTertiary,
                    ),
                  ),
                ),
              ),
            const SizedBox(height: DdSpace.s12),
            for (final List<String?> row in rows) ...<Widget>[
              Row(
                children: <Widget>[
                  for (int i = 0; i < 3; i++) ...<Widget>[
                    if (i > 0) const SizedBox(width: DdSpace.s8),
                    Expanded(
                      child: _key(dd, row, i, identical(row, rows.last)),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: DdSpace.s8),
            ],
            _doneKey(dd),
          ],
        ),
      ),
    );
  }

  /// «Готово»: `dd-numpad__key--primary` (radius 12, 18/24 w600).
  Widget _doneKey(DdTheme dd) {
    final DdColors c = dd.colors;
    return FilledButton(
      onPressed: _ready ? _submit : null,
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll<Size>(
          Size(double.infinity, DdSizesTokens.controlPosXl),
        ),
        padding: const WidgetStatePropertyAll<EdgeInsetsGeometry>(
          EdgeInsets.symmetric(horizontal: DdSpace.s24),
        ),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
        elevation: const WidgetStatePropertyAll<double>(0),
        textStyle: WidgetStatePropertyAll<TextStyle>(dd.type.posButton),
        shape: WidgetStateProperty.resolveWith<OutlinedBorder>(
          (states) => RoundedRectangleBorder(
            borderRadius: DdRadius.borderLg,
            side: BorderSide(
              color: states.contains(WidgetState.disabled)
                  ? c.borderSubtle
                  : c.primary,
            ),
          ),
        ),
        backgroundColor: WidgetStateProperty.resolveWith<Color>((states) {
          if (states.contains(WidgetState.disabled)) return c.surface2;
          if (states.contains(WidgetState.pressed)) return c.primaryPressed;
          if (states.contains(WidgetState.hovered)) return c.primaryHover;
          return c.primary;
        }),
        foregroundColor: WidgetStateProperty.resolveWith<Color>(
          (states) => states.contains(WidgetState.disabled)
              ? c.textDisabled
              : c.onPrimary,
        ),
        overlayColor: const WidgetStatePropertyAll<Color>(Colors.transparent),
        splashFactory: NoSplash.splashFactory,
      ),
      child: Text(widget.doneLabel, textAlign: TextAlign.center),
    );
  }

  Widget _key(DdTheme dd, List<String?> row, int i, bool last) {
    final String? k = row[i];
    if (last && i == 2) {
      return _KeyCap(
        onTap: widget.enabled ? _erase : null,
        action: true,
        semanticLabel: widget.eraseTooltip,
        child: Tooltip(
          message: widget.eraseTooltip,
          child: Icon(
            Icons.backspace_outlined,
            size: DdSizesTokens.iconLg,
            color: dd.colors.textSecondary,
          ),
        ),
      );
    }
    if (k == null) return const SizedBox(height: DdSizesTokens.controlPosXl);
    return _KeyCap(
      onTap: widget.enabled ? () => _append(k) : null,
      action: k.length > 1 || k == ',',
      semanticLabel: k,
      child: Text(
        k,
        style: dd.type.posKey.copyWith(color: dd.colors.textPrimary),
      ),
    );
  }

  Widget _display(DdTheme dd) {
    final DdColors c = dd.colors;
    final Widget inner;
    if (widget.mode == DdNumPadMode.pin) {
      final int count = _value.length < widget.minLength
          ? widget.minLength
          : _value.length;
      inner = Semantics(
        label: '${_value.length}/${widget.maxLength}',
        excludeSemantics: true,
        child: Row(
          key: const ValueKey<String>('dd-numpad-dots'),
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            for (int i = 0; i < count; i++)
              DdPinDot(key: ValueKey<int>(i), filled: i < _value.length),
          ],
        ),
      );
    } else {
      inner = Text.rich(
        TextSpan(
          text: _value.isEmpty ? '0' : _value,
          children: <InlineSpan>[
            if (widget.unit != null)
              TextSpan(
                text: ' ${widget.unit}',
                style: dd.type.posBody.copyWith(
                  color: c.textSecondary,
                  fontWeight: FontWeight.w500,
                  letterSpacing: 0,
                ),
              ),
          ],
        ),
        textAlign: TextAlign.end,
        maxLines: 1,
        // `dd-numpad__display`: 32 px w600, -0.01em, tabular figures.
        style: dd.type.posPrice.copyWith(
          color: c.textPrimary,
          fontSize: 32,
          height: 1.25,
          letterSpacing: -0.32,
        ),
      );
    }
    return Container(
      height: DdSizesTokens.controlPosLg,
      padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16),
      alignment: widget.mode == DdNumPadMode.pin
          ? Alignment.center
          : AlignmentDirectional.centerEnd,
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: DdRadius.borderLg,
        border: Border.all(
          color: widget.errorText != null ? c.dangerText : c.borderStrong,
        ),
      ),
      child: inner,
    );
  }
}

class _KeyCap extends StatelessWidget {
  const _KeyCap({
    required this.child,
    required this.onTap,
    required this.semanticLabel,
    this.action = false,
  });

  final Widget child;
  final VoidCallback? onTap;
  final String semanticLabel;
  final bool action;

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: semanticLabel,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: action ? c.surface2 : c.surface,
        shape: RoundedRectangleBorder(
          borderRadius: DdRadius.borderLg,
          side: BorderSide(color: c.borderDefault),
        ),
        child: InkWell(
          onTap: onTap,
          canRequestFocus: false,
          customBorder: const RoundedRectangleBorder(
            borderRadius: DdRadius.borderLg,
          ),
          splashFactory: NoSplash.splashFactory,
          highlightColor: c.surface3,
          hoverColor: c.surface3,
          child: SizedBox(
            height: DdSizesTokens.controlPosXl,
            child: Center(child: child),
          ),
        ),
      ),
    );
  }
}

/// One PIN dot: filled for an entered digit, hollow for a required one.
class DdPinDot extends StatelessWidget {
  const DdPinDot({super.key, required this.filled});

  final bool filled;

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    return Container(
      width: 14,
      height: 14,
      margin: const EdgeInsets.symmetric(horizontal: DdSpace.s6),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: filled ? c.textPrimary : Colors.transparent,
        border: Border.all(
          color: filled ? c.textPrimary : c.borderStrong,
          width: 2,
        ),
      ),
    );
  }
}
