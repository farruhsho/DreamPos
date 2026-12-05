// «Привести телефоны к формату» (phone shops, the catalog's «Ещё»): the
// «было → станет» preview of the phone-name conversion
// (lib/modules/m04_catalog/domain/phone_name_convert.dart). The recognised
// names come ticked; «Не уверен» unticked with the reason; «Применить»
// renames the ticked ones through the caller ([showPhoneNamesPreview]'s
// apply, bulk_dialogs.dart: the repository).
import 'package:flutter/material.dart';

import '../../core/design/design.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../../modules/m04_catalog/domain/phone_name_convert.dart';
import 'product_ui.dart';

/// Shows the preview of [items]: a full page on phones, a dialog wider.
/// [apply] renames the ticked ones; true closes the preview. Returns true
/// when something was renamed.
Future<bool> showPhoneNamesPreview(BuildContext context, List<PhoneRenameItem> items,
    {required Future<bool> Function(List<PhoneRenameItem> chosen) apply}) async {
  final l = context.l10n;
  if (context.isCompact) {
    final r = await Navigator.of(context).push<bool>(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (c) => Scaffold(
        appBar: AppBar(title: Text(l.prodPhoneNamesAction)),
        body: SafeArea(top: false, child: PhoneNamesPreview(items: items, apply: apply, page: true)),
      ),
    ));
    return r ?? false;
  }
  final r = await showFormDialog<bool>(context,
      title: l.prodPhoneNamesAction, width: 760, child: PhoneNamesPreview(items: items, apply: apply));
  return r ?? false;
}

/// Why a proposal is not sure, in the UI language.
String phoneNameDoubtLabel(PhoneNameDoubt d, PhoneNameProposal p, AppLocalizations l) => switch (d) {
      PhoneNameDoubt.bareNumber => l.prodPhoneDoubtBare,
      PhoneNameDoubt.oneSize => l.prodPhoneDoubtOneSize,
      PhoneNameDoubt.twoSizes => l.prodPhoneDoubtTwoSizes,
      PhoneNameDoubt.order => l.prodPhoneDoubtOrder,
      PhoneNameDoubt.unknownWord => l.prodPhoneDoubtWord(p.unknownWords.join(' ')),
      PhoneNameDoubt.accessory => l.prodPhoneDoubtAccessory,
      PhoneNameDoubt.sameName => l.prodPhoneDoubtSameName,
    };

class PhoneNamesPreview extends StatefulWidget {
  const PhoneNamesPreview({super.key, required this.items, required this.apply, this.page = false});
  final List<PhoneRenameItem> items;
  final Future<bool> Function(List<PhoneRenameItem> chosen) apply;

  /// A full page (phones): the list fills it, the buttons stay at the bottom.
  final bool page;

  @override
  State<PhoneNamesPreview> createState() => _PhoneNamesPreviewState();
}

class _PhoneNamesPreviewState extends State<PhoneNamesPreview> {
  late final Set<String> _checked = {for (final i in widget.items) if (i.sure) i.id};
  bool _busy = false;

