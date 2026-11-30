import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database.dart';
import '../../core/money.dart';
import '../../core/providers.dart';
import '../../core/design/design.dart';
import '../../core/widgets/pickers.dart';
import '../../core/widgets/widgets.dart';
import '../../domain/pricing.dart';
import '../../l10n/l10n.dart';
import '../customers/crm_ui.dart';

Future<void> showPromoSimulator(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  if (size.width < 700) {
    return Navigator.of(context).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text(context.l10n.mktSimTitle)),
          body: const PromoSimulator(),
        ),
      ),
    );
  }
  return showFormDialog<void>(context, title: context.l10n.mktSimTitle, width: 860, child: const PromoSimulator());
}

class _SimLine {
  _SimLine(this.product, double qty) : qty = TextEditingController(text: Qty.format(qty));
  final Product product;
  final TextEditingController qty;
  final key = UniqueKey().toString();
  double get value => double.tryParse(qty.text.replaceAll(',', '.')) ?? 0;
}

/// Runs the real PricingEngine with currently active promotions on a sample
/// cart, so the owner sees which discount wins (D-008: no stacking per line).
class PromoSimulator extends ConsumerStatefulWidget {
  const PromoSimulator({super.key});
  @override
  ConsumerState<PromoSimulator> createState() => _PromoSimulatorState();
}

class _PromoSimulatorState extends ConsumerState<PromoSimulator> {
  final _lines = <_SimLine>[];
  final _customerPct = TextEditingController();
  final _code = TextEditingController();
  List<PromoRule>? _rules;
  Object? _loadError;

  @override
  void initState() {
    super.initState();
    _loadRules();
  }

  Future<void> _loadRules() async {
    try {
      final r = await ref.read(saleServiceProvider).activePromotions();
      if (mounted) setState(() => _rules = r);
    } catch (e) {
      if (mounted) setState(() => _loadError = e);
    }
  }

  @override
  void dispose() {
    for (final l in _lines) {
      l.qty.dispose();
    }
    _customerPct.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final p = await pickProduct(context, title: context.l10n.mktSimAddProductTitle);
    if (p == null) return;
    setState(() {
      final existing = _lines.where((l) => l.product.id == p.id).firstOrNull;
      if (existing != null) {
        existing.qty.text = Qty.format(existing.value + 1);
      } else {
        _lines.add(_SimLine(p, 1));
      }
    });
  }

  /// Customer discount as typed; null when invalid (not a number or > 100).
  double? get _customerPercent {
    final t = _customerPct.text.trim().replaceAll(',', '.');
    if (t.isEmpty) return 0;
    final v = double.tryParse(t);
    if (v == null || v < 0 || v > 100) return null;
    return v;
  }

  void _removeLine(_SimLine l) {
    setState(() => _lines.remove(l));
    // The TextField still holds the controller until this frame is built.
    WidgetsBinding.instance.addPostFrameCallback((_) => l.qty.dispose());
  }

