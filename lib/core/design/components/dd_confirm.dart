import 'package:flutter/material.dart';

import '../theme/dd_theme.dart';
import '../tokens/dd_tokens.g.dart';
import 'dd_button.dart';
import 'dd_dialog.dart';
import 'dd_text_field.dart';

/// Confirmation levels (UI §8.7, SYS-29). Reversible actions get no dialog
/// at all: they show a toast «… · Отменить» instead.
enum DdConfirmLevel {
  /// Consequential but not dangerous: primary button.
  normal,

  /// Delete, void, reverse, bulk: danger icon + danger button.
  danger,

  /// A reason is required (text) before the button enables.
  withReason,

  /// The user types [ddConfirm]'s `requireText` (e.g. the branch name)
  /// exactly before the button enables.
  critical,
}

/// Asks a confirmation question and returns `true` only when confirmed.
///
/// Built on [AlertDialog]. Copy rules: [title] is the question with its
/// object («Аннулировать чек № A-482?»), [confirmLabel] repeats the verb,
/// [cancelLabel] is meaningful («Не аннулировать»). Focus starts on cancel.
/// For [DdConfirmLevel.critical] pass [requireText] and [requireTextLabel]
/// («Введите Регистан, чтобы подтвердить»).
Future<bool> ddConfirm(
  BuildContext context, {
  required String title,
  String? message,
  required String confirmLabel,
  required String cancelLabel,
  DdConfirmLevel level = DdConfirmLevel.normal,
  String? requireText,
  String? requireTextLabel,
  String? reasonLabel,
}) async {
  final String? r = await _show(
    context,
    title: title,
    message: message,
    confirmLabel: confirmLabel,
    cancelLabel: cancelLabel,
    level: level,
    requireText: requireText,
    requireTextLabel: requireTextLabel,
    reasonLabel: reasonLabel,
  );
  return r != null;
}

/// [DdConfirmLevel.withReason]: returns the trimmed reason, or `null` when
/// cancelled. [danger] draws the danger icon and button.
Future<String?> ddConfirmReason(
  BuildContext context, {
  required String title,
  String? message,
  required String confirmLabel,
  required String cancelLabel,
  required String reasonLabel,
  bool danger = true,
}) => _show(
  context,
  title: title,
  message: message,
  confirmLabel: confirmLabel,
  cancelLabel: cancelLabel,
  level: DdConfirmLevel.withReason,
  reasonLabel: reasonLabel,
  dangerReason: danger,
);

Future<String?> _show(
  BuildContext context, {
  required String title,
  required String? message,
  required String confirmLabel,
  required String cancelLabel,
  required DdConfirmLevel level,
  String? requireText,
  String? requireTextLabel,
  String? reasonLabel,
  bool dangerReason = true,
}) {
  assert(
    level != DdConfirmLevel.critical || requireText != null,
    'Critical confirmation needs requireText',
  );
  assert(
    level != DdConfirmLevel.withReason || reasonLabel != null,
    'A confirmation with reason needs reasonLabel',
  );
  return showDdModal<String>(
    context: context,
    builder: (_) => DdConfirmDialog(
      title: title,
      message: message,
      confirmLabel: confirmLabel,
      cancelLabel: cancelLabel,
      level: level,
      requireText: requireText,
      requireTextLabel: requireTextLabel,
      reasonLabel: reasonLabel,
      dangerReason: dangerReason,
    ),
  );
}

/// The confirmation dialog. Pops with the reason (or `''`) on confirm and
/// `null` on cancel.
class DdConfirmDialog extends StatefulWidget {
  const DdConfirmDialog({
    super.key,
    required this.title,
    required this.confirmLabel,
    required this.cancelLabel,
    this.message,
    this.level = DdConfirmLevel.normal,
    this.requireText,
    this.requireTextLabel,
    this.reasonLabel,
    this.dangerReason = true,
  });

  final String title;
  final String? message;
  final String confirmLabel;
  final String cancelLabel;
  final DdConfirmLevel level;
  final String? requireText;
  final String? requireTextLabel;
  final String? reasonLabel;
  final bool dangerReason;

  @override
  State<DdConfirmDialog> createState() => _DdConfirmDialogState();
}

class _DdConfirmDialogState extends State<DdConfirmDialog> {
  final TextEditingController _text = TextEditingController();

  bool get _danger =>
      widget.level == DdConfirmLevel.danger ||
      widget.level == DdConfirmLevel.critical ||
      (widget.level == DdConfirmLevel.withReason && widget.dangerReason);

  bool get _ready => switch (widget.level) {
    DdConfirmLevel.normal || DdConfirmLevel.danger => true,
    DdConfirmLevel.withReason => _text.text.trim().isNotEmpty,
    DdConfirmLevel.critical => _text.text == widget.requireText,
  };

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final DdTheme dd = context.dd;
    final DdColors c = dd.colors;
    final bool needsInput =
        widget.level == DdConfirmLevel.withReason ||
        widget.level == DdConfirmLevel.critical;
    return AlertDialog(
      backgroundColor: c.surfaceOverlay,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: DdRadius.borderXl,
        side: BorderSide(color: c.borderDefault),
      ),
      insetPadding: const EdgeInsets.all(DdSpace.s16),
      icon: _danger
          ? Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: c.dangerSubtle,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.warning_amber_rounded,
                size: DdSizesTokens.iconMd,
                color: c.dangerText,
              ),
            )
          : null,
      title: Text(
        widget.title,
        style: dd.type.heading2.copyWith(color: c.textPrimary),
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: DdSizesTokens.dialogSm),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (widget.message != null)
              Text(
                widget.message!,
                style: dd.type.body.copyWith(color: c.textSecondary),
              ),
            if (needsInput) ...<Widget>[
              if (widget.message != null) const SizedBox(height: DdSpace.s16),
              DdTextField(
                controller: _text,
                label: widget.level == DdConfirmLevel.critical
                    ? widget.requireTextLabel
                    : widget.reasonLabel,
                maxLines: widget.level == DdConfirmLevel.withReason ? 3 : 1,
                onChanged: (_) => setState(() {}),
              ),
            ],
          ],
        ),
      ),
      actions: <Widget>[
        DdButton(
          label: widget.cancelLabel,
          variant: DdButtonVariant.ghost,
          autofocus: true,
          onPressed: () => Navigator.of(context).pop(),
        ),
        DdButton(
          label: widget.confirmLabel,
          variant: _danger ? DdButtonVariant.danger : DdButtonVariant.primary,
          onPressed: _ready
              ? () => Navigator.of(context).pop(_text.text.trim())
              : null,
        ),
      ],
    );
  }
}
