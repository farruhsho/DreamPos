import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/l10n.dart';
import '../design/design.dart';

/// Numeric PIN pad with dots in the Dream UI look (`.au-pin` field above a
/// `.dd-numpad` of 64 px keys). Supports physical keyboard input. Digits are
/// [OutlinedButton]s, OK is a [FilledButton] with [Icons.arrow_forward]
/// (tests find both).
class PinPad extends StatefulWidget {
  const PinPad({
    super.key,
    required this.onCompleted,
    this.length = 4,
    this.maxLength = 8,
    this.error,
    this.busy = false,
  });

  /// Called when user presses OK or reaches [length] digits (auto-submit).
  final Future<void> Function(String pin) onCompleted;
  final int length;
  final int maxLength;
  final String? error;
  final bool busy;

  @override
  State<PinPad> createState() => PinPadState();
}

class PinPadState extends State<PinPad> {
  static const double _keyW = 80;
  static const double _keyH = DdSizesTokens.controlPosLg;
  static const double _gap = DdSpace.s8;
  static const double _padWidth = 3 * _keyW + 2 * _gap;

  String _pin = '';
  final _focus = FocusNode();

  void clear() => setState(() => _pin = '');

  /// Whether the pad's own keyboard listener has the focus (then it gets
  /// the hardware keys itself, see [handleKey]).
  bool get hasKeyFocus => _focus.hasFocus;

  /// A hardware key for this pad: a digit, Backspace or Enter. For a screen
  /// that keeps the focus on an ancestor (AUTH-12 tile mode: the arrows pick
  /// the employee) and forwards the keys here. Returns whether it was one.
  bool handleKey(KeyEvent e) {
    if (e is! KeyDownEvent) return false;
    final ch = e.character;
    if (ch != null && RegExp(r'^\d$').hasMatch(ch)) {
      _press(ch);
    } else if (e.logicalKey == LogicalKeyboardKey.backspace) {
      _back();
    } else if (e.logicalKey == LogicalKeyboardKey.enter || e.logicalKey == LogicalKeyboardKey.numpadEnter) {
      _submit();
    } else {
      return false;
    }
    return true;
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_pin.length < 4 || widget.busy) return;
    final p = _pin;
    await widget.onCompleted(p);
    if (mounted) setState(() => _pin = '');
  }

  void _press(String d) {
    if (widget.busy) return;
    if (_pin.length >= widget.maxLength) return;
    setState(() => _pin += d);
  }

  void _back() {
    if (_pin.isEmpty) return;
    setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  @override
  Widget build(BuildContext context) {
    final DdTheme dd = context.dd;
    final DdColors c = dd.colors;
    final bool hasError = widget.error != null;
    final int cells = _pin.length < widget.length ? widget.length : _pin.length;
    // `.dd-numpad__key`: surface, border-default, radius-lg, shadow-xs.
    final ButtonStyle keyStyle = OutlinedButton.styleFrom(
      padding: EdgeInsets.zero,
      minimumSize: Size.zero,
      backgroundColor: c.surface,
      foregroundColor: c.textPrimary,
      side: BorderSide(color: c.borderDefault),
      shape: const RoundedRectangleBorder(borderRadius: DdRadius.borderLg),
      textStyle: dd.type.posKey,
      elevation: 0,
    );
    // `.dd-numpad__key--action`: surface-2, text-secondary.
    final ButtonStyle actionStyle = keyStyle.copyWith(
      backgroundColor: WidgetStatePropertyAll(c.surface2),
      foregroundColor: WidgetStatePropertyAll(c.textSecondary),
    );
    return KeyboardListener(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: handleKey,
      child: SizedBox(
        width: _padWidth,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          // `.au-pin`: the PIN field, dots grow with input.
          AnimatedContainer(
            duration: dd.motion.fast,
            height: DdSizesTokens.controlPos,
            padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16),
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: DdRadius.borderLg,
              border: Border.all(color: hasError ? c.dangerText : c.focusRing),
              boxShadow: [
                BoxShadow(color: hasError ? c.dangerText : c.focusRing, spreadRadius: 1),
              ],
            ),
            child: Semantics(
              label: '${_pin.length} / ${widget.length}',
              excludeSemantics: true,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(
                  cells,
                  (i) => AnimatedContainer(
                    duration: dd.motion.fast,
                    margin: const EdgeInsets.symmetric(horizontal: DdSpace.s6),
                    width: DdSpace.s12,
                    height: DdSpace.s12,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: i < _pin.length
                          ? (hasError ? c.dangerText : c.textPrimary)
                          : Colors.transparent,
                      border: i < _pin.length
                          ? null
                          : Border.all(color: c.borderStrong, width: 1.5),
                    ),
                  ),
                ),
              ),
            ),
          ),
          SizedBox(
            height: 24,
            child: widget.error == null
                ? null
                : Center(
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      DdIcon(DdIcons.alertCircle, size: DdSizesTokens.iconSm, color: c.dangerText),
                      const SizedBox(width: DdSpace.s6),
                      Flexible(
                        child: Text(widget.error!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: dd.type.bodySm.copyWith(color: c.dangerText)),
                      ),
                    ]),
                  ),
          ),
          const SizedBox(height: DdSpace.s8),
          for (final (r, row) in const [
            ['1', '2', '3'],
            ['4', '5', '6'],
            ['7', '8', '9'],
            ['<', '0', 'ok'],
          ].indexed) ...[
            if (r > 0) const SizedBox(height: _gap),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (i, k) in row.indexed) ...[
                  if (i > 0) const SizedBox(width: _gap),
                  SizedBox(
                    width: _keyW,
                    height: _keyH,
                    child: switch (k) {
                      '<' => Tooltip(
                          message: context.l10n.coreErase,
                          child: OutlinedButton(
                              onPressed: _back,
                              style: actionStyle,
                              child: const DdIcon(DdIcons.delete, size: DdSizesTokens.iconLg)),
                        ),
                      'ok' => FilledButton(
                          onPressed: _pin.length >= 4 && !widget.busy ? _submit : null,
                          style: FilledButton.styleFrom(
                            padding: EdgeInsets.zero,
                            minimumSize: Size.zero,
                            shape: const RoundedRectangleBorder(borderRadius: DdRadius.borderLg),
                          ),
                          child: widget.busy
                              ? SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: c.onPrimary))
                              : const Icon(Icons.arrow_forward, size: DdSizesTokens.iconLg)),
                      _ => OutlinedButton(
                          onPressed: () => _press(k),
                          style: keyStyle,
                          child: Text(k)),
                    },
                  ),
                ],
              ],
            ),
          ],
        ]),
      ),
    );
  }
}
