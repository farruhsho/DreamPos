// New warranty claim: by receipt number (pick the sold item) or manually
// (product + customer), serial number and problem description.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database.dart';
import '../doc_number_sql.dart';
import '../../core/money.dart';
import '../../core/providers.dart';
import '../../core/design/design.dart';
import '../../core/widgets/pickers.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../customers/crm_ui.dart';
import 'warranty_logic.dart';
import 'warranty_repository.dart';

Future<WarrantyClaim?> showNewClaim(BuildContext context, {String? receipt}) {
  if (context.isCompact) {
    return Navigator.of(context).push<WarrantyClaim>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text(context.l10n.warrantyNewClaimTitle)),
          body: NewClaimForm(initialReceipt: receipt),
        ),
      ),
    );
  }
  return showFormDialog<WarrantyClaim>(
    context,
    title: context.l10n.warrantyNewClaimTitle,
    width: DdSizesTokens.dialogLg,
    child: NewClaimForm(initialReceipt: receipt),
  );
}

class NewClaimForm extends ConsumerStatefulWidget {
  const NewClaimForm({super.key, this.initialReceipt});
  final String? initialReceipt;

  @override
  ConsumerState<NewClaimForm> createState() => _NewClaimFormState();
}

class _NewClaimFormState extends ConsumerState<NewClaimForm> {
  int _mode = 0; // 0 = by receipt, 1 = manual
  late final _receipt = TextEditingController(text: widget.initialReceipt ?? '');
  final _serial = TextEditingController();
  final _problem = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  SaleLookup? _sale;
  String? _lookupError;
  bool _looking = false;
  SaleItem? _item;
  Product? _product;
  Customer? _customer;
  bool _busy = false;
  bool _triedSubmit = false;

