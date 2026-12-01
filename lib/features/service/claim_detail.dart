// Warranty claim card (SRV-03): header with the status workflow actions,
// stepper, product / problem / resolution, customer and history.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/db/database.dart' show AuditEntry;
import '../../core/money.dart' show Qty;
import '../../core/design/design.dart';
import '../../core/doc_number.dart';
import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../customers/crm_ui.dart';
import '../../modules/m10_crm/domain/customer_logic.dart' show initials;
import '../../modules/m23_service/application/warranty_act.dart';
import '../../modules/m23_service/domain/warranty_logic.dart';
import '../../modules/m23_service/data/warranty_repository.dart';
import '../../app/routes.dart' show AppRoutes;
import '../../modules/m06_stock/application/providers.dart';

class ClaimDetailPage extends StatelessWidget {
  const ClaimDetailPage({super.key, required this.claimId});
  final String claimId;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: context.dd.colors.canvas,
    appBar: AppBar(title: Text(context.l10n.warrantyClaimTitle)),
    body: ClaimDetailView(claimId: claimId),
  );
}

class ClaimDetailView extends ConsumerWidget {
  const ClaimDetailView({super.key, required this.claimId, this.padding});
  final String claimId;

  /// Scroll padding; `s16` all round by default (phone page).
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) => AsyncView<ClaimRow?>(
    value: ref.watch(claimProvider(claimId)),
    onRetry: () => ref.invalidate(claimProvider(claimId)),
    data: (row) => row == null
        ? Center(
            child: DdEmptyState(kind: DdEmptyKind.noResults, title: context.l10n.warrantyClaimNotFound),
          )
        : _Body(row: row, padding: padding ?? const EdgeInsets.all(DdSpace.s16)),
  );
}

/// Statuses a claim went through, from the audit details «from→to; note».
final _transition = RegExp(r'^(\w+)→(\w+)(.*)$');

class _Body extends ConsumerWidget {
  const _Body({required this.row, required this.padding});
  final ClaimRow row;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dd = context.dd;
    final col = dd.colors;
    final l = context.l10n;
    final c = row.claim;
    final next = nextStatuses(c.status);
    final wState = warrantyState(row.warrantyUntil, c.createdAt);
    final history = ref.watch(claimHistoryProvider(c.id)).value ?? const [];
    void toReceipt() =>
        context.go(row.saleNumber == null ? AppRoutes.salesReceipts : AppRoutes.salesReceipt(row.saleNo!));

