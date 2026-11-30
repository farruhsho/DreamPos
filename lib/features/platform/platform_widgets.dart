// Shared pieces of the platform console (D-027, docs/specs/platform-admin.md):
// the reason dialog every destructive action goes through, the text edit
// dialog (plan / notes), the busy guard against double taps, badges, facts
// and the paging footer.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/platform/platform_providers.dart';
import '../../core/theme.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../settings/settings_widgets.dart' show InfoBanner;
import '../settings/sync_widgets.dart' show SyncErrorBox;

/// Widest content column of the console.
const platformMaxWidth = 1100.0;

/// Centers [child] in a column at most [maxWidth] wide.
class PlatformColumn extends StatelessWidget {
  const PlatformColumn({super.key, required this.child, this.maxWidth = platformMaxWidth});
  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(constraints: BoxConstraints(maxWidth: maxWidth), child: child),
      );
}

/// One operation at a time: a second tap while an operation runs is
/// ignored, success / failure is shown as a toast.
mixin PlatformBusy<T extends StatefulWidget> on State<T> {
  bool busy = false;

  /// Runs [op]; returns true on success. Ignored (false) while busy.
  Future<bool> runPlatform(Future<void> Function() op, {String? success}) async {
    if (busy) return false;
    setState(() => busy = true);
    try {
      await op();
      if (mounted && success != null) showSuccess(context, success);
      return true;
    } catch (e) {
      if (mounted) showError(context, e);
      return false;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
}

/// Confirmation with a required reason (block, unblock, remove a member…).
/// Returns the trimmed reason, or null when cancelled.
Future<String?> askPlatformReason(
  BuildContext context, {
  required String title,
  required String message,
  required String ok,
  bool destructive = true,
}) =>
    showDialog<String>(
      context: context,
      builder: (_) => _ReasonDialog(title: title, message: message, ok: ok, destructive: destructive),
    );

class _ReasonDialog extends StatefulWidget {
  const _ReasonDialog({required this.title, required this.message, required this.ok, required this.destructive});
  final String title;
  final String message;
  final String ok;
  final bool destructive;

  @override
  State<_ReasonDialog> createState() => _ReasonDialogState();
}

class _ReasonDialogState extends State<_ReasonDialog> {
  final _form = GlobalKey<FormState>();
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  void _submit() {
    if (_form.currentState?.validate() ?? false) Navigator.pop(context, _reason.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return AlertDialog(
      key: const ValueKey('platform-reason-dialog'),
      title: Text(widget.title),
      scrollable: true,
      content: SizedBox(
        width: 440,
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(widget.message),
              const SizedBox(height: DdSpace.s16),
              TextFormField(
                key: const ValueKey('platform-reason'),
                controller: _reason,
                autofocus: true,
                maxLength: PlatformApi.maxReasonLength,
                minLines: 1,
                maxLines: 3,
                textInputAction: TextInputAction.done,
                // The 0/500 counter shares the helper's row: up to four
                // lines, so the hint is never cut on a phone (uz / ky).
                decoration: InputDecoration(labelText: l.platformReason, helperText: l.platformReasonHelp, helperMaxLines: 4),
                validator: (v) => (v ?? '').trim().isEmpty ? l.commonRequired : null,
                onFieldSubmitted: (_) => _submit(),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l.commonCancel)),
        FilledButton(
          key: const ValueKey('platform-reason-ok'),
          style: widget.destructive ? FilledButton.styleFrom(backgroundColor: AppColors.danger) : null,
          onPressed: _submit,
          child: Text(widget.ok),
        ),
      ],
    );
  }
}

/// Before a store is handed to the account [p] (add member, store for a
/// client): an account whose e-mail is not verified may belong to anyone who
/// signed up with that address first, so the admin sees the e-mail and the
/// UID and confirms. True to go on (always for a verified e-mail).
Future<bool> confirmUnverifiedProfile(BuildContext context, PlatformProfile p) async {
  if (p.emailVerified) return true;
  final l = context.l10n;
  return confirm(
    context,
    title: l.platformEmailUnverified,
    message: l.platformUnverifiedMessage(p.email, p.uid),
    ok: l.platformUnverifiedOk,
    destructive: true,
  );
}

/// «E-mail не подтверждён» badge.
class PlatformUnverifiedBadge extends StatelessWidget {
  const PlatformUnverifiedBadge({super.key});
  @override
  Widget build(BuildContext context) => StatusChip(context.l10n.platformEmailUnverified, color: AppColors.warning);
}

/// Edits one text value (plan, notes). Returns the trimmed text (may be
/// empty: clears the value), or null when cancelled.
Future<String?> askPlatformText(
  BuildContext context, {
  required String title,
  required String label,
  required String initial,
  required int maxLength,
  bool multiline = false,
}) =>
    showDialog<String>(
      context: context,
      builder: (_) =>
          _TextDialog(title: title, label: label, initial: initial, maxLength: maxLength, multiline: multiline),
    );

class _TextDialog extends StatefulWidget {
  const _TextDialog({
    required this.title,
    required this.label,
    required this.initial,
    required this.maxLength,
    required this.multiline,
  });
  final String title;
  final String label;
  final String initial;
  final int maxLength;
  final bool multiline;

  @override
  State<_TextDialog> createState() => _TextDialogState();
}

class _TextDialogState extends State<_TextDialog> {
  late final _text = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _submit() => Navigator.pop(context, _text.text.trim());

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return AlertDialog(
      key: const ValueKey('platform-text-dialog'),
      title: Text(widget.title),
      scrollable: true,
      content: SizedBox(
        width: 480,
        child: TextField(
          key: const ValueKey('platform-text'),
          controller: _text,
          autofocus: true,
          maxLength: widget.maxLength,
          minLines: widget.multiline ? 4 : 1,
          maxLines: widget.multiline ? 10 : 1,
          keyboardType: widget.multiline ? TextInputType.multiline : TextInputType.text,
          textInputAction: widget.multiline ? TextInputAction.newline : TextInputAction.done,
          decoration: InputDecoration(labelText: widget.label, alignLabelWithHint: true),
          onSubmitted: widget.multiline ? null : (_) => _submit(),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l.commonCancel)),
        FilledButton(key: const ValueKey('platform-text-ok'), onPressed: _submit, child: Text(l.commonSave)),
      ],
    );
  }
}