  @override
  void initState() {
    super.initState();
    if ((widget.initialReceipt ?? '').isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _lookup());
    }
  }

  @override
  void dispose() {
    _receipt.dispose();
    _serial.dispose();
    _problem.dispose();
    super.dispose();
  }

  int _lookupSeq = 0;

  Future<void> _lookup() async {
    final n = parseDocNo(_receipt.text);
    if (n == null) {
      setState(() => _lookupError = context.l10n.warrantyEnterReceiptDigits);
      return;
    }
    final seq = ++_lookupSeq; // only the latest lookup may update the form
    setState(() {
      _looking = true;
      _lookupError = null;
    });
    try {
      final r = await ref.read(warrantyRepositoryProvider).findSale(n.number, code: n.code);
      if (!mounted || seq != _lookupSeq) return;
      final selectable = r == null ? const <SaleItem>[] : r.items.where((i) => _itemBlock(r, i) == null).toList();
      setState(() {
        _looking = false;
        _sale = r;
        _lookupError = r == null ? context.l10n.warrantyReceiptNotFound(docNo(n.number, n.code)) : null;
        _item = selectable.length == 1 ? selectable.first : null;
        _customer = r?.customer ?? _customer;
      });
    } catch (e) {
      if (mounted && seq == _lookupSeq) {
        setState(() => _looking = false);
        showError(context, e);
      }
    }
  }

  /// Why an item of the found receipt cannot be taken on warranty.
  String? _itemBlock(SaleLookup s, SaleItem it) {
    if (s.sale.status == 'voided') return context.l10n.warrantyBlockVoided;
    if (it.returnedQty >= it.qty - 1e-9) return context.l10n.warrantyBlockReturned;
    return null;
  }

  DateTime? get _until => _mode == 0 ? _item?.warrantyUntil : null;

  /// Expired / missing warranty and duplicate open claim need a confirmation.
  Future<bool> _confirmWarnings() async {
    if (_mode != 0) return true;
    final state = warrantyState(_until, DateTime.now());
    if (state != WarrantyState.active) {
      final ok = await confirm(
        context,
        title: state == WarrantyState.expired ? context.l10n.warrantyExpiredTitle : context.l10n.warrantyNotSetTitle,
        message: context.l10n.warrantyPaidRepairQuestion,
        ok: context.l10n.warrantyAccept,
      );
      if (!ok || !mounted) return false;
    }
    final dup = await ref.read(warrantyRepositoryProvider).openClaimFor(_item!.id);
    if (dup != null && mounted) {
      return confirm(
        context,
        title: context.l10n.warrantyDuplicateTitle,
        message: context.l10n.warrantyDuplicateMessage(
          docNo(dup.number, dup.deviceCode),
          warrantyStatusLabel(dup.status, context.l10n).toLowerCase(),
        ),
        ok: context.l10n.commonCreate,
      );
    }
    return mounted;
  }

  Future<void> _submit() async {
    if (_busy) return; // Ctrl+Enter / double click while a dialog or save is pending
    setState(() => _triedSubmit = true);
    if (!_formKey.currentState!.validate()) return;
    if (_mode == 0 && _item == null) return showError(context, context.l10n.warrantyFindReceiptAndItem);
    if (_mode == 1 && _product == null) return showError(context, context.l10n.warrantySelectProduct);
    setState(() => _busy = true);
    try {
      if (!await _confirmWarnings() || !mounted) {
        if (mounted) setState(() => _busy = false);
        return;
      }
      final claim = await ref
          .read(warrantyRepositoryProvider)
          .createClaim(
            saleItemId: _mode == 0 ? _item!.id : null,
            productId: _mode == 0 ? _item!.productId : _product!.id,
            customerId: _customer?.id,
            serialNumber: _serial.text,
            problem: _problem.text,
            userId: ref.read(sessionProvider)!.user.id,
          );
      if (mounted) Navigator.of(context).pop(claim);
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        showError(context, e);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final l = context.l10n;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.of(context).maybePop(),
        const SingleActivator(LogicalKeyboardKey.enter, control: true): () {
          if (!_busy) _submit();
        },
      },
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              // eager scroll body: every field exists for validation and
              // focus even when the dialog is shorter than the form
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(DdSpace.s24, DdSpace.s8, DdSpace.s24, DdSpace.s16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<int>(
                        showSelectedIcon: false,
                        segments: [
                          ButtonSegment(
                            value: 0,
                            icon: const DdIcon(DdIcons.receiptText, size: DdSizesTokens.iconSm),
                            label: Text(l.warrantyByReceipt),
                          ),
                          ButtonSegment(
                            value: 1,
                            icon: const DdIcon(DdIcons.package, size: DdSizesTokens.iconSm),
                            label: Text(l.warrantyWithoutReceipt),
                          ),
                        ],
                        selected: {_mode},
                        onSelectionChanged: (s) => setState(() => _mode = s.first),
                      ),
                    ),
                    const SizedBox(height: DdSpace.s16),
                    if (_mode == 0) ..._receiptSection() else ..._manualSection(),
                    const SizedBox(height: DdSpace.s16),
                    _customerTile(),
                    const SizedBox(height: DdSpace.s16),
                    TextFormField(
                      controller: _serial,
                      style: dd.type.mono.copyWith(color: dd.colors.textPrimary),
                      decoration: InputDecoration(
                        labelText: l.warrantySerialImei,
                        prefixIcon: const CrmFieldIcon(DdIcons.scan),
                      ),
                    ),
                    const SizedBox(height: DdSpace.s16),
                    TextFormField(
                      key: const Key('claim-problem'),
                      controller: _problem,
                      minLines: 3,
                      maxLines: 6,
                      decoration: InputDecoration(
                        labelText: l.warrantyProblemLabel,
                        hintText: l.warrantyProblemHint,
                        alignLabelWithHint: true,
                      ),
                      validator: (v) => (v ?? '').trim().length < 3 ? l.warrantyDescribeProblem : null,
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(DdSpace.s24, DdSpace.s8, DdSpace.s24, DdSpace.s20),
              child: OverflowBar(
                alignment: MainAxisAlignment.end,
                spacing: DdSpace.s8,
                overflowSpacing: DdSpace.s8,
                children: [
                  TextButton(onPressed: () => Navigator.of(context).maybePop(), child: Text(l.commonCancel)),
                  FilledButton.icon(
                    onPressed: _busy ? null : _submit,
                    icon: _busy ? const CrmSpinner() : const DdIcon(DdIcons.check),
                    label: Text(l.warrantySubmit),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _receiptSection() {
    final s = _sale;
    final l = context.l10n;
    final dd = context.dd;
    final multiRegister = deviceCodeOf(ref.watch(settingsProvider).value) != null;
    return [
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: TextField(
              key: const Key('claim-receipt'),
              controller: _receipt,
              autofocus: _receipt.text.isEmpty,
              // with sync on, receipts of other registers are typed as «A-15»
              keyboardType: multiRegister ? TextInputType.text : TextInputType.number,
              inputFormatters: [
                multiRegister
                    ? FilteringTextInputFormatter.allow(RegExp(r'[0-9A-Za-z№#\- ]'))
                    : FilteringTextInputFormatter.digitsOnly,
              ],
              style: dd.type.mono.copyWith(color: dd.colors.textPrimary),
              decoration: InputDecoration(
                labelText: l.warrantyReceiptNumber,
                prefixIcon: const CrmFieldIcon(DdIcons.receiptText),
                errorText: _lookupError,
              ),
              onSubmitted: (_) => _lookup(),
            ),
          ),
          const SizedBox(width: DdSpace.s8),
          Padding(
            padding: const EdgeInsets.only(top: DdSpace.s4),
            child: OutlinedButton.icon(
              onPressed: _looking ? null : _lookup,
              icon: _looking ? const CrmSpinner() : const DdIcon(DdIcons.search),
              label: Text(l.warrantyFind),
            ),
          ),
        ],
      ),
      if (s != null) ...[
        const SizedBox(height: DdSpace.s16),
        CrmFieldLabel(
          l.warrantyReceiptPickItem(docNo(s.sale.number, s.sale.deviceCode), formatDateTime(s.sale.createdAt)),
        ),
        if (s.sale.status == 'voided')
          Padding(
            padding: const EdgeInsets.only(bottom: DdSpace.s8),
            child: DdBanner(variant: DdBannerVariant.danger, message: l.warrantyReceiptVoided),
          ),
        for (final it in s.items) _itemTile(s, it),
        if (_item != null) ...[const SizedBox(height: DdSpace.s4), _warrantyBanner(_item!.warrantyUntil)],
      ],
    ];
  }

  /// `srv-opt`: a radio card per sold item with its warranty state.
  Widget _itemTile(SaleLookup s, SaleItem it) {
    final dd = context.dd;
    final c = dd.colors;
    final sel = _item?.id == it.id;
    final block = _itemBlock(s, it);
    final st = warrantyState(it.warrantyUntil, DateTime.now());
    final l = context.l10n;
    final enabled = block == null;
    final (label, tone, mark) = switch (st) {
      WarrantyState.none => (l.warrantyNoWarranty, DdTone.neutral, null),
      WarrantyState.active => (l.warrantyChipUntil(formatDate(it.warrantyUntil!)), DdTone.success, null),
      WarrantyState.expired => (
        l.warrantyChipExpired(formatDate(it.warrantyUntil!)),
        DdTone.warning,
        Icons.schedule, // lucide: clock
      ),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: DdSpace.s8),
      child: Material(
        color: sel ? c.primarySubtle : c.surface,
        shape: RoundedRectangleBorder(
          borderRadius: DdRadius.borderLg,
          side: BorderSide(color: sel ? c.primary : c.borderDefault, width: sel ? 2 : 1),
        ),
        child: InkWell(
          customBorder: const RoundedRectangleBorder(borderRadius: DdRadius.borderLg),
          onTap: enabled ? () => setState(() => _item = it) : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DdIcon(
                  sel ? DdIcons.checkCircle : DdIcons.circleDashed,
                  size: DdSizesTokens.iconMd,
                  color: sel ? c.primary : (enabled ? c.textTertiary : c.textDisabled),
                ),
                const SizedBox(width: DdSpace.s12),
                // chips under the name (not trailing) so long dates fit on 360px phones
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        it.productName,
                        style: dd.type.bodyStrong.copyWith(color: enabled ? c.textPrimary : c.textDisabled),
                      ),
                      Text(
                        '${Qty.format(it.qty)} × ${Money.format(it.unitPrice)}',
                        style: dd.type.bodySm.copyWith(color: c.textTertiary, fontFeatures: crmTabular),
                      ),
                      const SizedBox(height: DdSpace.s6),
                      Wrap(
                        spacing: DdSpace.s4,
                        runSpacing: DdSpace.s4,
                        children: [
                          DdStatusPill(label: label, tone: tone, icon: mark),
                          if (block != null)
                            DdStatusPill(
                              label: block,
                              tone: DdTone.danger,
                              icon: Icons.block, // lucide: ban
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _warrantyBanner(DateTime? until) {
    final st = warrantyState(until, DateTime.now());
    final l = context.l10n;
    return switch (st) {
      WarrantyState.active => DdBanner(
        variant: DdBannerVariant.success,
        icon: Icons.verified_user_outlined, // lucide: shield-check
        message: l.warrantyBannerActive(formatDate(until!)),
      ),
      WarrantyState.expired => DdBanner(
        variant: DdBannerVariant.warning,
        message: l.warrantyBannerExpired(formatDate(until!)),
      ),
      WarrantyState.none => DdBanner(variant: DdBannerVariant.warning, message: l.warrantyBannerNone),
    };
  }

  /// A select-like box (`dd-select`): label, value or placeholder, affordance.
  Widget _selectBox({
    required DdIconData icon,
    required String? value,
    required String placeholder,
    String? help,
    bool error = false,
    Widget? clear,
    required VoidCallback onTap,
  }) {
    final dd = context.dd;
    final c = dd.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: c.surface,
          shape: RoundedRectangleBorder(
            borderRadius: DdRadius.borderMd,
            side: BorderSide(color: error ? c.danger : c.borderStrong),
          ),
          child: InkWell(
            customBorder: const RoundedRectangleBorder(borderRadius: DdRadius.borderMd),
            onTap: onTap,
            child: Container(
              constraints: const BoxConstraints(minHeight: DdSizesTokens.controlLg),
              padding: const EdgeInsetsDirectional.fromSTEB(DdSpace.s12, DdSpace.s4, DdSpace.s4, DdSpace.s4),
              child: Row(
                children: [
                  DdIcon(icon, size: DdSizesTokens.iconMd, color: error ? c.dangerText : c.textTertiary),
                  const SizedBox(width: DdSpace.s8),
                  Expanded(
                    child: Text(
                      value ?? placeholder,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: dd.type.body.copyWith(
                        color: error ? c.dangerText : (value == null ? c.textTertiary : c.textPrimary),
                      ),
                    ),
                  ),
                  ?clear,
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: DdSpace.s8),
                    child: DdIcon(DdIcons.chevronRight, size: DdSizesTokens.iconSm, color: c.textTertiary),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (help != null)
          Padding(
            padding: const EdgeInsets.only(top: DdSpace.s4, left: DdSpace.s12),
            child: Text(
              help,
              style: dd.type.caption.copyWith(
                color: error ? c.dangerText : c.textTertiary,
                fontWeight: FontWeight.w400,
              ),
            ),
          ),
      ],
    );
  }

  List<Widget> _manualSection() {
    final missing = _triedSubmit && _product == null;
    final l = context.l10n;
    return [
      _selectBox(
        icon: DdIcons.package,
        value: _product?.name,
        placeholder: l.warrantySelectProductRequired,
        help: _product == null ? (missing ? l.warrantyRequiredNoReceipt : l.warrantyManualHint) : null,
        error: missing,
        onTap: () async {
          final p = await pickProduct(context);
          if (p != null) setState(() => _product = p);
        },
      ),
    ];
  }

  Widget _customerTile() {
    final l = context.l10n;
    final cu = _customer;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CrmFieldLabel(l.commonCustomer),
        _selectBox(
          icon: DdIcons.user,
          value: cu == null ? null : [cu.name, ?cu.phone].join(' · '),
          placeholder: l.warrantyCustomerOptional,
          help: cu == null ? l.warrantyCustomerHint : null,
          clear: cu == null
              ? null
              : IconButton(
                  tooltip: l.warrantyRemoveCustomer,
                  onPressed: () => setState(() => _customer = null),
                  icon: const DdIcon(DdIcons.x, size: DdSizesTokens.iconSm),
                ),
          onTap: () async {
            final c = await pickCustomer(context);
            if (c != null) setState(() => _customer = c);
          },
        ),
      ],
    );
  }
}