    // ---- header
    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: DdSpace.s12,
          runSpacing: DdSpace.s4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              l.warrantyClaimNumber(docNo(c.number, c.deviceCode)),
              style: dd.type.heading1.copyWith(color: col.textPrimary),
            ),
            warrantyStatusPill(c.status, l),
          ],
        ),
        if (row.productName != null) Text(row.productName!, style: dd.type.heading3.copyWith(color: col.textSecondary)),
        const SizedBox(height: DdSpace.s2),
        Text(
          '${l.warrantyAcceptedAt(formatDateTime(c.createdAt))}'
          '${row.userName == null ? '' : ' · ${row.userName}'}',
          style: dd.type.bodySm.copyWith(color: col.textTertiary),
        ),
      ],
    );

    // A replacement writes one unit off: without the stock right it is not
    // offered (CANON §22 #10), the button says why.
    final canStock = ref.watch(sessionProvider)?.can(Perm.stockOps) ?? false;
    Widget why(String s, Widget button) => s == WStatus.replaced && !canStock
        ? Tooltip(message: l.warrantyReplaceNeedsStockRight, child: button)
        : button;
    VoidCallback? onStatus(String s) => s == WStatus.replaced && !canStock ? null : () => _change(context, ref, s);
    final actions = _ActionGrid(
      children: [
        for (final (i, s) in next.indexed)
          why(
            s,
            i == 0
                ? FilledButton.icon(
                    key: ValueKey('warranty_to_$s'),
                    onPressed: onStatus(s),
                    icon: DdIcon(warrantyActionIcon(s)),
                    label: Text(warrantyActionLabel(s, l)),
                  )
                : OutlinedButton.icon(
                    key: ValueKey('warranty_to_$s'),
                    style: s == WStatus.rejected
                        ? OutlinedButton.styleFrom(
                            foregroundColor: col.dangerText,
                            side: BorderSide(color: col.dangerBorder),
                          )
                        : null,
                    onPressed: onStatus(s),
                    icon: DdIcon(warrantyActionIcon(s)),
                    label: Text(warrantyActionLabel(s, l)),
                  ),
          ),
        if (row.saleNumber != null && c.status != WStatus.refunded)
          OutlinedButton.icon(
            onPressed: toReceipt,
            icon: const DdIcon(DdIcons.receiptText),
            label: Text(l.warrantyToReceipt),
          ),
        OutlinedButton.icon(
          onPressed: () => runGuarded(context, () => printClaimAct(ref.read(databaseProvider), row)),
          icon: const DdIcon(DdIcons.printer),
          label: Text(l.warrantyActButton),
        ),
      ],
    );

    // ---- cards
    final (wLabel, wTone, wMark) = switch (wState) {
      WarrantyState.none => (l.warrantyNotSet, DdTone.neutral, null),
      WarrantyState.active => (l.warrantyUntil(formatDate(row.warrantyUntil!)), DdTone.success, null),
      WarrantyState.expired => (
        l.warrantyExpiredOn(formatDate(row.warrantyUntil!)),
        DdTone.warning,
        Icons.schedule, // lucide: clock
      ),
    };
    final product = DdCard(
      title: l.commonProduct,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // `srv-thing`
          Row(
            children: [
              CrmIconTile(icon: c.serialNumber == null ? DdIcons.package : DdIcons.smartphone),
              const SizedBox(width: DdSpace.s12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(row.productName ?? '—', style: dd.type.bodyStrong.copyWith(color: col.textPrimary)),
                    if (c.serialNumber != null)
                      Text('S/N ${c.serialNumber}', style: dd.type.monoSm.copyWith(color: col.textTertiary)),
                  ],
                ),
              ),
              const SizedBox(width: DdSpace.s8),
              DdStatusPill(label: wLabel, tone: wTone, icon: wMark),
            ],
          ),
          const SizedBox(height: DdSpace.s12),
          CrmDl(
            rows: [
              (l.warrantyProductName, Text(row.productName ?? '—')),
              (
                l.warrantySerialNumber,
                Text(c.serialNumber ?? '—', style: dd.type.mono.copyWith(color: col.textPrimary)),
              ),
              (
                l.warrantyPurchase,
                Text(
                  row.saleNumber == null
                      ? l.warrantyNoReceipt
                      : l.warrantyReceiptRef(row.saleNo!, formatDate(row.saleDate!)),
                ),
              ),
              (
                l.warrantyWarranty,
                Text(
                  wLabel,
                  style: dd.type.bodyStrong.copyWith(
                    color: switch (wState) {
                      WarrantyState.active => col.successText,
                      WarrantyState.expired => col.warningText,
                      WarrantyState.none => col.textSecondary,
                    },
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
    final problem = DdCard(
      title: l.warrantyProblem,
      child: SelectableText(c.problem, style: dd.type.body.copyWith(color: col.textPrimary)),
    );
    final resolution = (c.resolution ?? '').isEmpty
        ? null
        : DdCard(
            title: l.warrantyResolution,
            trailing: WStatus.resolved.contains(c.status) ? warrantyStatusPill(c.status, l) : null,
            child: SelectableText(c.resolution!, style: dd.type.body.copyWith(color: col.textPrimary)),
          );
    final customer = DdCard(
      title: l.commonCustomer,
      child: row.customerName == null
          ? Text(l.warrantyNotSpecified, style: dd.type.body.copyWith(color: col.textTertiary))
          : Row(
              children: [
                CrmAvatar(initials: initials(row.customerName!), size: DdSizesTokens.avatarLg),
                const SizedBox(width: DdSpace.s12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(row.customerName!, style: dd.type.bodyStrong.copyWith(color: col.textPrimary)),
                      if (row.customerPhone != null)
                        Text(
                          row.customerPhone!,
                          style: dd.type.bodySm.copyWith(color: col.textTertiary, fontFeatures: crmTabular),
                        ),
                    ],
                  ),
                ),
              ],
            ),
    );
    final historyCard = history.isEmpty
        ? null
        : DdCard(
            title: l.warrantyHistory,
            child: CrmTimeline(
              items: [
                for (final (e, user) in history)
                  CrmTimelineItem(
                    title: _historyTitle(l, e.action, e.details),
                    time: '${formatDateTime(e.at)}${user == null ? '' : ' · $user'}',
                    tone: e.action == 'warranty.create' ? DdTone.primary : DdTone.info,
                  ),
              ],
            ),
          );

    return LayoutBuilder(
      builder: (context, box) {
        final split = box.maxWidth >= 1100;
        final left = <Widget>[product, problem, ?resolution];
        final right = <Widget>[customer, ?historyCard];
        List<Widget> gapped(List<Widget> ws) => [
          for (var i = 0; i < ws.length; i++) ...[if (i > 0) const SizedBox(height: DdSpace.s16), ws[i]],
        ];
        return ListView(
          padding: padding,
          children: [
            header,
            const SizedBox(height: DdSpace.s16),
            actions,
            const SizedBox(height: DdSpace.s16),
            _Stepper(row: row, history: history, vertical: box.maxWidth < 600),
            if (isClosed(c.status)) ...[
              const SizedBox(height: DdSpace.s16),
              DdBanner(
                icon: Icons.lock_outline, // lucide: lock
                message: warrantyStatusLabel(c.status, l),
              ),
            ],
            if (c.status == WStatus.refunded) ...[
              const SizedBox(height: DdSpace.s16),
              DdBanner(
                message: l.warrantyRefundHint,
                actions: [DdBannerAction(label: l.warrantyToReceipt, onPressed: toReceipt)],
              ),
            ],
            const SizedBox(height: DdSpace.s16),
            if (split)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: gapped(left)),
                  ),
                  const SizedBox(width: DdSpace.s24),
                  SizedBox(
                    width: 360,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: gapped(right)),
                  ),
                ],
              )
            else
              ...gapped([product, customer, problem, ?resolution, ?historyCard]),
          ],
        );
      },
    );
  }

  String _historyTitle(AppLocalizations l, String action, String? details) {
    if (action == 'warranty.create') return l.warrantyHistoryCreated;
    final d = details ?? '';
    final m = _transition.firstMatch(d);
    if (m == null) return d;
    final rest = m.group(3)!.replaceFirst(RegExp(r'^;\s*'), '');
    return '${warrantyStatusLabel(m.group(1)!, l)} → ${warrantyStatusLabel(m.group(2)!, l)}'
        '${rest.isEmpty ? '' : ': $rest'}';
  }

  Future<void> _change(BuildContext context, WidgetRef ref, String to) async {
    final session = ref.read(sessionProvider)!;
    final note = await showDialog<String>(
      context: context,
      barrierColor: context.dd.colors.scrim,
      builder: (_) => _StatusDialog(row: row, to: to),
    );
    if (note == null || !context.mounted) return;
    final l = context.l10n;
    final replace = to == WStatus.replaced;
    final ok = await runGuarded(
      context,
      () => ref
          .read(warrantyRepositoryProvider)
          .changeStatus(
            claimId: row.claim.id,
            to: to,
            userId: session.user.id,
            note: note,
            stock: ref.read(stockServiceProvider),
          ),
      success: replace
          ? l.warrantyStatusChangedWriteOff(warrantyStatusLabel(to, l))
          : l.warrantyStatusChanged(warrantyStatusLabel(to, l)),
    );
    if (ok && to == WStatus.refunded && context.mounted) {
      final go = await confirm(
        context,
        title: l.warrantyRefundTitle,
        message: l.warrantyRefundMessage,
        ok: row.saleNumber == null ? l.warrantyOpenReceipts : l.warrantyOpenReceiptNumber(row.saleNo!),
      );
      if (go && context.mounted) {
        context.go(row.saleNumber == null ? AppRoutes.salesReceipts : AppRoutes.salesReceipt(row.saleNo!));
      }
    }
  }
}

