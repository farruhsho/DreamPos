import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/design/design.dart';
import '../l10n/l10n.dart';
import 'shell_kbd.dart';

/// Command palette SCR-SYS-04 (Ctrl+K in the back office; the till keeps its
/// own menu POS-37). Canvas `dash/SYS-04-command-palette-*`: `dd-cmdk` 720
/// wide under the top bar, search row, grouped results, footer with keys.
///
/// v7 scope: the destinations the session may open and the actions that
/// already exist in the app (no entity search yet: products, customers and
/// receipts come with their entity routes). Fuzzy matching ignores case,
/// ё/е and the ru/en keyboard layout («yjdsq» finds «новый»).

/// Group of a [PaletteEntry].
enum PaletteGroup { sections, actions }

/// One `dd-cmdk__item`.
class PaletteEntry {
  const PaletteEntry({
    required this.id,
    required this.group,
    required this.icon,
    required this.label,
    required this.run,
    this.hotkey,
  });

  /// Stable id: the row gets `Key('cmd-palette-<id>')`, recents store it.
  final String id;
  final PaletteGroup group;
  final DdIconData icon;
  final String label;

  /// Shown right-aligned (`dd-cmdk__meta`), e.g. `F1`.
  final String? hotkey;

  /// Runs after the palette has closed.
  final VoidCallback run;
}

/// Recently chosen entry ids, newest first (device preference
/// `palette_recent`; entries the session may not use are skipped when
/// shown).
class PaletteRecentNotifier extends Notifier<List<String>> {
  static const prefsKey = 'palette_recent';
  static const max = 5;

  @override
  List<String> build() {
    _load();
    return const [];
  }

  Future<void> _load() async {
    try {
      final saved = (await SharedPreferences.getInstance()).getStringList(prefsKey);
      if (saved != null && ref.mounted && state.isEmpty) state = saved.take(max).toList();
    } catch (_) {/* no prefs (tests) */}
  }

  void add(String id) {
    state = [id, ...state.where((e) => e != id)].take(max).toList();
    final list = state;
    SharedPreferences.getInstance().then((p) => p.setStringList(prefsKey, list)).catchError((_) => false);
  }
}

final paletteRecentProvider = NotifierProvider<PaletteRecentNotifier, List<String>>(PaletteRecentNotifier.new);

/// Opens the palette over [context] with [entries] (already filtered by the
/// session's permissions) and runs the chosen one after it closes.
Future<void> showCommandPalette(BuildContext context, WidgetRef ref, {required List<PaletteEntry> entries}) async {
  final recent = ref.read(paletteRecentProvider.notifier);
  final run = await showDdModal<PaletteEntry>(
    context: context,
    barrierDismissible: true,
    builder: (_) => CommandPalette(entries: entries, recent: ref.read(paletteRecentProvider)),
  );
  if (run == null) return;
  recent.add(run.id);
  run.run();
}

// ---------------------------------------------------------------------------
// Matching
// ---------------------------------------------------------------------------

const _en = "qwertyuiop[]asdfghjkl;'zxcvbnm,.`";
const _ru = 'йцукенгшщзхъфывапролджэячсмитьбюё'; // l10n-ignore: keyboard layout table, not UI text

/// [s] lowercased, ё → е.
String _norm(String s) => s.toLowerCase().replaceAll('ё', 'е'); // l10n-ignore: matching rule, not UI text

/// [s] typed in the other layout (ru ↔ en, same physical keys).
String _swapLayout(String s) {
  final b = StringBuffer();
  for (final ch in s.split('')) {
    final i = _en.indexOf(ch);
    final j = _ru.indexOf(ch);
    b.write(i >= 0 ? _ru[i] : (j >= 0 ? _en[j] : ch));
  }
  return b.toString();
}

/// Match score of [query] in [text] (higher = better), null = no match:
/// prefix > word start > substring > letters in order (2+ letters).
int? paletteScore(String query, String text) {
  final q0 = _norm(query.trim());
  if (q0.isEmpty) return 0;
  final t = _norm(text);
  int? best;
  for (final q in {q0, _norm(_swapLayout(q0))}) {
    final s = _score(q, t);
    if (s != null && (best == null || s > best)) best = s;
  }
  return best;
}

