import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/money.dart';
import '../../core/providers.dart';
import '../../core/design/design.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../../app/routes.dart' show AppRoutes;
import '../../modules/m08_pos/application/parked_carts.dart';
import '../../modules/m14_shifts/domain/shift_logic.dart';
import 'shift_providers.dart';
import 'shift_widgets.dart';
import 'z_report.dart';

/// Opens the close-shift (Z) flow. Returns true when the shift was closed.
///
/// POS-42 «Проверки» first: parked receipts of this till are warned about
/// (CANON §22 #11, W26) — «Открыть отложенные» takes the cashier to them,
/// «Закрыть смену всё равно» goes on to the count (they stay parked).
Future<bool> showCloseShiftDialog(BuildContext context, String shiftId) async {
  // The caller (open-shift dashboard) is unmounted as soon as the shift is
  // closed, so the Z-report is shown from the navigator's own context.
  final navContext = Navigator.of(context).context;
  List<ParkedCart> parked;
  try {
    // loaded with the till; a list that cannot be read in time never blocks
    // the close
    parked = await ProviderScope.containerOf(context, listen: false)
        .read(parkedCartsProvider.future)
        .timeout(const Duration(seconds: 2));
  } catch (_) {
    parked = const [];
  }
  if (!context.mounted) return false;
  if (parked.isNotEmpty) {
    final choice = await showDialog<_ParkedChoice>(
      context: context,
      barrierColor: context.dd.colors.scrim,
      builder: (_) => _ParkedCheckDialog(parked: parked),
    );
    if (!context.mounted || choice == null) return false;
    if (choice == _ParkedChoice.open) {
      GoRouter.of(context).go(AppRoutes.posParked);
      return false;
    }
  }
  final closed = await showFormDialog<bool>(
    context,
    title: context.l10n.shiftClosingTitle,
    // count | summary side by side (POS-42) from 1100 px
    width: MediaQuery.sizeOf(context).width >= 1100 ? 1040 : 620,
    child: _CloseShiftForm(shiftId: shiftId),
  );
  if (closed == true && navContext.mounted) {
    await showZReportDialog(navContext, shiftId, title: navContext.l10n.shiftClosed);
  }
  return closed == true;
}

class _CloseShiftForm extends ConsumerStatefulWidget {
  const _CloseShiftForm({required this.shiftId});
  final String shiftId;

  @override
  ConsumerState<_CloseShiftForm> createState() => _CloseShiftFormState();
}

