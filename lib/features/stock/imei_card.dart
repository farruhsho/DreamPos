// «Узнать по IMEI» (owner: «сканирую IMEI и могу узнать: мы продали? когда,
// где, инфо детально»): the card of one phone — product (photo, name, phone
// specs), status, IMEI 1 / IMEI 2, received (date, supplier, cost — only
// with «Видеть себестоимость», receipt №, who), sold (date, receipt №,
// cashier, customer, price, register), the whole history (receipts, sales,
// voids, returns, write-offs), warranty claims, «Открыть чек» / «Открыть
// приход» — and the lookup page (a field + the camera; IMEI 1, IMEI 2, a
// corrected former number or the last digits). Not found → what to do.
// Where a register without IMEIs may have sold the phone the status is
// shown as «Возможно, продан» (ImeiCard.certain).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../core/db/imei_state.dart';
import '../../core/design/design.dart';
import '../../core/hardware/camera/camera_scan.dart';
import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../core/widgets/product_hooks.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../../modules/m04_catalog/application/product_photo_store.dart';
import '../../modules/m06_stock/application/imei_providers.dart';
import '../../modules/m23_service/domain/warranty_logic.dart' show warrantyStatusLabel;
import 'imei_ui.dart';
import 'receipt_document.dart' show showReceiptDocument;

/// Opens the card of the phone [unitId] full screen.
Future<void> openImeiCard(BuildContext context, String unitId) => Navigator.of(context, rootNavigator: true)
    .push<void>(MaterialPageRoute(builder: (_) => ImeiCardPage(unitId: unitId)));

/// Opens «Узнать по IMEI» ([query] typed in; [scan]: the camera first).
Future<void> openImeiLookup(BuildContext context, {String? query, bool scan = false}) =>
    Navigator.of(context, rootNavigator: true)
        .push<void>(MaterialPageRoute(builder: (_) => ImeiLookupPage(initialQuery: query, scanOnOpen: scan)));

class ImeiCardPage extends StatelessWidget {
  const ImeiCardPage({super.key, required this.unitId});
  final String unitId;

  @override
  Widget build(BuildContext context) => PageScaffold(
        title: context.l10n.imeiCardTitle,
        body: ImeiCardView(unitId: unitId),
      );
}

/// The card of one phone (scrolls by itself).
class ImeiCardView extends ConsumerWidget {
  const ImeiCardView({super.key, required this.unitId});
  final String unitId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(imeiCardProvider(unitId));
    return AsyncView<ImeiCard?>(
      value: async,
      onRetry: () => ref.invalidate(imeiCardProvider(unitId)),
      data: (card) => card == null
          ? DdEmptyState(kind: DdEmptyKind.error, title: context.l10n.errImeiUnitNotFound)
          : _CardBody(card: card),
    );
  }
}

class _CardBody extends ConsumerWidget {
  const _CardBody({required this.card});
  final ImeiCard card;

