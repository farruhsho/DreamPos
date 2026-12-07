import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/doc_number.dart';
import '../../../core/money.dart';
import '../../../modules/m08_pos/application/providers.dart' show receiptSharerProvider;
import '../../../modules/m08_pos/application/receipt.dart';
import '../../../core/providers.dart';
import '../../../core/design/design.dart';
import '../../../core/widgets/widgets.dart';
import '../../../l10n/l10n.dart';
import '../../../modules/m08_pos/domain/sale_service.dart';
import '../pos_providers.dart';
import 'pos_ui.dart';

/// Shown after a successful checkout: big change due, print, new sale; on a
/// phone also «Поделиться чеком» (the receipt PDF in the share sheet, for a
/// till without a printer).
///
/// The cashier often scans the next customer's first item while this dialog
/// is still open. Typed characters are collected instead of being lost; Enter
/// closes the dialog ("new sale") and the result carries what was typed:
/// `submit: true` for digits + Enter (a scan — add the product), `false` when
/// the dialog was closed otherwise (the text just goes into the search field).
Future<ScanForward?> showSaleSuccess(BuildContext context, CheckoutResult result) {
  return showDialog<ScanForward>(
    context: context,
    builder: (_) => SaleSuccessDialog(result: result),
  );
}

class SaleSuccessDialog extends ConsumerStatefulWidget {
  const SaleSuccessDialog({super.key, required this.result});
  final CheckoutResult result;

  static int _open = 0;

  /// Whether the window is open: it collects the next scan itself, so the
  /// till's scanner hook stays out of the way.
  static bool get isOpen => _open > 0;

  @override
  ConsumerState<SaleSuccessDialog> createState() => _SaleSuccessDialogState();
}

class _SaleSuccessDialogState extends ConsumerState<SaleSuccessDialog> {
  bool _printing = false;
  bool _printed = false;
  bool _sharing = false;
  final _typed = StringBuffer();

  @override
  void dispose() {
    SaleSuccessDialog._open--;
    super.dispose();
  }

  static final _scanChar = RegExp(r'^[0-9A-Za-z*.,\-]$');

