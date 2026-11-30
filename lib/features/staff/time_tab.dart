import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database.dart';
import '../../core/design/design.dart';
import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../../modules/m16_staff/domain/staff_logic.dart';
import 'staff_providers.dart';
import 'staff_widgets.dart';

/// Clock in / out button for the current session user (STF-11).
class ClockButton extends ConsumerStatefulWidget {
  const ClockButton({super.key, this.compact = false, this.short = false});

  /// Icon only (app bar).
  final bool compact;

  /// Labelled, but with a short label (page header on phones).
  final bool short;

  @override
  ConsumerState<ClockButton> createState() => _ClockButtonState();
}

class _ClockButtonState extends ConsumerState<ClockButton> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() action, String success) async {
    if (_busy) return;
    setState(() => _busy = true);
    await runGuarded(context, action, success: success);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.dd.colors;
    final open = ref.watch(myOpenWorkSessionProvider);
    final user = ref.watch(sessionProvider)?.user;
    if (user == null || open.isLoading && !open.hasValue) return const SizedBox.shrink();
    final s = open.value;
    final clock = ref.read(timeClockProvider);
    final compact = widget.compact;
    if (s == null) {
      if (compact) {
        // `dd-icon-btn` in the topbar: transparent border, radius-md.
        return IconButton(
          key: const ValueKey('clock_in'),
          tooltip: l.staffClockIn,
          onPressed: _busy
              ? null
              : () => _run(() => clock.clockIn(user.id), l.staffClockedIn(formatTime(DateTime.now()))),
          icon: const DdIcon(DdIcons.timer),
        );
      }
      return OutlinedButton.icon(
        key: const ValueKey('clock_in'),
        onPressed: _busy
            ? null
            : () => _run(() => clock.clockIn(user.id), l.staffClockedIn(formatTime(DateTime.now()))),
        icon: const DdIcon(DdIcons.logIn, size: DdSizesTokens.iconSm),
        label: Text(widget.short ? l.staffClockInShort : l.staffClockIn),
      );
    }
    final dur = DateTime.now().difference(s.startedAt);
    Future<void> clockOut() async {
      final ok = await confirm(
        context,
        title: l.staffClockOutTitle,
        message: l.staffClockOutMessage(formatTime(s.startedAt), formatDuration(dur, l)),
        ok: l.staffClockOut,
      );
      if (!ok || !mounted) return;
      await _run(() => clock.clockOut(user.id), l.staffClockedOut);
    }

    if (compact) {
      return IconButton(
        key: const ValueKey('clock_out'),
        tooltip: l.staffClockOutTip(formatTime(s.startedAt)),
        onPressed: _busy ? null : clockOut,
        icon: DdIcon(DdIcons.timer, color: c.successText),
      );
    }
    // Clocked in: secondary button with the green «at work» dot.
    return Tooltip(
      message: l.staffAtWorkSince(formatTime(s.startedAt)),
      child: OutlinedButton.icon(
        key: const ValueKey('clock_out'),
        onPressed: _busy ? null : clockOut,
        icon: Container(
          width: DdSpace.s8,
          height: DdSpace.s8,
          decoration: BoxDecoration(color: c.successText, shape: BoxShape.circle),
        ),
        label: Text(
          widget.short ? l.staffClockOutShortDur(formatDuration(dur, l)) : l.staffClockOutDur(formatDuration(dur, l)),
          style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
        ),
      ),
    );
  }
}

enum _Range { today, week, month, lastMonth }

Period _periodFor(_Range r, DateTime now) {
  final d = DateTime(now.year, now.month, now.day);
  return switch (r) {
    _Range.today => (from: d, to: DateTime(d.year, d.month, d.day + 1)),
    _Range.week => (from: DateTime(d.year, d.month, d.day - (d.weekday - 1)), to: DateTime(d.year, d.month, d.day + 1)),
    _Range.month => (from: DateTime(d.year, d.month), to: DateTime(d.year, d.month + 1)),
    _Range.lastMonth => (from: DateTime(d.year, d.month - 1), to: DateTime(d.year, d.month)),
  };
}

String _rangeLabel(_Range r, AppLocalizations l) => switch (r) {
  _Range.today => l.commonToday,
  _Range.week => l.staffThisWeek,
  _Range.month => l.staffThisMonth,
  _Range.lastMonth => l.staffLastMonth,
};