  /// «Открыть чек»: the sales journal on that receipt (this page closes).
  void _openSale(BuildContext context, ImeiTimelineEntry e) {
    final no = e.docNo;
    final router = GoRouter.maybeOf(context);
    if (no == null || router == null) return;
    Navigator.of(context, rootNavigator: true).popUntil((r) => r.isFirst);
    router.go(AppRoutes.salesReceipt(no));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    final t = dd.type;
    final session = ref.watch(sessionProvider);
    final canCost = session?.can(Perm.viewCost) ?? false;
    final canCustomers = session?.can(Perm.viewCustomers) ?? false;
    final canSales = session?.can(Perm.sell) ?? false;
    final canReceipts = (session?.can(Perm.stockOps) ?? false) || (session?.can(Perm.purchasing) ?? false);
    final u = card.unit;
    final reader = ref.watch(phoneNameReaderProvider);
    final phone = reader?.call(card.productName);
    final photo = ref.watch(productPhotosProvider.select((s) => s.photoOf(u.productId)));
    final wide = MediaQuery.sizeOf(context).width >= 1000;

    void openEntry(ImeiTimelineEntry e) {
      if (e.docType == ImeiDocType.sales && canSales) {
        _openSale(context, e);
      } else if (e.docType == ImeiDocType.goodsReceipts && canReceipts) {
        showReceiptDocument(context, e.docId);
      }
    }

    // ---- the phone
    final header = DdCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          DdProductThumb(image: photo, size: DdSizesTokens.avatarXl),
          const SizedBox(width: DdSpace.s16),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(phone?.model ?? card.productName,
                  key: const ValueKey('imei-card-product'), style: t.heading2.copyWith(color: c.textPrimary)),
              const SizedBox(height: DdSpace.s8),
              Wrap(spacing: DdSpace.s6, runSpacing: DdSpace.s6, children: [
                ImeiStatusPill(key: const ValueKey('imei-card-status'), status: u.status, certain: card.certain),
                if (u.isBlocked) DdBadge(label: l.imeiBlocked, tone: DdTone.danger),
              ]),
            ]),
          ),
        ]),
        const SizedBox(height: DdSpace.s12),
        _KvRows(rows: [
          // the phone's memory, RAM and colour (read from its name)
          ...?phone?.parts,
          (l.imeiImei1, u.serialNo),
          if (u.serialNo2 != null) (l.imeiImei2, u.serialNo2!),
          if (u.serialNoPrev != null) (l.imeiPrevNumber, u.serialNoPrev!),
          if ((u.note ?? '').isNotEmpty) (l.commonComment, u.note!),
        ]),
        if (!card.certain) ...[
          const SizedBox(height: DdSpace.s12),
          DdBanner(
            key: const ValueKey('imei-card-uncertain'),
            variant: DdBannerVariant.warning,
            title: l.imeiUncertainTitle,
            message: l.imeiUncertainMessage(
                '${card.availability.trackedInStock}', Qty.format(card.availability.stock)),
          ),
        ],
        for (final h in card.sameNumberElsewhere) ...[
          const SizedBox(height: DdSpace.s8),
          DdBanner(variant: DdBannerVariant.info, message: l.imeiSameElsewhere(h.productName)),
        ],
      ]),
    );

    // ---- received
    final r = card.received;
    final received = r == null
        ? null
        : DdCard(
            key: const ValueKey('imei-card-received'),
            title: l.imeiSecReceived,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _KvRows(rows: [
                (l.commonDate, formatDateTime(r.at)),
                if (r.docType == ImeiDocType.goodsReceipts) ...[
                  (l.commonSupplier, r.counterpartyName ?? '—'),
                  (l.imeiRowReceiptNo, r.docNo ?? '—'),
                ] else
                  (l.imeiSecHistory, imeiEntryLabel(r, l)),
                if (canCost) (l.commonCost, Money.format(r.amount ?? u.unitCost)),
                (l.imeiRowReceivedBy, r.userName ?? '—'),
              ]),
              if (r.docType == ImeiDocType.goodsReceipts && canReceipts) ...[
                const SizedBox(height: DdSpace.s12),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: OutlinedButton.icon(
                    key: const ValueKey('imei-open-receipt'),
                    onPressed: () => showReceiptDocument(context, r.docId),
                    icon: const DdIcon(DdIcons.packagePlus, size: DdSizesTokens.iconSm),
                    label: Text(l.imeiOpenReceipt),
                  ),
                ),
              ],
            ]),
          );

    // ---- sold
    final s = card.sold;
    final sold = s == null
        ? null
        : DdCard(
            key: const ValueKey('imei-card-sold'),
            title: l.imeiSecSale,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _KvRows(rows: [
                (l.commonDate, formatDateTime(s.at)),
                (l.imeiRowSaleNo, s.docNo ?? '—'),
                (l.imeiRowCashier, s.userName ?? '—'),
                if (canCustomers)
                  (
                    l.imeiRowCustomer,
                    [?s.counterpartyName, ?s.counterpartyPhone].join(', ').ifEmpty('—'),
                  ),
                if (s.amount != null) (l.imeiRowPrice, Money.format(s.amount!)),
                if ((s.registerName ?? s.deviceCode) != null) (l.imeiRowRegister, s.registerName ?? s.deviceCode!),
                if (s.warrantyUntil != null) (l.imeiRowWarrantyUntil, formatDate(s.warrantyUntil!)),
              ]),
              if (canSales && s.docNo != null) ...[
                const SizedBox(height: DdSpace.s12),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: OutlinedButton.icon(
                    key: const ValueKey('imei-open-sale'),
                    onPressed: () => _openSale(context, s),
                    icon: const DdIcon(DdIcons.receiptText, size: DdSizesTokens.iconSm),
                    label: Text(l.imeiOpenSale),
                  ),
                ),
              ],
            ]),
          );

    // ---- history
    final history = DdCard(
      key: const ValueKey('imei-card-history'),
      title: l.imeiSecHistory,
      padding: const EdgeInsets.symmetric(vertical: DdSpace.s8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final (i, e) in card.timeline.indexed)
          _TimelineRow(
            entry: e,
            first: i == 0,
            canCost: canCost,
            canCustomers: canCustomers,
            onTap: (e.docType == ImeiDocType.sales && canSales && e.docNo != null) ||
                    (e.docType == ImeiDocType.goodsReceipts && canReceipts)
                ? () => openEntry(e)
                : null,
          ),
      ]),
    );

    // ---- warranty
    final warranty = card.warranty.isEmpty
        ? null
        : DdCard(
            title: l.imeiSecWarranty,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final w in card.warranty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: DdSpace.s6),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${l.imeiDocNo(w.docNo)} · ${formatDate(w.at)} · ${warrantyStatusLabel(w.status, l)}',
                        style: t.bodyStrong.copyWith(color: c.textPrimary)),
                    Text(
                      [w.problem, ?w.resolution, w.bySerial ? l.imeiWarrantyBySerial : l.imeiWarrantyBySale]
                          .join(' · '),
                      style: t.bodySm.copyWith(color: c.textSecondary),
                    ),
                  ]),
                ),
            ]),
          );

    const gap = SizedBox(height: DdSpace.s16);
    // «мы продали? когда, где»: the sale first, then where it came from.
    final left = [header, if (sold != null) ...[gap, sold], if (received != null) ...[gap, received]];
    final right = [history, if (warranty != null) ...[gap, warranty]];
    if (wide) {
      return SingleChildScrollView(
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: left)),
          const SizedBox(width: DdSpace.s16),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: right)),
        ]),
      );
    }
    return ListView(children: [...left, gap, ...right]);
  }
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

