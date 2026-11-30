// Breakpoints and page layout classes (UI §5.3, PR-UI-05). Use DdLayout for
// page-level decisions; component-level thresholds go through LayoutBuilder.
import 'package:flutter/widgets.dart';

import '../tokens/dd_tokens.g.dart';

/// Minimum widths of the layout classes (tokens `bp-*`): 600 / 1024 / 1440.
abstract final class DdBreakpoints {
  /// `bp-phone`: 0.
  static const double phone = DdBreakpointTokens.phone;

  /// `bp-tablet`: 600 (rail 64, KPIs in 2 columns).
  static const double tablet = DdBreakpointTokens.tablet;

  /// `bp-desktop`: 1024 (sidebar 248, all table columns, drawer 480).
  static const double desktop = DdBreakpointTokens.desktop;

  /// `bp-wide`: 1440 (content capped at 1440, margins 40).
  static const double wide = DdBreakpointTokens.wide;

  /// Till: the cart is a side panel from this width, a bottom sheet below it
  /// (proposed token `size.pos-cart-side-min`).
  static const double posCartSideMin = 900;
}

/// Page layout class for a window width.
enum DdLayout {
  /// < 600: bottom navigation or drawer, one column, tables become lists,
  /// dialogs become bottom sheets.
  phone,

  /// 600-1023: rail 64, secondary table columns hidden.
  tablet,

  /// 1024-1439: full sidebar, all columns, drawer 480.
  desktop,

  /// >= 1440: like desktop, content capped at 1440.
  wide;

  /// Layout class for a window [width].
  static DdLayout forWidth(double width) {
    if (width >= DdBreakpoints.wide) return wide;
    if (width >= DdBreakpoints.desktop) return desktop;
    if (width >= DdBreakpoints.tablet) return tablet;
    return phone;
  }

  /// Layout class of the current window (rebuilds only on size changes).
  static DdLayout of(BuildContext context) =>
      forWidth(MediaQuery.sizeOf(context).width);

  bool get isPhone => this == phone;
  bool get isTablet => this == tablet;
  bool get isDesktop => this == desktop;
  bool get isWide => this == wide;

  /// True when this class is [other] or wider.
  bool atLeast(DdLayout other) => index >= other.index;

  /// True when this class is narrower than [other].
  bool below(DdLayout other) => index < other.index;
}