/// Timesheet, «Записи» view (STF-09): per-employee totals, then one card
/// with the filter bar and the list of work sessions.
class TimeTab extends ConsumerStatefulWidget {
  const TimeTab({super.key});

  @override
  ConsumerState<TimeTab> createState() => _TimeTabState();
}

class _TimeTabState extends ConsumerState<TimeTab> {
  _Range _range = _Range.week;
  String? _userId;
  late Period _period = _periodFor(_range, DateTime.now());

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    final users = ref.watch(staffUsersProvider).value ?? const <User>[];
    final byId = {for (final u in users) u.id: u};
    final sessions = ref.watch(workSessionsProvider(_period));
    final canManage = ref.watch(sessionProvider)?.can(Perm.manageStaff) ?? false;
    final now = DateTime.now();
    const tabular = [FontFeature.tabularFigures()];

    final chips = [
      for (final r in _Range.values)
        ChoiceChip(
          label: Text(_rangeLabel(r, l)),
          selected: _range == r,
          showCheckmark: false,
          onSelected: (_) => setState(() {
            _range = r;
            _period = _periodFor(r, DateTime.now());
          }),
        ),
    ];
    final userPicker = DropdownButtonFormField<String?>(
      isExpanded: true,
      isDense: true,
      initialValue: _userId,
      decoration: InputDecoration(
        isDense: true,
        prefixIcon: const DdIcon(DdIcons.user, size: DdSizesTokens.iconSm),
        prefixIconConstraints: const BoxConstraints(minWidth: DdSpace.s32, minHeight: DdSpace.s32),
        hintText: l.commonEmployee,
      ),
      items: [
        DropdownMenuItem(value: null, child: Text(l.staffAllEmployees)),
        for (final u in users)
          DropdownMenuItem(
            value: u.id,
            child: Text(u.name, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (v) => setState(() => _userId = v),
    );
    Widget addButton(bool compact) => FilledButton.icon(
      key: const ValueKey('add_session'),
      onPressed: () => showWorkSessionDialog(context, users: users, userId: _userId),
      icon: const DdIcon(DdIcons.plus, size: DdSizesTokens.iconSm),
      label: Text(compact ? l.staffEntryShort : l.staffAddEntry),
    );
    // Phone: one scrollable row of periods, then employee + add on one row.
    // Wider: filters left, action pinned right (`dd-filterbar`).
    final filters = LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth < 600) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final (i, chip) in chips.indexed) ...[if (i > 0) const SizedBox(width: DdSpace.s8), chip],
                  ],
                ),
              ),
              const SizedBox(height: DdSpace.s8),
              Row(
                children: [
                  Expanded(child: userPicker),
                  if (canManage) ...[const SizedBox(width: DdSpace.s8), addButton(true)],
                ],
              ),
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Wrap(
                spacing: DdSpace.s8,
                runSpacing: DdSpace.s8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ...chips,
                  ConstrainedBox(constraints: const BoxConstraints(maxWidth: 240), child: userPicker),
                ],
              ),
            ),
            if (canManage) ...[const SizedBox(width: DdSpace.s12), addButton(false)],
          ],
        );
      },
    );

    Widget card(List<Widget> body) => StaffPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StaffFilterBar(child: filters),
          ...body,
        ],
      ),
    );

    List<Widget> content(List<WorkSession> all) {
      final list = all.where((s) => _userId == null || s.userId == _userId).toList();
      final totals = <String, (Duration, int)>{};
      for (final s in list) {
        final cur = totals[s.userId] ?? (Duration.zero, 0);
        totals[s.userId] = (cur.$1 + overlap(s, _period.from, _period.to, now: now), cur.$2 + 1);
      }
      if (list.isEmpty) {
        return [
          card([
            Padding(
              padding: const EdgeInsets.symmetric(vertical: DdSpace.s24),
              child: DdEmptyState(kind: DdEmptyKind.empty, title: l.staffNoMarks, message: l.staffNoMarksHint),
            ),
          ]),
        ];
      }
      final sorted = totals.entries.toList()..sort((a, b) => b.value.$1.compareTo(a.value.$1));
      String count(int n) => l.commonMarksCount(n);
      final summary = LayoutBuilder(
        builder: (context, box) {
          if (box.maxWidth < 600) {
            // Phone: compact totals rows (`stf-mini-stats`) instead of tall cards.
            return StaffPanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, e) in sorted.indexed) ...[
                    if (i > 0) const StaffDivider(),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s8),
                      child: Row(
                        children: [
                          StaffAvatar(byId[e.key]?.name ?? '—', size: DdSizesTokens.avatarSm),
                          const SizedBox(width: DdSpace.s8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  byId[e.key]?.name ?? '—',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: dd.type.body.copyWith(color: c.textPrimary),
                                ),
                                Text(count(e.value.$2), style: dd.type.caption.copyWith(color: c.textTertiary)),
                              ],
                            ),
                          ),
                          const SizedBox(width: DdSpace.s12),
                          Text(formatDuration(e.value.$1), style: dd.type.numericStrong.copyWith(color: c.textPrimary)),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            );
          }
          final cols = (box.maxWidth / 240).floor().clamp(2, 4);
          final w = (box.maxWidth - DdSpace.s16 * (cols - 1)) / cols;
          return Wrap(
            spacing: DdSpace.s16,
            runSpacing: DdSpace.s16,
            children: [
              for (final e in sorted)
                SizedBox(
                  width: w,
                  child: DdStatCard(
                    label: byId[e.key]?.name ?? '—',
                    value: formatDuration(e.value.$1),
                    comparison: count(e.value.$2),
                  ),
                ),
            ],
          );
        },
      );
      return [
        summary,
        const SizedBox(height: DdSpace.s16),
        card([
          for (final (i, s) in list.indexed) ...[
            if (i > 0) const StaffDivider(),
            _SessionRow(
              name: byId[s.userId]?.name ?? '—',
              range:
                  '${formatDateTime(s.startedAt)} — ${s.endedAt == null ? l.staffAtWorkLower : _endText(s.startedAt, s.endedAt!)}',
              note: s.note,
              duration: formatDuration((s.endedAt ?? now).difference(s.startedAt)),
              open: s.endedAt == null,
              onTap: canManage ? () => showWorkSessionDialog(context, users: users, session: s) : null,
              tabular: tabular,
            ),
          ],
        ]),
      ];
    }

    return ListView(
      children: [
        ...switch (sessions) {
          AsyncData(:final value) => content(value),
          AsyncError(:final error) => [
            card([
              Padding(
                padding: const EdgeInsets.symmetric(vertical: DdSpace.s24),
                child: DdEmptyState(
                  kind: DdEmptyKind.error,
                  title: errorText(error),
                  actionLabel: l.commonRetry,
                  onAction: () => ref.invalidate(workSessionsProvider(_period)),
                ),
              ),
            ]),
          ],
          _ => [
            card([
              for (var i = 0; i < 4; i++)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s12),
                  child: Row(
                    children: [
                      DdSkeleton.circle(size: DdSizesTokens.avatarSm),
                      SizedBox(width: DdSpace.s12),
                      Expanded(child: DdSkeleton.text()),
                      SizedBox(width: DdSpace.s24),
                      DdSkeleton.text(width: 64),
                    ],
                  ),
                ),
            ]),
          ],
        },
      ],
    );
  }

  static String _endText(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day ? formatTime(b) : formatDateTime(b);
}

