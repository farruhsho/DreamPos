import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/design/design.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../../modules/m01_tenancy/domain/settings_logic.dart';

/// Saves settings with audit as the current user.
Future<int> applySettings(WidgetRef ref, Map<String, String> values) =>
    saveSettings(ref.read(databaseProvider), values, userId: ref.read(sessionProvider)?.user.id);

String? currentUserId(WidgetRef ref) => ref.read(sessionProvider)?.user.id;

/// Shares "has unsaved changes" between a section form and the screen, so
/// switching sections / leaving the page can ask before discarding edits.
class SettingsDirtyScope extends InheritedWidget {
  const SettingsDirtyScope({super.key, required this.dirty, required super.child});
  final ValueNotifier<bool> dirty;

  static ValueNotifier<bool>? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<SettingsDirtyScope>()?.dirty;

  @override
  bool updateShouldNotify(SettingsDirtyScope oldWidget) => dirty != oldWidget.dirty;
}

Future<bool> confirmDiscard(BuildContext context) => confirm(
  context,
  title: context.l10n.settingsDiscardTitle,
  message: context.l10n.settingsDiscardMessage,
  ok: context.l10n.settingsDiscardOk,
  destructive: true,
);

/// Scrollable section body (`set-page` / `set-body`): page header with the
/// section title and description on wide screens, a description line on
/// narrow ones (the pushed page shows the title), groups 24 apart and an
/// optional sticky save bar.
class SectionView extends StatelessWidget {
  const SectionView({
    super.key,
    required this.title,
    required this.children,
    this.description,
    this.bottom,
    this.actions = const [],
  });

  final String title;
  final String? description;
  final List<Widget> children;
  final Widget? bottom;

  /// Header actions (under the description on narrow pages).
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final wide = context.isWide;
    final gutter = ddPageGutter(context);
    final gap = wide ? DdSpace.s24 : DdSpace.s16;
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: wide
                ? const EdgeInsets.fromLTRB(DdSpace.s32, DdSpace.s32, DdSpace.s32, DdSpace.s40)
                : EdgeInsets.fromLTRB(gutter, DdSpace.s16, gutter, DdSpace.s32),
            children: [
              Align(
                alignment: AlignmentDirectional.topStart,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1080),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (wide)
                        DdPageHeader(title: title, subtitle: description, actions: actions)
                      else ...[
                        if (description != null)
                          Text(description!, style: dd.type.bodySm.copyWith(color: dd.colors.textSecondary)),
                        if (actions.isNotEmpty) ...[
                          if (description != null) const SizedBox(height: DdSpace.s12),
                          Wrap(spacing: DdSpace.s8, runSpacing: DdSpace.s8, children: actions),
                        ],
                      ],
                      if (wide || description != null || actions.isNotEmpty) SizedBox(height: gap),
                      for (final (i, c) in children.indexed) ...[if (i > 0) SizedBox(height: gap), c],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        ?bottom,
      ],
    );
  }
}

/// Settings group (`set-sec`): title and description on the left and the
/// card on the right when there is room (>= 840), stacked above the card
/// otherwise or when [stacked].
class SettingsGroup extends StatelessWidget {
  const SettingsGroup({
    super.key,
    required this.child,
    this.title,
    this.description,
    this.titleTrailing,
    this.trailing,
    this.stacked = false,
  });

  final String? title;
  final String? description;

  /// Small widget right after the title (a lock icon, a status pill).
  final Widget? titleTrailing;

  /// Action in the head (end of the head row when stacked, under the
  /// description in the side layout).
  final Widget? trailing;
  final Widget child;
  final bool stacked;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    if (title == null && description == null && trailing == null) return child;
    Widget head(bool side) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (title != null)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Semantics(
                  header: true,
                  child: Text(title!, style: dd.type.heading3.copyWith(color: dd.colors.textPrimary)),
                ),
              ),
              if (titleTrailing != null) ...[const SizedBox(width: DdSpace.s8), titleTrailing!],
            ],
          ),
        if (description != null) ...[
          if (title != null) const SizedBox(height: DdSpace.s4),
          Text(description!, style: dd.type.bodySm.copyWith(color: dd.colors.textTertiary)),
        ],
        if (side && trailing != null) ...[const SizedBox(height: DdSpace.s12), trailing!],
      ],
    );
    return LayoutBuilder(
      builder: (context, c) {
        if (!stacked && c.maxWidth >= 840) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 10,
                child: Padding(
                  padding: const EdgeInsets.only(top: DdSpace.s12),
                  child: head(true),
                ),
              ),
              const SizedBox(width: DdSpace.s24),
              Expanded(flex: 24, child: child),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(child: head(false)),
                if (trailing != null) ...[const SizedBox(width: DdSpace.s12), trailing!],
              ],
            ),
            const SizedBox(height: DdSpace.s8),
            child,
          ],
        );
      },
    );
  }
}

