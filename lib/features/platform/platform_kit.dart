// The console's list kit (SHELL §2.6 list page, shell-console): status tabs
// with counts (`dd-tabs` + `dd-tab__count`), the health dot with its reason,
// labels and tones of the store buckets, relative times («5 мин назад») and
// «Экспорт» (CSV of what the list shows). Shared by every console page.
import 'dart:async' show unawaited;
import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart' show XTypeGroup, getSaveLocation;
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/csv_writer.dart';
import '../../core/design/design.dart';
import '../../core/platform/downloads.dart';
import '../../core/platform/platform_providers.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';

// ---------------------------------------------------------------- buckets

String platformBucketLabel(AppLocalizations l, StoreBucket? b) => switch (b) {
      null => l.platformBucketAll,
      StoreBucket.pending => l.platformBucketPending,
      StoreBucket.trial => l.platformBucketTrial,
      StoreBucket.active => l.platformBucketActive,
      StoreBucket.pilot => l.platformBucketPilot,
      StoreBucket.grace => l.platformBucketGrace,
      StoreBucket.expired => l.platformBucketExpired,
      StoreBucket.blocked => l.platformBucketBlocked,
    };

DdTone platformBucketTone(StoreBucket b) => switch (b) {
      StoreBucket.pending => DdTone.warning,
      StoreBucket.trial => DdTone.info,
      StoreBucket.active => DdTone.success,
      StoreBucket.pilot => DdTone.neutral,
      StoreBucket.grace => DdTone.warning,
      StoreBucket.expired || StoreBucket.blocked => DdTone.danger,
    };

// ----------------------------------------------------------------- health

String platformHealthLabel(AppLocalizations l, StoreHealthLevel h) => switch (h) {
      StoreHealthLevel.ok => l.platformHealthOk,
      StoreHealthLevel.warn => l.platformHealthWarn,
      StoreHealthLevel.bad => l.platformHealthBad,
    };

String platformHealthReasonLabel(AppLocalizations l, StoreHealthReason r) => switch (r) {
      StoreHealthReason.blocked => l.platformHealthBlocked,
      StoreHealthReason.expired => l.platformHealthExpired,
      StoreHealthReason.ownerBlocked => l.platformHealthOwnerBlocked,
      StoreHealthReason.pendingLong => l.platformHealthPendingLong,
      StoreHealthReason.grace => l.platformHealthGrace,
      StoreHealthReason.pending => l.platformHealthPending,
      StoreHealthReason.endingSoon => l.platformHealthEndingSoon,
      StoreHealthReason.noUpload => l.platformHealthNoUpload,
      StoreHealthReason.tillsOverLimit => l.platformHealthTillsOverLimit,
      StoreHealthReason.ownerUnverified => l.platformHealthOwnerUnverified,
    };

DdTone platformHealthTone(StoreHealthLevel h) => switch (h) {
      StoreHealthLevel.ok => DdTone.success,
      StoreHealthLevel.warn => DdTone.warning,
      StoreHealthLevel.bad => DdTone.danger,
    };