/// One work session (`dd-list-item`): avatar, name, «start — end», note;
/// duration on the right, green with «на работе» while open.
class _SessionRow extends StatelessWidget {
  const _SessionRow({
    required this.name,
    required this.range,
    required this.note,
    required this.duration,
    required this.open,
    required this.onTap,
    required this.tabular,
  });

  final String name;
  final String range;
  final String? note;
  final String duration;
  final bool open;
  final VoidCallback? onTap;
  final List<FontFeature> tabular;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final caption = dd.type.caption.copyWith(color: c.textTertiary);
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: DdSizesTokens.rowPos),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s8),
          child: Row(
            children: [
              StaffAvatar(name, size: DdSizesTokens.avatarSm),
              const SizedBox(width: DdSpace.s12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(name, style: dd.type.bodyStrong.copyWith(color: c.textPrimary)),
                    const SizedBox(height: DdSpace.s2),
                    Text(range, style: caption.copyWith(fontFeatures: tabular)),
                    if ((note ?? '').isNotEmpty) Text(note!, style: caption),
                  ],
                ),
              ),
              const SizedBox(width: DdSpace.s12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    duration,
                    style: dd.type.bodyStrong.copyWith(
                      color: open ? c.successText : c.textPrimary,
                      fontFeatures: tabular,
                    ),
                  ),
                  if (open) Text(context.l10n.staffAtWorkLower, style: caption.copyWith(color: c.successText)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Add ([session] == null) or edit a work session (manager), STF-10.
Future<void> showWorkSessionDialog(
  BuildContext context, {
  required List<User> users,
  WorkSession? session,
  String? userId,
}) {
  return showFormDialog<void>(
    context,
    title: session == null ? context.l10n.staffNewEntryTitle : context.l10n.staffEntryTitle,
    width: DdSizesTokens.dialogMd,
    child: _SessionForm(users: users, session: session, userId: userId),
  );
}

class _SessionForm extends ConsumerStatefulWidget {
  const _SessionForm({required this.users, this.session, this.userId});
  final List<User> users;
  final WorkSession? session;
  final String? userId;

  @override
  ConsumerState<_SessionForm> createState() => _SessionFormState();
}

class _SessionFormState extends ConsumerState<_SessionForm> {
  late String? _userId = widget.session?.userId ?? widget.userId;
  late final _defaults = defaultManualSession(DateTime.now());
  late DateTime _start = widget.session?.startedAt ?? _defaults.start;
  late DateTime? _end = widget.session == null ? _defaults.end : widget.session!.endedAt;
  late final _note = TextEditingController(text: widget.session?.note);
  bool _busy = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<DateTime?> _pick(DateTime initial) async {
    final d = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );
    if (d == null || !mounted) return null;
    final tm = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(initial));
    if (tm == null) return null;
    return DateTime(d.year, d.month, d.day, tm.hour, tm.minute);
  }

  Future<void> _save() async {
    if (_busy) return;
    if (_userId == null) {
      showError(context, context.l10n.staffSelectEmployee);
      return;
    }
    final actor = ref.read(sessionProvider)?.user;
    if (actor == null) return;
    setState(() => _busy = true);
    final ok = await runGuarded(
      context,
      () => ref
          .read(timeClockProvider)
          .save(
            id: widget.session?.id,
            userId: _userId!,
            start: _start,
            end: _end,
            note: _note.text,
            actorId: actor.id,
          ),
      success: context.l10n.staffEntrySaved,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) Navigator.pop(context);
  }

  Future<void> _delete() async {
    final actor = ref.read(sessionProvider)?.user;
    if (actor == null || widget.session == null) return;
    final l = context.l10n;
    final ok = await confirm(
      context,
      title: l.staffDeleteEntryTitle,
      message: l.staffDeleteEntryMessage,
      ok: l.commonDelete,
      destructive: true,
    );
    if (!ok || !mounted) return;
    final done = await runGuarded(
      context,
      () => ref.read(timeClockProvider).delete(widget.session!.id, actorId: actor.id),
      success: l.staffEntryDeleted,
    );
    if (done && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final dd = context.dd;
    final dur = _end?.difference(_start);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(DdSpace.s24, DdSpace.s8, DdSpace.s24, DdSpace.s16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DdField(
                  label: l.staffEmployeeRequired,
                  enabled: widget.session == null,
                  child: DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: _userId,
                    items: [
                      for (final u in widget.users)
                        DropdownMenuItem(
                          value: u.id,
                          child: Text(u.name, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: widget.session == null ? (v) => setState(() => _userId = v) : null,
                  ),
                ),
                const SizedBox(height: DdSpace.s16),
                LayoutBuilder(
                  builder: (context, box) {
                    final start = _DateTimeField(
                      label: l.staffClockInField,
                      value: formatDateTime(_start),
                      onTap: () async {
                        final v = await _pick(_start);
                        if (v != null) setState(() => _start = v);
                      },
                    );
                    final end = _DateTimeField(
                      label: l.staffClockOutField,
                      value: _end == null ? l.staffStillAtWorkLower : formatDateTime(_end!),
                      muted: _end == null,
                      onTap: () async {
                        final v = await _pick(_end ?? DateTime.now());
                        if (v != null) setState(() => _end = v);
                      },
                      onClear: _end == null ? null : () => setState(() => _end = null),
                      clearTooltip: l.staffStillAtWork,
                    );
                    if (box.maxWidth < 440) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          start,
                          const SizedBox(height: DdSpace.s16),
                          end,
                        ],
                      );
                    }
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: start),
                        const SizedBox(width: DdSpace.s16),
                        Expanded(child: end),
                      ],
                    );
                  },
                ),
                if (dur != null) ...[
                  const SizedBox(height: DdSpace.s8),
                  Text(
                    dur.isNegative ? l.staffEndBeforeStartShort : l.staffDurationLabel(formatDuration(dur, l)),
                    style: dd.type.bodySm.copyWith(
                      color: dur.isNegative ? dd.colors.dangerText : dd.colors.textSecondary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
                const SizedBox(height: DdSpace.s16),
                DdTextField(controller: _note, label: l.staffEntryNote, onSubmitted: (_) => _save()),
              ],
            ),
          ),
        ),
        // `dd-dialog__footer`: delete on the left, cancel + save on the right.
        DecoratedBox(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: dd.colors.borderSubtle)),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: DdSpace.s24, vertical: DdSpace.s16),
            child: LayoutBuilder(
              builder: (context, box) {
                // Phone dialogs (~280 px): delete shrinks to an icon and the
                // two actions share the row instead of overflowing it.
                final narrow = box.maxWidth < 400;
                final cancel = TextButton(
                  onPressed: _busy ? null : () => Navigator.pop(context),
                  child: Text(l.commonCancel, maxLines: 1, overflow: TextOverflow.ellipsis),
                );
                final save = FilledButton(
                  key: const ValueKey('session_save'),
                  onPressed: _busy ? null : _save,
                  child: Text(l.commonSave, maxLines: 1, overflow: TextOverflow.ellipsis),
                );
                return Row(
                  children: [
                    if (widget.session != null)
                      narrow
                          ? IconButton(
                              tooltip: l.commonDelete,
                              color: dd.colors.dangerText,
                              onPressed: _busy ? null : _delete,
                              icon: const DdIcon(DdIcons.trash, size: DdSizesTokens.iconSm),
                            )
                          : TextButton.icon(
                              style: TextButton.styleFrom(foregroundColor: dd.colors.dangerText),
                              onPressed: _busy ? null : _delete,
                              icon: const DdIcon(DdIcons.trash, size: DdSizesTokens.iconSm),
                              label: Text(l.commonDelete),
                            ),
                    if (narrow) ...[
                      if (widget.session != null) const SizedBox(width: DdSpace.s8),
                      Expanded(child: cancel),
                      const SizedBox(width: DdSpace.s8),
                      Expanded(child: save),
                    ] else ...[
                      const Spacer(),
                      cancel,
                      const SizedBox(width: DdSpace.s8),
                      save,
                    ],
                  ],
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

/// Read-only date-time box that opens the pickers (`dd-input-group` with a
/// calendar affix), with an optional clear button.
class _DateTimeField extends StatelessWidget {
  const _DateTimeField({
    required this.label,
    required this.value,
    required this.onTap,
    this.onClear,
    this.clearTooltip,
    this.muted = false,
  });

  final String label;
  final String value;
  final VoidCallback onTap;
  final VoidCallback? onClear;
  final String? clearTooltip;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final h = dd.sizes.controlDefault;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: dd.type.label.copyWith(color: c.textSecondary)),
        const SizedBox(height: DdSpace.s6),
        Material(
          color: c.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(dd.sizes.controlRadius)),
            side: BorderSide(color: c.borderStrong),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              height: h,
              child: Row(
                children: [
                  const SizedBox(width: DdSpace.s12),
                  DdIcon(DdIcons.calendar, size: DdSizesTokens.iconSm, color: c.textTertiary),
                  const SizedBox(width: DdSpace.s8),
                  Expanded(
                    child: Text(
                      value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: dd.type.body.copyWith(
                        color: muted ? c.textTertiary : c.textPrimary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  if (onClear != null)
                    IconButton(
                      tooltip: clearTooltip,
                      onPressed: onClear,
                      visualDensity: VisualDensity.compact,
                      iconSize: DdSizesTokens.iconSm,
                      icon: const DdIcon(DdIcons.x, size: DdSizesTokens.iconSm),
                    )
                  else ...[
                    DdIcon(DdIcons.chevronDown, size: DdSizesTokens.iconSm, color: c.textTertiary),
                    const SizedBox(width: DdSpace.s12),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
