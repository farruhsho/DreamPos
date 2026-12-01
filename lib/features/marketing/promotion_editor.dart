import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database.dart';
import '../../core/money.dart';
import '../../core/providers.dart';
import '../../core/design/design.dart';
import '../../core/widgets/pickers.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../customers/crm_ui.dart';
import '../../modules/m11_marketing/data/marketing_repo.dart';
import 'promo_simulator.dart';
import 'promotions_tab.dart' show promoStatusPill;
import '../../modules/m11_marketing/domain/promotion_logic.dart';

Future<String?> showPromotionEditor(BuildContext context, {Promotion? promotion, bool duplicate = false}) {
  return showFormDialog<String>(
    context,
    title: promotion == null || duplicate ? context.l10n.mktNewPromo : context.l10n.mktEditPromo,
    width: DdSizesTokens.dialogLg,
    child: PromotionEditor(promotion: promotion, duplicate: duplicate),
  );
}

class PromotionEditor extends ConsumerStatefulWidget {
  const PromotionEditor({super.key, this.promotion, this.duplicate = false});
  final Promotion? promotion;
  final bool duplicate;

  @override
  ConsumerState<PromotionEditor> createState() => _PromotionEditorState();
}

class _PromotionEditorState extends ConsumerState<PromotionEditor> {
  final _form = GlobalKey<FormState>();
  late final PromoDraft d = () {
    final p = widget.promotion;
    if (p == null) return PromoDraft();
    final draft = PromoDraft.from(p);
    if (widget.duplicate) {
      draft
        ..id = null
        ..name = L.current
            .mktCopyName(p.name) // initState-safe (no inherited lookup)
        ..code = null
        ..isActive = false;
    }
    return draft;
  }();
  late final _name = TextEditingController(text: d.name);
  late final _percent = TextEditingController(text: d.percent == null ? '' : _fmt(d.percent!));
  late final _amount = TextEditingController(text: d.amount == null ? '' : Money.toInput(d.amount!));
  late final _minOrder = TextEditingController(text: d.minOrderTotal == 0 ? '' : Money.toInput(d.minOrderTotal));
  late final _code = TextEditingController(text: d.code);
  late final _buy = TextEditingController(text: '${d.buyQty}');
  late final _get = TextEditingController(text: '${d.getQty}');
  String? _productName;
  String? _error;
  bool _saving = false;

