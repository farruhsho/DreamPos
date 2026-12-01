// Warranty / service claims: list with status groups and search,
// master-detail, new claim (by receipt or manual), status workflow.
// Deep link: /warranty?receipt=<number> opens "new claim" for that receipt.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/subscription_ui.dart' show SubFeature, ensureFeature;
import '../../core/doc_number.dart';
import '../../core/providers.dart';
import '../../core/design/design.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../customers/crm_ui.dart';
import 'claim_detail.dart';
import 'claim_form.dart';
import '../../modules/m23_service/application/warranty_act.dart';
import '../../modules/m23_service/domain/warranty_logic.dart';
import '../../modules/m23_service/data/warranty_repository.dart';

class WarrantyScreen extends ConsumerStatefulWidget {
  const WarrantyScreen({super.key});

  @override
  ConsumerState<WarrantyScreen> createState() => _WarrantyScreenState();
}

class _WarrantyScreenState extends ConsumerState<WarrantyScreen> {
  ClaimsFilter _filter = const ClaimsFilter();
  String? _selected;
  List<ClaimRow>? _last;
  String? _handledLink;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    String? receipt;
    try {
      receipt = GoRouterState.of(context).uri.queryParameters['receipt'];
    } catch (_) {
      receipt = null; // not under go_router (tests)
    }
    if (receipt == null) {
      _handledLink = null; // the same link may be followed again later
    } else if (receipt != _handledLink) {
      _handledLink = receipt;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _create(receipt: receipt);
      });
    }
  }

  Future<void> _create({String? receipt}) async {
    // R3: no NEW claims outside the tariff (open ones can still be closed).
    if (!ensureFeature(context, ref, SubFeature.warranty)) return;
    final claim = await showNewClaim(context, receipt: receipt);
    if (claim == null || !mounted) return;
    setState(() => _selected = claim.id);
    if (!context.isWide) {
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => ClaimDetailPage(claimId: claim.id)));
    }
    final print = await confirm(
      context,
      title: context.l10n.warrantyClaimAccepted(docNo(claim.number, claim.deviceCode)),
      message: context.l10n.warrantyPrintActQuestion,
      ok: context.l10n.warrantyPrintAct,
    );
    if (!print || !mounted) return;
    final db = ref.read(databaseProvider);
    await runGuarded(context, () async {
      final row = await watchClaim(db, claim.id).first;
      if (row != null) await printClaimAct(db, row);
    });
  }

  void _open(String id) {
    if (context.isWide) {
      setState(() => _selected = id);
    } else {
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => ClaimDetailPage(claimId: id)));
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(settingsProvider);
    final async = ref.watch(claimsProvider(_filter));
    if (async.hasValue) _last = async.value;
    final wide = context.isWide;
    final l = context.l10n;
    final dd = context.dd;
    final g = ddPageGutter(context);
    // no claims at all: one centred empty state instead of a pointless split
    final nothingYet =
        (_last?.isEmpty ?? false) && _filter.query.isEmpty && _filter.group == ClaimGroup.all && _selected == null;

    final list = CrmListCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CrmTabs<ClaimGroup>(
            tabs: [for (final gr in ClaimGroup.values) CrmTab(gr, gr.labelIn(l))],
            selected: _filter.group,
            onSelected: (gr) => setState(() => _filter = _filter.copyWith(group: gr)),
          ),
          CrmFilterBar(
            children: [
              CrmSearchSlot(
                width: 320,
                child: SearchField(
                  autofocus: wide,
                  hint: wide ? l.warrantySearchHintWide : l.warrantySearchHint,
                  onChanged: (v) => setState(() => _filter = _filter.copyWith(query: v)),
                ),
              ),
            ],
          ),
          if (async.isLoading && _last != null) const LinearProgressIndicator(minHeight: 2),
          Expanded(child: _listBody(async)),
        ],
      ),
    );

    final Widget body;
    if (nothingYet) {
      body = CrmListCard(
        child: Center(child: SingleChildScrollView(child: _listBody(async))),
      );
    } else if (!wide) {
      body = list;
    } else {
      body = Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(flex: 5, child: list),
          const SizedBox(width: DdSpace.s16),
          Expanded(
            flex: 6,
            child: _selected == null
                ? CrmListCard(
                    child: Center(
                      child: DdEmptyState(
                        icon: Icons.touch_app_outlined, // lucide: mouse-pointer-click
                        title: l.warrantySelectClaim,
                        message: l.warrantySelectClaimHint,
                      ),
                    ),
                  )
                : ClaimDetailView(
                    key: ValueKey(_selected),
                    claimId: _selected!,
                    padding: const EdgeInsets.only(bottom: DdSpace.s16),
                  ),
          ),
        ],
      );
    }

    return Scaffold(
      backgroundColor: dd.colors.canvas,
      // the empty state already carries the "new claim" button
      floatingActionButton: wide || nothingYet
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _create(),
              icon: const DdIcon(DdIcons.plus),
              label: Text(l.warrantyClaimFab),
            ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(g, g, g, DdSpace.s16),
            child: CrmPageHeader(
              title: l.warrantyTitle,
              subtitle: l.warrantySubtitle,
              actions: [
                if (wide)
                  FilledButton.icon(
                    onPressed: () => _create(),
                    icon: const DdIcon(DdIcons.plus),
                    label: Text(l.warrantyNewClaim),
                  ),
              ],
            ),
          ),
          Expanded(
            child: Padding(padding: EdgeInsets.fromLTRB(g, 0, g, g), child: body),
          ),
        ],
      ),
    );
  }

  Widget _listBody(AsyncValue<List<ClaimRow>> async) {
    final rows = async.value ?? _last;
    final l = context.l10n;
    if (rows == null) {
      if (async.hasError) {
        return ErrorView(error: async.error!, onRetry: () => ref.invalidate(claimsProvider(_filter)));
      }
      return const CrmSkeletonList();
    }
    if (rows.isEmpty) {
      final filtered = _filter.query.isNotEmpty || _filter.group != ClaimGroup.all;
      if (filtered) {
        return SingleChildScrollView(
          child: CrmEmpty(
            left: true,
            icon: DdIcons.search,
            title: l.commonNothingFound,
            message: l.warrantyEmptyFiltered,
          ),
        );
      }
      return CrmEmpty(
        icon: DdIcons.shieldCheck,
        title: l.warrantyEmptyTitle,
        message: l.warrantyEmptyHint,
        actions: [
          FilledButton.icon(
            onPressed: () => _create(),
            icon: const DdIcon(DdIcons.plus),
            label: Text(l.warrantyNewClaim),
          ),
        ],
      );
    }
    final more = rows.length >= _filter.limit;
    return ListView.builder(
      // room for the FAB on phones
      padding: EdgeInsets.only(bottom: context.isWide ? 0 : 88),
      itemCount: rows.length + (more ? 1 : 0),
      itemBuilder: (context, i) {
        if (i == rows.length) {
          return Container(
            padding: const EdgeInsets.all(DdSpace.s12),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: context.dd.colors.borderSubtle)),
            ),
            child: Center(
              child: TextButton.icon(
                onPressed: () =>
                    setState(() => _filter = _filter.copyWith(limit: _filter.limit + ClaimsFilter.pageSize)),
                icon: const DdIcon(DdIcons.chevronDown, size: DdSizesTokens.iconSm),
                label: Text(l.warrantyShowMore),
              ),
            ),
          );
        }
        return _ClaimTile(
          row: rows[i],
          selected: rows[i].claim.id == _selected,
          last: i == rows.length - 1 && !more,
          onTap: () => _open(rows[i].claim.id),
        );
      },
    );
  }
}