class _CloseShiftFormState extends ConsumerState<_CloseShiftForm> {
  bool _byDenomination = true;
  CashCount _count = CashCount();
  int? _total;
  int _collection = 0;
  final _note = TextEditingController();
  final _totalCtl = TextEditingController();
  final _collectionCtl = TextEditingController();
  final Map<int, TextEditingController> _denCtl = {};
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    _totalCtl.dispose();
    _collectionCtl.dispose();
    for (final c in _denCtl.values) {
      c.dispose();
    }
    super.dispose();
  }

  int? get _counted => _byDenomination ? _count.total : _total;

  Future<void> _submit(int expected) async {
    if (_busy) return;
    final l = context.l10n;
    final err = validateClose(
        counted: _counted, expected: expected, note: _note.text, collection: _collection, l: l);
    setState(() => _error = err);
    if (err != null) return;
    final counted = _counted!;
    final diff = counted - expected;
    final ok = await confirm(
      context,
      title: l.shiftCloseConfirmTitle,
      message: [
        l.shiftCountedValue(Money.format(counted)),
        l.shiftExpectedValue(Money.format(expected)),
        if (diff != 0) '${diff < 0 ? l.shiftShortage : l.shiftSurplus}: ${Money.format(diff.abs())}',
        if (_collection > 0) l.shiftCollectionAtCloseValue(Money.format(_collection)),
        '',
        l.shiftCloseConfirmMessage,
      ].join('\n'),
      ok: l.shiftCloseAction,
    );
    if (!ok || !mounted) return;
    final session = ref.read(sessionProvider);
    if (session == null) return;
    final db = ref.read(databaseProvider);
    final collection = _collection;
    final parts = <String>[
      if (_note.text.trim().isNotEmpty) _note.text.trim(),
      // Written to the shift note in the DB: not translated.
      if (_byDenomination && _count.pieces > 0) 'Купюры: ${_count.describe(Money.currency)}', // l10n-ignore
    ];
    setState(() => _busy = true);
    final success = await runGuarded(
      context,
      () => closeShiftWithCollection(
        db,
        shiftId: widget.shiftId,
        userId: session.user.id,
        counted: counted,
        collection: collection,
        note: parts.isEmpty ? null : parts.join('\n'),
      ),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (success) Navigator.pop(context, true);
  }

  TextEditingController _ctlFor(int d) =>
      _denCtl.putIfAbsent(d, () => TextEditingController(text: '${_count.counts[d] ?? ''}'));

  @override
  Widget build(BuildContext context) {
    final fig = ref.watch(shiftFiguresProvider(widget.shiftId));
    return AsyncView(value: fig, data: (f) => _form(context, f.expectedCash, giftCashNet: f.report.giftCashNet));
  }

  Widget _form(BuildContext context, int expected, {int giftCashNet = 0}) {
    final DdColors c = context.dd.colors;
    final DdType t = context.dd.type;
    final l = context.l10n;
    final counted = _counted;
    final diff = counted == null ? null : counted - expected;
    final kind = counted == null ? null : classifyDiff(counted, expected);
    final diffColor = switch (kind) {
      CashDiff.shortage => c.dangerText,
      CashDiff.surplus => c.warningText,
      CashDiff.exact => c.successText,
      null => c.textSecondary,
    };
    final dens = denominationsFor(Money.currency);
    final size = MediaQuery.sizeOf(context);

    // ---------------- the count (left column)
    final count = <Widget>[
      Text(l.shiftCountCashHint, style: t.body.copyWith(color: c.textSecondary)),
      const SizedBox(height: DdSpace.s12),
      SegmentedButton<bool>(
        showSelectedIcon: false,
        segments: [
          ButtonSegment(
            value: true,
            icon: const DdIcon(DdIcons.banknote, size: DdSizesTokens.iconSm),
            label: Text(l.shiftByDenomination),
          ),
          ButtonSegment(
            value: false,
            icon: const DdIcon(DdIcons.calculator, size: DdSizesTokens.iconSm),
            label: Text(l.shiftByTotal),
          ),
        ],
        selected: {_byDenomination},
        onSelectionChanged: (s) => setState(() {
          _byDenomination = s.first;
          if (!_byDenomination && _total == null && _count.total > 0) {
            _total = _count.total;
            _totalCtl.text = Money.toInput(_total!);
          }
        }),
      ),
      const SizedBox(height: DdSpace.s16),
      if (_byDenomination)
        LayoutBuilder(
          builder: (context, box) {
            final cols = box.maxWidth >= 440 ? 2 : 1;
            final w = (box.maxWidth - DdSpace.s12 * (cols - 1)) / cols;
            return Wrap(
              spacing: DdSpace.s12,
              runSpacing: DdSpace.s8,
              children: [
                for (final (i, d) in dens.indexed)
                  SizedBox(
                    width: w,
                    child: _DenominationRow(
                      key: ValueKey('den_$d'),
                      denomination: d,
                      controller: _ctlFor(d),
                      autofocus: i == 0,
                      onChanged: (n) => setState(() => _count = _count.withCount(d, n)),
                    ),
                  ),
              ],
            );
          },
        )
      else
        MoneyField(
          key: const ValueKey('close_total'),
          label: l.shiftCashInDrawer,
          controller: _totalCtl,
          autofocus: true,
          onChanged: (v) => setState(() => _total = v),
          onSubmitted: (_) => _submit(expected),
        ),
    ];

    // ---------------- summary, note and collection (`pm-panel`)
    final panel = Container(
      padding: const EdgeInsets.all(DdSpace.s20),
      decoration: BoxDecoration(
        color: c.surface2,
        borderRadius: DdRadius.borderLg,
        border: Border.all(color: c.borderDefault),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l.shiftCounted, style: t.label.copyWith(color: c.textSecondary)),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              counted == null ? '—' : Money.format(counted),
              style: t.kpi.copyWith(color: c.textPrimary),
            ),
          ),
          const SizedBox(height: DdSpace.s12),
          ShiftKv(l.shiftExpectedInDrawer, Money.format(expected)),
          if (giftCashNet != 0)
            ShiftKv(
              l.shiftInclGiftCash,
              '${giftCashNet < 0 ? '−' : '+'}${Money.format(giftCashNet.abs())}',
              sub: true,
            ),
          ShiftKv(
            switch (kind) {
              CashDiff.shortage => l.shiftShortage,
              CashDiff.surplus => l.shiftSurplus,
              _ => l.shiftDifference,
            },
            diff == null ? '—' : Money.format(diff.abs()),
            color: diffColor,
            total: true,
            leading: kind == CashDiff.shortage
                ? Padding(
                    padding: const EdgeInsets.only(top: DdSpace.s2),
                    child: DdIcon(DdIcons.alertTriangle, size: DdSizesTokens.iconSm, color: c.dangerText),
                  )
                : null,
          ),
          const SizedBox(height: DdSpace.s12),
          DdTextField(
            controller: _note,
            minLines: 2,
            maxLines: 3,
            label: diff != null && diff != 0 ? l.shiftDiffReasonLabel : l.shiftNoteOptional,
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
          ),
          const SizedBox(height: DdSpace.s4),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            shape: const Border(),
            collapsedShape: const Border(),
            title: Text(l.shiftCollectionAtClose, style: t.bodyStrong.copyWith(color: c.textPrimary)),
            subtitle: Text(
              _collection > 0
                  ? l.shiftCollectionSummary(Money.format(_collection), Money.format((counted ?? 0) - _collection))
                  : l.shiftCollectionHint,
              style: t.bodySm.copyWith(color: c.textTertiary),
            ),
            children: [
              MoneyField(
                key: const ValueKey('close_collection'),
                label: l.shiftCollectionAmount,
                controller: _collectionCtl,
                onChanged: (v) => setState(() => _collection = v ?? 0),
              ),
              const SizedBox(height: DdSpace.s8),
              Align(
                alignment: Alignment.centerLeft,
                child: ShiftButton(
                  variant: ShiftButtonVariant.ghost,
                  size: DdButtonSize.sm,
                  label: l.shiftCollectAll,
                  onPressed: counted == null || counted <= 0
                      ? null
                      : () => setState(() {
                          _collection = counted;
                          _collectionCtl.text = Money.toInput(counted);
                        }),
                ),
              ),
              const SizedBox(height: DdSpace.s8),
            ],
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: DdSpace.s8),
              child: Text(_error!, style: t.bodySm.copyWith(color: c.dangerText)),
            ),
        ],
      ),
    );

    final footer = Container(
      padding: const EdgeInsets.fromLTRB(DdSpace.s24, DdSpace.s12, DdSpace.s24, DdSpace.s16),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: c.borderSubtle))),
      child: Row(
        children: [
          if (size.width >= 600) ...[
            const _Kbd('Ctrl'),
            const SizedBox(width: DdSpace.s4),
            const _Kbd('Enter'),
          ],
          const Spacer(),
          Flexible(
            flex: 4,
            child: OverflowBar(
              alignment: MainAxisAlignment.end,
              overflowAlignment: OverflowBarAlignment.end,
              spacing: DdSpace.s8,
              overflowSpacing: DdSpace.s8,
              children: [
                ShiftButton(
                  variant: ShiftButtonVariant.ghost,
                  label: l.commonCancel,
                  onPressed: _busy ? null : () => Navigator.pop(context, false),
                ),
                ShiftButton(
                  key: const ValueKey('close_submit'),
                  variant: ShiftButtonVariant.primary,
                  icon: DdIcons.clock,
                  loading: _busy,
                  label: l.shiftCloseAction,
                  onPressed: () => _submit(expected),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.enter, control: true): () => _submit(expected)},
      child: LayoutBuilder(
        builder: (context, box) {
          final twoCols = box.maxWidth >= 900;
          final Widget body = twoCols
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(DdSpace.s24, DdSpace.s8, DdSpace.s20, DdSpace.s16),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: count),
                      ),
                    ),
                    SizedBox(
                      width: 352,
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(0, DdSpace.s8, DdSpace.s24, DdSpace.s16),
                        child: panel,
                      ),
                    ),
                  ],
                )
              : SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(DdSpace.s24, DdSpace.s8, DdSpace.s24, DdSpace.s16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [...count, const SizedBox(height: DdSpace.s16), panel],
                  ),
                );
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Flexible(child: body),
              // On phones the summary scrolls away behind the denomination
              // list, so the running total stays pinned above the buttons.
              if (!twoCols && (size.height < 900 || size.width < 600))
                Container(
                  key: const ValueKey('close_sticky_total'),
                  padding: const EdgeInsets.symmetric(horizontal: DdSpace.s24, vertical: DdSpace.s8),
                  decoration: BoxDecoration(
                    color: c.surface,
                    border: Border(top: BorderSide(color: c.borderSubtle)),
                  ),
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: DdSpace.s12,
                    runSpacing: DdSpace.s2,
                    children: [
                      Text(
                        l.shiftCountedValue(counted == null ? '—' : Money.format(counted)),
                        style: t.bodyStrong.copyWith(color: c.textPrimary),
                      ),
                      if (diff != null)
                        Text(
                          diff == 0
                              ? l.shiftNoDifference
                              : '${diff < 0 ? l.shiftShortageLower : l.shiftSurplusLower} ${Money.format(diff.abs())}',
                          style: t.bodySm.copyWith(color: diffColor, fontWeight: FontWeight.w600),
                        ),
                    ],
                  ),
                ),
              footer,
            ],
          );
        },
      ),
    );
  }
}