/// Plain Dream UI card surface (`dd-card`, clipped, no shadow) for
/// [SettingRow] lists and custom bodies.
class SettingsCard extends StatelessWidget {
  const SettingsCard({super.key, required this.child, this.padding = EdgeInsets.zero});
  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: DdRadius.borderLg,
        border: Border.all(color: c.borderDefault),
      ),
      child: ClipRRect(
        borderRadius: DdRadius.borderLg,
        child: Material(
          type: MaterialType.transparency,
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

/// One settings row (`set-row`): title and help on the left, the control on
/// the right; the control drops under the text on narrow cards or when [top].
class SettingRow extends StatelessWidget {
  const SettingRow({
    super.key,
    required this.title,
    this.help,
    this.control,
    this.leading,
    this.onTap,
    this.top = false,
    this.helpWidget,
  });

  final String title;
  final String? help;

  /// Replaces [help] (e.g. selectable text).
  final Widget? helpWidget;
  final Widget? control;
  final Widget? leading;
  final VoidCallback? onTap;

  /// `set-row--top`: the control always goes under the text.
  final bool top;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(title, style: dd.type.bodyStrong.copyWith(color: dd.colors.textPrimary)),
        if (helpWidget != null || help != null) ...[
          const SizedBox(height: DdSpace.s2),
          helpWidget ?? Text(help!, style: dd.type.bodySm.copyWith(color: dd.colors.textTertiary)),
        ],
      ],
    );
    Widget row = LayoutBuilder(
      builder: (context, c) {
        final under = top || c.maxWidth < 520;
        final lead = leading == null ? null : [leading!, const SizedBox(width: DdSpace.s12)];
        if (control == null || !under) {
          return Row(
            children: [
              ...?lead,
              Expanded(child: text),
              if (control != null) ...[const SizedBox(width: DdSpace.s24), Flexible(child: control!)],
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                ...?lead,
                Expanded(child: text),
              ],
            ),
            const SizedBox(height: DdSpace.s12),
            Align(alignment: AlignmentDirectional.centerStart, child: control),
          ],
        );
      },
    );
    row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: DdSizesTokens.rowPos),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: DdSpace.s20, vertical: DdSpace.s12),
        child: Align(alignment: AlignmentDirectional.centerStart, child: row),
      ),
    );
    return onTap == null ? row : InkWell(onTap: onTap, child: row);
  }
}

/// Square icon tile (`set-ico`): [size] 32 (sm), 40 or 56, tinted by [tone].
class SettingsIcon extends StatelessWidget {
  const SettingsIcon(this.icon, {super.key, this.tone = DdTone.neutral, this.size = DdSizesTokens.controlSm});
  final DdIconData icon;
  final DdTone tone;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    final neutral = tone == DdTone.neutral;
    final tc = tone.colors(c);
    final small = size <= DdSizesTokens.controlSm;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: neutral ? c.surface2 : tc.subtle,
        borderRadius: small ? DdRadius.borderSm : DdRadius.borderMd,
        border: Border.all(color: neutral ? c.borderSubtle : tc.border),
      ),
      child: DdIcon(
        icon,
        size: small
            ? DdSizesTokens.iconSm
            : (size >= DdSizesTokens.rowPos ? DdSizesTokens.iconLg : DdSizesTokens.iconMd),
        color: neutral ? c.textSecondary : tc.text,
      ),
    );
  }
}

/// Monospace path / diagnostics box (`set-codebox`).
class SettingsCodeBox extends StatelessWidget {
  const SettingsCodeBox(
    this.text, {
    super.key,
    this.padding = const EdgeInsets.symmetric(horizontal: DdSpace.s8, vertical: DdSpace.s6),
  });
  final String text;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: dd.colors.surface2,
        borderRadius: DdRadius.borderSm,
        border: Border.all(color: dd.colors.borderSubtle),
      ),
      child: SelectableText(text, style: dd.type.monoSm.copyWith(color: dd.colors.textSecondary)),
    );
  }
}