int? _score(String q, String t) {
  if (t.startsWith(q)) return 1000 - t.length;
  final words = t.split(RegExp(r'[\s/·,.«»()-]+'));
  if (words.any((w) => w.startsWith(q))) return 800 - t.length;
  final at = t.indexOf(q);
  if (at >= 0) return 600 - at;
  if (q.length < 2) return null;
  var ti = 0;
  var gaps = 0;
  for (final ch in q.split('')) {
    final found = t.indexOf(ch, ti);
    if (found < 0) return null;
    gaps += found - ti;
    ti = found + 1;
  }
  return math.max(1, 300 - gaps);
}

// ---------------------------------------------------------------------------
// Widget
// ---------------------------------------------------------------------------

class _Section {
  _Section(this.title, this.entries);
  final String title;
  final List<PaletteEntry> entries;
}

/// The `dd-cmdk` dialog. Pops with the chosen [PaletteEntry].
class CommandPalette extends StatefulWidget {
  const CommandPalette({super.key, required this.entries, this.recent = const []});
  final List<PaletteEntry> entries;
  final List<String> recent;

  @override
  State<CommandPalette> createState() => _CommandPaletteState();
}

class _CommandPaletteState extends State<CommandPalette> {
  final _search = TextEditingController();
  final _keys = <String, GlobalKey>{};
  String _query = '';
  int _active = 0;
  bool _done = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<_Section> _sections(AppLocalizations l) {
    var q = _query.trim();
    final actionsOnly = q.startsWith('>');
    if (actionsOnly) q = q.substring(1).trim();
    final all = [
      for (final e in widget.entries)
        if (!actionsOnly || e.group == PaletteGroup.actions) e,
    ];
    String title(PaletteGroup g) => switch (g) {
          PaletteGroup.sections => l.appPaletteSections,
          PaletteGroup.actions => l.appPaletteActions,
        };
    if (q.isEmpty) {
      final byId = {for (final e in all) e.id: e};
      final recent = [
        if (!actionsOnly)
          for (final id in widget.recent)
            if (byId[id] != null) byId[id]!,
      ];
      return [
        if (recent.isNotEmpty) _Section(l.appPaletteRecent, recent),
        for (final g in PaletteGroup.values)
          if (all.any((e) => e.group == g)) _Section(title(g), [for (final e in all) if (e.group == g) e]),
      ];
    }
    final out = <_Section>[];
    for (final g in PaletteGroup.values) {
      final hits = <(PaletteEntry, int)>[];
      for (final e in all) {
        if (e.group != g) continue;
        final s = paletteScore(q, e.label);
        if (s != null) hits.add((e, s));
      }
      if (hits.isEmpty) continue;
      hits.sort((a, b) => b.$2.compareTo(a.$2));
      out.add(_Section(title(g), [for (final h in hits) h.$1]));
    }
    // The best match leads: the group with the higher top score goes first.
    if (out.length == 2) {
      final a = paletteScore(q, out[0].entries.first.label)!;
      final b = paletteScore(q, out[1].entries.first.label)!;
      if (b > a) out.insert(0, out.removeAt(1));
    }
    return out;
  }

  List<PaletteEntry> _flat(List<_Section> s) => [for (final x in s) ...x.entries];

  void _choose(PaletteEntry e) {
    if (_done) return;
    _done = true;
    Navigator.of(context).pop(e);
  }

  void _move(int delta, int count) {
    if (count == 0) return;
    setState(() => _active = (_active + delta) % count);
    _reveal(down: delta > 0);
  }

  /// Tab: first entry of the next (or, with [back], previous) group.
  void _jumpGroup(List<_Section> sections, {required bool back}) {
    if (sections.isEmpty) return;
    var start = 0;
    var current = 0;
    for (var i = 0; i < sections.length; i++) {
      final n = sections[i].entries.length;
      if (_active >= start && _active < start + n) current = i;
      start += n;
    }
    final next = (current + (back ? -1 : 1)) % sections.length;
    var index = 0;
    for (var i = 0; i < next; i++) {
      index += sections[i].entries.length;
    }
    setState(() => _active = index);
    _reveal(down: !back);
  }