/// «Заблокирован» badge.
class PlatformBlockedBadge extends StatelessWidget {
  const PlatformBlockedBadge({super.key});
  @override
  Widget build(BuildContext context) => StatusChip(context.l10n.platformBlocked, color: AppColors.danger);
}

/// Label above a value (store / account facts).
class PlatformFact extends StatelessWidget {
  const PlatformFact(this.label, this.value, {super.key, this.selectable = false});
  final String label;
  final String value;
  final bool selectable;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final style = t.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600);
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 140, maxWidth: 360),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
          const SizedBox(height: 2),
          selectable ? SelectableText(value, style: style) : Text(value, style: style),
        ],
      ),
    );
  }
}

String platformDate(DateTime? d) => d == null ? '—' : formatDateTime(d);

/// Banner of a blocked store or account: reason and date.
class PlatformBlockedBanner extends StatelessWidget {
  const PlatformBlockedBanner({super.key, required this.text, this.reason, this.at});
  final String text;
  final String? reason;
  final DateTime? at;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final lines = [
      text,
      if ((reason ?? '').isNotEmpty) l.platformReasonValue(reason!),
      if (at != null) l.platformBlockedAt(formatDateTime(at!)),
    ];
    return InfoBanner(
      key: const ValueKey('platform-blocked-banner'),
      icon: Icons.block,
      color: AppColors.danger,
      text: lines.join('\n'),
    );
  }
}

/// Footer of a paged list: spinner, error with retry, or «Загрузить ещё».
class PlatformPageFooter extends StatelessWidget {
  const PlatformPageFooter({super.key, required this.last, required this.onMore, required this.onRetry});
  final AsyncValue<PlatformPage<Object?>> last;
  final VoidCallback onMore;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: DdSpace.s12),
      child: switch (last) {
        AsyncData(:final value) when value.hasMore => Center(
            child: OutlinedButton.icon(
              key: const ValueKey('platform-load-more'),
              onPressed: onMore,
              icon: const Icon(Icons.expand_more),
              label: Text(l.platformLoadMore),
            ),
          ),
        AsyncData() => const SizedBox.shrink(),
        AsyncError(:final error) =>
          SyncErrorBox(error, action: TextButton(onPressed: onRetry, child: Text(l.commonRetry))),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}

/// Top of a list tab: the [search] field and [actions] side by side, the
/// actions below the field on a phone.
class PlatformToolbar extends StatelessWidget {
  const PlatformToolbar({super.key, required this.search, this.actions = const []});
  final Widget search;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    if (context.isCompact || actions.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          search,
          if (actions.isNotEmpty) ...[
            const SizedBox(height: DdSpace.s8),
            Wrap(spacing: DdSpace.s8, runSpacing: DdSpace.s8, alignment: WrapAlignment.end, children: actions),
          ],
        ],
      );
    }
    return Row(
      children: [
        Expanded(child: search),
        const SizedBox(width: DdSpace.s12),
        for (final (i, a) in actions.indexed) ...[
          if (i > 0) const SizedBox(width: DdSpace.s8),
          a,
        ],
      ],
    );
  }
}

/// A list item card: [leading], [content] and [trailing] (buttons) in a row;
/// on a phone the trailing buttons go under the text.
class PlatformRowCard extends StatelessWidget {
  const PlatformRowCard({super.key, required this.content, this.leading, this.trailing, this.onTap});
  final Widget content;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    // A plain icon (chevron) stays in the row; buttons go under the text.
    final compact = context.isCompact && trailing is! Icon;
    final main = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (leading != null) ...[leading!, const SizedBox(width: DdSpace.s12)],
        Expanded(child: content),
        if (!compact && trailing != null) ...[const SizedBox(width: DdSpace.s12), trailing!],
      ],
    );
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s12),
          child: compact && trailing != null
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    main,
                    const SizedBox(height: DdSpace.s8),
                    Align(alignment: AlignmentDirectional.centerEnd, child: trailing),
                  ],
                )
              : main,
        ),
      ),
    );
  }
}

/// Title line with badges, and a secondary line.
class PlatformItemText extends StatelessWidget {
  const PlatformItemText({super.key, required this.title, this.badges = const [], this.lines = const []});
  final String title;
  final List<Widget> badges;
  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          spacing: DdSpace.s8,
          runSpacing: DdSpace.s4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(title, style: t.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
            ...badges,
          ],
        ),
        for (final s in lines)
          if (s.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(s, style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
            ),
      ],
    );
  }
}