  static String _fmt(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : '$v';

  @override
  void initState() {
    super.initState();
    if (d.targetId != null && d.type != 'percent_category') _loadProductName(d.targetId!);
  }

  Future<void> _loadProductName(String id) async {
    final db = ref.read(databaseProvider);
    final p = await (db.select(db.products)..where((t) => t.id.equals(id))).getSingleOrNull();
    if (mounted) setState(() => _productName = p?.name ?? context.l10n.mktProductDeleted);
  }

  @override
  void dispose() {
    for (final c in [_name, _percent, _amount, _minOrder, _code, _buy, _get]) {
      c.dispose();
    }
    super.dispose();
  }

  void _setType(String t) {
    setState(() {
      final wasCategory = d.type == 'percent_category';
      final isCategory = t == 'percent_category';
      if (wasCategory != isCategory) {
        d.targetId = null;
        _productName = null;
      }
      d.type = t;
      _error = null;
    });
  }

  void _collect() {
    d
      ..name = _name.text
      ..percent = double.tryParse(_percent.text.trim().replaceAll(',', '.'))
      ..amount = Money.parse(_amount.text)
      ..minOrderTotal = Money.parse(_minOrder.text) ?? 0
      ..code = normalizePromoCode(_code.text)
      ..buyQty = int.tryParse(_buy.text.trim()) ?? 0
      ..getQty = int.tryParse(_get.text.trim()) ?? 0;
  }

  Future<void> _save() async {
    // Guard before any await so a double Enter cannot create two promotions.
    if (_saving) return;
    _form.currentState!.validate();
    _collect();
    // Fast synchronous check for an immediate message; code uniqueness and
    // the full validation are re-checked by the repo inside a transaction.
    final err = validatePromo(d);
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final repo = ref.read(marketingRepoProvider);
    try {
      final id = await repo.savePromotion(d, userId: ref.read(sessionProvider)!.user.id);
      if (mounted) Navigator.pop(context, id);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = errorText(e);
        });
      }
    }
  }

  Future<void> _pickDate(bool start) async {
    final now = DateTime.now();
    final initial = (start ? d.startDay : d.endDay) ?? (start ? now : (d.startDay ?? now).add(const Duration(days: 7)));
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(now.year - 2),
      lastDate: DateTime(now.year + 5),
      helpText: start ? context.l10n.mktStartDate : context.l10n.mktLastDay,
    );
    if (picked == null) return;
    setState(() {
      if (start) {
        d.startDay = picked;
      } else {
        d.endDay = picked;
      }
      _error = null;
    });
  }

  Future<void> _pickProduct() async {
    final p = await pickProduct(context, title: context.l10n.mktPromoProduct);
    if (p == null) return;
    setState(() {
      d.targetId = p.id;
      _productName = p.name;
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final dd = context.dd;
    final col = dd.colors;
    final status = promoStatus(isActive: d.isActive, startsAt: d.startsAt, endsAt: d.endsAt, now: DateTime.now());
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter, control: true): _save,
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): _save,
      },
      // Own focus scope under the shortcuts: a click outside a text field
      // moves the focus to this scope, so Ctrl+S / Ctrl+Enter still reach
      // the shortcuts above it.
      child: FocusScope(
        child: Form(
        key: _form,
        child: CrmDialogBody(
          footer: [
            TextButton(onPressed: () => Navigator.pop(context), child: Text(l.commonCancel)),
            FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: _saving ? const CrmSpinner() : const DdIcon(DdIcons.check),
              label: Text(d.id == null ? l.commonCreate : l.commonSave),
            ),
          ],
          children: [
            LayoutBuilder(
              builder: (context, box) {
                final form = Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Align(alignment: AlignmentDirectional.centerStart, child: promoStatusPill(status, l)),
                    const SizedBox(height: DdSpace.s16),
                    _pair(
                      DdTextField(
                        label: l.mktNameLabel,
                        controller: _name,
                        autofocus: true,
                        hint: l.mktNameHint,
                        validator: (v) => (v ?? '').trim().isEmpty ? l.mktEnterName : null,
                        onSubmitted: (_) => _save(),
                      ),
                      DdField(
                        label: l.mktPromoType,
                        child: DropdownButtonFormField<String>(
                          initialValue: d.type,
                          isExpanded: true,
                          items: [
                            for (final ty in promoTypes) DropdownMenuItem(value: ty, child: Text(promoTypeLabel(ty, l))),
                          ],
                          onChanged: (v) => _setType(v!),
                        ),
                      ),
                    ),
                    const SizedBox(height: DdSpace.s16),
                    ..._typeFields(),
                    const SizedBox(height: DdSpace.s16),
                    CrmFormSection(
                      title: l.mktValidityPeriod,
                      child: _pair(
                        _dateBox(
                          l.mktDateFrom,
                          d.startDay,
                          () => _pickDate(true),
                          () => setState(() => d.startDay = null),
                        ),
                        _dateBox(l.mktDateTo, d.endDay, () => _pickDate(false), () => setState(() => d.endDay = null)),
                      ),
                    ),
                    const SizedBox(height: DdSpace.s8),
                    // `dd-list-item` with a trailing switch
                    InkWell(
                      borderRadius: DdRadius.borderMd,
                      onTap: () => setState(() => d.isActive = !d.isActive),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: DdSpace.s8),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(l.mktPromoEnabled, style: dd.type.bodyStrong.copyWith(color: col.textPrimary)),
                                  Text(
                                    l.mktStatusLine(status.labelIn(l)),
                                    style: dd.type.bodySm.copyWith(color: col.textTertiary),
                                  ),
                                ],
                              ),
                            ),
                            DdSwitch(value: d.isActive, onChanged: (v) => setState(() => d.isActive = v)),
                          ],
                        ),
                      ),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: DdSpace.s8),
                      DdBanner(variant: DdBannerVariant.danger, message: _error!),
                    ],
                  ],
                );
                // «Как сработает»: the type help and a test on a receipt.
                final side = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CrmSectionTitle(l.mktPromoType),
                    const SizedBox(height: DdSpace.s8),
                    Text(promoTypeHelp(d.type, l), style: dd.type.bodySm.copyWith(color: col.textSecondary)),
                    const SizedBox(height: DdSpace.s12),
                    OutlinedButton.icon(
                      onPressed: () => showPromoSimulator(context),
                      icon: const DdIcon(DdIcons.calculator, size: DdSizesTokens.iconSm),
                      label: Text(l.mktTestOnReceipt),
                    ),
                  ],
                );
                if (box.maxWidth < 600) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      form,
                      const SizedBox(height: DdSpace.s16),
                      CrmInset(child: side),
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: form),
                    const SizedBox(width: DdSpace.s24),
                    Container(
                      width: 240,
                      padding: const EdgeInsets.only(left: DdSpace.s24),
                      decoration: BoxDecoration(
                        border: Border(left: BorderSide(color: col.borderSubtle)),
                      ),
                      child: side,
                    ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
      ),
    );
  }

  /// Two fields side by side on wide dialogs, stacked on phones.
  Widget _pair(Widget a, Widget b) => MediaQuery.sizeOf(context).width >= 560
      ? Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: a),
            const SizedBox(width: DdSpace.s12),
            Expanded(child: b),
          ],
        )
      : Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            a,
            const SizedBox(height: DdSpace.s12),
            b,
          ],
        );

  Widget _dateBox(String label, DateTime? value, VoidCallback onTap, VoidCallback onClear) => DdField(
    label: label,
    child: InkWell(
      onTap: onTap,
      borderRadius: DdRadius.borderMd,
      child: InputDecorator(
        decoration: InputDecoration(
          suffixIcon: value == null
              ? const CrmFieldIcon(DdIcons.calendar)
              : IconButton(tooltip: context.l10n.commonClear, icon: const DdIcon(DdIcons.x), onPressed: onClear),
        ),
        child: Text(value == null ? context.l10n.mktUnlimited : formatDate(value)),
      ),
    ),
  );

  List<Widget> _typeFields() {
    final fields = <Widget>[];
    final dd = context.dd;
    final type = d.type;
    final l = context.l10n;

    if (type == 'promo_code') {
      fields.addAll([
        DdTextField(
          label: l.mktPromoCodeLabel,
          controller: _code,
          textCapitalization: TextCapitalization.characters,
          inputFormatters: [
            // Deny whitespace with the stock formatter (it keeps the selection
            // valid); a custom replaceAll changed the length and crashed.
            FilteringTextInputFormatter.deny(RegExp(r'\s')),
            TextInputFormatter.withFunction((o, n) => n.copyWith(text: n.text.toUpperCase())),
          ],
          hint: 'SALE10',
          prefixIcon: const CrmFieldIcon(DdIcons.ticket),
          validator: (v) => (v ?? '').trim().length < 3 ? l.mktMin3Chars : null,
          onSubmitted: (_) => _save(),
        ),
        const SizedBox(height: DdSpace.s12),
        Wrap(
          spacing: DdSpace.s12,
          runSpacing: DdSpace.s8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(l.mktDiscountColon, style: dd.type.body.copyWith(color: dd.colors.textSecondary)),
            SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: [
                const ButtonSegment(value: true, label: Text('%')),
                ButtonSegment(value: false, label: Text(l.mktAmountIn(Money.currency.symbol))),
              ],
              selected: {d.percentMode},
              onSelectionChanged: (s) => setState(() => d.percentMode = s.first),
            ),
          ],
        ),
        const SizedBox(height: DdSpace.s12),
      ]);
    }

    if (promoTypeHasTarget(type)) {
      if (type == 'percent_category') {
        final cats = ref.watch(categoriesListProvider);
        fields.add(
          cats.when(
            loading: () => const LinearProgressIndicator(),
            error: (e, _) => Text(errorText(e)),
            data: (list) => list.isEmpty
                ? DdBanner(variant: DdBannerVariant.warning, message: l.mktCreateCategoriesFirst)
                : DdField(
                    label: l.mktCategoryLabel,
                    child: DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: list.any((c) => c.id == d.targetId) ? d.targetId : null,
                      items: [for (final c in list) DropdownMenuItem(value: c.id, child: Text(c.name))],
                      onChanged: (v) => setState(() => d.targetId = v),
                    ),
                  ),
          ),
        );
      } else {
        fields.add(
          DdField(
            label: l.mktProductLabel,
            child: InkWell(
              onTap: _pickProduct,
              borderRadius: DdRadius.borderMd,
              child: InputDecorator(
                decoration: const InputDecoration(suffixIcon: CrmFieldIcon(DdIcons.search)),
                child: Text(_productName ?? l.mktPickProduct, overflow: TextOverflow.ellipsis),
              ),
            ),
          ),
        );
      }
      fields.add(const SizedBox(height: DdSpace.s12));
    }

    if (type == 'buy_x_get_y') {
      final buy = int.tryParse(_buy.text) ?? 0;
      final get = int.tryParse(_get.text) ?? 0;
      fields.addAll([
        Row(
          children: [
            Expanded(
              child: DdTextField(
                label: l.mktBuyQty,
                controller: _buy,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                validator: (v) => (int.tryParse(v ?? '') ?? 0) < 1 ? l.mktMin1 : null,
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(width: DdSpace.s12),
            Expanded(
              child: DdTextField(
                label: l.mktGetQty,
                controller: _get,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                validator: (v) => (int.tryParse(v ?? '') ?? 0) < 1 ? l.mktMin1 : null,
                onChanged: (_) => setState(() {}),
              ),
            ),
          ],
        ),
        if (buy > 0 && get > 0)
          Padding(
            padding: const EdgeInsets.only(top: DdSpace.s8),
            child: Text(
              l.mktBuyGetPreview('${buy + get}', '$get'),
              style: dd.type.bodySm.copyWith(color: dd.colors.textTertiary),
            ),
          ),
      ]);
      return fields;
    }

    final usesPercent = type == 'promo_code' ? d.percentMode : promoTypeIsPercent(type);
    final valueField = usesPercent
        ? DdTextField(
            label: l.mktDiscountLabel,
            controller: _percent,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
            suffixText: '%',
            validator: (v) {
              final p = double.tryParse((v ?? '').trim().replaceAll(',', '.'));
              if (p == null) return l.mktEnterPercent;
              if (p <= 0 || p > 100) return l.mktPercentRangeShort;
              return null;
            },
            onSubmitted: (_) => _save(),
          )
        : MoneyField(
            key: const ValueKey('amount'),
            label: l.mktDiscountAmountLabel,
            controller: _amount,
            required: true,
            allowZero: false,
            onSubmitted: (_) => _save(),
          );
    if (promoTypeHasMinOrder(type)) {
      fields.add(
        _pair(
          valueField,
          MoneyField(
            label: l.mktMinOrderLabel,
            controller: _minOrder,
            helper: l.mktMinOrderHelper,
            onSubmitted: (_) => _save(),
          ),
        ),
      );
    } else {
      fields.add(valueField);
    }
    return fields;
  }
}
