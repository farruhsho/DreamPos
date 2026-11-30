import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database.dart';
import '../../core/money.dart';
import '../../core/providers.dart';
import '../../core/design/design.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../customers/crm_ui.dart';
import '../customers/customer_logic.dart';
import '../customers/customer_repo.dart';

/// Segments offered for campaigns.
const mailingSegments = [
  CustomerSegment.birthdays,
  CustomerSegment.sleeping,
  CustomerSegment.debtors,
  CustomerSegment.overdue,
  CustomerSegment.vip,
];

/// Stock message for a segment. The `{name}`-style tokens are substituted by
/// [fillTemplate]; they are passed into the ARB messages verbatim.
String defaultTemplate(CustomerSegment s, [AppLocalizations? l]) {
  final t = l ?? L.current;
  return switch (s) {
    CustomerSegment.birthdays => t.mktTplBirthday('{name}', '{store}'),
    CustomerSegment.sleeping => t.mktTplSleeping('{name}', '{store}', '{bonus}'),
    CustomerSegment.debtors || CustomerSegment.overdue => t.mktTplDebt('{name}', '{store}', '{debt}'),
    CustomerSegment.vip => t.mktTplVip('{name}', '{store}', '{bonus}'),
    CustomerSegment.all => t.mktTplAll('{name}'),
  };
}

/// Builds customer lists for manual campaigns (no SMS gateway — D-014):
/// copy phones or personalised messages to the clipboard.
class MailingTab extends ConsumerStatefulWidget {
  const MailingTab({super.key});
  @override
  ConsumerState<MailingTab> createState() => _MailingTabState();
}

class _MailingTabState extends ConsumerState<MailingTab> {
  CustomerSegment _segment = CustomerSegment.birthdays;
  late final _template = TextEditingController(text: defaultTemplate(_segment));
  final _excluded = <String>{};

  @override
  void dispose() {
    _template.dispose();
    super.dispose();
  }

  void _setSegment(CustomerSegment s) {
    setState(() {
      // Keep a text the user has written; replace only the stock template.
      final untouched = _template.text.trim().isEmpty || _template.text == defaultTemplate(_segment);
      _segment = s;
      if (untouched) _template.text = defaultTemplate(s);
      _excluded.clear();
    });
  }

