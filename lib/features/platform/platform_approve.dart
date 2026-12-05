// The platform owner's control (2026-12-04): «Подтвердить магазин». A store
// a shop set up waits («Ожидает подтверждения») and its tills do not sell
// until the platform owner confirms it here with a trial of the days he
// chooses, a paid term or the free pilot.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/design/design.dart';
import '../../core/platform/platform_api.dart' show PlatformApi;
import '../../core/platform/subscription.dart';
import '../../l10n/l10n.dart';
import '../../l10n/subscription_labels.dart';
import 'platform_widgets.dart';

/// The term of a confirmation.
enum PlatformApprovalTerm { trial, paid, pilot }

/// What the platform owner chose in [PlatformApproveDialog].
class PlatformApproval {
  const PlatformApproval({required this.term, required this.tariff, required this.amount});

  final PlatformApprovalTerm term;
  final Tariff tariff;

  /// Days of a trial, months of a paid term (unused for the pilot).
  final int amount;

  /// The store's first subscription document, from [now] (UTC). Selling
  /// stops after the grace days of an ended term (the owner's decision).
  StoreSubscription subscription(DateTime now) => switch (term) {
        PlatformApprovalTerm.pilot => const StoreSubscription(tariff: Tariff.pilot, sellWhenExpired: false),
        PlatformApprovalTerm.trial =>
          StoreSubscription(tariff: tariff, trialUntil: now.add(Duration(days: amount)), sellWhenExpired: false),
        PlatformApprovalTerm.paid =>
          StoreSubscription(tariff: tariff, paidUntil: addMonths(now, amount), sellWhenExpired: false),
      };
}

/// «Подтвердить магазин» (the store's name under it): term (trial days / paid months / pilot) and
/// tariff. Pops a [PlatformApproval], or null when cancelled.
class PlatformApproveDialog extends StatefulWidget {
  const PlatformApproveDialog({super.key, required this.storeName});
  final String storeName;

  @override
  State<PlatformApproveDialog> createState() => _PlatformApproveDialogState();
}

class _PlatformApproveDialogState extends State<PlatformApproveDialog> {
  PlatformApprovalTerm _term = PlatformApprovalTerm.trial;
  Tariff _tariff = Tariff.business;
  final _amount = TextEditingController(text: '$defaultTrialDays');

  int get _max => _term == PlatformApprovalTerm.trial ? 365 : PlatformApi.maxExtendMonths;

  int? get _value {
    final n = int.tryParse(_amount.text.trim());
    return n == null || n < 1 || n > _max ? null : n;
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  void _setTerm(PlatformApprovalTerm t) {
    setState(() {
      if (t != _term) _amount.text = t == PlatformApprovalTerm.trial ? '$defaultTrialDays' : '1';
      _term = t;
    });
  }

  void _ok() {
    final v = _term == PlatformApprovalTerm.pilot ? 0 : _value;
    if (v == null) return;
    Navigator.pop(context, PlatformApproval(term: _term, tariff: _tariff, amount: v));
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final pilot = _term == PlatformApprovalTerm.pilot;
    final valid = pilot || _value != null;
    // The console's `dd-dialog` chrome (icon disc, small title), the terms
    // as one radio choice, the number's label above its field.
    return AlertDialog(
      key: const ValueKey('platform-approve-dialog'),
      titlePadding: platformDialogTitlePadding,
      contentPadding: platformDialogContentPadding,
      actionsPadding: platformDialogActionsPadding,
      // «Подтвердить магазин» over the store's name on a line of its own
      // (a sentence around a name that has its own quotes read «…магазин
      // «Магазин «Нур»»»).
      title: PlatformDialogTitle(l.platformApprove, icon: DdIcons.checkCircle),
      scrollable: true,
      content: SizedBox(
        width: platformDialogWidth(context, DdSizesTokens.dialogSm + DdSpace.s64),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.storeName,
              key: const ValueKey('platform-approve-store'),
              style: context.dd.type.bodyStrong.copyWith(color: context.dd.colors.textPrimary),
            ),
            const SizedBox(height: DdSpace.s4),
            PlatformDialogLead(l.platformApproveHint),
            const SizedBox(height: DdSpace.s12),
            RadioGroup<PlatformApprovalTerm>(
              groupValue: _term,
              onChanged: (t) {
                if (t != null) _setTerm(t);
              },
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final t in PlatformApprovalTerm.values)
                    RadioListTile<PlatformApprovalTerm>(
                      key: ValueKey('platform-approve-term-${t.name}'),
                      value: t,
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(switch (t) {
                        PlatformApprovalTerm.trial => l.platformApproveTrial,
                        PlatformApprovalTerm.paid => l.platformApprovePaid,
                        PlatformApprovalTerm.pilot => l.platformApprovePilot,
                      }),
                    ),
                ],
              ),
            ),
            if (!pilot) ...[
              const SizedBox(height: DdSpace.s12),
              PlatformFieldLabel(_term == PlatformApprovalTerm.trial ? l.platformApproveDays : l.platformSubMonths),
              TextField(
                key: const ValueKey('platform-approve-amount'),
                controller: _amount,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(3)],
                decoration: InputDecoration(
                  errorText: _value == null ? l.platformSubInvalidNumber('1', '$_max') : null,
                ),
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _ok(),
              ),
              const SizedBox(height: DdSpace.s16),
              PlatformFieldLabel(l.platformApproveTariff),
              Wrap(
                spacing: DdSpace.s8,
                runSpacing: DdSpace.s8,
                children: [
                  for (final t in Tariff.offered)
                    ChoiceChip(
                      key: ValueKey('platform-approve-tariff-${t.wire}'),
                      label: Text(tariffLabel(l, t)),
                      selected: t == _tariff,
                      onSelected: (_) => setState(() => _tariff = t),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
      actions: platformDialogActions(context, [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l.commonCancel)),
        FilledButton.icon(
          key: const ValueKey('platform-approve-ok'),
          onPressed: valid ? _ok : null,
          icon: const DdIcon(DdIcons.check),
          label: Text(l.platformApprove),
        ),
      ]),
    );
  }
}
