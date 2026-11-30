import 'package:flutter/material.dart';

import '../tokens/dd_motion.dart';
import '../tokens/dd_tokens.g.dart';
import '../theme/dd_theme.dart';

/// Skeleton shapes (UI §7.9).
enum DdSkeletonShape {
  /// 12 px line, radius 4.
  text,

  /// 20 px line, radius 4.
  title,

  /// Circle of [DdSkeleton.width] (avatars, icon discs).
  circle,

  /// Block with radius 12 (cards, tiles, charts).
  block,
}

/// Loading placeholder that mirrors the real layout (UI §7.9, SYS-20).
///
/// Fill `skeleton`, shine `skeleton-shine` sweeping over [DdMotion.shimmer]
/// (1.4 s, linear). The shine is off under reduced motion ([DdMotion.none]).
/// The POS catalogue never shows a skeleton.
class DdSkeleton extends StatefulWidget {
  const DdSkeleton({
    super.key,
    this.shape = DdSkeletonShape.text,
    this.width,
    this.height,
  });

  const DdSkeleton.text({super.key, this.width})
    : shape = DdSkeletonShape.text,
      height = null;

  const DdSkeleton.title({super.key, this.width})
    : shape = DdSkeletonShape.title,
      height = null;

  const DdSkeleton.circle({super.key, double size = 32})
    : shape = DdSkeletonShape.circle,
      width = size,
      height = size;

  const DdSkeleton.block({super.key, this.width, this.height})
    : shape = DdSkeletonShape.block;

  final DdSkeletonShape shape;

  /// `null` fills the available width (except [DdSkeletonShape.circle]).
  final double? width;
  final double? height;

  @override
  State<DdSkeleton> createState() => _DdSkeletonState();
}

class _DdSkeletonState extends State<DdSkeleton> with TickerProviderStateMixin {
  AnimationController? _controller;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final Duration d = context.dd.motion.shimmer;
    if (d == Duration.zero) {
      _controller?.dispose();
      _controller = null;
    } else if (_controller == null) {
      _controller = AnimationController(vsync: this, duration: d)..repeat();
    } else if (_controller!.duration != d) {
      _controller!
        ..duration = d
        ..repeat();
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  double get _height => switch (widget.shape) {
    DdSkeletonShape.text => 12,
    DdSkeletonShape.title => 20,
    DdSkeletonShape.circle => widget.width ?? 32,
    DdSkeletonShape.block => widget.height ?? 96,
  };

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    final BorderRadius radius = switch (widget.shape) {
      DdSkeletonShape.circle => DdRadius.borderFull,
      DdSkeletonShape.block => DdRadius.borderLg,
      _ => DdRadius.borderXs,
    };
    Widget box(double t) => Container(
      width: widget.width,
      height: _height,
      decoration: BoxDecoration(
        borderRadius: radius,
        color: c.skeleton,
        gradient: _controller == null
            ? null
            : LinearGradient(
                colors: <Color>[c.skeleton, c.skeletonShine, c.skeleton],
                stops: const <double>[0.35, 0.5, 0.65],
                transform: _Slide(t),
              ),
      ),
    );
    final AnimationController? ctrl = _controller;
    return ExcludeSemantics(
      child: ctrl == null
          ? box(0)
          : AnimatedBuilder(
              animation: ctrl,
              builder: (context, _) => box(ctrl.value),
            ),
    );
  }
}

class _Slide extends GradientTransform {
  const _Slide(this.t);

  final double t;

  @override
  Matrix4 transform(Rect bounds, {TextDirection? textDirection}) =>
      Matrix4.translationValues(bounds.width * (t * 2 - 1), 0, 0);
}