  Future<void> _copy(String text, String msg) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) showSuccess(context, msg);
  }

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    final async = ref.watch(customersListProvider);
    final overdue = ref.watch(overdueDebtsProvider).value ?? const <String, int>{};
    final store = ref.watch(settingProvider('store_name')) ?? l.mktOurStore;
    final now = DateTime.now();
    final g = ddPageGutter(context);

    return AsyncView<List<Customer>>(
      value: async,
      onRetry: () => ref.invalidate(customersListProvider),
      data: (all) {
        final list = applyCustomerQuery(
          all,
          CustomerQuery(segment: _segment),
          now: now,
          overdue: overdue,
        );
        final withPhone = list.where((c) => c.phone != null && !_excluded.contains(c.id)).toList();
        final noPhone = list.where((c) => c.phone == null).length;
        int count(CustomerSegment s) => applyCustomerQuery(
          all,
          CustomerQuery(segment: s),
          now: now,
          overdue: overdue,
        ).length;

        // «Кому»: one radio card per segment (`crm-seg`).
        final segments = DdCard(
          title: l.mktSegment,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final s in mailingSegments) ...[
                _SegmentOption(segment: s, count: count(s), selected: _segment == s, onTap: () => _setSegment(s)),
                const SizedBox(height: DdSpace.s6),
              ],
            ],
          ),
        );

        final buttons = [
          FilledButton.icon(
            onPressed: withPhone.isEmpty
                ? null
                : () => _copy(withPhone.map((c) => c.phone!).join('\n'), l.mktPhonesCopied('${withPhone.length}')),
            icon: const DdIcon(DdIcons.phone),
            label: Text(l.mktCopyPhones('${withPhone.length}')),
          ),
          OutlinedButton.icon(
            onPressed: withPhone.isEmpty
                ? null
                : () => _copy(
                    withPhone
                        .map((c) => '${c.name} — ${c.phone}\n${fillTemplate(_template.text, c, store: store)}')
                        .join('\n\n'),
                    l.mktMessagesCopied('${withPhone.length}'),
                  ),
            icon: const DdIcon(DdIcons.message),
            label: Text(l.mktCopyMessages),
          ),
        ];
        final caption = dd.type.caption.copyWith(color: c.textTertiary, fontWeight: FontWeight.w400);
        final message = DdCard(
          title: l.mktMessageText,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _template,
                minLines: 4,
                maxLines: 8,
                decoration: InputDecoration(labelText: l.mktMessageText, alignLabelWithHint: true),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: DdSpace.s6),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      l.mktTemplateVars('{name}', '{fullname}', '{store}', '{debt}', '{bonus}', '{discount}'),
                      style: caption,
                    ),
                  ),
                  const SizedBox(width: DdSpace.s12),
                  Text('${_template.text.length}', style: caption.copyWith(fontFeatures: crmTabular)),
                ],
              ),
              const SizedBox(height: DdSpace.s16),
              // Narrow column: full-width buttons instead of two ragged ones.
              LayoutBuilder(
                builder: (context, bx) {
                  if (bx.maxWidth >= 480) {
                    return Wrap(spacing: DdSpace.s8, runSpacing: DdSpace.s8, children: buttons);
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      buttons[0],
                      const SizedBox(height: DdSpace.s8),
                      buttons[1],
                    ],
                  );
                },
              ),
              const SizedBox(height: DdSpace.s12),
              CrmInset(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    DdIcon(DdIcons.info, size: DdSizesTokens.iconSm, color: c.textTertiary),
                    const SizedBox(width: DdSpace.s8),
                    Expanded(
                      child: Text(
                        '${l.mktSmsNote} ${noPhone > 0 ? l.mktNoPhoneNote('$noPhone') : ''}',
                        style: dd.type.bodySm.copyWith(color: c.textSecondary),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );

        Widget tile(Customer cu, bool last) {
          final bday = daysUntilBirthday(cu.birthday, now);
          final enabled = cu.phone != null;
          return CrmRow(
            divider: !last,
            minHeight: DdSizesTokens.rowPos,
            padding: const EdgeInsets.fromLTRB(DdSpace.s8, DdSpace.s8, DdSpace.s16, DdSpace.s8),
            onTap: enabled
                ? () => setState(() => _excluded.contains(cu.id) ? _excluded.remove(cu.id) : _excluded.add(cu.id))
                : null,
            leading: Checkbox(
              value: enabled && !_excluded.contains(cu.id),
              onChanged: enabled
                  ? (v) => setState(() => v == true ? _excluded.remove(cu.id) : _excluded.add(cu.id))
                  : null,
            ),
            title: Text(cu.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            meta: [
              [
                cu.phone ?? l.mktNoPhone,
                if (_segment == CustomerSegment.birthdays && bday != null)
                  bday == 0 ? l.mktToday : l.mktInDays('$bday'),
                if (_segment == CustomerSegment.sleeping && cu.lastVisitAt != null)
                  l.mktLastVisit(formatDate(cu.lastVisitAt!)),
                if (cu.debtBalance > 0) l.coreDebtShort(Money.format(cu.debtBalance)),
                if (_segment == CustomerSegment.vip) l.mktPurchases(Money.format(cu.totalSpent)),
              ].join(' · '),
            ],
            trailing: (overdue[cu.id] ?? 0) > 0 ? DdStatusPill(label: l.mktOverdue, tone: DdTone.danger) : null,
          );
        }

        final empty = CrmEmpty(icon: _segmentIcon(_segment), title: l.mktSegmentEmpty, message: _segment.hint);
        final header = '${_segment.label}: ${list.length}';

        return LayoutBuilder(
          builder: (context, box) {
            final pad = EdgeInsets.fromLTRB(g, DdSpace.s16, g, DdSpace.s24);
            if (box.maxWidth >= 900) {
              final recipients = CrmListCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(DdSpace.s20, DdSpace.s16, DdSpace.s20, DdSpace.s12),
                      child: CrmSectionTitle(header),
                    ),
                    Divider(height: 1, thickness: 1, color: c.borderSubtle),
                    Expanded(
                      child: list.isEmpty
                          ? SingleChildScrollView(child: empty)
                          : ListView.builder(
                              itemCount: list.length,
                              itemBuilder: (_, i) => tile(list[i], i == list.length - 1),
                            ),
                    ),
                  ],
                ),
              );
              // `crm-mail`: Кому 272 | Сообщение | Получатели 312 (≥ 1100);
              // Кому + Сообщение stacked on the left below that.
              final three = box.maxWidth >= 1100;
              return Padding(
                padding: pad,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (three) ...[
                      SizedBox(width: 272, child: SingleChildScrollView(child: segments)),
                      const SizedBox(width: DdSpace.s16),
                      Expanded(child: SingleChildScrollView(child: message)),
                      const SizedBox(width: DdSpace.s16),
                      SizedBox(width: 312, child: recipients),
                    ] else ...[
                      SizedBox(
                        width: 360,
                        child: SingleChildScrollView(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              segments,
                              const SizedBox(height: DdSpace.s16),
                              message,
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: DdSpace.s16),
                      Expanded(child: recipients),
                    ],
                  ],
                ),
              );
            }
            return ListView(
              padding: pad,
              children: [
                segments,
                const SizedBox(height: DdSpace.s16),
                message,
                const SizedBox(height: DdSpace.s16),
                CrmListCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(DdSpace.s16, DdSpace.s16, DdSpace.s16, DdSpace.s12),
                        child: CrmSectionTitle(header),
                      ),
                      Divider(height: 1, thickness: 1, color: c.borderSubtle),
                      if (list.isEmpty)
                        empty
                      else
                        for (var i = 0; i < list.length; i++) tile(list[i], i == list.length - 1),
                    ],
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

