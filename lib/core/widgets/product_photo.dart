// Product photo and its placeholder (PICK-01/02/11/16, PICKER_SPEC §3.1,
// `dd-tile__media`, `pk-thumb`). The image comes from the caller (M04
// `productPhotosProvider`); a missing or unreadable file shows the
// placeholder, never an error.
//
// Photos are decoded at the size they are shown ([DdProductPhoto.decodeWidth],
// by default the box width × device pixel ratio), not at the stored 400 px:
// a till with hundreds of cards would otherwise keep re-decoding photos
// (the image cache holds about 150 full 400 px photos) and they blink.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../design/design.dart';

/// Decode width for a box [logicalWidth] wide: device pixels, clamped to
/// 64..[maxSide] and rounded up to a multiple of 32 so nearby widths share
/// one image cache entry.
int productPhotoDecodeWidth(double logicalWidth, double devicePixelRatio, {int maxSide = 400}) {
  if (!logicalWidth.isFinite || logicalWidth <= 0) return maxSide;
  final px = (logicalWidth * devicePixelRatio).ceil().clamp(64, maxSide);
  return math.min(maxSide, ((px + 31) ~/ 32) * 32);
}

/// Photo in its box, or the placeholder. [fit] is `cover` by default (the
/// editor and the catalog); the till cards use `scaleDown` (never cropped
/// nor upscaled) with a transparent [background] and a [placeholderLabel]
/// plate.
class DdProductPhoto extends StatelessWidget {
  const DdProductPhoto({
    super.key,
    required this.image,
    this.iconSize = DdSizesTokens.iconMd,
    this.placeholderColor,
    this.icon = DdIcons.package,
    this.dimmed = false,
    this.fit = BoxFit.cover,
    this.placeholderLabel,
    this.background,
    this.decodeWidth,
  });

  /// Null: the product has no photo.
  final ImageProvider? image;
  final double iconSize;
  final Color? placeholderColor;
  final DdIconData icon;

  /// `opacity-dimmed` (out of stock, archived).
  final bool dimmed;
  final BoxFit fit;

  /// Text under the placeholder icon («Нет фото»); null: icon only.
  final String? placeholderLabel;

  /// Fill behind the photo; default the placeholder colour.
  final Color? background;

  /// Decode width in device pixels; null: measured from the box.
  final int? decodeWidth;

  /// Largest decode width: the stored photo size.
  static const maxDecodeWidth = 400;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    final fill = placeholderColor ?? c.surface3;
    final label = placeholderLabel;
    final Widget mark = label == null
        ? DdIcon(icon, size: iconSize, color: c.textTertiary)
        : Column(mainAxisSize: MainAxisSize.min, children: [
            DdIcon(DdIcons.image, size: iconSize, color: c.textTertiary),
            const SizedBox(height: DdSpace.s4),
            Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: context.dd.type.caption.copyWith(color: c.textTertiary)),
          ]);
    final Widget placeholder = label == null
        ? ColoredBox(
            key: const ValueKey('product-photo-placeholder'),
            color: fill,
            child: Center(child: Opacity(opacity: dimmed ? DdOpacity.dimmed : 1, child: mark)),
          )
        : DecoratedBox(
            key: const ValueKey('product-photo-placeholder'),
            decoration: BoxDecoration(color: fill, borderRadius: DdRadius.borderMd),
            child: Center(child: FittedBox(fit: BoxFit.scaleDown, child: mark)),
          );
    final img = image;
    if (img == null) return placeholder;
    Widget picture(int width) => Image(
          key: const ValueKey('product-photo-image'),
          image: ResizeImage.resizeIfNeeded(width, null, img),
          fit: fit,
          width: double.infinity,
          height: double.infinity,
          gaplessPlayback: true,
          filterQuality: FilterQuality.medium,
          excludeFromSemantics: true,
          frameBuilder: (context, child, frame, sync) {
            if (sync) return child;
            // a short fade on the first frame only; the placeholder until then
            return Stack(fit: StackFit.expand, children: [
              if (frame == null) placeholder,
              AnimatedOpacity(
                opacity: frame == null ? 0 : 1,
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOut,
                child: child,
              ),
            ]);
          },
          errorBuilder: (_, _, _) => placeholder,
        );
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1;
    Widget body(int width) => ColoredBox(
          color: background ?? fill,
          // always wrapped, so a stock change never recreates the image
          child: Opacity(opacity: dimmed ? DdOpacity.dimmed : 1, child: picture(width)),
        );
    final w = decodeWidth;
    if (w != null) return body(w.clamp(1, maxDecodeWidth));
    return LayoutBuilder(
      builder: (context, box) => body(productPhotoDecodeWidth(box.maxWidth, dpr, maxSide: maxDecodeWidth)),
    );
  }
}

/// Square thumbnail (`pk-thumb`): [size] 40 (`avatar-lg`, tables and lists)
/// or 48 (phone list, receipt lines); radius md; the icon follows the size.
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
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1;
    return SizedBox.square(
      dimension: size,
      child: ClipRRect(
        borderRadius: radius,
        child: DdProductPhoto(
          image: image,
          iconSize: icon,
          dimmed: dimmed,
          decodeWidth: productPhotoDecodeWidth(size, dpr, maxSide: DdProductPhoto.maxDecodeWidth),
        ),
      ),
    );
  }
}
