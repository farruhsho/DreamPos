// Material component themes built from Dream UI tokens (UI §12.4, impl §4).
// Dd* components draw their own look; these themes restyle the Material
// widgets that screens still use directly, so the whole app changes in step 1
// of the migration (UI §13.4) without screen edits.
import 'package:flutter/material.dart';

import '../tokens/dd_tokens.g.dart';
import 'dd_density.dart';

const Color _transparent = Color(0x00000000);

/// Overlay that keeps Material's hover/press feedback (null falls through to
/// the widget defaults) but drops the focus fill: [DdFocusRing] draws keyboard
/// focus as an outline instead (UI §7.13).
final WidgetStateProperty<Color?> _focusOff =
    WidgetStateProperty.resolveWith((states) {
  if (states.contains(WidgetState.pressed) ||
      states.contains(WidgetState.hovered)) {
    return null;
  }
  return states.contains(WidgetState.focused) ? _transparent : null;
});

/// Text style of a default-size button for [sizes] (UI §7.2 DdButton sizes:
/// md 14/20 w500, lg 16/24 w500, pos 16/24 w600).
TextStyle ddButtonTextStyle(DdType type, DdSizes sizes) =>
    switch (sizes.density) {
      DdDensity.desktop => type.bodyStrong,
      DdDensity.touch => type.posBody.copyWith(fontWeight: FontWeight.w500),
      DdDensity.pos => type.posBodyStrong,
    };