/// Numbered list (scanner tips, demo steps) with 20 px number discs.
class SettingsSteps extends StatelessWidget {
  const SettingsSteps(this.steps, {super.key});
  final List<String> steps;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, s) in steps.indexed)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : DdSpace.s8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: DdSpace.s20,
                  height: DdSpace.s20,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: dd.colors.surface3, shape: BoxShape.circle),
                  child: Text(
                    '${i + 1}',
                    style: dd.type.caption.copyWith(
                      color: dd.colors.textSecondary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                const SizedBox(width: DdSpace.s8),
                Expanded(
                  child: Text(s, style: dd.type.bodySm.copyWith(color: dd.colors.textPrimary)),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Sticky bar shown when a form has unsaved edits (`set-savebar`).
class SaveBar extends StatelessWidget {
  const SaveBar({super.key, required this.visible, required this.saving, required this.onSave, required this.onReset});
  final bool visible;
  final bool saving;
  final VoidCallback onSave;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    if (!visible) return const SizedBox.shrink();
    final dd = context.dd;
    final compact = context.isCompact;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: dd.colors.surface,
        border: Border(top: BorderSide(color: dd.colors.borderDefault)),
        boxShadow: dd.shadows.md,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: compact ? DdSpace.s16 : DdSpace.s32, vertical: DdSpace.s12),
            // On phones the buttons take the whole bar (no hint) so nothing
            // overflows at 360px.
            child: Row(
              children: [
                if (!compact) ...[
                  Container(
                    width: DdSpace.s8,
                    height: DdSpace.s8,
                    decoration: BoxDecoration(color: dd.colors.warningText, shape: BoxShape.circle),
                  ),
                  const SizedBox(width: DdSpace.s8),
                ],
                Expanded(
                  child: compact
                      ? const SizedBox.shrink()
                      : Text(
                          context.l10n.settingsUnsavedBar,
                          overflow: TextOverflow.ellipsis,
                          style: dd.type.bodyStrong.copyWith(color: dd.colors.textPrimary),
                        ),
                ),
                DdButton(
                  label: context.l10n.settingsCancelVerb,
                  variant: DdButtonVariant.ghost,
                  onPressed: saving ? null : onReset,
                ),
                const SizedBox(width: DdSpace.s8),
                DdButton(label: context.l10n.commonSave, loading: saving, onPressed: onSave),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Text-field based settings form: tracks a baseline, dirty state, saves only
/// changed keys (so two admins editing different fields don't overwrite each
/// other) and reloads from DB when the settings change elsewhere.
mixin SettingsFormMixin<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  final formKey = GlobalKey<FormState>();
  final Map<String, TextEditingController> _ctls = {};
  Map<String, String> _baseline = {};
  bool saving = false;
  bool _loading = false;
  ValueNotifier<bool>? _dirtyScope;

  // The form's own focus scope (see buildForm). Tab past its last or first
  // field goes on to the parent scope (the section list, the shell) instead
  // of wrapping around inside the form.
  final _formScope = FocusScopeNode(
      debugLabel: 'settings form', traversalEdgeBehavior: TraversalEdgeBehavior.parentScope);

  List<String> get formKeys;

  /// Display value when the key is missing in the DB.
  String defaultFor(String key) => '';
  String toDisplay(String key, String stored) => stored;
  String toStored(String key, String display) => display.trim();

  TextEditingController ctl(String key) => _ctls.putIfAbsent(key, () => TextEditingController()..addListener(_changed));

  String _display(String key) {
    final v = _baseline[key];
    return v == null ? defaultFor(key) : toDisplay(key, v);
  }

  bool get dirty => formKeys.any((k) => ctl(k).text != _display(k));

  void _changed() {
    if (_loading || !mounted) return;
    _dirtyScope?.value = dirty;
    setState(() {});
  }

  void loadFrom(Map<String, String> s) {
    _loading = true;
    _baseline = {
      for (final k in formKeys)
        if (s.containsKey(k)) k: s[k]!,
    };
    for (final k in formKeys) {
      final d = _display(k);
      if (ctl(k).text != d) ctl(k).text = d;
    }
    _loading = false;
    _dirtyScope?.value = false;
  }

  @override
  void initState() {
    super.initState();
    loadFrom(ref.read(settingsProvider).value ?? const {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dirtyScope = SettingsDirtyScope.maybeOf(context);
  }

  @override
  void dispose() {
    _dirtyScope?.value = false;
    for (final c in _ctls.values) {
      c.dispose();
    }
    _formScope.dispose();
    super.dispose();
  }

  /// Call from build(): reloads untouched forms when settings change elsewhere.
  void listenSettings() {
    ref.listen(settingsProvider, (_, next) {
      final s = next.value;
      if (s == null || dirty || saving) return;
      if (mounted) setState(() => loadFrom(s));
    });
  }

  /// Extra validation beyond field validators. Return an error to abort.
  String? validateForm() => null;

  Future<void> save() async {
    if (saving || !dirty) return;
    if (!(formKey.currentState?.validate() ?? false)) return;
    final err = validateForm();
    if (err != null) {
      showError(context, err);
      return;
    }
    final changes = <String, String>{
      for (final k in formKeys)
        if (ctl(k).text != _display(k)) k: toStored(k, ctl(k).text),
    };
    setState(() => saving = true);
    final ok = await runGuarded(context, () async {
      await applySettings(ref, changes);
    }, success: context.l10n.settingsSaved);
    if (!mounted) return;
    setState(() {
      saving = false;
      if (ok) {
        final merged = {..._baseline, ...changes};
        loadFrom(merged);
      }
    });
  }

  void reset() => setState(() => loadFrom(_baseline));

  /// Wraps the form with Ctrl+S and a sticky save bar.
  Widget buildForm({
    required String title,
    String? description,
    required List<Widget> children,
    List<Widget> actions = const [],
  }) {
    listenSettings();
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): save,
        const SingleActivator(LogicalKeyboardKey.keyS, meta: true): save,
      },
      // A focus scope, not a plain Focus: a click outside a text field moves
      // the focus to this scope (under the shortcuts), so Ctrl+S still saves.
      child: FocusScope(
        node: _formScope,
        child: Form(
          key: formKey,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          child: SectionView(
            title: title,
            description: description,
            actions: actions,
            bottom: SaveBar(visible: dirty, saving: saving, onSave: save, onReset: reset),
            children: children,
          ),
        ),
      ),
    );
  }
}

/// A switch bound to a setting, applied (and audited) immediately. Drawn as
/// a `set-row` with the switch on the right; [icon] is kept for callers but
/// no longer shown (the artboard rows have none).
class SettingSwitch extends ConsumerWidget {
  const SettingSwitch({
    super.key,
    required this.settingKey,
    required this.title,
    this.subtitle,
    this.defaultOn = false,
    this.confirmChange,
    this.enabled = true,
    this.icon,
  });

  final String settingKey;
  final String title;
  final String? subtitle;
  final bool defaultOn;
  final IconData? icon;
  final bool enabled;

  /// Return false to cancel the change (e.g. after a warning dialog).
  final Future<bool> Function(BuildContext context, bool newValue)? confirmChange;

  static bool isOn(String? v, {bool defaultOn = false}) => v == null ? defaultOn : v != '0' && v.isNotEmpty;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = isOn(ref.watch(settingProvider(settingKey)), defaultOn: defaultOn);
    return SettingsSwitchTile(
      title: title,
      subtitle: subtitle,
      value: on,
      onChanged: !enabled
          ? null
          : (v) async {
              if (confirmChange != null && !await confirmChange!(context, v)) return;
              if (!context.mounted) return;
              await runGuarded(
                context,
                () => applySettings(ref, {settingKey: v ? '1' : '0'}),
                success: v ? context.l10n.settingsSwitchOn(title) : context.l10n.settingsSwitchOff(title),
              );
            },
    );
  }
}

/// Switch row styled as a `set-row` (title 14/20 w500, help 13/18
/// tertiary, 20 px side padding).
class SettingsSwitchTile extends StatelessWidget {
  const SettingsSwitchTile({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.padding = const EdgeInsets.symmetric(horizontal: DdSpace.s20),
  });

  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    // A ListTile with a [DdSwitch] (36 x 20 `dd-switch`) instead of a
    // SwitchListTile, whose M3 switch cannot be resized.
    final change = onChanged;
    return MergeSemantics(
      child: ListTile(
        contentPadding: padding,
        enabled: change != null,
        onTap: change == null ? null : () => change(!value),
        title: Text(title, style: dd.type.bodyStrong.copyWith(color: dd.colors.textPrimary)),
        subtitle: subtitle == null
            ? null
            : Padding(
                padding: const EdgeInsets.only(top: DdSpace.s2),
                child: Text(subtitle!, style: dd.type.bodySm.copyWith(color: dd.colors.textTertiary)),
              ),
        trailing: DdSwitch(value: value, onChanged: change),
      ),
    );
  }
}

/// Card with a list of rows (`set-rows`): no inner padding, rows divided by
/// `border-subtle`. [title] draws a card head; prefer a [SettingsGroup] title.
class TileCard extends StatelessWidget {
  const TileCard({super.key, required this.children, this.title});
  final String? title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    return SettingsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(DdSpace.s20, DdSpace.s16, DdSpace.s20, DdSpace.s12),
              child: Text(title!, style: dd.type.heading3.copyWith(color: dd.colors.textPrimary)),
            ),
          for (final (i, c) in children.indexed) ...[
            if (i > 0 || title != null) Divider(height: 1, thickness: 1, color: dd.colors.borderSubtle),
            c,
          ],
        ],
      ),
    );
  }
}