  void _close() {
    final text = _typed.toString();
    Navigator.pop(context, text.isEmpty ? null : (text: text, submit: false));
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter) {
      final text = _typed.toString();
      Navigator.pop(context, text.isEmpty ? null : (text: text, submit: true));
      return KeyEventResult.handled;
    }
    final ch = e.character;
    final hw = HardwareKeyboard.instance;
    // a shortcut is not a character of a code (the browser reports «b» for
    // Ctrl+B, a slow scanner's STX prefix)
    final chord = hw.isControlPressed || hw.isAltPressed || hw.isMetaPressed;
    if (ch != null && !chord && _scanChar.hasMatch(ch)) {
      _typed.write(ch);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.backspace && _typed.isNotEmpty) {
      final t = _typed.toString();
      _typed
        ..clear()
        ..write(t.substring(0, t.length - 1));
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  void initState() {
    super.initState();
    SaleSuccessDialog._open++;
    if (ref.read(settingProvider('auto_print_receipt')) == '1') {
      WidgetsBinding.instance.addPostFrameCallback((_) => _print());
    }
  }

  Future<void> _print() async {
    if (_printing) return;
    setState(() => _printing = true);
    try {
      await printReceipt(ref.read(databaseProvider), widget.result.sale.id);
      if (mounted) setState(() => _printed = true);
    } catch (e) {
      if (mounted) showError(context, context.l10n.posPrintFailed(errorText(e)));
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  Future<void> _share() async {
    if (_sharing) return;
    setState(() => _sharing = true);
    try {
      await ref.read(receiptSharerProvider)(ref.read(databaseProvider), widget.result.sale.id);
    } catch (e) {
      if (mounted) showError(context, context.l10n.posShareFailed(errorText(e)));
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final sale = widget.result.sale;
    final change = widget.result.changeDue;
    final l = context.l10n;
    const tab = [FontFeature.tabularFigures()];
    // A label and its amount on one line. An amount that would leave the
    // label under 40 % of the line (a phone's price on a phone: «12 990 000
    // сум» in a 228 px row squeezed «Итого по чеку» to 0 px, its letters in
    // a column) goes under the label, at the end, scaled down only if wider
    // than the whole line.
    Widget kv(String label, String value, {Color? color, Key? key}) {
      final labelText = Text(label, style: dd.type.posBody.copyWith(color: c.textSecondary));
      final valueStyle = dd.type.posBody.copyWith(color: color ?? c.textPrimary, fontFeatures: tab);
      final valueText = Text(value, key: key, maxLines: 1, softWrap: false, style: valueStyle);
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: DdSpace.s2),
        child: LayoutBuilder(builder: (context, box) {
          final tp = TextPainter(
            text: TextSpan(text: value, style: valueStyle),
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
            maxLines: 1,
          )..layout();
          final valueWidth = tp.width;
          tp.dispose();
          if (valueWidth + DdSpace.s12 <= box.maxWidth * 0.6) {
            return Row(children: [
              Expanded(child: labelText),
              const SizedBox(width: DdSpace.s12),
              valueText,
            ]);
          }
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            labelText,
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: FittedBox(fit: BoxFit.scaleDown, child: valueText),
            ),
          ]);
        }),
      );
    }
    return Focus(
      onKeyEvent: _onKey,
      child: PosAlertDialog(
        header: PosDialogHeader(
          icon: DdIcons.checkCircle,
          tone: DdTone.success,
          title: l.posSaleDone(docNo(sale.number, sale.deviceCode)),
          closeTooltip: l.commonClose,
          onClose: _close,
        ),
        body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // ---- change (`ps-change`)
          Container(
            padding: const EdgeInsets.all(DdSpace.s24),
            decoration: BoxDecoration(
              color: c.successSubtle,
              borderRadius: DdRadius.borderLg,
              border: Border.all(color: c.successBorder),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(change > 0 ? l.commonChange : l.posNoChange,
                  style: dd.type.posBodyStrong.copyWith(color: c.successText)),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(Money.format(change),
                    key: const Key('success-change'),
                    style: dd.type.posTotal.copyWith(color: change > 0 ? c.moneyPositive : c.textPrimary)),
              ),
            ]),
          ),
          const SizedBox(height: DdSpace.s16),
          // ---- figures
          Container(
            padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s12),
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: DdRadius.borderLg,
              border: Border.all(color: c.borderDefault),
            ),
            child: Column(children: [
              kv(l.posReceiptTotalLabel, Money.format(sale.total), key: const Key('success-total')),
              if (sale.discountTotal > 0) kv(l.commonDiscount, '−${Money.format(sale.discountTotal)}'),
              if (sale.bonusEarned > 0)
                kv(l.posBonusEarnedLabel, '+${Money.format(sale.bonusEarned)}', color: c.moneyPositive),
            ]),
          ),
          if (_printed) ...[
            const SizedBox(height: DdSpace.s12),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: DdStatusPill(label: l.posReceiptPrinted, tone: DdTone.success),
            ),
          ],
          const SizedBox(height: DdSpace.s20),
          Row(children: [
            DdIcon(DdIcons.scan, size: DdSizesTokens.iconSm, color: c.textTertiary),
            const SizedBox(width: DdSpace.s8),
            Expanded(child: Text(l.posNextScanHint, style: dd.type.bodySm.copyWith(color: c.textTertiary))),
          ]),
        ]),
        footer: Padding(
          padding: const EdgeInsets.fromLTRB(DdSpace.s24, 0, DdSpace.s24, DdSpace.s24),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            DdButton(
              label: l.posNewSale,
              size: DdButtonSize.posXl,
              block: true,
              autofocus: true,
              onPressed: _close,
            ),
            const SizedBox(height: DdSpace.s8),
            if (receiptShareSupported) ...[
              DdButton(
                key: const Key('success-share'),
                label: l.posShareReceipt,
                ddIcon: DdIcons.share,
                variant: DdButtonVariant.secondary,
                size: DdButtonSize.pos,
                block: true,
                loading: _sharing,
                onPressed: _sharing ? null : _share,
              ),
              const SizedBox(height: DdSpace.s8),
            ],
            DdButton(
              key: const Key('success-print'),
              label: _printed ? l.posPrintAgain : l.posPrintReceipt,
              variant: DdButtonVariant.secondary,
              size: DdButtonSize.pos,
              block: true,
              loading: _printing,
              onPressed: _printing ? null : _print,
            ),
          ]),
        ),
      ),
    );
  }
}
