import 'package:flutter/material.dart';

import '../core/design/design.dart';

/// `dd-kbd`: a key cap (min 20×20, 12/16 600, border-default with a 2 px
/// bottom edge, radius xs, surface-2). Used by the command palette and the
/// keyboard help.
class ShellKbd extends StatelessWidget {
  const ShellKbd(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    return Container(
      constraints: const BoxConstraints(minWidth: DdSpace.s20, minHeight: DdSpace.s20),
      padding: const EdgeInsets.symmetric(horizontal: DdSpace.s6),
      decoration: BoxDecoration(
        color: c.surface2,
        borderRadius: DdRadius.borderXs,
        border: Border.all(color: c.borderDefault),
        // The 2 px bottom edge: a rounded box needs a uniform border, so the
        // extra pixel is a hard shadow in the border colour.
        boxShadow: [BoxShadow(color: c.borderDefault, offset: const Offset(0, 1))],
      ),
      // Centred in the 20 px minimum, never stretched by the row it sits in.
      child: Center(
        widthFactor: 1,
        heightFactor: 1,
        child: Text(
          text,
          maxLines: 1,
          style: context.dd.type.caption.copyWith(color: c.textSecondary, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}

/// A key combination as caps ([keys] = `['Ctrl', 'K']`), 4 px apart.
class ShellKeys extends StatelessWidget {
  const ShellKeys(this.keys, {super.key});
  final List<String> keys;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < keys.length; i++) ...[
            if (i > 0) const SizedBox(width: DdSpace.s4),
            ShellKbd(keys[i]),
          ],
        ],
      );
}