DdIconData _segmentIcon(CustomerSegment s) => switch (s) {
  CustomerSegment.birthdays => DdIcons.cake,
  CustomerSegment.sleeping => DdIcons.clock,
  CustomerSegment.vip => DdIcons.award,
  CustomerSegment.debtors => DdIcons.notebook,
  CustomerSegment.overdue => DdIcons.alertTriangle,
  CustomerSegment.all => DdIcons.users,
};

/// `crm-seg`: a 44px radio card «label count»; one Text, so finders match
/// «Должники 1».
class _SegmentOption extends StatelessWidget {
  const _SegmentOption({required this.segment, required this.count, required this.selected, required this.onTap});
  final CustomerSegment segment;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    return Tooltip(
      message: segment.hint,
      child: Material(
        color: selected ? c.primarySubtle : c.surface,
        shape: RoundedRectangleBorder(
          borderRadius: DdRadius.borderMd,
          side: BorderSide(color: selected ? c.primary : c.borderDefault, width: selected ? 2 : 1),
        ),
        child: InkWell(
          customBorder: const RoundedRectangleBorder(borderRadius: DdRadius.borderMd),
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: DdSizesTokens.controlLg),
            padding: const EdgeInsets.symmetric(horizontal: DdSpace.s12),
            child: Row(
              children: [
                DdIcon(
                  _segmentIcon(segment),
                  size: DdSizesTokens.iconSm,
                  color: selected ? c.primaryText : c.textTertiary,
                ),
                const SizedBox(width: DdSpace.s8),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      text: segment.label,
                      children: [
                        TextSpan(
                          text: ' $count',
                          style: dd.type.label.copyWith(
                            color: c.textSecondary,
                            fontWeight: FontWeight.w600,
                            fontFeatures: crmTabular,
                          ),
                        ),
                      ],
                    ),
                    style: dd.type.bodyStrong.copyWith(color: c.textPrimary),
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