/// `dd-kbd` hotkey chip.
class _Kbd extends StatelessWidget {
  const _Kbd(this.label);
  final String label;

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: DdSpace.s6, vertical: DdSpace.s2),
      decoration: BoxDecoration(
        color: c.surface2,
        borderRadius: DdRadius.borderXs,
        border: Border.all(color: c.borderDefault),
      ),
      child: Text(label, style: context.dd.type.caption.copyWith(color: c.textTertiary)),
    );
  }
}

/// One denomination (`pm-denom`): the note on the left, «= sum» under it,
/// the piece count on the right; the focused row gets a primary border.
class _DenominationRow extends StatefulWidget {
  const _DenominationRow({
    super.key,
    required this.denomination,
    required this.controller,
    required this.onChanged,
    this.autofocus = false,
  });

  final int denomination;
  final TextEditingController controller;
  final ValueChanged<int> onChanged;
  final bool autofocus;

  @override
  State<_DenominationRow> createState() => _DenominationRowState();
}

class _DenominationRowState extends State<_DenominationRow> {
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
  }

  void _onFocus() => setState(() {});

  @override
  void dispose() {
    _focus.removeListener(_onFocus);
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final DdColors c = context.dd.colors;
    final DdType t = context.dd.type;
    final d = widget.denomination;
    final n = int.tryParse(widget.controller.text) ?? 0;
    final focused = _focus.hasFocus;
    return Container(
      padding: const EdgeInsets.fromLTRB(DdSpace.s16, DdSpace.s6, DdSpace.s6, DdSpace.s6),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: DdRadius.borderLg,
        border: Border.all(color: focused ? c.primary : c.borderDefault),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(Money.format(d, withSymbol: false), style: t.numericStrong.copyWith(color: c.textPrimary)),
                Text(
                  n == 0 ? ' ' : '= ${Money.format(d * n, withSymbol: false)}',
                  style: t.bodySm.copyWith(
                    color: c.textTertiary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: DdSpace.s8),
          SizedBox(
            width: 96,
            child: TextField(
              controller: widget.controller,
              focusNode: _focus,
              autofocus: widget.autofocus,
              textAlign: TextAlign.right,
              style: t.numericStrong.copyWith(color: c.textPrimary),
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.next,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(5)],
              decoration: InputDecoration(
                isDense: true,
                hintText: '0',
                hintStyle: t.numericStrong.copyWith(color: c.textDisabled),
                suffixText: context.l10n.unitPcs,
                suffixStyle: t.bodySm.copyWith(color: c.textTertiary),
              ),
              onChanged: (v) => widget.onChanged(int.tryParse(v) ?? 0),
            ),
          ),
        ],
      ),
    );
  }
}

