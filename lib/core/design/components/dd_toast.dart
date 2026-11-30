import 'dart:async';

import 'package:flutter/material.dart';

import '../status/dd_tone.dart';
import '../theme/dd_density.dart';
import '../theme/dd_shadow.dart';
import '../theme/dd_theme.dart';
import '../tokens/dd_tokens.g.dart';

/// Where a toast appears: bottom-right in the back office, top-centre in
/// the till (UI §7.9 Toast).
enum DdToastPosition { bottomEnd, topCenter }

/// One toast. [actionLabel] is e.g. «Отменить» (passed in, never built here).
@immutable
class DdToastData {
  const DdToastData({
    required this.message,
    this.title,
    this.tone = DdTone.info,
    this.actionLabel,
    this.onAction,
    this.closeTooltip,
    this.duration,
    this.position = DdToastPosition.bottomEnd,
  });

  final String message;
  final String? title;
  final DdTone tone;
  final String? actionLabel;
  final VoidCallback? onAction;

  /// Tooltip of the close button; no close button when null.
  final String? closeTooltip;

  /// `null`: 8 s with an action (undo) or for danger, otherwise 4 s.
  final Duration? duration;
  final DdToastPosition position;

  /// Max toasts on screen at once.
  static const int maxVisible = 3;

  /// Toast width.
  static const double width = 380;

  Duration get effectiveDuration =>
      duration ??
      (actionLabel != null || tone == DdTone.danger
          ? const Duration(seconds: 8)
          : const Duration(seconds: 4));

  bool sameAs(DdToastData o) =>
      o.message == message &&
      o.title == title &&
      o.tone == tone &&
      o.actionLabel == actionLabel &&
      o.position == position;
}

/// Hosts toasts above everything else (`z-toast` 70 > `z-dialog` 60).
///
/// Put it in `MaterialApp.builder` so it sits above the Navigator and
/// therefore above dialogs. Without a host, [ddShowToast] inserts one into
/// the root [Overlay]. The toasts live in the host's own [Overlay], so their
/// tooltips work even above the Navigator.
class DdToastHost extends StatefulWidget {
  const DdToastHost({super.key, required this.child});

  final Widget child;

  /// The nearest host, or null.
  static DdToastHostState? maybeOf(BuildContext context) =>
      context.findAncestorStateOfType<DdToastHostState>();

  @override
  State<DdToastHost> createState() => DdToastHostState();
}

class DdToastHostState extends State<DdToastHost> {
  final List<_Entry> _entries = <_Entry>[];
  int _seq = 0;

  /// The toast layer; an [OverlayEntry] so that toast widgets have an
  /// [Overlay] ancestor (Tooltip needs one).
  late final OverlayEntry _layer = OverlayEntry(builder: _buildToasts);

  void _update(VoidCallback fn) {
    setState(fn);
    _layer.markNeedsBuild();
  }

  /// Toasts currently visible, oldest first.
  List<DdToastData> get visible =>
      List<DdToastData>.unmodifiable(_entries.map((e) => e.data));

  /// Shows [data]. An identical visible toast is merged (its timer restarts);
  /// beyond [DdToastData.maxVisible] the oldest is dropped.
  void show(DdToastData data) {
    _update(() {
      final int same = _entries.indexWhere((e) => e.data.sameAs(data));
      if (same >= 0) _entries.removeAt(same).timer?.cancel();
      final _Entry e = _Entry(_seq++, data);
      _entries.add(e);
      while (_entries.length > DdToastData.maxVisible) {
        _entries.removeAt(0).timer?.cancel();
      }
      _start(e);
    });
  }

  /// Removes every toast.
  void clear() {
    _update(() {
      for (final _Entry e in _entries) {
        e.timer?.cancel();
      }
      _entries.clear();
    });
  }

  void _start(_Entry e) {
    e.timer?.cancel();
    e.timer = Timer(e.data.effectiveDuration, () => _dismiss(e));
  }

  void _dismiss(_Entry e) {
    if (!mounted) return;
    e.timer?.cancel();
    _update(() => _entries.remove(e));
  }

  @override
  void dispose() {
    for (final _Entry e in _entries) {
      e.timer?.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      textDirection: TextDirection.ltr,
      children: <Widget>[
        widget.child,
        Positioned.fill(
          child: Overlay(initialEntries: <OverlayEntry>[_layer]),
        ),
      ],
    );
  }

  Widget _buildToasts(BuildContext context) {
    final double screenW = MediaQuery.sizeOf(context).width;
    final double w = (screenW - 2 * DdSpace.s16).clamp(0, DdToastData.width);
    Widget column(DdToastPosition p) {
      final List<_Entry> list = _entries
          .where((e) => e.data.position == p)
          .toList();
      if (list.isEmpty) return const SizedBox.shrink();
      return SizedBox(
        width: w,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (final _Entry e
                in p == DdToastPosition.topCenter ? list.reversed : list)
              Padding(
                key: ValueKey<int>(e.id),
                padding: const EdgeInsets.only(top: DdSpace.s8),
                child: MouseRegion(
                  onEnter: (_) => e.timer?.cancel(),
                  onExit: (_) => _start(e),
                  child: DdToast(
                    data: e.data,
                    onClose: () => _dismiss(e),
                    onAction: e.data.onAction == null
                        ? null
                        : () {
                            _dismiss(e);
                            e.data.onAction!();
                          },
                  ),
                ),
              ),
          ],
        ),
      );
    }

    return Stack(
      textDirection: TextDirection.ltr,
      children: <Widget>[
        PositionedDirectional(
          end: DdSpace.s16,
          bottom: DdSpace.s16,
          child: SafeArea(child: column(DdToastPosition.bottomEnd)),
        ),
        Positioned(
          top: DdSpace.s8,
          left: 0,
          right: 0,
          child: SafeArea(
            child: Center(child: column(DdToastPosition.topCenter)),
          ),
        ),
      ],
    );
  }
}

