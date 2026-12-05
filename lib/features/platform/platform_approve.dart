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

/// «Подтвердить магазин «…»»: term (trial days / paid months / pilot) and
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
    final dd = context.dd;
    final pilot = _term == PlatformApprovalTerm.pilot;
    final valid = pilot || _value != null;
    return AlertDialog(
      key: const ValueKey('platform-approve-dialog'),
      title: Text(l.platformApproveTitle(widget.storeName)),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(l.platformApproveHint, style: dd.type.bodySm.copyWith(color: dd.colors.textSecondary)),
              const SizedBox(height: DdSpace.s12),
              for (final t in PlatformApprovalTerm.values)
                ListTile(
                  key: ValueKey('platform-approve-term-${t.name}'),
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  leading: DdIcon(t == _term ? DdIcons.check : DdIcons.clock, size: DdSizesTokens.iconSm),
                  selected: t == _term,
                  title: Text(switch (t) {
                    PlatformApprovalTerm.trial => l.platformApproveTrial,
                    PlatformApprovalTerm.paid => l.platformApprovePaid,
                    PlatformApprovalTerm.pilot => l.platformApprovePilot,
                  }),
                  onTap: () => _setTerm(t),
                ),
              if (!pilot) ...[
                const SizedBox(height: DdSpace.s8),
                TextField(
                  key: const ValueKey('platform-approve-amount'),
                  controller: _amount,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(3)],
                  decoration: InputDecoration(
                    labelText: _term == PlatformApprovalTerm.trial ? l.platformApproveDays : l.platformSubMonths,
                    errorText: _value == null ? l.platformSubInvalidNumber('1', '$_max') : null,
                  ),
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => _ok(),
                ),
                const SizedBox(height: DdSpace.s12),
                Text(l.platformApproveTariff, style: dd.type.label.copyWith(color: dd.colors.textPrimary)),
                const SizedBox(height: DdSpace.s4),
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
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l.commonCancel)),
        FilledButton(
          key: const ValueKey('platform-approve-ok'),
          onPressed: valid ? _ok : null,
          child: Text(l.platformApprove),
        ),
      ],
    );
  }
}