  /// Scrolls the active row into view after the frame.
  void _reveal({required bool down}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = mounted ? _keys['$_active']?.currentContext : null;
      if (ctx == null) return;
      Scrollable.ensureVisible(
        ctx,
        alignmentPolicy:
            down ? ScrollPositionAlignmentPolicy.keepVisibleAtEnd : ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      );
    });
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e, List<_Section> sections) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final flat = _flat(sections);
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.arrowDown) {
      _move(1, flat.length);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowUp) {
      _move(-1, flat.length);
      return KeyEventResult.handled;
    }
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    if (k == LogicalKeyboardKey.tab) {
      _jumpGroup(sections, back: HardwareKeyboard.instance.isShiftPressed);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter) {
      if (flat.isNotEmpty) _choose(flat[_active.clamp(0, flat.length - 1)]);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    final size = MediaQuery.sizeOf(context);
    final sections = _sections(l);
    final flat = _flat(sections);
    if (_active >= flat.length) _active = flat.isEmpty ? 0 : flat.length - 1;
    final top = size.height < 600 ? DdSpace.s16 : DdSizesTokens.topbarHeight + DdSpace.s48;
    final listMax = math.min(DdSpace.s64 * 7, size.height - top - DdSizesTokens.topbarHeight * 2 - DdSpace.s32);

    final rows = <Widget>[];
    var index = 0;
    for (final s in sections) {
      rows.add(_GroupLabel(s.title));
      for (final e in s.entries) {
        final i = index++;
        final key = _keys.putIfAbsent('$i', GlobalKey.new);
        rows.add(
          KeyedSubtree(
            key: key,
            child: _Item(
              entry: e,
              active: i == _active,
              onHover: () => setState(() => _active = i),
              onTap: () => _choose(e),
            ),
          ),
        );
      }
    }

    final search = Container(
      height: DdSizesTokens.topbarHeight,
      padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.borderSubtle))),
      child: Row(
        children: [
          DdIcon(DdIcons.search, size: DdSizesTokens.iconMd, color: c.textTertiary),
          const SizedBox(width: DdSpace.s12),
          Expanded(
            child: Focus(
              onKeyEvent: (node, e) => _onKey(node, e, sections),
              child: TextField(
                key: const Key('cmd-palette-search'),
                controller: _search,
                autofocus: true,
                textInputAction: TextInputAction.go,
                style: dd.type.posBody.copyWith(color: c.textPrimary),
                cursorColor: c.primary,
                decoration: InputDecoration(
                  isCollapsed: true,
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  hintText: l.appPaletteHint,
                  hintStyle: dd.type.posBody.copyWith(color: c.textTertiary),
                ),
                onChanged: (v) => setState(() {
                  _query = v;
                  _active = 0;
                }),
                onSubmitted: (_) {
                  if (flat.isNotEmpty) _choose(flat[_active.clamp(0, flat.length - 1)]);
                },
              ),
            ),
          ),
          const SizedBox(width: DdSpace.s12),
          const ShellKbd('Esc'),
        ],
      ),
    );

    final Widget list = flat.isEmpty
        ? _Empty(query: _query.trim().startsWith('>') ? _query.trim().substring(1).trim() : _query.trim())
        // A column, not a lazy list: at most a few dozen rows, and every row
        // must exist for ensureVisible and the keyboard.
        : SingleChildScrollView(
            key: const Key('cmd-palette-list'),
            padding: const EdgeInsets.all(DdSpace.s8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows),
          );

    final footer = Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s8),
      decoration: BoxDecoration(
        color: c.surface2,
        border: Border(top: BorderSide(color: c.borderSubtle)),
      ),
      child: Wrap(
        spacing: DdSpace.s16,
        runSpacing: DdSpace.s6,
        children: [
          _FooterHint(keys: const ['↑', '↓'], label: l.appPaletteKeySelect),
          _FooterHint(keys: const ['Enter'], label: l.appPaletteKeyOpen),
          _FooterHint(keys: const ['Tab'], label: l.appPaletteKeyNextGroup),
          _FooterHint(keys: const ['>'], label: l.appPaletteKeyActions),
        ],
      ),
    );

    return Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: EdgeInsets.fromLTRB(DdSpace.s16, top, DdSpace.s16, DdSpace.s16),
        child: Semantics(
          scopesRoute: true,
          namesRoute: true,
          explicitChildNodes: true,
          label: l.appPaletteTitle,
          child: Container(
            key: const Key('cmd-palette'),
            constraints: const BoxConstraints(maxWidth: DdSizesTokens.dialogLg),
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: c.surfaceOverlay,
              borderRadius: DdRadius.borderXl,
              border: Border.all(color: c.borderDefault),
              boxShadow: ddOverlayShadows(dd.shadows.overlay),
            ),
            child: Material(
              type: MaterialType.transparency,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  search,
                  ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: math.max(DdSpace.s64 * 2, listMax)),
                    child: list,
                  ),
                  footer,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// `dd-cmdk__group`: 12/16 600 tertiary caption.