class _Entry {
  _Entry(this.id, this.data);

  final int id;
  final DdToastData data;
  Timer? timer;
}

/// Shows a toast via the nearest [DdToastHost] (or a host lazily inserted
/// into the root [Overlay]). [position] defaults to top-centre on the till
/// (`pos` density) and bottom-right elsewhere.
void ddShowToast(
  BuildContext context, {
  required String message,
  String? title,
  DdTone tone = DdTone.info,
  String? actionLabel,
  VoidCallback? onAction,
  String? closeTooltip,
  Duration? duration,
  DdToastPosition? position,
}) {
  final DdToastData data = DdToastData(
    message: message,
    title: title,
    tone: tone,
    actionLabel: actionLabel,
    onAction: onAction,
    closeTooltip: closeTooltip,
    duration: duration,
    position:
        position ??
        (context.dd.density == DdDensity.pos
            ? DdToastPosition.topCenter
            : DdToastPosition.bottomEnd),
  );
  final DdToastHostState? host = DdToastHost.maybeOf(context);
  if (host != null) {
    host.show(data);
    return;
  }
  _showInRootOverlay(context, data);
}

/// The host lazily inserted into a root [Overlay], plus the toasts asked for
/// before it mounted.
class _OverlayHost {
  final GlobalKey<DdToastHostState> key = GlobalKey<DdToastHostState>();
  final List<DdToastData> pending = <DdToastData>[];
  bool mounted = false;
}

final Expando<_OverlayHost> _overlayHosts = Expando<_OverlayHost>(
  'ddToastHost',
);

void _showInRootOverlay(BuildContext context, DdToastData data) {
  final OverlayState overlay = Overlay.of(context, rootOverlay: true);
  final _OverlayHost? known = _overlayHosts[overlay];
  if (known != null) {
    final DdToastHostState? state = known.key.currentState;
    if (state != null) {
      state.show(data);
      return;
    }
    if (!known.mounted) {
      // Inserted this frame, not built yet: queue behind the first toast.
      known.pending.add(data);
      return;
    }
    // The host was mounted once and is gone: insert a new one.
  }
  final _OverlayHost host = _OverlayHost()..pending.add(data);
  _overlayHosts[overlay] = host;
  // No captured Theme: the root Overlay sits inside MaterialApp's theme, so
  // the host follows light/dark switches.
  overlay.insert(
    OverlayEntry(
      builder: (_) =>
          DdToastHost(key: host.key, child: const SizedBox.expand()),
    ),
  );
  // The entry mounts on the next frame.
  WidgetsBinding.instance.addPostFrameCallback((_) {
    final DdToastHostState? state = host.key.currentState;
    if (state == null) return;
    host.mounted = true;
    for (final DdToastData d in host.pending) {
      state.show(d);
    }
    host.pending.clear();
  });
  WidgetsBinding.instance.scheduleFrame();
}

/// The toast card: `surface-raised`, `border-default`, `shadow-lg`, radius
/// 8; tone shown only by the icon in `*-text`.
class DdToast extends StatelessWidget {
  const DdToast({super.key, required this.data, this.onClose, this.onAction});

  final DdToastData data;
  final VoidCallback? onClose;
  final VoidCallback? onAction;

  IconData get _icon => switch (data.tone) {
    DdTone.success => Icons.check_circle_outline,
    DdTone.warning => Icons.warning_amber_outlined,
    DdTone.danger => Icons.error_outline,
    _ => Icons.info_outline,
  };

  @override
  Widget build(BuildContext context) {
    final DdTheme dd = context.dd;
    final DdColors c = dd.colors;
    final DdType t = dd.type;
    final Color iconColor = data.tone == DdTone.neutral
        ? c.textSecondary
        : data.tone.colors(c).text;
    return Semantics(
      container: true,
      liveRegion: true,
      child: Material(
        type: MaterialType.transparency,
        child: Container(
          decoration: BoxDecoration(
            color: c.surfaceRaised,
            border: Border.all(color: c.borderDefault),
            borderRadius: DdRadius.borderMd,
            boxShadow: ddOverlayShadows(dd.shadows.lg),
          ),
          padding: const EdgeInsetsDirectional.fromSTEB(
            DdSpace.s12,
            DdSpace.s12,
            DdSpace.s8,
            DdSpace.s12,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Icon(_icon, size: DdSizesTokens.iconMd, color: iconColor),
              const SizedBox(width: DdSpace.s12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    if (data.title != null)
                      Text(
                        data.title!,
                        style: t.bodyStrong.copyWith(color: c.textPrimary),
                      ),
                    Text(
                      data.message,
                      style: (data.title == null ? t.body : t.bodySm).copyWith(
                        color: data.title == null
                            ? c.textPrimary
                            : c.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (data.actionLabel != null)
                TextButton(
                  onPressed: onAction,
                  style: TextButton.styleFrom(
                    foregroundColor: c.primaryText,
                    textStyle: t.bodyStrong,
                    minimumSize: const Size(0, DdSizesTokens.controlSm),
                    padding: const EdgeInsets.symmetric(horizontal: DdSpace.s8),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(data.actionLabel!),
                ),
              if (data.closeTooltip != null)
                IconButton(
                  onPressed: onClose,
                  tooltip: data.closeTooltip,
                  iconSize: DdSizesTokens.iconSm,
                  color: c.textTertiary,
                  constraints: const BoxConstraints.tightFor(
                    width: DdSizesTokens.controlSm,
                    height: DdSizesTokens.controlSm,
                  ),
                  padding: EdgeInsets.zero,
                  icon: const Icon(Icons.close),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
