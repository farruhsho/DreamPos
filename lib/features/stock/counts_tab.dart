import '../../core/doc_number.dart';
import 'dart:async';

import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database.dart';
import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../core/design/design.dart';
import '../../core/hardware/camera/camera_scan.dart';
import '../../core/widgets/pickers.dart';
import '../../core/widgets/product_hooks.dart';
import '../../core/widgets/widgets.dart';
import '../../core/barcode/scan_label.dart' show imeiDigitsOf;
import '../../core/db/imei_state.dart' show ImeiStatus;
import '../../modules/m06_stock/application/imei_providers.dart';
import '../../modules/m22_data/application/subscription_providers.dart' show phoneShopProvider;
import '../../modules/m06_stock/application/inventory_logic.dart';
import '../../modules/m06_stock/application/inventory_pdf.dart';
import 'imei_ui.dart' show imeiStatusLabel;
import 'stock_tab.dart' show InvChipBar;
import 'stock_ui.dart';
import '../../l10n/l10n.dart';

/// Tone of a count status: in progress (draft) → primary, completed →
/// success, cancelled → neutral.
DdTone countStatusTone(String s) => switch (s) {
  'draft' => DdTone.primary,
  'completed' => DdTone.success,
  _ => DdTone.neutral,
};

/// Status pill of a count.
Widget countStatusPill(BuildContext context, String status) =>
    DdStatusPill(label: countStatusLabelsOf(context.l10n)[status] ?? status, tone: countStatusTone(status));

/// «Инвентаризация» ↔ STK-11: list of counts with a master-detail editor
/// (two cards on wide screens).
class CountsTab extends ConsumerStatefulWidget {
  const CountsTab({super.key});
  @override
  ConsumerState<CountsTab> createState() => _CountsTabState();
}

class _CountsTabState extends ConsumerState<CountsTab> {
  String? _selected;

  Future<void> _create(bool wide) async {
    final id = await showFormDialog<String>(
      context,
      title: context.l10n.invNewCount,
      width: 640,
      child: const _CreateCount(),
    );
    if (id == null || !mounted) return;
    _open(id, wide);
  }

  void _open(String id, bool wide) {
    if (wide) {
      setState(() => _selected = id);
    } else {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            appBar: AppBar(title: Text(context.l10n.invCount)),
            body: Padding(
              padding: const EdgeInsets.all(DdSpace.s16),
              child: CountEditor(countId: id),
            ),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final wide = c.maxWidth >= 1000;
        final list = _CountList(
          selected: wide ? _selected : null,
          onOpen: (id) => _open(id, wide),
          onCreate: () => _create(wide),
        );
        if (!wide) return list;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(width: 340, child: list),
            const SizedBox(width: DdSpace.s24),
            Expanded(
              child: _selected == null
                  ? DdListCard(
                      child: DdEmptyState(
                        title: context.l10n.invSelectCount,
                        message: context.l10n.invSelectCountMessage,
                      ),
                    )
                  : CountEditor(key: ValueKey(_selected), countId: _selected!),
            ),
          ],
        );
      },
    );
  }
}