class _GroupLabel extends StatelessWidget {
  const _GroupLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(DdSpace.s8, DdSpace.s8, DdSpace.s8, DdSpace.s4),
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: context.dd.type.caption.copyWith(color: context.dd.colors.textTertiary, fontWeight: FontWeight.w600),
        ),
      );
}

/// `dd-cmdk__item`: 40 px row, radius md, icon 16 secondary, label 14/20,
/// meta right; the active row (keyboard or hover) is surface-3.
class _Item extends StatelessWidget {
  const _Item({required this.entry, required this.active, required this.onHover, required this.onTap});
  final PaletteEntry entry;
  final bool active;
  final VoidCallback onHover;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    return Semantics(
      button: true,
      selected: active,
      child: MouseRegion(
        onEnter: (_) => onHover(),
        child: Material(
          key: Key('cmd-palette-${entry.id}'),
          color: active ? c.surface3 : Colors.transparent,
          borderRadius: DdRadius.borderMd,
          child: InkWell(
            borderRadius: DdRadius.borderMd,
            hoverColor: Colors.transparent,
            focusColor: Colors.transparent,
            canRequestFocus: false,
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: DdSizesTokens.rowHeader),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: DdSpace.s12),
                child: Row(
                  children: [
                    DdIcon(entry.icon, size: DdSizesTokens.iconSm, color: c.textSecondary),
                    const SizedBox(width: DdSpace.s12),
                    Expanded(
                      child: Text(
                        entry.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: dd.type.body.copyWith(color: c.textPrimary),
                      ),
                    ),
                    if (entry.hotkey != null) ...[
                      const SizedBox(width: DdSpace.s12),
                      Text(
                        entry.hotkey!,
                        style: dd.type.caption.copyWith(
                          color: c.textTertiary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// `dd-empty` inside the list: «Ничего не найдено по «…»».
class _Empty extends StatelessWidget {
  const _Empty({required this.query});
  final String query;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    return Padding(
      key: const Key('cmd-palette-empty'),
      padding: const EdgeInsets.fromLTRB(DdSpace.s24, DdSpace.s24, DdSpace.s24, DdSpace.s16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: DdSizesTokens.avatarLg,
            height: DdSizesTokens.avatarLg,
            decoration: BoxDecoration(color: c.surface3, shape: BoxShape.circle),
            alignment: Alignment.center,
            child: DdIcon(DdIcons.search, size: DdSizesTokens.iconMd, color: c.textTertiary),
          ),
          const SizedBox(height: DdSpace.s12),
          Text(
            l.appPaletteNothing(query),
            textAlign: TextAlign.center,
            style: dd.type.heading3.copyWith(color: c.textPrimary),
          ),
          const SizedBox(height: DdSpace.s4),
          Text(
            l.appPaletteNothingHint,
            textAlign: TextAlign.center,
            style: dd.type.bodySm.copyWith(color: c.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _FooterHint extends StatelessWidget {
  const _FooterHint({required this.keys, required this.label});
  final List<String> keys;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ShellKeys(keys),
          const SizedBox(width: DdSpace.s6),
          Text(label, style: context.dd.type.caption.copyWith(color: context.dd.colors.textTertiary)),
        ],
      );
}
