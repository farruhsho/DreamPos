import 'package:flutter/material.dart';

import '../tokens/dd_tokens.g.dart';

/// `dd-switch` (UI §7.9): a 36 x 20 track with an even round thumb. Builds a
/// Material [Switch] (styled by `switchTheme`) scaled down from its M3 size,
/// so finders and semantics stay those of a [Switch].
class DdSwitch extends StatelessWidget {
  const DdSwitch({super.key, required this.value, required this.onChanged, this.focusNode});

  final bool value;
  final ValueChanged<bool>? onChanged;
  final FocusNode? focusNode;

  /// Track width of `dd-switch`.
  static const double width = DdSizesTokens.controlMd;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: DdSpace.s24,
      child: FittedBox(
        child: Switch(
          value: value,
          onChanged: onChanged,
          focusNode: focusNode,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
      ),
    );
  }
}
