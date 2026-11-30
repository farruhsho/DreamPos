// Product photo and its placeholder (PICK-01/02/11/16, PICKER_SPEC §3.1,
// `dd-tile__media`, `pk-thumb`). The image comes from the caller (M04
// `productPhotosProvider`); a missing or unreadable file shows the
// placeholder, never an error.
import 'package:flutter/material.dart';

import '../design/design.dart';

/// Photo that fills its box (`object-fit: cover`), or the placeholder: a
/// [placeholderColor] fill (default `surface-3`) with a package icon in
/// `text-tertiary`.
class DdProductPhoto extends StatelessWidget {
  const DdProductPhoto({
    super.key,
    required this.image,
    this.iconSize = DdSizesTokens.iconMd,
    this.placeholderColor,
    this.icon = DdIcons.package,
    this.dimmed = false,
  });

  /// Null: the product has no photo.
  final ImageProvider? image;
  final double iconSize;
  final Color? placeholderColor;
  final DdIconData icon;

  /// `opacity-dimmed` (out of stock, archived).
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    final placeholder = ColoredBox(
      key: const ValueKey('product-photo-placeholder'),
      color: placeholderColor ?? c.surface3,
      child: Center(
        child: Opacity(
          opacity: dimmed ? DdOpacity.dimmed : 1,
          child: DdIcon(icon, size: iconSize, color: c.textTertiary),
        ),
      ),
    );
    final img = image;
    if (img == null) return placeholder;
    final picture = Image(
      key: const ValueKey('product-photo-image'),
      image: img,
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      gaplessPlayback: true,
      filterQuality: FilterQuality.medium,
      excludeFromSemantics: true,
      frameBuilder: (context, child, frame, sync) => frame == null && !sync ? placeholder : child,
      errorBuilder: (_, _, _) => placeholder,
    );
    return ColoredBox(
      color: placeholderColor ?? c.surface3,
      child: dimmed ? Opacity(opacity: DdOpacity.dimmed, child: picture) : picture,
    );
  }
}

/// Square thumbnail (`pk-thumb`): [size] 40 (`avatar-lg`, tables and lists)
/// or 48 (phone list); radius md; the icon follows the size.
class DdProductThumb extends StatelessWidget {
  const DdProductThumb({super.key, required this.image, this.size = DdSizesTokens.avatarLg, this.dimmed = false});
  final ImageProvider? image;
  final double size;
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final radius = size >= DdSizesTokens.avatarXl
        ? DdRadius.borderLg
        : size <= DdSizesTokens.avatarMd
            ? DdRadius.borderSm
            : DdRadius.borderMd;
    final icon = size >= DdSizesTokens.avatarLg + DdSpace.s8
        ? DdSizesTokens.iconLg
        : size <= DdSizesTokens.avatarMd
            ? DdSizesTokens.iconSm
            : DdSizesTokens.iconMd;
    return SizedBox.square(
      dimension: size,
      child: ClipRRect(
        borderRadius: radius,
        child: DdProductPhoto(image: image, iconSize: icon, dimmed: dimmed),
      ),
    );
  }
}