/// Returns [base] with every Material component theme set from tokens.
ThemeData ddApplyComponentThemes(
  ThemeData base, {
  required DdColors colors,
  required DdType type,
  required DdSizes sizes,
  required DdShadows shadows,
}) {
  final c = colors;
  final controlRadius = sizes.controlBorderRadius;
  final controlShape = RoundedRectangleBorder(borderRadius: controlRadius);
  final buttonText = ddButtonTextStyle(type, sizes);
  final buttonMin = Size(64, sizes.controlDefault);
  final buttonPadding = EdgeInsets.symmetric(horizontal: sizes.buttonPaddingH);
  final lineHeight = switch (sizes.density) {
    DdDensity.desktop => 20.0, // body 14/20
    DdDensity.touch || DdDensity.pos => 24.0, // 16/24
  };
  final fieldPaddingV = (sizes.controlDefault - lineHeight) / 2;
  final fieldPaddingH = sizes.density == DdDensity.pos ? DdSpace.s16 : DdSpace.s12;

  OutlineInputBorder field(Color color, [double width = 1]) => OutlineInputBorder(
        borderRadius: controlRadius,
        borderSide: BorderSide(color: color, width: width),
      );

  // Material takes one shadow colour: the strongest blurred layer of
  // `shadow-lg` (dark mode's last layer is a 1 px white ring, not a shadow).
  Color? menuShadow;
  for (final s in shadows.lg) {
    if (s.blurRadius <= 0) continue;
    if (menuShadow == null || s.color.a > menuShadow.a) menuShadow = s.color;
  }
  final menuShape = RoundedRectangleBorder(
    borderRadius: DdRadius.borderLg,
    side: BorderSide(color: c.borderDefault),
  );

  return base.copyWith(
    appBarTheme: AppBarTheme(
      backgroundColor: c.surface,
      foregroundColor: c.textPrimary,
      surfaceTintColor: _transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      toolbarHeight: 56,
      shape: Border(bottom: BorderSide(color: c.borderDefault)),
      titleTextStyle: type.heading2.copyWith(color: c.textPrimary),
      iconTheme: IconThemeData(color: c.textSecondary, size: sizes.icon),
      actionsIconTheme: IconThemeData(color: c.textSecondary, size: sizes.icon),
    ),
    cardTheme: CardThemeData(
      color: c.surface,
      surfaceTintColor: _transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: DdRadius.borderLg,
        side: BorderSide(color: c.borderDefault),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: WidgetStateColor.resolveWith((states) =>
          states.contains(WidgetState.disabled) ? c.surface2 : c.surface),
      isDense: true,
      contentPadding: EdgeInsets.symmetric(
          horizontal: fieldPaddingH, vertical: fieldPaddingV),
      // `.dd-input` states (UI §7.4) from one resolver: border-strong,
      // hover text-tertiary, focus ring 2 px, error danger-text, disabled
      // border-default. The per-state borders stay unset so a field that
      // overrides only `enabledBorder` still gets the rest from here.
      border: WidgetStateInputBorder.resolveWith((states) {
        final bool error = states.contains(WidgetState.error);
        if (states.contains(WidgetState.disabled)) {
          return field(error ? c.dangerText : c.borderDefault);
        }
        if (states.contains(WidgetState.focused)) {
          return field(error ? c.dangerText : c.focusRing, 2);
        }
        if (error) return field(c.dangerText);
        if (states.contains(WidgetState.hovered)) return field(c.textTertiary);
        return field(c.borderStrong);
      }),
      // No hover fill: `.dd-input:hover` changes only the border.
      hoverColor: _transparent,
      hintStyle: TextStyle(color: c.textTertiary),
      labelStyle: TextStyle(color: c.textSecondary),
      floatingLabelStyle: WidgetStateTextStyle.resolveWith((states) {
        if (states.contains(WidgetState.error)) {
          return TextStyle(color: c.dangerText);
        }
        if (states.contains(WidgetState.focused)) {
          return TextStyle(color: c.primaryText);
        }
        return TextStyle(color: c.textSecondary);
      }),
      // Same as DdTextField's helper: body-sm in text-tertiary.
      helperStyle: type.bodySm.copyWith(color: c.textTertiary),
      errorStyle: type.caption.copyWith(color: c.dangerText),
      prefixIconColor: c.textTertiary,
      suffixIconColor: c.textTertiary,
      helperMaxLines: 2,
      errorMaxLines: 3,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: ButtonStyle(
        minimumSize: WidgetStatePropertyAll(buttonMin),
        padding: WidgetStatePropertyAll(buttonPadding),
        shape: WidgetStatePropertyAll(controlShape),
        textStyle: WidgetStatePropertyAll(buttonText),
        iconSize: WidgetStatePropertyAll(sizes.density == DdDensity.pos ? 24 : 16),
        elevation: const WidgetStatePropertyAll(0),
        overlayColor: _focusOff,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: ButtonStyle(
        minimumSize: WidgetStatePropertyAll(buttonMin),
        padding: WidgetStatePropertyAll(buttonPadding),
        shape: WidgetStatePropertyAll(controlShape),
        textStyle: WidgetStatePropertyAll(buttonText),
        iconSize: WidgetStatePropertyAll(sizes.density == DdDensity.pos ? 24 : 16),
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return _transparent;
          if (states.contains(WidgetState.pressed) ||
              states.contains(WidgetState.hovered)) {
            return c.surface3;
          }
          return c.surface;
        }),
        foregroundColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.disabled) ? c.textDisabled : c.textPrimary),
        side: WidgetStateProperty.resolveWith((states) => BorderSide(
            color: states.contains(WidgetState.disabled)
                ? c.borderSubtle
                : c.borderDefault)),
        overlayColor: _focusOff,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: ButtonStyle(
        minimumSize: WidgetStatePropertyAll(buttonMin),
        padding: WidgetStatePropertyAll(buttonPadding),
        shape: WidgetStatePropertyAll(controlShape),
        textStyle: WidgetStatePropertyAll(buttonText),
        iconSize: WidgetStatePropertyAll(sizes.density == DdDensity.pos ? 24 : 16),
        foregroundColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.disabled) ? c.textDisabled : c.primaryText),
        overlayColor: _focusOff,
      ),
    ),
    // `dd-icon-btn`: square with `radius-md`, not the M3 circle.
    iconButtonTheme: IconButtonThemeData(
      style: ButtonStyle(
        overlayColor: _focusOff,
        shape: const WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: DdRadius.borderMd)),
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        minimumSize: WidgetStatePropertyAll(Size(0, sizes.controlDefault)),
        shape: WidgetStatePropertyAll(controlShape),
        textStyle: WidgetStatePropertyAll(buttonText),
        backgroundColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.selected) ? c.primarySubtle : c.surface),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return c.textDisabled;
          return states.contains(WidgetState.selected) ? c.primaryText : c.textPrimary;
        }),
        side: WidgetStatePropertyAll(BorderSide(color: c.borderDefault)),
        overlayColor: _focusOff,
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: c.surfaceOverlay,
      surfaceTintColor: _transparent,
      shape: RoundedRectangleBorder(
        borderRadius: DdRadius.borderXl,
        side: BorderSide(color: c.borderDefault),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.surfaceOverlay,
      modalBackgroundColor: c.surfaceOverlay,
      surfaceTintColor: _transparent,
      dragHandleColor: c.borderStrong,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(DdRadius.xxl)),
      ),
    ),
    tooltipTheme: TooltipThemeData(
      // `.dd-tooltip`: radius-md, padding 6×8.
      decoration: BoxDecoration(
        color: c.surfaceInverse,
        borderRadius: DdRadius.borderMd,
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: DdSpace.s8,
        vertical: DdSpace.s6,
      ),
      textStyle: type.caption.copyWith(color: c.textOnInverse),
      waitDuration: const Duration(milliseconds: 400),
      exitDuration: const Duration(milliseconds: 120),
    ),
    // Screens not yet on DdToastHost still use SnackBar: keep the legacy
    // floating 420 px look (UI §13.4 step 1 changes no behaviour).
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      width: 420,
      backgroundColor: c.surfaceInverse,
      contentTextStyle: type.body.copyWith(color: c.textOnInverse),
      actionTextColor: c.textOnInverse,
      shape: const RoundedRectangleBorder(borderRadius: DdRadius.borderMd),
    ),
    listTileTheme: ListTileThemeData(
      contentPadding: const EdgeInsets.symmetric(horizontal: DdSpace.s16),
      minTileHeight: sizes.row,
      iconColor: c.textSecondary,
      selectedColor: c.primaryText,
      selectedTileColor: c.primarySubtle,
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: c.surface2,
      indicatorColor: c.primarySubtle,
      selectedIconTheme: IconThemeData(color: c.primaryText),
      unselectedIconTheme: IconThemeData(color: c.textSecondary),
      selectedLabelTextStyle: type.caption.copyWith(color: c.primaryText),
      unselectedLabelTextStyle: type.caption.copyWith(color: c.textSecondary),
    ),
    navigationDrawerTheme: NavigationDrawerThemeData(
      backgroundColor: c.surface2,
      surfaceTintColor: _transparent,
      indicatorColor: c.primarySubtle,
      iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(
          color: states.contains(WidgetState.selected)
              ? c.primaryText
              : c.textSecondary)),
      labelTextStyle: WidgetStateProperty.resolveWith((states) =>
          type.bodyStrong.copyWith(
              color: states.contains(WidgetState.selected)
                  ? c.primaryText
                  : c.textSecondary)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: DdSizesTokens.bottomnavHeight,
      backgroundColor: c.surface,
      surfaceTintColor: _transparent,
      indicatorColor: c.primarySubtle,
    ),
    tabBarTheme: TabBarThemeData(
      indicator: UnderlineTabIndicator(
        borderSide: BorderSide(color: c.primary, width: 2),
      ),
      indicatorColor: c.primary,
      labelColor: c.textPrimary,
      unselectedLabelColor: c.textSecondary,
      dividerColor: c.borderDefault,
      overlayColor: _focusOff,
    ),
    chipTheme: base.chipTheme.copyWith(
      shape: const StadiumBorder(),
      backgroundColor: c.surface,
      selectedColor: c.primarySubtle,
      disabledColor: c.surface2,
      surfaceTintColor: _transparent,
      padding: sizes.density == DdDensity.pos
          ? const EdgeInsets.symmetric(horizontal: DdSpace.s12, vertical: DdSpace.s12)
          : null,
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith((states) {
        if (!states.contains(WidgetState.selected)) return _transparent;
        if (states.contains(WidgetState.disabled)) return c.textDisabled;
        return c.primary;
      }),
      checkColor: WidgetStatePropertyAll(c.onPrimary),
      side: WidgetStateBorderSide.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return const BorderSide(width: 0, color: _transparent);
        }
        return BorderSide(
          color: states.contains(WidgetState.disabled)
              ? c.borderDefault
              : c.borderStrong,
          width: 1.5,
        );
      }),
      overlayColor: _focusOff,
    ),
    radioTheme: RadioThemeData(
      fillColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) return c.textDisabled;
        return states.contains(WidgetState.selected) ? c.primary : c.borderStrong;
      }),
      overlayColor: _focusOff,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) return null;
        return states.contains(WidgetState.selected) ? c.onPrimary : c.surface;
      }),
      trackColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) return null;
        return states.contains(WidgetState.selected) ? c.primary : c.borderStrong;
      }),
      trackOutlineColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) return null;
        return states.contains(WidgetState.selected) ? c.primary : c.borderStrong;
      }),
      // `dd-switch`: an even round thumb and no track outline.
      thumbIcon: const WidgetStatePropertyAll(Icon(null)),
      trackOutlineWidth: const WidgetStatePropertyAll(0),
      overlayColor: _focusOff,
    ),
    menuTheme: MenuThemeData(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(c.surfaceRaised),
        surfaceTintColor: const WidgetStatePropertyAll(_transparent),
        shadowColor: WidgetStatePropertyAll(menuShadow),
        elevation: const WidgetStatePropertyAll(8),
        shape: WidgetStatePropertyAll(menuShape),
      ),
    ),
    dropdownMenuTheme: DropdownMenuThemeData(
      menuStyle: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(c.surfaceRaised),
        surfaceTintColor: const WidgetStatePropertyAll(_transparent),
        shadowColor: WidgetStatePropertyAll(menuShadow),
        elevation: const WidgetStatePropertyAll(8),
        shape: WidgetStatePropertyAll(menuShape),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: c.surfaceRaised,
      surfaceTintColor: _transparent,
      shadowColor: menuShadow,
      elevation: 8,
      shape: menuShape,
    ),
    dataTableTheme: DataTableThemeData(
      headingRowColor: WidgetStatePropertyAll(c.surface2),
      headingTextStyle: type.tableHead.copyWith(color: c.textSecondary),
      headingRowHeight: DdSizesTokens.rowHeader,
      dataRowMinHeight: sizes.row,
      dataRowMaxHeight: sizes.row > kMinInteractiveDimension
          ? sizes.row
          : kMinInteractiveDimension,
      dividerThickness: 1,
    ),
    dividerTheme: DividerThemeData(color: c.borderSubtle, space: 1, thickness: 1),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: c.primary,
      linearTrackColor: c.surface3,
    ),
    scrollbarTheme: ScrollbarThemeData(
      thumbColor: WidgetStatePropertyAll(c.borderStrong),
      radius: const Radius.circular(DdRadius.xs),
    ),
  );
}