  PricingResult? _compute() {
    final rules = _rules;
    if (rules == null || _lines.isEmpty) return null;
    return PricingEngine.price(
      lines: [
        for (final l in _lines)
          if (l.value > 0)
            PricingLine(
              key: l.key,
              productId: l.product.id,
              categoryId: l.product.categoryId,
              qty: l.value,
              unitPrice: l.product.price,
              vatPercent: l.product.vatPercent,
            ),
      ],
      promotions: rules,
      customerDiscountPercent: _customerPercent ?? 0,
      promoCode: _code.text.trim().isEmpty ? null : _code.text.trim(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    if (_loadError != null) return ErrorView(error: _loadError!, onRetry: _loadRules);
    if (_rules == null) return const SizedBox(height: 200, child: LoadingView());
    final res = _compute();
    final s = context.l10n;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(DdSpace.s24, DdSpace.s4, DdSpace.s24, DdSpace.s24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(s.mktSimIntro('${_rules!.length}'), style: dd.type.bodySm.copyWith(color: c.textTertiary)),
          const SizedBox(height: DdSpace.s16),
          // `crm-simbar`: customer discount, promo code, add product
          LayoutBuilder(
            builder: (context, box) {
              final addBtn = OutlinedButton.icon(
                autofocus: true,
                onPressed: _add,
                icon: const DdIcon(DdIcons.plus),
                label: Text(s.mktSimAddProduct),
              );
              final pct = TextField(
                controller: _customerPct,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                decoration: InputDecoration(
                  labelText: s.mktSimCustomerDiscount,
                  suffixText: '%',
                  errorText: _customerPercent == null ? s.mktSim0To100 : null,
                ),
                onChanged: (_) => setState(() {}),
              );
              final code = TextField(
                controller: _code,
                textCapitalization: TextCapitalization.characters,
                style: dd.type.mono.copyWith(color: c.textPrimary),
                decoration: InputDecoration(labelText: s.mktTypePromoCode),
                onChanged: (_) => setState(() {}),
              );
              // Phones: full-width button, both inputs share one row instead of
              // two half-empty 200px fields stacked under each other.
              if (box.maxWidth < 520) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    addBtn,
                    const SizedBox(height: DdSpace.s12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: pct),
                        const SizedBox(width: DdSpace.s8),
                        Expanded(child: code),
                      ],
                    ),
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: pct),
                  const SizedBox(width: DdSpace.s12),
                  Expanded(child: code),
                  const SizedBox(width: DdSpace.s12),
                  Padding(
                    padding: const EdgeInsets.only(top: DdSpace.s4),
                    child: addBtn,
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: DdSpace.s16),
          if (_lines.isEmpty)
            CrmListCard(
              child: CrmEmpty(icon: DdIcons.cart, title: s.mktSimEmptyTitle, message: s.mktSimEmptyMessage),
            )
          else ...[
            CrmListCard(
              child: LayoutBuilder(
                builder: (context, box) {
                  final wide = box.maxWidth >= 520;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (wide)
                        CrmTableHead(
                          cols: [
                            CrmCol(s.commonProduct, flex: 3),
                            CrmCol(s.mktSimQtyShort, width: 120),
                            CrmCol(s.commonAmount, width: 132, numeric: true),
                            const CrmCol('', width: 56),
                          ],
                        ),
                      for (final l in _lines)
                        Container(
                          decoration: l == _lines.last
                              ? null
                              : BoxDecoration(
                                  border: Border(bottom: BorderSide(color: c.borderSubtle)),
                                ),
                          child: _lineRow(l, res?.byKey(l.key), wide),
                        ),
                    ],
                  );
                },
              ),
            ),
            if (res != null) ...[const SizedBox(height: DdSpace.s16), _summary(res)],
          ],
        ],
      ),
    );
  }

  Widget _lineRow(_SimLine l, PricedLine? pl, bool wide) {
    final s = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l.product.name, style: dd.type.bodyStrong.copyWith(color: c.textPrimary)),
        Text(
          s.mktSimPricePer(Money.format(l.product.price), Qty.unitLabel(l.product.unit, s)),
          style: dd.type.caption.copyWith(color: c.textTertiary, fontWeight: FontWeight.w400),
        ),
        if (pl != null && (pl.autoDiscount > 0 || pl.orderDiscount > 0)) ...[
          const SizedBox(height: DdSpace.s4),
          Wrap(
            spacing: DdSpace.s4,
            runSpacing: DdSpace.s4,
            children: [
              if (pl.autoDiscount > 0)
                DdBadge(label: '−${Money.format(pl.autoDiscount)} · ${pl.autoReason ?? ''}', tone: DdTone.primary),
              if (pl.orderDiscount > 0)
                DdBadge(label: s.mktSimOrderShare(Money.format(pl.orderDiscount)), tone: DdTone.info),
            ],
          ),
        ],
        if (l.value <= 0) Text(s.mktSimQtyPositive, style: dd.type.caption.copyWith(color: c.dangerText)),
      ],
    );
    final qty = SizedBox(
      width: 96,
      child: TextField(
        controller: l.qty,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
        style: dd.type.numeric.copyWith(color: c.textPrimary),
        decoration: InputDecoration(labelText: s.mktSimQtyShort, suffixText: Qty.unitLabel(l.product.unit, s)),
        onChanged: (_) => setState(() {}),
      ),
    );
    final total = Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (pl != null && pl.discount > 0)
          Text(
            Money.format(pl.line.gross),
            style: dd.type.caption.copyWith(
              color: c.textTertiary,
              decoration: TextDecoration.lineThrough,
              fontFeatures: crmTabular,
            ),
          ),
        Text(Money.format(pl?.total ?? 0), style: dd.type.numericStrong.copyWith(color: c.textPrimary)),
      ],
    );
    final remove = IconButton(tooltip: s.mktRemove, icon: const DdIcon(DdIcons.x), onPressed: () => _removeLine(l));
    if (wide) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: DdSpace.s8),
        child: Row(
          children: [
            Expanded(
              flex: 3,
              child: Padding(
                padding: const EdgeInsetsDirectional.only(start: DdSpace.s16),
                child: info,
              ),
            ),
            SizedBox(
              width: 120,
              child: Padding(
                padding: const EdgeInsetsDirectional.only(start: DdSpace.s12),
                child: Align(alignment: AlignmentDirectional.centerStart, child: qty),
              ),
            ),
            SizedBox(
              width: 132,
              child: Padding(
                padding: const EdgeInsetsDirectional.only(end: DdSpace.s12),
                child: total,
              ),
            ),
            SizedBox(width: 56, child: Center(child: remove)),
          ],
        ),
      );
    }
    // Phones: product info on top, quantity and total below.
    return Padding(
      padding: const EdgeInsets.fromLTRB(DdSpace.s16, DdSpace.s8, DdSpace.s4, DdSpace.s12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: info),
              remove,
            ],
          ),
          const SizedBox(height: DdSpace.s4),
          Padding(
            padding: const EdgeInsetsDirectional.only(end: DdSpace.s12),
            child: Row(children: [qty, const Spacer(), total]),
          ),
        ],
      ),
    );
  }

  Widget _summary(PricingResult res) {
    final dd = context.dd;
    final c = dd.colors;
    final code = res.promoCodeValid;
    final s = context.l10n;
    // `crm-simtot`: subtotal, discount, total to pay.
    final totals = CrmInset(
      padding: const EdgeInsets.all(DdSpace.s16),
      radius: DdRadius.borderLg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CrmKv(label: s.mktSimSubtotal, value: Money.format(res.subtotal)),
          CrmKv(label: s.commonDiscount, value: '−${Money.format(res.discountTotal)}', valueColor: c.successText),
          Container(
            margin: const EdgeInsets.only(top: DdSpace.s8),
            padding: const EdgeInsets.symmetric(vertical: DdSpace.s8),
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: c.borderDefault),
                bottom: BorderSide(color: c.borderDefault),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(s.mktSimToPay, style: dd.type.heading3.copyWith(color: c.textPrimary)),
                ),
                Text(Money.format(res.total), style: dd.type.kpiSm.copyWith(color: c.textPrimary)),
              ],
            ),
          ),
          if (code != null) ...[
            const SizedBox(height: DdSpace.s8),
            CrmIconText(
              icon: code ? DdIcons.check : DdIcons.x,
              text: code ? s.mktSimCodeAccepted : s.mktSimCodeRejected,
              color: code ? c.successText : c.dangerText,
            ),
          ],
        ],
      ),
    );
    final applied = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CrmSectionTitle(s.mktSimApplied),
        const SizedBox(height: DdSpace.s8),
        if (res.appliedPromotions.isEmpty)
          Text(s.mktSimNone, style: dd.type.bodySm.copyWith(color: c.textTertiary))
        else
          Wrap(
            spacing: DdSpace.s6,
            runSpacing: DdSpace.s6,
            children: [for (final a in res.appliedPromotions) DdBadge(label: a, tone: DdTone.success)],
          ),
      ],
    );
    // `crm-simres`: applied promotions left, totals right (312) when wide.
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth < 720) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              totals,
              const SizedBox(height: DdSpace.s16),
              applied,
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: applied),
            const SizedBox(width: DdSpace.s24),
            SizedBox(width: 312, child: totals),
          ],
        );
      },
    );
  }
}
