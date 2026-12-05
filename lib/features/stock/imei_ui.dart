// Shared pieces of the IMEI screens of phone shops (store feature
// `phone_shop`): status words and tones, the history labels, the live check
// of a typed or scanned number. The domain: lib/modules/m06_stock/domain/imei/.
import 'package:flutter/material.dart';

import '../../core/db/imei_state.dart';
import '../../core/design/design.dart';
import '../../l10n/l10n.dart';
import '../../modules/m06_stock/application/imei_providers.dart';

/// The status word of an IMEI unit.
String imeiStatusLabel(String status, AppLocalizations l) => switch (status) {
      ImeiStatus.inStock => l.imeiStatusInStock,
      ImeiStatus.sold => l.imeiStatusSold,
      ImeiStatus.writtenOff => l.imeiStatusWrittenOff,
      ImeiStatus.receiptReversed => l.imeiStatusReceiptReversed,
      _ => l.imeiStatusUnknown,
    };

DdTone imeiStatusTone(String status) => switch (status) {
      ImeiStatus.inStock => DdTone.success,
      ImeiStatus.sold => DdTone.info,
      ImeiStatus.writtenOff || ImeiStatus.receiptReversed => DdTone.neutral,
      _ => DdTone.warning,
    };

/// The status pill of a unit; «Возможно, продан» (warning) when [certain]
/// is false (a register without IMEIs may have sold it).
class ImeiStatusPill extends StatelessWidget {
  const ImeiStatusPill({super.key, required this.status, this.certain = true});
  final String status;
  final bool certain;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    if (!certain) return DdStatusPill(label: l.imeiStatusMaybeSold, tone: DdTone.warning);
    return DdStatusPill(label: imeiStatusLabel(status, l), tone: imeiStatusTone(status));
  }
}

/// The history word of one entry of a phone's timeline.
String imeiEntryLabel(ImeiTimelineEntry e, AppLocalizations l) {
  if (e.docType == ImeiDocType.legacyManual) {
    if (e.kind == ImeiEventKind.writeoff) return l.imeiKindWriteoff;
    return e.qty > 0 ? l.imeiKindAdded : l.imeiKindInventoryOut;
  }
  return switch (e.kind) {
    ImeiEventKind.receipt => l.imeiKindReceipt,
    ImeiEventKind.receiptReversal => l.imeiKindReceiptReversal,
    ImeiEventKind.sale => l.imeiKindSale,
    ImeiEventKind.saleVoid => l.imeiKindSaleVoid,
    ImeiEventKind.return_ => l.imeiKindReturn,
    ImeiEventKind.writeoff => l.imeiKindWriteoff,
    ImeiEventKind.inventory => e.qty > 0 ? l.imeiKindAdded : l.imeiKindInventoryOut,
    _ => e.kind,
  };
}

/// Why [raw] is not an IMEI (the domain's own texts), or null when it is
/// one. An empty input is no problem (nothing typed yet).
String? imeiProblemText(String raw, AppLocalizations l) {
  final shown = ImeiNumber.strip(raw).isEmpty ? raw.trim() : ImeiNumber.strip(raw);
  return switch (ImeiNumber.problemOf(raw)) {
    null || ImeiProblem.empty => null,
    ImeiProblem.imeisv => l.errImeiSv(shown),
    ImeiProblem.invalid => l.errImeiInvalid(shown),
  };
}

/// True when [raw] is 15 digits with a valid check digit (separators
/// allowed): what a scanner reads off a phone's box.
bool looksLikeImei(String raw) => ImeiNumber.isValid(raw);

/// The IMEI in monospace (`mono` body), selectable.
class ImeiText extends StatelessWidget {
  const ImeiText(this.digits, {super.key, this.strong = false, this.color});
  final String digits;
  final bool strong;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final base = strong ? dd.type.mono.copyWith(fontWeight: FontWeight.w600) : dd.type.mono;
    return SelectableText(digits, style: base.copyWith(color: color ?? dd.colors.textPrimary));
  }
}