enum _StepState { done, current, future }

/// `dd-stepper`: accepted → in repair → decision → returned to the customer,
/// derived from the status and the audit history (presentation only).
class _Stepper extends StatelessWidget {
  const _Stepper({required this.row, required this.history, required this.vertical});
  final ClaimRow row;
  final List<(AuditEntry, String?)> history;
  final bool vertical;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final col = dd.colors;
    final l = context.l10n;
    final s = row.claim.status;
    // when each status was entered
    final reached = <String, DateTime>{};
    for (final (e, _) in history) {
      final m = _transition.firstMatch(e.details ?? '');
      if (m != null) reached.putIfAbsent(m.group(2)!, () => e.at);
    }
    final decided = WStatus.resolved.contains(s) ? s : reached.keys.where(WStatus.resolved.contains).firstOrNull;
    final repairState = s == WStatus.inRepair
        ? _StepState.current
        : (reached.containsKey(WStatus.inRepair) ? _StepState.done : _StepState.future);
    final decisionState = decided != null ? _StepState.done : _StepState.future;
    final issuedState = isClosed(s)
        ? _StepState.done
        : (WStatus.resolved.contains(s) ? _StepState.current : _StepState.future);
    String? date(String status) => reached[status] == null ? null : formatDate(reached[status]!);
    final steps = <(String, String?, _StepState)>[
      (l.warrantyStepAccepted, formatDate(row.claim.createdAt), _StepState.done),
      (l.warrantyStatusInRepair, date(WStatus.inRepair), repairState),
      (
        l.warrantyStepDecision,
        [if (decided != null) warrantyStatusLabel(decided, l), ?(decided == null ? null : date(decided))].join(' · '),
        decisionState,
      ),
      (l.warrantyStepIssued, date(WStatus.returnedToClient), issuedState),
    ];