/// Left-aligned box that keeps short inputs (percent, days, a picker) from
/// stretching across the whole card on desktop.
class NarrowField extends StatelessWidget {
  const NarrowField({super.key, required this.child, this.maxWidth = 360});
  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: child,
    ),
  );
}

/// Information / warning banner drawn as `dd-banner`. The legacy [color] is
/// mapped to a tone; [tone] wins when given.
class InfoBanner extends StatelessWidget {
  const InfoBanner({
    super.key,
    required this.text,
    this.icon,
    this.lucide,
    this.color,
    this.action,
    this.tone,
    this.title,
  });
  final String text;

  /// Material icon (legacy callers); [lucide] wins, the default is `info`.
  final IconData? icon;
  final DdIconData? lucide;
  final Color? color;
  final Widget? action;
  final DdTone? tone;
  final String? title;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    var tn = tone ?? (color == null ? DdTone.info : toneForColor(color));
    if (tn == DdTone.neutral || tn == DdTone.primary) tn = DdTone.info;
    final tc = tn.colors(dd.colors);
    return Semantics(
      container: true,
      liveRegion: tn == DdTone.danger || tn == DdTone.warning,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s12),
        decoration: BoxDecoration(
          color: tc.subtle,
          borderRadius: DdRadius.borderLg,
          border: Border.all(color: tc.border),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: DdSpace.s2),
              child: icon != null && lucide == null
                  ? Icon(icon, color: tc.text, size: DdSizesTokens.iconSm)
                  : DdIcon(lucide ?? DdIcons.info, color: tc.text, size: DdSizesTokens.iconSm),
            ),
            const SizedBox(width: DdSpace.s12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (title != null) ...[
                    Text(title!, style: dd.type.bodyStrong.copyWith(color: dd.colors.textPrimary)),
                    const SizedBox(height: DdSpace.s2),
                  ],
                  Text(text, style: dd.type.body.copyWith(color: dd.colors.textPrimary)),
                ],
              ),
            ),
            if (action != null) ...[const SizedBox(width: DdSpace.s8), action!],
          ],
        ),
      ),
    );
  }
}

/// Copies text and confirms with a toast.
Future<void> copyToClipboard(BuildContext context, String text, {String? message}) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (context.mounted) showSuccess(context, message ?? context.l10n.settingsCopied);
}

/// Popup menu row: 16 px icon and label; danger text for destructive items.
class SettingsMenuRow extends StatelessWidget {
  const SettingsMenuRow(this.icon, this.label, {super.key, this.danger = false});
  final DdIconData icon;
  final String label;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        DdIcon(icon, size: DdSizesTokens.iconSm, color: danger ? c.dangerText : c.textSecondary),
        const SizedBox(width: DdSpace.s8),
        Flexible(
          child: Text(label, style: dd.type.body.copyWith(color: danger ? c.dangerText : c.textPrimary)),
        ),
      ],
    );
  }
}
