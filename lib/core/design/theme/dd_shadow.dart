import 'package:flutter/painting.dart';

/// [shadows] as painted by Dream UI overlays (dialogs, toasts).
///
/// Under [debugDisableShadows] (flutter_test turns it on, so every widget
/// test, golden and screenshot run) [BoxShadow] paints without blur: an
/// `shadow-overlay` layer (offset 24, spread −8) then shows as a hard grey
/// band under the dialog. Like Material's `PhysicalModel`, which skips its
/// elevation shadow in that mode, the blurred layers are dropped there; the
/// unblurred ones (the dark theme's 1 px ring) stay. Release and debug app
/// runs paint [shadows] unchanged.
List<BoxShadow> ddOverlayShadows(List<BoxShadow> shadows) {
  if (!debugDisableShadows) return shadows;
  return <BoxShadow>[
    for (final BoxShadow s in shadows)
      if (s.blurRadius <= 0) s,
  ];
}