    Widget marker(int i, _StepState st) => Container(
      width: 24,
      height: 24,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: switch (st) {
          _StepState.done => col.primary,
          _StepState.current => col.primarySubtle,
          _StepState.future => col.surface2,
        },
        border: st == _StepState.done
            ? null
            : Border.all(color: st == _StepState.current ? col.primaryBorder : col.borderDefault),
      ),
      child: st == _StepState.done
          ? DdIcon(DdIcons.check, size: DdSizesTokens.iconXs, color: col.onPrimary, strokeWidth: 2.5)
          : Text(
              '${i + 1}',
              style: dd.type.caption.copyWith(
                color: st == _StepState.current ? col.primaryText : col.textTertiary,
                fontWeight: FontWeight.w600,
              ),
            ),
    );
    Widget label((String, String?, _StepState) step) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          step.$1,
          style: dd.type.bodySm.copyWith(
            color: step.$3 == _StepState.future ? col.textTertiary : col.textPrimary,
            fontWeight: step.$3 == _StepState.current ? FontWeight.w500 : null,
          ),
        ),
        if (step.$2 != null && step.$2!.isNotEmpty)
          Text(
            step.$2!,
            style: dd.type.caption.copyWith(color: col.textTertiary, fontWeight: FontWeight.w400),
          ),
      ],
    );

    if (vertical) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < steps.length; i++)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Column(
                    children: [
                      marker(i, steps[i].$3),
                      if (i < steps.length - 1) Expanded(child: Container(width: 1, color: col.borderDefault)),
                    ],
                  ),
                  const SizedBox(width: DdSpace.s12),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(top: 2, bottom: i < steps.length - 1 ? DdSpace.s12 : 0),
                      child: label(steps[i]),
                    ),
                  ),
                ],
              ),
            ),
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < steps.length; i++) ...[
          marker(i, steps[i].$3),
          const SizedBox(width: DdSpace.s8),
          Flexible(flex: 3, child: label(steps[i])),
          if (i < steps.length - 1)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(DdSpace.s12, 12, DdSpace.s12, 0),
                child: Container(height: 1, color: col.borderDefault),
              ),
            ),
        ],
      ],
    );
  }
}

/// SRV-04: confirm a status change with a note (required for decisions),
/// the unit a replacement issues from stock (always written off, CANON §22
/// #10) and the refund note.
class _StatusDialog extends ConsumerStatefulWidget {
  const _StatusDialog({required this.row, required this.to});
  final ClaimRow row;
  final String to;

  @override
  ConsumerState<_StatusDialog> createState() => _StatusDialogState();
}

class _StatusDialogState extends ConsumerState<_StatusDialog> {
  final _note = TextEditingController();
  final _key = GlobalKey<FormState>();

  /// The replacement problem shown by the last build (blocks Save).
  String? _problem;

  /// Why a replacement cannot be posted (no unit in stock, not tracked, no
  /// product), null when it can.
  String? _replaceProblem(AppLocalizations l) {
    final id = widget.row.claim.productId;
    if (id == null) return l.warrantyNoProductInClaim;
    final p = ref.watch(replacementProductProvider(id)).value;
    if (p == null) return null;
    if (!p.trackStock) return l.warrantyReplaceUntracked;
    if (p.stockQty < 1) return l.warrantyReplaceNoStock(Qty.format(p.stockQty, p.unit));
    return null;
  }