class _CountList extends ConsumerWidget {
  const _CountList({required this.selected, required this.onOpen, required this.onCreate});
  final String? selected;
  final ValueChanged<String> onOpen;
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Full width in the narrow master pane / on phones; natural width when
        // the list spans a tablet screen, so the button isn't a 900px bar.
        LayoutBuilder(
          builder: (context, box) {
            final btn = FilledButton.icon(
              onPressed: onCreate,
              icon: const DdIcon(DdIcons.plus, size: DdSizesTokens.iconSm),
              label: Text(l.invNewCount),
            );
            return box.maxWidth > 560 ? Align(alignment: AlignmentDirectional.centerStart, child: btn) : btn;
          },
        ),
        const SizedBox(height: DdSpace.s16),
        Expanded(
          child: DdListCard(
            child: AsyncView(
              value: ref.watch(inventoryCountsProvider),
              data: (list) => list.isEmpty
                  ? DdEmptyState(title: l.invNoCountsYet, message: l.invNoCountsMessage)
                  : ListView.builder(
                      itemCount: list.length,
                      itemBuilder: (_, i) {
                        final cn = list[i];
                        final sel = cn.id == selected;
                        // Count row: «Инвентаризация №N» + status pill, then
                        // date · note.
                        return Material(
                          type: MaterialType.transparency,
                          child: InkWell(
                            onTap: () => onOpen(cn.id),
                            hoverColor: sel ? c.primarySubtleHover : c.surface3,
                            splashFactory: NoSplash.splashFactory,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s12),
                              decoration: BoxDecoration(
                                color: sel ? c.primarySubtle : null,
                                border: Border(bottom: BorderSide(color: c.borderSubtle)),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          l.invCountTitle(docNo(cn.number, cn.deviceCode)),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: t.bodyStrong.copyWith(color: sel ? c.primaryText : c.textPrimary),
                                        ),
                                      ),
                                      const SizedBox(width: DdSpace.s8),
                                      countStatusPill(context, cn.status),
                                    ],
                                  ),
                                  const SizedBox(height: DdSpace.s2),
                                  Text(
                                    [formatDateTime(cn.createdAt), if (cn.note != null) cn.note!].join(' · '),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: t.bodySm.copyWith(color: c.textTertiary),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ create

class _CreateCount extends ConsumerStatefulWidget {
  const _CreateCount();
  @override
  ConsumerState<_CreateCount> createState() => _CreateCountState();
}

class _CreateCountState extends ConsumerState<_CreateCount> {
  CountScope _scope = CountScope.all;
  String? _categoryId;
  final _products = <Product>[];
  final _note = TextEditingController();
  bool _busy = false;

  Future<void> _addProduct() async {
    final p = await pickProduct(context, title: context.l10n.invAddToCount);
    if (p != null && !_products.any((x) => x.id == p.id)) setState(() => _products.add(p));
  }

  Future<void> _submit() async {
    if (_busy) return;
    if (_scope == CountScope.category && _categoryId == null) {
      showError(context, context.l10n.invSelectCategory);
      return;
    }
    if (_scope == CountScope.selected && _products.isEmpty) {
      showError(context, context.l10n.invAddAtLeastOneProduct);
      return;
    }
    setState(() => _busy = true);
    try {
      final id = await ref
          .read(inventoryRepoProvider)
          .createCount(
            scope: _scope,
            categoryId: _categoryId,
            productIds: _products.map((p) => p.id).toList(),
            userId: ref.read(sessionProvider)?.user.id,
            note: _note.text,
          );
      if (mounted) Navigator.pop(context, id);
    } catch (e) {
      if (mounted) {
        showError(context, e);
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cats = ref.watch(invCategoriesProvider).value ?? const <Category>[];
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    final compact = context.isCompact;
    // «Что считаем»: `stk-choice` cards with the same CountScope values.
    final scopes = [
      (CountScope.all, compact ? l.commonAll : l.invAllProducts, DdIcons.boxes),
      (CountScope.category, l.commonCategory, DdIcons.folder),
      (CountScope.selected, l.invSelected, DdIcons.list),
    ];
    final cards = [
      for (final (scope, label, icon) in scopes)
        _ScopeCard(label: label, icon: icon, selected: _scope == scope, onTap: () => setState(() => _scope = scope)),
    ];
    return SingleChildScrollView(
      padding: const EdgeInsets.all(DdSpace.s24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              for (final (i, card) in cards.indexed) ...[
                if (i > 0) const SizedBox(width: DdSpace.s8),
                Expanded(child: card),
              ],
            ],
          ),
          const SizedBox(height: DdSpace.s16),
          if (_scope == CountScope.category)
            DdField(
              label: l.invCategoryRequired,
              child: DropdownButtonFormField<String>(
                initialValue: _categoryId,
                isExpanded: true,
                icon: DdIcon(DdIcons.chevronDown, size: DdSizesTokens.iconSm, color: c.textTertiary),
                items: [for (final c in cats) DropdownMenuItem(value: c.id, child: Text(c.name))],
                onChanged: (v) => setState(() => _categoryId = v),
              ),
            ),
          if (_scope == CountScope.selected) ...[
            if (_products.isNotEmpty)
              DdListCard(
                child: Column(
                  children: [
                    for (final (i, p) in _products.indexed)
                      DdTableRow(
                        divider: i < _products.length - 1,
                        children: [
                          Expanded(child: DdTitleCell(p.name, sub: l.invStockAfter(Qty.format(p.stockQty, p.unit)))),
                          IconButton(
                            tooltip: l.invRemove,
                            icon: DdIcon(DdIcons.x, size: DdSizesTokens.iconSm, color: c.textSecondary),
                            onPressed: () => setState(() => _products.remove(p)),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            const SizedBox(height: DdSpace.s8),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton.icon(
                onPressed: _addProduct,
                icon: const DdIcon(DdIcons.plus, size: DdSizesTokens.iconSm),
                label: Text(l.invAddProduct),
              ),
            ),
          ],
          const SizedBox(height: DdSpace.s16),
          DdTextField(
            label: l.commonComment,
            controller: _note,
            hint: l.invCountNoteHint,
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: DdSpace.s12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DdIcon(DdIcons.info, size: DdSizesTokens.iconSm, color: c.infoText),
              const SizedBox(width: DdSpace.s8),
              Expanded(
                child: Text(l.invCountCreateInfo, style: t.bodySm.copyWith(color: c.textSecondary)),
              ),
            ],
          ),
          const SizedBox(height: DdSpace.s20),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: FilledButton.icon(
              onPressed: _busy ? null : _submit,
              icon: const DdIcon(DdIcons.clipboardCheck, size: DdSizesTokens.iconSm),
              label: Text(l.commonCreate),
            ),
          ),
        ],
      ),
    );
  }
}

/// `stk-choice` card: radio dot, icon and title; the selected card has a
/// `primary` border and `primarySubtle` ground.
class _ScopeCard extends StatelessWidget {
  const _ScopeCard({required this.label, required this.icon, required this.selected, required this.onTap});
  final String label;
  final DdIconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    final t = context.dd.type;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: DdRadius.borderLg,
          splashFactory: NoSplash.splashFactory,
          child: Container(
            constraints: const BoxConstraints(minHeight: 72),
            padding: const EdgeInsets.symmetric(horizontal: DdSpace.s12, vertical: DdSpace.s12),
            decoration: BoxDecoration(
              color: selected ? c.primarySubtle : c.surface,
              border: Border.all(color: selected ? c.primary : c.borderDefault, width: selected ? 1.5 : 1),
              borderRadius: DdRadius.borderLg,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    DdIcon(icon, size: DdSizesTokens.iconSm, color: selected ? c.primaryText : c.textSecondary),
                    const Spacer(),
                    Container(
                      width: 16,
                      height: 16,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: selected ? c.primary : c.borderStrong, width: selected ? 5 : 1.5),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: DdSpace.s8),
                Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: t.bodyStrong.copyWith(color: selected ? c.primaryText : c.textPrimary),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ editor

enum _LineFilter { all, uncounted, diff }

final _countMovesProvider = StreamProvider.family<Map<String, double>, String>((ref, countId) {
  final db = ref.watch(databaseProvider);
  return (db.select(db.stockMovements)..where((m) => m.refType.equals('count') & m.refId.equals(countId))).watch().map(
    (l) => {for (final m in l) m.productId: m.qty},
  );
});

class CountEditor extends ConsumerStatefulWidget {
  const CountEditor({super.key, required this.countId});
  final String countId;
  @override
  ConsumerState<CountEditor> createState() => _CountEditorState();
}

class _CountEditorState extends ConsumerState<CountEditor> {
  final _ctl = <String, TextEditingController>{};
  final _pending = <String, double?>{};

  /// When each pending value was typed: the counting moment of the line
  /// (INV §8.5), not the moment of the delayed save.
  final _pendingAt = <String, DateTime>{};
  final _scan = TextEditingController();
  final _scanFocus = FocusNode();
  Timer? _save;
  String _q = '';
  _LineFilter _filter = _LineFilter.all;
  bool _busy = false;

  late final InventoryRepo _repo;

  @override
  void initState() {
    super.initState();
    _repo = ref.read(inventoryRepoProvider);
  }

  @override
  void dispose() {
    _save?.cancel();
    if (_pending.isNotEmpty) {
      // Best-effort flush when leaving the editor.
      final p = Map.of(_pending);
      _repo.saveCounted(widget.countId, p, countedAt: Map.of(_pendingAt)).catchError((_) {});
    }
    for (final c in _ctl.values) {
      c.dispose();
    }
    _scan.dispose();
    _scanFocus.dispose();
    super.dispose();
  }

  TextEditingController _controller(InventoryCountItem it) =>
      _ctl.putIfAbsent(it.id, () => TextEditingController(text: it.countedQty == null ? '' : _fmt(it.countedQty!)));

  String _fmt(double q) => Qty.format(q);

  void _onEdit(InventoryCountItem it, String v, String unit) {
    final t = v.trim();
    final q = QtyField.parse(t);
    _pendingAt[it.id] = DateTime.now();
    if (t.isEmpty) {
      _pending[it.id] = null;
    } else if (validateQty(q, unit, allowZero: true) == null) {
      _pending[it.id] = q;
    } else {
      _pending.remove(it.id); // invalid input is never saved
    }
    _save?.cancel();
    _save = Timer(const Duration(milliseconds: 700), _flush);
    setState(() {});
  }

  Future<void> _flush() async {
    _save?.cancel();
    if (_pending.isEmpty) return;
    final p = Map.of(_pending);
    final at = {for (final id in p.keys) if (_pendingAt[id] != null) id: _pendingAt[id]!};
    _pending.clear();
    _pendingAt.clear();
    try {
      await _repo.saveCounted(widget.countId, p, countedAt: at);
    } catch (e) {
      if (mounted) showError(context, e);
    }
    if (mounted) setState(() {});
  }

  /// Scans are processed strictly one after another: a hardware scanner can
  /// fire several codes before the drift stream delivers the previous write,
  /// and each +1 must build on the value actually stored.
  Future<void> _scanQueue = Future.value();

  void _onScan(String code) {
    final c = code.trim();
    _scan.clear();
    _scanFocus.requestFocus();
    if (c.isEmpty) return;
    _scanQueue = _scanQueue.then((_) => _scanOne(c)).catchError((Object e) {
      if (mounted) showError(context, e);
    });
  }

  /// Finds the sheet line of a scanned code (shared by the hardware scanner
  /// and the camera).
  Future<_ScanHit> _lookup(String c) async {
    final db = ref.read(databaseProvider);
    final items = await (db.select(
      db.inventoryCountItems,
    )..where((i) => i.countId.equals(widget.countId) & i.deletedAt.isNull())).get();
    final byProduct = {for (final i in items) i.productId: i};
    final products = ref.read(invProductMapProvider).value ?? const <String, Product>{};
    final it = items
        .where((i) => products[i.productId]?.barcode == c || products[i.productId]?.sku == c)
        .firstOrNull;
    if (it != null) return _ScanHit(product: products[it.productId], item: it);
    final found = await findByCode(db, c);
    if (found != null) return _ScanHit(product: found, item: byProduct[found.id]);
    // a phone box counted by its IMEI (the neighbour of the small EAN): the
    // phone's product, each phone once per count
    final imei = ref.read(phoneShopProvider) ? imeiDigitsOf(c) : null;
    if (imei == null) return const _ScanHit();
    final phone = await _phoneOf(imei);
    if (phone == null) return _ScanHit(imei: imei);
    if (phone.status != ImeiStatus.inStock && mounted) {
      // an empty box kept after the sale, a written-off phone: not here
      final l = context.l10n;
      return _ScanHit(imei: imei, refusal: '${l.errImeiNotInStock(imei)}. ${l.imeiStatusLine(imeiStatusLabel(phone.status, l))}');
    }
    final p = await productById(db, phone.productId);
    if (p == null) return _ScanHit(imei: imei);
    return _ScanHit(product: p, item: byProduct[p.id], imei: imei, phone: phone.id);
  }

  /// The last box counted by one of its codes only (its barcode, or its
  /// IMEI) in a phone shop: the other code of that box read next completes
  /// it — one box, one +1.
  ({String productId, String? phone, DateTime at})? _openBox;

  /// How long a box stays open for its other code.
  static const _boxWindow = Duration(seconds: 30);

  /// True when [hit] is the other code of the box counted just before
  /// (its barcode, then its IMEI, or the other way round): nothing more to
  /// count. [both]: the scan carried the barcode and the IMEI together (a
  /// camera label) — a box of its own unless [repeat] (the camera read the
  /// same barcode a moment ago, now with its IMEIs).
  bool _completesBox(_ScanHit hit, {bool both = false, bool repeat = false}) {
    final box = _openBox;
    final p = hit.product;
    if (box == null || p == null || box.productId != p.id) return false;
    if (DateTime.now().difference(box.at) > _boxWindow) return false;
    if (both && !repeat) return false;
    final phone = hit.phone;
    final completes = box.phone == null ? phone != null : phone == null;
    if (completes) _openBox = null;
    return completes;
  }

  /// [hit] was counted +1: the box stays open for its other code.
  void _counted(_ScanHit hit, {bool both = false}) {
    final p = hit.product;
    _openBox = p == null || both || !ref.read(phoneShopProvider) ? null : (productId: p.id, phone: hit.phone, at: DateTime.now());
  }

  /// The message for a code that completed the box before it.
  String _sameBoxText(_ScanHit hit) {
    final l = context.l10n;
    final name = hit.product?.name ?? '';
    return hit.phone != null ? l.invCountSameBoxImei(name, hit.imei ?? '') : l.invCountSameBoxBarcode(name);
  }

  /// The phone with IMEI [digits] (one in stock first).
  Future<ImeiUnit?> _phoneOf(String digits) async {
    final hits = await ref.read(imeiLookupProvider).find(digits);
    final own = hits.where((h) => h.matched != 'suffix').toList();
    return (own.where((h) => h.unit.status == ImeiStatus.inStock).firstOrNull ?? own.firstOrNull)?.unit;
  }

  /// Phones counted by their IMEI in this count (on this screen): a box
  /// scanned twice is counted once.
  final _countedPhones = <String>{};

  /// The refusal for a phone counted already (null: count it now).
  String? _phoneCounted(_ScanHit hit) {
    final phone = hit.phone;
    if (phone == null) return null;
    if (!_countedPhones.add(phone)) return context.l10n.invCountPhoneTwice(hit.product?.name ?? '', hit.imei ?? '');
    return null;
  }

  /// Counted quantity of [item]: unsaved typing wins over the stored value.
  double _current(InventoryCountItem item) =>
      Qty.round((_pending.containsKey(item.id) ? _pending[item.id] : item.countedQty) ?? 0);

  /// Sets the counted quantity of [item] (saved at once).
  Future<void> _setCounted(InventoryCountItem item, double next) async {
    _controller(item).text = _fmt(next);
    _pending[item.id] = next;
    _pendingAt[item.id] = DateTime.now();
    await _flush();
  }

  Future<void> _scanOne(String c) async {
    if (!mounted) return;
    final l = context.l10n;
    final hit = await _lookup(c);
    if (!mounted) return;
    final found = hit.product;
    if (hit.refusal != null) {
      showError(context, hit.refusal!);
      return;
    }
    if (found == null) {
      showError(context, hit.imei != null ? l.invCountImeiUnknown(hit.imei!) : l.invProductNotFound(c));
      return;
    }
    final twice = _phoneCounted(hit);
    if (twice != null) {
      showError(context, twice);
      return;
    }
    if (_completesBox(hit)) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(duration: const Duration(milliseconds: 2000), content: Text(_sameBoxText(hit))));
      return;
    }
    final item = hit.item;
    if (item == null) {
      final add = await confirm(
        context,
        title: l.invNotInSheetTitle,
        message: l.invNotInSheetMessage(found.name, Qty.unitLabel(found.unit, l)),
        ok: l.commonAdd,
      );
      if (!add) _countedPhones.remove(hit.phone);
      if (!add || !mounted) return;
      _counted(hit);
      await runGuarded(
        context,
        () => _repo.addCountItem(widget.countId, found, counted: 1),
        success: l.invAddedOne(found.name),
      );
      if (mounted) _scanFocus.requestFocus();
      return;
    }
    final next = _current(item) + 1;
    _counted(hit);
    await _setCounted(item, next);
    if (mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            duration: const Duration(milliseconds: 1200),
            content: Text('${found.name}: ${Qty.format(next, found.unit)}'),
          ),
        );
    }
  }

  // ---------------------------------------------------------------- camera

  /// Products scanned by the camera that are not in the sheet: collected
  /// while the camera is open and confirmed in one question when it closes
  /// (plan_final G12), so a partial count is never widened silently.
  final _notInSheet = <String, ({Product product, double qty})>{};

  Future<void> _openCamera() async {
    final scanner = ref.read(cameraScannerProvider);
    await scanner.scanLabels(context,
        expect: ScanExpect.product,
        onLabel: (label) =>
            _onCameraCode(label.primary, imeis: label.isLabel ? label.imeis : const [], repeat: label.repeatsPrimary),
        title: context.l10n.invCount);
    await _scanQueue;
    if (!mounted || _notInSheet.isEmpty) return;
    final l = context.l10n;
    final list = _notInSheet.values.toList();
    _notInSheet.clear();
    final add = await confirm(
      context,
      title: l.invNotInSheetBatchTitle('${list.length}'),
      message: [
        for (final e in list.take(10)) '• ${e.product.name}: ${Qty.format(e.qty, e.product.unit, l)}',
        if (list.length > 10) '…',
        '',
        l.invNotInSheetBatchMessage,
      ].join('\n'),
      ok: l.commonAdd,
    );
    if (!add || !mounted) return;
    await runGuarded(context, () async {
      for (final e in list) {
        await _repo.addCountItem(widget.countId, e.product, counted: e.qty);
      }
    }, success: l.invNotInSheetAdded('${list.length}'));
  }

  /// One camera code, in the same strict order as hardware scans.
  Future<ScanFeedback> _onCameraCode(String code, {List<String> imeis = const [], bool repeat = false}) {
    final done = Completer<ScanFeedback>();
    _scanQueue = _scanQueue.then((_) async {
      done.complete(await _cameraOne(code.trim(), imeis: imeis, repeat: repeat));
    }).catchError((Object e) {
      if (!done.isCompleted) done.complete(ScanFeedback.error(errorText(e)));
    });
    return done.future;
  }

  /// [imeis]: the phone's IMEIs read with the product's barcode (a box
  /// label): the box is counted once even when scanned again. [repeat]:
  /// the camera handled this code a moment ago (the box's barcode, now
  /// with its IMEIs in view) — never a second +1.
  Future<ScanFeedback> _cameraOne(String c, {List<String> imeis = const [], bool repeat = false}) async {
    final l = context.l10n;
    var hit = await _lookup(c);
    if (!mounted) return ScanFeedback.error(l.invProductNotFound(c));
    final p = hit.product;
    if (hit.refusal != null) return ScanFeedback.error(hit.refusal!);
    if (p == null && hit.imei != null) return ScanFeedback.error(l.invCountImeiUnknown(hit.imei!));
    var both = false;
    if (p != null && hit.phone == null && imeis.isNotEmpty && ref.read(phoneShopProvider)) {
      final phone = await _phoneOf(imeis.first);
      if (!mounted) return ScanFeedback.error(l.invProductNotFound(c));
      if (phone != null && phone.productId == p.id && phone.status == ImeiStatus.inStock) {
        hit = _ScanHit(product: p, item: hit.item, imei: imeis.first, phone: phone.id);
        both = true;
      }
    }
    final twice = _phoneCounted(hit);
    if (twice != null) return ScanFeedback(ScanFeedbackKind.info, twice);
    if (_completesBox(hit, both: both, repeat: repeat)) return ScanFeedback(ScanFeedbackKind.info, _sameBoxText(hit));
    // the same barcode a moment ago, nothing new to tie to it
    if (repeat) {
      if (hit.phone != null) _countedPhones.remove(hit.phone);
      return ScanFeedback.nothing;
    }
    if (p == null) {
      final creator = ref.read(productCreatorProvider);
      return ScanFeedback.unknown(
        l.invProductNotFound(c),
        onCreate: creator == null
            ? null
            : (scanner) async {
                final id = await creator(scanner, barcode: c);
                if (id == null || !mounted) return null;
                final db = ref.read(databaseProvider);
                final created = await productById(db, id);
                if (created == null || !mounted) return null;
                // «Это он» in the «похожий товар» warning returns an EXISTING
                // product, which may already be a line of this sheet: count
                // the scan there (adding it again would be a no-op).
                final item = await (db.select(db.inventoryCountItems)
                      ..where((i) =>
                          i.countId.equals(widget.countId) & i.productId.equals(id) & i.deletedAt.isNull()))
                    .getSingleOrNull();
                if (!mounted) return null;
                if (item != null) {
                  await _setCounted(item, _current(item) + 1);
                  return _itemFeedback(item, created);
                }
                return _pendingFeedback(created, add: 1);
              },
      );
    }
    final item = hit.item;
    _counted(hit, both: both);
    if (item == null) return _pendingFeedback(p, add: 1);
    await _setCounted(item, _current(item) + 1);
    return _itemFeedback(item, p);
  }

  ScanFeedback _itemFeedback(InventoryCountItem item, Product p) {
    final l = context.l10n;
    final q = _current(item);
    return ScanFeedback.ok(
      '${p.name}: ${Qty.format(q, p.unit, l)}',
      qty: q,
      unit: p.unit,
      onPlusOne: () async {
        if (!mounted) return null;
        await _setCounted(item, _current(item) + 1);
        return _itemFeedback(item, p);
      },
      onSetQty: (v) async {
        if (!mounted) return null;
        final err = validateQty(v, p.unit, allowZero: true);
        if (err != null) return ScanFeedback.error(err);
        await _setCounted(item, Qty.round(v));
        return _itemFeedback(item, p);
      },
    );
  }

  /// A product not in the sheet: counted on the pending list.
  ScanFeedback _pendingFeedback(Product p, {double add = 0, double? set}) {
    final l = context.l10n;
    final prev = _notInSheet[p.id]?.qty ?? 0;
    final q = Qty.round(set ?? prev + add);
    _notInSheet[p.id] = (product: p, qty: q);
    return ScanFeedback(
      ScanFeedbackKind.info,
      l.invNotInSheetPending(p.name, Qty.format(q, p.unit, l)),
      qty: q,
      unit: p.unit,
      onPlusOne: () async => mounted ? _pendingFeedback(p, add: 1) : null,
      onSetQty: (v) async {
        if (!mounted) return null;
        final err = validateQty(v, p.unit);
        if (err != null) return ScanFeedback.error(err);
        return _pendingFeedback(p, set: v);
      },
    );
  }

  Future<void> _complete(InventoryCount count) async {
    await _scanQueue;
    await _flush();
    final lines = await _repo.loadLines(widget.countId);
    if (!mounted) return;
    final l = context.l10n;
    final s = CountSummary.of(lines);
    if (s.counted == 0) {
      showError(context, l.invNoCountedQty);
      return;
    }
    final canCost = ref.read(sessionProvider)?.can(Perm.viewCost) ?? false;
    final ok = await confirm(
      context,
      title: l.invCompleteTitle(docNo(count.number, count.deviceCode)),
      message: [
        l.invCompleteCounted('${s.counted}', '${s.lines}'),
        if (s.uncounted > 0) l.invCompleteUncounted('${s.uncounted}'),
        canCost
            ? l.invCompleteSurplusSum('${s.surplusLines}', Money.format(s.surplusValue))
            : l.invCompleteSurplus('${s.surplusLines}'),
        canCost
            ? l.invCompleteShortageSum('${s.shortageLines}', Money.format(s.shortageValue))
            : l.invCompleteShortage('${s.shortageLines}'),
        if (canCost) l.invCompleteNet(Money.format(s.netValue)),
        if (s.changedSinceStart > 0) '\n${l.invCompleteChanged('${s.changedSinceStart}')}',
        '\n${l.invCompleteFinal}',
      ].join('\n'),
      ok: l.invPost,
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    await runGuarded(
      context,
      () => _repo.completeCount(widget.countId, userId: ref.read(sessionProvider)?.user.id),
      success: l.invCountCompletedToast(docNo(count.number, count.deviceCode)),
    );
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _cancel(InventoryCount count) async {
    final l = context.l10n;
    final ok = await confirm(
      context,
      title: l.invCancelCountTitle(docNo(count.number, count.deviceCode)),
      message: l.invCancelCountMessage,
      ok: l.invCancelCount,
      destructive: true,
    );
    if (!ok || !mounted) return;
    _pending.clear();
    _pendingAt.clear();
    await runGuarded(
      context,
      () => _repo.cancelCount(widget.countId, userId: ref.read(sessionProvider)?.user.id),
      success: l.invCountCancelledToast,
    );
  }

  Future<void> _print(InventoryCount count) async {
    await _flush();
    if (!mounted) return;
    await runGuarded(
      context,
      () => printCountSheet(ref.read(databaseProvider), _repo, count, showExpected: count.status != 'draft'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final countV = ref.watch(inventoryCountProvider(widget.countId));
    final itemsV = ref.watch(inventoryCountItemsProvider(widget.countId));
    final products = ref.watch(invProductMapProvider).value;
    final canCost = ref.watch(sessionProvider)?.can(Perm.viewCost) ?? false;
    final l = context.l10n;
    final c = context.dd.colors;
    return AsyncView(
      value: countV,
      data: (count) {
        if (count == null) return DdEmptyState(kind: DdEmptyKind.error, title: l.invCountNotFound);
        return AsyncView(
          value: itemsV,
          data: (items) {
            if (products == null) return const LoadingView();
            final draft = count.status == 'draft';
            final posted = count.status == 'completed'
                ? ref.watch(_countMovesProvider(count.id)).value ?? const {}
                : const <String, double>{};
            final moved = ref.watch(countMovedSinceProvider(count.id)).value ?? const <String, double>{};
            // Merge pending (unsaved) values so totals update while typing; a
            // changed value will be counted now, so nothing has moved since.
            final lines = [
              for (final it in items)
                if (_pending.containsKey(it.id) && _pending[it.id] != it.countedQty)
                  CountLine(it.copyWith(countedQty: Value(_pending[it.id])), products[it.productId])
                else
                  CountLine(it, products[it.productId], movedSinceCount: moved[it.id] ?? 0),
            ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
            final s = CountSummary.of(lines);
            final shown = lines.where((l) {
              if (_q.isNotEmpty && !(l.product != null && matchesQuery(l.product!, _q))) return false;
              return switch (_filter) {
                _LineFilter.all => true,
                _LineFilter.uncounted => l.item.countedQty == null,
                _LineFilter.diff => draft ? (l.diff != null && l.diff != 0) : (posted[l.item.productId] ?? 0) != 0,
              };
            }).toList();
            final filterBar = LayoutBuilder(
              builder: (context, box) {
                final fieldW = box.maxWidth < 640 ? box.maxWidth : 280.0;
                return Wrap(
                  spacing: DdSpace.s12,
                  runSpacing: DdSpace.s8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (draft && ref.watch(cameraScanSupportProvider))
                      CameraScanButton(onPressed: _openCamera),
                    if (draft)
                      SizedBox(
                        width: fieldW,
                        // `dd-input-group` with a placeholder, as in the canvas
                        // (no label above in the filter bar).
                        child: DdTextField(
                          controller: _scan,
                          focusNode: _scanFocus,
                          autofocus: true,
                          hint: l.invScanPlusOne,
                          semanticLabel: l.invScanPlusOne,
                          prefixIcon: DdIcon(DdIcons.scan, size: DdSizesTokens.iconSm, color: c.textTertiary),
                          onSubmitted: _onScan,
                        ),
                      ),
                    SizedBox(
                      width: fieldW,
                      child: SearchField(hint: l.invSearchInSheet, onChanged: (v) => setState(() => _q = v)),
                    ),
                    InvChipBar(
                      children: [
                        for (final (f, label) in [
                          (_LineFilter.all, l.invFilterAllCount('${s.lines}')),
                          if (draft) (_LineFilter.uncounted, l.invFilterUncounted('${s.uncounted}')),
                          (_LineFilter.diff, l.invDiscrepancies),
                        ])
                          ddChoiceChip(
                            context,
                            label: label,
                            selected: _filter == f,
                            onSelected: (_) => setState(() => _filter = f),
                          ),
                      ],
                    ),
                  ],
                );
              },
            );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _header(count, draft),
                const SizedBox(height: DdSpace.s16),
                _progress(s, canCost, draft),
                if (draft && s.changedSinceStart > 0) ...[
                  const SizedBox(height: DdSpace.s12),
                  DdBanner(variant: DdBannerVariant.warning, message: l.invChangedWarning('${s.changedSinceStart}')),
                ],
                const SizedBox(height: DdSpace.s16),
                // Sheet card: filter bar, header, rows.
                Expanded(
                  child: DdListCard(
                    child: LayoutBuilder(
                      builder: (context, box) {
                        final wide = box.maxWidth >= 760;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            DdFilterBar(child: filterBar),
                            if (shown.isNotEmpty) _columnsHeader(draft, wide, canCost),
                            Expanded(
                              child: shown.isEmpty
                                  ? DdEmptyState(kind: DdEmptyKind.noResults, title: l.invNoLinesForFilter)
                                  : ListView.builder(
                                      itemCount: shown.length,
                                      itemBuilder: (_, i) => _lineRow(shown[i], draft, canCost, posted, wide),
                                    ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  /// Progress strip (`stk-split`): counted with a bar, discrepancies,
  /// shortage and surplus.
  Widget _progress(CountSummary s, bool canCost, bool draft) {
    final l = context.l10n;
    final c = context.dd.colors;
    final pct = s.lines == 0 ? 0.0 : s.counted / s.lines;
    return DdMetricStrip(
      dense: true,
      metrics: [
        DdMetric(
          label: l.invCountedChip('${s.counted}', '${s.lines}'),
          value: '${(pct * 100).round()}%',
          progress: pct,
          flex: 13,
        ),
        if (draft) ...[
          DdMetric(label: l.invDiffLabel, value: '${s.surplusLines + s.shortageLines}'),
          DdMetric(
            label: l.invShortageLabel,
            value: canCost ? Money.format(s.shortageValue) : '${s.shortageLines}',
            foot: canCost ? l.invShortageChip('${s.shortageLines}') : null,
            valueColor: s.shortageLines > 0 ? c.moneyNegative : null,
          ),
          DdMetric(
            label: l.invSurplusLabel,
            value: canCost ? Money.format(s.surplusValue) : '${s.surplusLines}',
            foot: canCost ? l.invSurplusChip('${s.surplusLines}') : null,
            valueColor: s.surplusLines > 0 ? c.moneyPositive : null,
          ),
        ],
      ],
    );
  }

  Widget _header(InventoryCount count, bool draft) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    final users = ref.watch(invUserNamesProvider).value ?? const {};
    final title = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: DdSpace.s12,
          runSpacing: DdSpace.s4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              l.invCountTitle(docNo(count.number, count.deviceCode)),
              style: t.heading2.copyWith(color: c.textPrimary),
            ),
            countStatusPill(context, count.status),
            if (_pending.isNotEmpty) DdBadge(label: l.invSaving, tone: DdTone.warning),
          ],
        ),
        const SizedBox(height: DdSpace.s2),
        Text(
          [
            l.invCreatedAt(formatDateTime(count.createdAt)),
            if (users[count.userId] != null) users[count.userId]!,
            if (count.completedAt != null) l.invCompletedAt(formatDateTime(count.completedAt!)),
            if (count.note != null) count.note!,
          ].join(' · '),
          style: t.bodySm.copyWith(color: c.textSecondary),
        ),
      ],
    );
    Future<void> save() async {
      await _flush();
      if (mounted) showSuccess(context, l.invDraftSaved);
    }

    final complete = FilledButton.icon(
      onPressed: _busy ? null : () => _complete(count),
      icon: const DdIcon(DdIcons.clipboardCheck, size: DdSizesTokens.iconSm),
      label: Text(l.invPost),
    );
    final actions = Wrap(
      spacing: DdSpace.s8,
      runSpacing: DdSpace.s8,
      children: [
        OutlinedButton.icon(
          onPressed: () => _print(count),
          icon: const DdIcon(DdIcons.printer, size: DdSizesTokens.iconSm),
          label: Text(l.invBlank),
        ),
        if (draft) ...[
          OutlinedButton(
            onPressed: _busy ? null : () => _cancel(count),
            style: ddDangerOutlinedStyle(context),
            child: Text(l.invCancelShort),
          ),
          OutlinedButton.icon(
            onPressed: _busy ? null : save,
            icon: const DdIcon(DdIcons.check, size: DdSizesTokens.iconSm),
            label: Text(l.commonSave),
          ),
          complete,
        ],
      ],
    );
    // Phones: one compact toolbar row (icon buttons + primary action) so the
    // count sheet keeps most of the screen.
    final iconStyle = IconButton.styleFrom(
      shape: const RoundedRectangleBorder(borderRadius: DdRadius.borderMd),
      side: BorderSide(color: c.borderDefault),
    );
    final compactActions = Row(
      children: [
        IconButton.outlined(
          tooltip: l.invBlank,
          style: iconStyle,
          onPressed: () => _print(count),
          icon: DdIcon(DdIcons.printer, size: DdSizesTokens.iconSm, color: c.textSecondary),
        ),
        if (draft) ...[
          IconButton.outlined(
            tooltip: l.commonSave,
            style: iconStyle,
            onPressed: _busy ? null : save,
            icon: DdIcon(DdIcons.check, size: DdSizesTokens.iconSm, color: c.textSecondary),
          ),
          IconButton.outlined(
            tooltip: l.invCancelShort,
            style: iconStyle,
            onPressed: _busy ? null : () => _cancel(count),
            icon: DdIcon(DdIcons.ban, size: DdSizesTokens.iconSm, color: c.dangerText),
          ),
          const SizedBox(width: DdSpace.s8),
          Expanded(child: complete),
        ],
      ],
    );
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth < 700) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              title,
              const SizedBox(height: DdSpace.s12),
              box.maxWidth < 480 ? compactActions : actions,
            ],
          );
        }
        // Actions keep their natural width so «Провести» stays on the same
        // line as the rest instead of wrapping under them.
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: title),
            const SizedBox(width: DdSpace.s12),
            actions,
          ],
        );
      },
    );
  }

  // Narrower qty/diff columns on phones leave room for product names.
  double get _factW => context.isCompact ? 96 : 110;
  double get _diffW => context.isCompact ? 80 : 100;
  static const double _bookW = 96;
  static const double _sumW = 120;

  Widget _columnsHeader(bool draft, bool wide, bool canCost) {
    final l = context.l10n;
    return DdTableHeadRow(
      cells: [
        DdHeadCell(wide ? l.commonProduct : (context.isCompact ? l.commonProduct : l.invProductBookStock)),
        if (wide) DdHeadCell(l.invBook, width: _bookW, numeric: true),
        DdHeadCell(l.invFact, width: draft ? _factW : 90, numeric: true),
        DdHeadCell(l.invDiff, width: _diffW, numeric: true),
        if (wide && canCost) DdHeadCell(l.commonAmount, width: _sumW, numeric: true),
      ],
    );
  }

  Widget _lineRow(CountLine l, bool draft, bool canCost, Map<String, double> posted, bool wide) {
    final tr = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    final it = l.item;
    final diff = draft ? l.diff : posted[it.productId];
    final diffColor = diff == null || diff == 0 ? c.textTertiary : (diff > 0 ? c.moneyPositive : c.moneyNegative);
    final sub = [
      // Quantities first: on phones the barcode is what gets ellipsized.
      if (!wide) tr.invBookShort(Qty.format(it.expectedQty, l.unit)),
      if (draft && l.stockChanged) tr.invNowShort(Qty.format(l.currentQty, l.unit)),
      if (l.product?.barcode != null) l.product!.barcode!,
    ].join(' · ');
    final value = diff == null || diff == 0 ? null : lineValue(diff, l.unitCost);
    final diffText = diff == null
        ? Text('—', style: t.numeric.copyWith(color: c.textTertiary))
        : Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('${diff > 0 ? '+' : ''}${Qty.format(diff)}', style: t.numericStrong.copyWith(color: diffColor)),
              if (!wide && canCost && value != null)
                Text(Money.format(value), style: t.caption.merge(t.numeric).copyWith(color: diffColor)),
            ],
          );
    final field = draft
        ? SizedBox(
            width: _factW,
            child: TextField(
              controller: _controller(it),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              textAlign: TextAlign.right,
              style: t.body.merge(t.numeric).copyWith(color: c.textPrimary),
              decoration: InputDecoration(
                hintText: context.isCompact ? '—' : tr.invFactHint,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: DdSpace.s8, vertical: DdSpace.s8),
                suffixText: Qty.unitLabel(l.unit),
                errorText: _invalid(it, l.unit),
              ),
              onChanged: (v) => _onEdit(it, v, l.unit),
              onSubmitted: (_) => _flush(),
            ),
          )
        : SizedBox(
            width: 90,
            child: Text(
              it.countedQty == null ? tr.invNotCounted : Qty.format(it.countedQty!, l.unit),
              textAlign: TextAlign.right,
              style: (it.countedQty == null ? t.bodySm : t.numeric).copyWith(
                color: it.countedQty == null ? c.textTertiary : c.textPrimary,
              ),
            ),
          );
    return DdTableRow(
      minHeight: DdSizesTokens.rowPos,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                l.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: t.body.copyWith(color: c.textPrimary),
              ),
              if (sub.isNotEmpty)
                Text(
                  sub,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.bodySm.copyWith(color: draft && l.stockChanged ? c.warningText : c.textTertiary),
                ),
            ],
          ),
        ),
        if (wide) DdNumCell(Qty.format(it.expectedQty, l.unit), width: _bookW, color: c.textSecondary),
        const SizedBox(width: DdSpace.s12),
        field,
        const SizedBox(width: DdSpace.s12),
        SizedBox(
          width: _diffW,
          // Scale long amounts down instead of wrapping «сум» onto a new line.
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerEnd, child: diffText),
          ),
        ),
        if (wide && canCost) DdNumCell(value == null ? null : Money.format(value), width: _sumW, color: diffColor),
      ],
    );
  }

  String? _invalid(InventoryCountItem it, String unit) {
    final text = _ctl[it.id]?.text.trim() ?? '';
    if (text.isEmpty) return null;
    final q = QtyField.parse(text);
    if (q == null) return context.l10n.invNumberQ;
    return validateQty(q, unit, allowZero: true) == null ? null : context.l10n.invInvalidShort;
  }
}

/// Sheet line of a scanned code: [product] null = unknown code, [item]
/// null = a known product that is not in the sheet.
class _ScanHit {
  const _ScanHit({this.product, this.item, this.imei, this.phone, this.refusal});
  final Product? product;
  final InventoryCountItem? item;

  /// A phone's IMEI was scanned (a phone shop): its digits and its phone
  /// (unit id; null when no phone has it).
  final String? imei;
  final String? phone;

  /// Why the phone found is not counted (not in stock: sold, written off…).
  final String? refusal;
}