/// The health dot and the first reason («● касс больше, чем в тарифе»);
/// every reason in the tooltip. [compact]: the dot alone. The reason wraps
/// to a second line rather than losing its end («ждёт подтверждения
/// больше 3 дн.» told apart from «…ждёт подтвер…»): a tooltip is not there
/// on a touch screen.
class PlatformHealthDot extends StatelessWidget {
  const PlatformHealthDot(this.health, {super.key, this.compact = false});
  final StoreHealth health;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final dd = context.dd;
    final tc = platformHealthTone(health.level).colors(dd.colors);
    final word = health.reasons.isEmpty
        ? platformHealthLabel(l, health.level)
        : platformHealthReasonLabel(l, health.reasons.first);
    final all = [
      platformHealthLabel(l, health.level),
      for (final r in health.reasons) '• ${platformHealthReasonLabel(l, r)}',
    ].join('\n');
    return Tooltip(
      message: all,
      child: Semantics(
        label: all,
        excludeSemantics: true,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: DdSpace.s8,
              height: DdSpace.s8,
              decoration: BoxDecoration(color: tc.fill, shape: BoxShape.circle),
            ),
            if (!compact) ...[
              const SizedBox(width: DdSpace.s6),
              Flexible(
                child: Text(word,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: dd.type.caption.copyWith(color: dd.colors.textSecondary)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------- time

/// «только что» / «5 мин назад» / «3 ч назад» / «2 дн. назад»; older than a
/// week: the date. Null: «—».
String platformAgo(AppLocalizations l, DateTime? t, {DateTime? now}) {
  if (t == null) return '—';
  final d = (now ?? DateTime.now()).difference(t);
  if (d.inMinutes < 1) return l.platformAgoJustNow;
  if (d.inHours < 1) return l.platformAgoMinutes('${d.inMinutes}');
  if (d.inDays < 1) return l.platformAgoHours('${d.inHours}');
  if (d.inDays <= 7) return l.platformAgoDays('${d.inDays}');
  return formatDate(t.toLocal());
}

// ------------------------------------------------------------- status tabs

/// One tab of [PlatformStatusTabs].
class PlatformStatusTab<T> {
  const PlatformStatusTab(this.value, this.label, {this.count, this.tone});
  final T value;
  final String label;

  /// Shown after the label; null = no counter.
  final int? count;

  /// Tone of a non-zero counter (neutral when null).
  final DdTone? tone;
}

/// `dd-tabs` with `dd-tab__count`: a scrolling row of tabs, the selected
/// one underlined in primary. Keys: `[keyPrefix]-<index>`.
///
/// When the tabs do not fit (a 1024 px window next to the sidebar, uz, a
/// phone), the row scrolls with any pointer — a mouse drags it as a finger
/// does — and each edge with more tabs behind it fades out under a round
/// chevron button that pages the row that way (keys `[keyPrefix]-more-start`
/// / `-more-end`): a tab is never just cut in the middle of a word, and the
/// hint is not a stray grey bar over the row. The selected tab is scrolled
/// into view when the row is first laid out (a deep link from «Обзор» to
/// «Заблокированы») and whenever it changes.
class PlatformStatusTabs<T> extends StatefulWidget {
  const PlatformStatusTabs({
    super.key,
    required this.tabs,
    required this.selected,
    required this.onSelected,
    required this.keyPrefix,
    this.semanticLabel,
  });
  final List<PlatformStatusTab<T>> tabs;
  final T selected;
  final ValueChanged<T> onSelected;
  final String keyPrefix;
  final String? semanticLabel;

  @override
  State<PlatformStatusTabs<T>> createState() => _PlatformStatusTabsState<T>();
}

class _PlatformStatusTabsState<T> extends State<PlatformStatusTabs<T>> {
  final _scroll = ScrollController();
  final _keys = <GlobalKey>[];

  /// More tabs before / after what the row shows.
  bool _moreStart = false;
  bool _moreEnd = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_edges);
    _reveal();
  }

  /// Which edges hide tabs (after a scroll or a new layout).
  void _edges() {
    if (!mounted || !_scroll.hasClients) return;
    final p = _scroll.position;
    if (!p.hasContentDimensions) return;
    final start = p.pixels > p.minScrollExtent + 0.5;
    final end = p.pixels < p.maxScrollExtent - 0.5;
    if (start != _moreStart || end != _moreEnd) {
      setState(() {
        _moreStart = start;
        _moreEnd = end;
      });
    }
  }

  /// A chevron: the row moves by most of its width that way.
  void _page(int dir) {
    if (!_scroll.hasClients) return;
    final p = _scroll.position;
    final to = (p.pixels + dir * p.viewportDimension * 0.7).clamp(p.minScrollExtent, p.maxScrollExtent);
    _scroll.animateTo(to, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
  }

  @override
  void didUpdateWidget(covariant PlatformStatusTabs<T> old) {
    super.didUpdateWidget(old);
    if (old.selected != widget.selected || old.tabs.length != widget.tabs.length) _reveal(animate: true);
  }

  @override
  void dispose() {
    _scroll.removeListener(_edges);
    _scroll.dispose();
    super.dispose();
  }

  /// After the next frame: the selected tab whole in the row (this row
  /// only: the page itself does not move).
  void _reveal({bool animate = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _edges();
      final i = widget.tabs.indexWhere((t) => t.value == widget.selected);
      if (i < 0 || i >= _keys.length) return;
      final box = _keys[i].currentContext?.findRenderObject();
      if (box == null || !box.attached) return;
      final viewport = RenderAbstractViewport.maybeOf(box);
      if (viewport == null) return;
      final position = _scroll.position;
      final start = viewport.getOffsetToReveal(box, 0).offset;
      final end = viewport.getOffsetToReveal(box, 1).offset;
      final now = position.pixels;
      // Leading edge out of view → align it; trailing edge out → align that.
      final target = now > start ? start : (now < end ? end : now);
      final to = target.clamp(position.minScrollExtent, position.maxScrollExtent);
      if ((to - now).abs() < 0.5) return;
      if (animate) {
        _scroll.animateTo(to, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
      } else {
        _scroll.jumpTo(to);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final touch = DdLayout.of(context).isPhone;
    final tabs = widget.tabs;
    while (_keys.length < tabs.length) {
      _keys.add(GlobalKey());
    }
    return Semantics(
      label: widget.semanticLabel,
      container: true,
      child: Container(
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.borderDefault))),
        // A mouse drags the row too (Flutter leaves it out by default).
        child: ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(
            dragDevices: PointerDeviceKind.values.toSet(),
            scrollbars: false,
          ),
          child: NotificationListener<ScrollMetricsNotification>(
            // A new width (a resize, the counters loaded) moves the edges.
            onNotification: (_) {
              WidgetsBinding.instance.addPostFrameCallback((_) => _edges());
              return false;
            },
            child: Stack(
              children: [
                ShaderMask(
                  // An edge with more behind it fades out (only the mask's
                  // alpha counts: the row shows through the opaque part).
                  blendMode: BlendMode.dstIn,
                  shaderCallback: (bounds) {
                    final f = bounds.width <= 0 ? 0.0 : (DdSpace.s48 / bounds.width).clamp(0.0, 0.5);
                    return LinearGradient(
                      colors: [
                        _moreStart ? Colors.transparent : c.canvas,
                        c.canvas,
                        c.canvas,
                        _moreEnd ? Colors.transparent : c.canvas,
                      ],
                      stops: [0, f, 1 - f, 1],
                    ).createShader(bounds);
                  },
                  child: SingleChildScrollView(
                    key: ValueKey('${widget.keyPrefix}-scroll'),
                    controller: _scroll,
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (var i = 0; i < tabs.length; i++)
                          () {
                            final t = tabs[i];
                            final active = t.value == widget.selected;
                            final n = t.count;
                            final tone = (n ?? 0) > 0 ? (t.tone ?? DdTone.neutral) : DdTone.neutral;
                            final tc = tone.colors(c);
                            return Semantics(
                              key: _keys[i],
                              selected: active,
                              button: true,
                              child: InkWell(
                                key: ValueKey('${widget.keyPrefix}-$i'),
                                onTap: () => widget.onSelected(t.value),
                                child: Container(
                                  height: touch ? DdSizesTokens.touchMin : DdSizesTokens.controlLg,
                                  padding: const EdgeInsets.symmetric(horizontal: DdSpace.s8 + DdSpace.s2),
                                  decoration: BoxDecoration(
                                    border: Border(
                                      bottom: BorderSide(color: active ? c.primary : Colors.transparent, width: 2),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(t.label,
                                          style: dd.type.body.copyWith(
                                              color: active ? c.textPrimary : c.textSecondary, fontWeight: FontWeight.w500)),
                                      if (n != null) ...[
                                        const SizedBox(width: DdSpace.s6),
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: DdSpace.s6),
                                          decoration: BoxDecoration(
                                            color: tone == DdTone.neutral ? c.surface3 : tc.subtle,
                                            borderRadius: DdRadius.borderFull,
                                          ),
                                          child: Text('$n',
                                              style: dd.type.caption.copyWith(
                                                color: tone == DdTone.neutral ? c.textSecondary : tc.text,
                                                fontWeight: FontWeight.w600,
                                                fontFeatures: const [FontFeature.tabularFigures()],
                                              )),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            );
                          }(),
                      ],
                    ),
                  ),
                ),
                if (_moreStart)
                  PositionedDirectional(
                    start: 0,
                    top: 0,
                    bottom: 0,
                    child: _TabsMore(
                      key: ValueKey('${widget.keyPrefix}-more-start'),
                      icon: Directionality.of(context) == TextDirection.ltr ? DdIcons.chevronLeft : DdIcons.chevronRight,
                      onTap: () => _page(Directionality.of(context) == TextDirection.ltr ? -1 : 1),
                    ),
                  ),
                if (_moreEnd)
                  PositionedDirectional(
                    end: 0,
                    top: 0,
                    bottom: 0,
                    child: _TabsMore(
                      key: ValueKey('${widget.keyPrefix}-more-end'),
                      icon: Directionality.of(context) == TextDirection.ltr ? DdIcons.chevronRight : DdIcons.chevronLeft,
                      onTap: () => _page(Directionality.of(context) == TextDirection.ltr ? 1 : -1),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The round chevron over a faded edge of [PlatformStatusTabs].
class _TabsMore extends StatelessWidget {
  const _TabsMore({super.key, required this.icon, required this.onTap});
  final DdIconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    return Center(
      child: Material(
        color: c.surface,
        shape: CircleBorder(side: BorderSide(color: c.borderDefault)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox.square(
            dimension: DdSizesTokens.avatarMd,
            child: Center(child: DdIcon(icon, size: DdSizesTokens.iconSm, color: c.textSecondary)),
          ),
        ),
      ),
    );
  }
}

// ----------------------------------------------------------------- export

/// Saves an export: a download in the browser, a save dialog on a desktop
/// (null = cancelled), the app's documents folder on a phone. Returns where
/// it went. Overridden in tests.
typedef PlatformFileSaver = Future<String?> Function(String fileName, List<int> bytes);

final platformFileSaverProvider = Provider<PlatformFileSaver>((ref) => _saveFile);

Future<String?> _saveFile(String name, List<int> bytes) async {
  if (kIsWeb) {
    downloadBytes(name, Uint8List.fromList(bytes), mime: 'text/csv');
    return name;
  }
  final desktop = defaultTargetPlatform == TargetPlatform.windows ||
      defaultTargetPlatform == TargetPlatform.linux ||
      defaultTargetPlatform == TargetPlatform.macOS;
  if (desktop) {
    final loc = await getSaveLocation(
      suggestedName: name,
      acceptedTypeGroups: const [
        XTypeGroup(label: 'CSV', extensions: ['csv']),
      ],
    );
    if (loc == null) return null;
    await File(loc.path).writeAsBytes(bytes, flush: true);
    return loc.path;
  }
  final dir = await getApplicationDocumentsDirectory();
  final path = p.join(dir.path, name);
  await File(path).writeAsBytes(bytes, flush: true);
  return path;
}

/// «dreampos_stores_20261205_1432.csv» for the stem `stores`.
String platformExportName(String stem, DateTime now) {
  String two(int v) => v.toString().padLeft(2, '0');
  return 'dreampos_${stem}_${now.year}${two(now.month)}${two(now.day)}_${two(now.hour)}${two(now.minute)}.csv';
}

/// «Экспорт»: [rows] (header first) as CSV under [stem]; a phone also gets
/// the table on the clipboard (its documents folder is not visible to the
/// person). Says how many rows went where.
Future<void> exportPlatformCsv(BuildContext context, WidgetRef ref,
    {required String stem, required List<List<Object?>> rows}) async {
  final l = context.l10n;
  if (rows.length <= 1) {
    showError(context, l.platformExportEmpty);
    return;
  }
  final csv = csvTable(rows);
  final phone = !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);
  try {
    final path = await ref.read(platformFileSaverProvider)(platformExportName(stem, DateTime.now()), csvBytes(csv));
    if (path == null || !context.mounted) return;
    // Not awaited: the clipboard never blocks the message (and a test
    // without the platform channel).
    if (phone) unawaited(Clipboard.setData(ClipboardData(text: csv)));
    if (!context.mounted) return;
    final n = '${rows.length - 1}';
    showSuccess(context, phone ? l.platformExportCopied(n, path) : l.platformExportSaved(n, path));
  } catch (e) {
    if (context.mounted) showError(context, e);
  }
}

/// The «Экспорт» button of a page head.
class PlatformExportButton extends StatelessWidget {
  const PlatformExportButton({super.key, required this.onPressed});
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
        key: key ?? const ValueKey('platform-export'),
        onPressed: onPressed,
        icon: const DdIcon(DdIcons.download, size: DdSizesTokens.iconSm),
        label: Text(context.l10n.platformExport),
      );
}