  /// SRV-04 «Замена»: the unit issued from stock is always written off, so
  /// the dialog says how much is left, or why it cannot be done.
  Widget _replacementStock(AppLocalizations l, String? problem) {
    if (problem != null) {
      return DdBanner(key: const ValueKey('warranty_replace_blocked'), variant: DdBannerVariant.danger, message: problem);
    }
    final p = ref.watch(replacementProductProvider(widget.row.claim.productId!)).value;
    return DdBanner(
      key: const ValueKey('warranty_replace_stock'),
      message: p == null ? l.warrantyWriteOffHint : l.warrantyReplaceWillWriteOff(Qty.format(p.stockQty, p.unit)),
    );
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  bool _closed = false;

  void _ok() {
    // guard: a double click must not pop the page under the dialog
    if (_problem != null) return;
    if (_closed || !_key.currentState!.validate()) return;
    _closed = true;
    Navigator.pop(context, _note.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final col = dd.colors;
    final to = widget.to;
    final l = context.l10n;
    final required = resolutionRequired(to);
    final problem = _problem = to == WStatus.replaced ? _replaceProblem(l) : null;
    final hint = switch (to) {
      WStatus.inRepair => l.warrantyHintInRepair,
      WStatus.replaced => l.warrantyHintReplaced,
      WStatus.refunded => l.warrantyHintRefunded,
      WStatus.rejected => l.warrantyHintRejected,
      WStatus.returnedToClient => l.warrantyHintReturned,
      _ => null,
    };
    final tone = warrantyStatusTone(to);
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.enter, control: true): _ok},
      child: AlertDialog(
        scrollable: true,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(warrantyActionLabel(to, l), style: dd.type.heading2.copyWith(color: col.textPrimary)),
            const SizedBox(height: DdSpace.s2),
            Text(
              l.warrantyTransition(
                docNo(widget.row.claim.number, widget.row.claim.deviceCode),
                warrantyStatusLabel(widget.row.claim.status, l),
                warrantyStatusLabel(to, l),
              ),
              style: dd.type.bodySm.copyWith(color: col.textTertiary),
            ),
          ],
        ),
        content: Form(
          key: _key,
          child: SizedBox(
            width: DdSizesTokens.dialogMd - 2 * DdSpace.s24,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // `srv-opt--active`: the new status chosen by the button
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s12),
                  decoration: BoxDecoration(
                    color: col.primarySubtle,
                    borderRadius: DdRadius.borderLg,
                    border: Border.all(color: col.primary),
                  ),
                  child: Row(
                    children: [
                      CrmIconTile(icon: warrantyActionIcon(to), tone: tone == DdTone.neutral ? DdTone.primary : tone),
                      const SizedBox(width: DdSpace.s12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              warrantyStatusLabel(to, l),
                              style: dd.type.bodyStrong.copyWith(color: col.textPrimary),
                            ),
                            if (hint != null) Text(hint, style: dd.type.bodySm.copyWith(color: col.textSecondary)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: DdSpace.s16),
                if (to == WStatus.replaced) ...[
                  _replacementStock(l, problem),
                  const SizedBox(height: DdSpace.s16),
                ],
                if (to == WStatus.refunded) ...[
                  DdBanner(message: l.warrantyRefundNote),
                  const SizedBox(height: DdSpace.s16),
                ],
                DdTextField(
                  controller: _note,
                  autofocus: true,
                  minLines: 2,
                  maxLines: 4,
                  label: required ? l.warrantyResolutionRequired : l.commonComment,
                  hint: hint,
                  validator: (v) => required && (v ?? '').trim().isEmpty ? l.warrantyEnterResolution : null,
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(l.commonCancel)),
          FilledButton(
            style: to == WStatus.rejected
                ? FilledButton.styleFrom(backgroundColor: col.danger, foregroundColor: col.onDanger)
                : null,
            key: const ValueKey('warranty_status_save'),
            onPressed: problem == null ? _ok : null,
            child: Text(l.commonSave),
          ),
        ],
      ),
    );
  }
}

/// Status actions: natural-width buttons that wrap; on phones the primary action
/// gets a full-width row and the rest an even two-column grid, so no single
/// button is left dangling on its own line and phone targets stay large.
class _ActionGrid extends StatelessWidget {
  const _ActionGrid({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      // panes wider than a phone keep natural-width buttons (SRV-03)
      if (c.maxWidth >= 560 || children.length < 3) {
        return Wrap(spacing: DdSpace.s8, runSpacing: DdSpace.s8, children: children);
      }
      final rest = children.sublist(1);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          children.first,
          for (var i = 0; i < rest.length; i += 2) ...[
            const SizedBox(height: DdSpace.s8),
            Row(
              children: [
                Expanded(child: rest[i]),
                const SizedBox(width: DdSpace.s8),
                Expanded(child: i + 1 < rest.length ? rest[i + 1] : const SizedBox.shrink()),
              ],
            ),
          ],
        ],
      );
    },
  );
}