/// Label / value rows (2 : 3, values start-aligned and wrapping), so long
/// labels («Себестоимость», uz/ky words) never break inside a word at 390.
class _KvRows extends StatelessWidget {
  const _KvRows({required this.rows});
  final List<(String, String)> rows;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    final t = context.dd.type;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final (i, (k, v)) in rows.indexed)
        Container(
          padding: const EdgeInsets.symmetric(vertical: DdSpace.s8),
          decoration: BoxDecoration(border: i == 0 ? null : Border(top: BorderSide(color: c.borderSubtle))),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(flex: 2, child: Text(k, style: t.body.copyWith(color: c.textSecondary))),
            const SizedBox(width: DdSpace.s12),
            Expanded(flex: 3, child: SelectableText(v, style: t.body.copyWith(color: c.textPrimary))),
          ]),
        ),
    ]);
  }
}

class _TimelineRow extends StatelessWidget {
  const _TimelineRow({
    required this.entry,
    required this.first,
    required this.canCost,
    required this.canCustomers,
    this.onTap,
  });
  final ImeiTimelineEntry entry;
  final bool first;
  final bool canCost;
  final bool canCustomers;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    final t = dd.type;
    final e = entry;
    final receipt = e.docType == ImeiDocType.goodsReceipts;
    final tone = e.qty > 0 ? DdTone.success : (e.kind == ImeiEventKind.sale ? DdTone.info : DdTone.neutral);
    final details = [
      if (e.docNo != null) l.imeiDocNo(e.docNo!),
      ?e.userName,
      if (receipt || canCustomers) ?e.counterpartyName,
      if (e.amount != null && (!receipt || canCost)) Money.format(e.amount!),
      if (e.restock != null) e.restock! ? l.imeiReturnToStock : l.imeiReturnNotToStock,
      if ((e.reason ?? '').isNotEmpty) e.reason!,
      if (e.implicit) l.imeiImplicit,
    ];
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s8),
        decoration: BoxDecoration(border: first ? null : Border(top: BorderSide(color: c.borderSubtle))),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.only(top: DdSpace.s6),
            child: Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: tone.colors(c).text, shape: BoxShape.circle),
            ),
          ),
          const SizedBox(width: DdSpace.s12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(imeiEntryLabel(e, l), style: t.bodyStrong.copyWith(color: c.textPrimary)),
              if (details.isNotEmpty)
                Text(details.join(' · '), style: t.bodySm.copyWith(color: c.textSecondary)),
            ]),
          ),
          const SizedBox(width: DdSpace.s8),
          Text(formatDateTime(e.at), style: t.caption.copyWith(color: c.textTertiary)),
        ]),
      ),
    );
  }
}

// ------------------------------------------------------------------ lookup

/// «Узнать по IMEI»: a field and the camera. A full IMEI of one phone shows
/// its card here; several phones (or the last digits) show the list.
class ImeiLookupPage extends ConsumerStatefulWidget {
  const ImeiLookupPage({super.key, this.initialQuery, this.scanOnOpen = false});
  final String? initialQuery;
  final bool scanOnOpen;

  @override
  ConsumerState<ImeiLookupPage> createState() => _ImeiLookupPageState();
}

class _ImeiLookupPageState extends ConsumerState<ImeiLookupPage> {
  late final _search = TextEditingController(text: widget.initialQuery);
  late String _q = ImeiNumber.strip(widget.initialQuery ?? '');