enum _ParkedChoice { open, closeAnyway }

/// POS-42 «Проверки» (canvas pos-m/POS-42-close-shift-checks): the till
/// still has parked receipts.
class _ParkedCheckDialog extends StatelessWidget {
  const _ParkedCheckDialog({required this.parked});
  final List<ParkedCart> parked;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final dd = context.dd;
    final total = parked.fold<int>(0, (s, p) => s + p.grossTotal);
    const shown = 3;
    final lines = [
      for (final p in parked.take(shown))
        [
          formatTime(p.createdAt),
          if (p.cashierName != null) p.cashierName!,
          if (p.note != null) p.note!,
          Money.format(p.grossTotal),
        ].join(' · '),
      if (parked.length > shown) l.shiftCheckParkedMore('${parked.length - shown}'),
    ];
    return AlertDialog(
      key: const ValueKey('close_parked_check'),
      title: Text(l.shiftCheckTitle, style: dd.type.heading2.copyWith(color: dd.colors.textPrimary)),
      content: SizedBox(
        width: DdSizesTokens.dialogMd - 2 * DdSpace.s24,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DdBanner(
              variant: DdBannerVariant.warning,
              title: l.shiftCheckParked('${parked.length}', Money.format(total)),
              message: [...lines, l.shiftCheckParkedHint].join('\n'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l.commonCancel)),
        OutlinedButton(
          key: const ValueKey('close_open_parked'),
          onPressed: () => Navigator.pop(context, _ParkedChoice.open),
          child: Text(l.shiftOpenParked),
        ),
        FilledButton(
          key: const ValueKey('close_anyway'),
          onPressed: () => Navigator.pop(context, _ParkedChoice.closeAnyway),
          child: Text(l.shiftCloseAnyway),
        ),
      ],
    );
  }
}