  Future<void> _apply() async {
    if (_busy) return;
    final chosen = [for (final i in widget.items) if (_checked.contains(i.id)) i];
    if (chosen.isEmpty) return;
    setState(() => _busy = true);
    final ok = await widget.apply(chosen);
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop(true);
    } else {
      setState(() => _busy = false);
    }
  }

  void _toggle(String id) => setState(() => _checked.contains(id) ? _checked.remove(id) : _checked.add(id));

  /// The group's checkbox: all ticked → untick all, otherwise tick all.
  void _toggleAll(List<PhoneRenameItem> group) => setState(() {
        if (group.every((i) => _checked.contains(i.id))) {
          _checked.removeAll(group.map((i) => i.id));
        } else {
          _checked.addAll(group.map((i) => i.id));
        }
      });

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    final sure = [for (final i in widget.items) if (i.sure) i];
    final unsure = [for (final i in widget.items) if (!i.sure) i];
    final rows = <Object>[
      if (sure.isNotEmpty) ...[true, ...sure],
      if (unsure.isNotEmpty) ...[false, ...unsure],
    ];

    Widget header(bool sureGroup) {
      final group = sureGroup ? sure : unsure;
      final ticked = group.where((i) => _checked.contains(i.id)).length;
      return Padding(
        padding: EdgeInsets.only(top: sureGroup ? 0 : DdSpace.s16, bottom: DdSpace.s4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Checkbox(
              key: ValueKey(sureGroup ? 'phone-names-all-sure' : 'phone-names-all-unsure'),
              tristate: true,
              value: ticked == 0 ? false : (ticked == group.length ? true : null),
              onChanged: _busy ? null : (_) => _toggleAll(group),
            ),
            const SizedBox(width: DdSpace.s4),
            Expanded(
              child: Text(
                sureGroup ? l.prodPhoneNamesSure('${group.length}') : l.prodPhoneNamesUnsure('${group.length}'),
                style: dd.type.label.copyWith(color: sureGroup ? c.textPrimary : c.warningText),
              ),
            ),
          ]),
          if (!sureGroup)
            Padding(
              padding: const EdgeInsets.only(left: DdSpace.s12),
              child: Text(l.prodPhoneNamesUnsureHint, style: dd.type.bodySm.copyWith(color: c.textSecondary)),
            ),
        ]),
      );
    }

    Widget item(PhoneRenameItem i) {
      final checked = _checked.contains(i.id);
      final reasons = [for (final d in i.proposal.doubts) phoneNameDoubtLabel(d, i.proposal, l)];
      return InkWell(
        key: ValueKey('phone-names-item-${i.id}'),
        onTap: _busy ? null : () => _toggle(i.id),
        borderRadius: DdRadius.borderMd,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: DdSpace.s4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Checkbox(
              key: ValueKey('phone-names-check-${i.id}'),
              value: checked,
              onChanged: _busy ? null : (_) => _toggle(i.id),
            ),
            const SizedBox(width: DdSpace.s4),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: DdSpace.s8, right: DdSpace.s8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(i.from, style: dd.type.bodySm.copyWith(color: c.textTertiary)),
                  const SizedBox(height: DdSpace.s2),
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Padding(
                      padding: const EdgeInsets.only(top: DdSpace.s2),
                      child: DdIcon(DdIcons.arrowRight, size: DdSizesTokens.iconSm, color: c.textTertiary),
                    ),
                    const SizedBox(width: DdSpace.s4),
                    Expanded(
                      child: Text(i.to,
                          key: ValueKey('phone-names-to-${i.id}'),
                          style: dd.type.body.copyWith(color: c.textPrimary, fontWeight: FontWeight.w500)),
                    ),
                  ]),
                  if (reasons.isNotEmpty) ...[
                    const SizedBox(height: DdSpace.s2),
                    Text(reasons.join(' · '),
                        key: ValueKey('phone-names-why-${i.id}'),
                        style: dd.type.caption.copyWith(color: c.warningText)),
                  ],
                ]),
              ),
            ),
          ]),
        ),
      );
    }

    final count = _checked.length;
    final list = ListView.builder(
      key: const ValueKey('phone-names-list'),
      shrinkWrap: !widget.page,
      padding: EdgeInsets.fromLTRB(DdSpace.s12, 0, DdSpace.s12, DdSpace.s8),
      itemCount: rows.length,
      itemBuilder: (_, n) => switch (rows[n]) {
        final bool g => header(g),
        final PhoneRenameItem i => item(i),
        _ => const SizedBox.shrink(),
      },
    );
    final buttons = Padding(
      padding: EdgeInsets.fromLTRB(DdSpace.s16, DdSpace.s12, DdSpace.s16, widget.page ? DdSpace.s16 : DdSpace.s20),
      child: Wrap(
        alignment: WrapAlignment.end,
        spacing: DdSpace.s8,
        runSpacing: DdSpace.s8,
        children: [
          PBtn(
            variant: DdButtonVariant.ghost,
            label: l.commonCancel,
            onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          ),
          PBtn(
            key: const ValueKey('phone-names-apply'),
            icon: DdIcons.check,
            label: count == 0 ? l.commonApply : l.prodApplyTo('$count'),
            loading: _busy,
            onPressed: _busy || count == 0 ? null : _apply,
          ),
        ],
      ),
    );
    return Column(
      mainAxisSize: widget.page ? MainAxisSize.max : MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(DdSpace.s24, widget.page ? DdSpace.s16 : DdSpace.s4, DdSpace.s24, DdSpace.s12),
          child: Text(l.prodPhoneNamesIntro, style: dd.type.bodySm.copyWith(color: c.textSecondary)),
        ),
        if (widget.page) Expanded(child: list) else Flexible(child: list),
        DecoratedBox(
          decoration: BoxDecoration(border: Border(top: BorderSide(color: c.borderSubtle))),
          child: buttons,
        ),
      ],
    );
  }
}