/// `dd-list-item` of a claim: status-tinted tile, «№ · product», meta lines,
/// status pill and the age of an open claim.
class _ClaimTile extends StatelessWidget {
  const _ClaimTile({required this.row, required this.selected, required this.onTap, required this.last});
  final ClaimRow row;
  final bool selected;
  final VoidCallback onTap;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    final cl = row.claim;
    final days = DateTime.now().difference(cl.createdAt).inDays;
    final overdue = WStatus.open.contains(cl.status) && days >= 14;
    return CrmRow(
      selected: selected,
      onTap: onTap,
      divider: !last,
      crossAxisAlignment: CrossAxisAlignment.start,
      leading: CrmIconTile(icon: DdIcons.shieldCheck, tone: warrantyStatusTone(cl.status)),
      title: Text(
        '№${docNo(cl.number, cl.deviceCode)} · ${row.productName ?? l.warrantyNoProduct}',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      metaWidget: Text(
        [
          formatDate(cl.createdAt),
          ?row.customerName,
          if (cl.serialNumber != null) 'S/N ${cl.serialNumber}',
          if (row.saleNumber != null) l.warrantyReceiptShort(row.saleNo!),
          cl.problem,
        ].join(' · '),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: dd.type.caption.copyWith(color: c.textTertiary, fontWeight: FontWeight.w400),
      ),
      trailing: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          warrantyStatusPill(cl.status, l),
          if (overdue)
            Padding(
              padding: const EdgeInsets.only(top: DdSpace.s4),
              child: CrmIconText(
                icon: DdIcons.alertTriangle,
                text: l.warrantyDaysShort('$days'),
                color: c.warningText,
                style: dd.type.caption,
              ),
            ),
        ],
      ),
    );
  }
}