  @override
  void initState() {
    super.initState();
    if (widget.scanOnOpen) WidgetsBinding.instance.addPostFrameCallback((_) => _scan());
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _scan() async {
    if (!mounted || !ref.read(cameraScanSupportProvider)) return;
    final code = await ref.read(cameraScannerProvider).scanOne(context, title: context.l10n.imeiLookupTitle);
    if (code != null && mounted) _set(code);
  }

  void _set(String raw) => setState(() {
        if (_search.text != raw) _search.text = raw;
        _q = ImeiNumber.strip(raw);
      });

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.dd.colors;
    final q = _q;
    Widget body;
    // 14 digits (no check digit) or an IMEISV (16): the IMEI they stand for
    final asImei = ImeiNumber.lookupImeiOf(q);
    final problem = q.length >= ImeiNumber.length && !(q.length == 16 && asImei != null) ? imeiProblemText(q, l) : null;
    if (q.isEmpty) {
      body = DdEmptyState(title: l.imeiLookupTitle, message: l.imeiLookupStart);
    } else if (problem != null) {
      body = DdEmptyState(kind: DdEmptyKind.noResults, title: problem, message: l.imeiLookupStart);
    } else if (q.length < 4 || !RegExp(r'^\d+$').hasMatch(q)) {
      body = DdEmptyState(kind: DdEmptyKind.noResults, title: l.commonNothingFound, message: l.imeiLookupHint);
    } else {
      body = AsyncView<List<ImeiHit>>(
        value: ref.watch(imeiFindProvider(q)),
        data: (hits) {
          if (hits.isEmpty) {
            return DdEmptyState(
              key: const ValueKey('imei-not-found'),
              kind: DdEmptyKind.noResults,
              title: q.length == ImeiNumber.length
                  ? l.imeiNotFoundTitle(q)
                  : (q.length == 16 && asImei != null ? l.imeiNotFoundTitle(asImei) : l.commonNothingFound),
              message: l.imeiNotFoundMessage,
            );
          }
          final exact = q.length == ImeiNumber.length || hits.every((h) => h.matched != 'suffix');
          final note = asImei != null && exact
              ? Padding(
                  padding: const EdgeInsets.only(bottom: DdSpace.s8),
                  child: Text(l.imeiLookupAs(asImei),
                      key: const ValueKey('imei-lookup-as'),
                      style: context.dd.type.bodySm.copyWith(color: c.textSecondary)),
                )
              : null;
          if (hits.length == 1 && exact) {
            final card = ImeiCardView(unitId: hits.first.unit.id);
            if (note == null) return card;
            return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch, children: [note, Expanded(child: card)]);
          }
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            ?note,
            Text(l.imeiFound('${hits.length}'), style: context.dd.type.label.copyWith(color: c.textSecondary)),
            const SizedBox(height: DdSpace.s8),
            Expanded(
              child: ListView.separated(
                itemCount: hits.length,
                separatorBuilder: (_, _) => Divider(height: 1, color: c.borderSubtle),
                itemBuilder: (_, i) => _HitTile(hit: hits[i]),
              ),
            ),
          ]);
        },
      );
    }
    return PageScaffold(
      title: l.imeiLookupTitle,
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: SearchField(
              key: const ValueKey('imei-lookup-field'),
              controller: _search,
              autofocus: !widget.scanOnOpen,
              hint: l.imeiLookupHint,
              onChanged: _set,
              onSubmitted: _set,
            ),
          ),
          if (ref.watch(cameraScanSupportProvider)) ...[
            const SizedBox(width: DdSpace.s8),
            CameraScanButton(onCode: _set, title: l.imeiLookupTitle, expect: ScanExpect.imei),
          ],
        ]),
        const SizedBox(height: DdSpace.s16),
        Expanded(child: body),
      ]),
    );
  }
}

class _HitTile extends ConsumerWidget {
  const _HitTile({required this.hit});
  final ImeiHit hit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    final u = hit.unit;
    final match = switch (hit.matched) {
      'imei2' => l.imeiMatchImei2,
      'prev' => l.imeiMatchPrev,
      _ => null,
    };
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: DdSpace.s4),
      onTap: () => openImeiCard(context, u.id),
      title: Text(hit.productName, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Text([u.serialNo, ?u.serialNo2, ?match].join(' · '), style: t.monoSm.copyWith(color: c.textSecondary)),
      // «in stock» only when certain, as on the card (ImeiCard.certain)
      trailing: ImeiStatusPill(
          status: u.status,
          certain: !(u.status == ImeiStatus.inStock &&
              (ref.watch(imeiAvailabilityProvider(u.productId)).value?.uncertain ?? false))),
    );
  }
}
