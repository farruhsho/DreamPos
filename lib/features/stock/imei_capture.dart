// «Сканируйте IMEI» (phone shops): the IMEIs of N phones of one product —
// the goods receipt (N = the line's quantity), «Добавить IMEI» for phones
// already in stock, and one phone at the till. A USB scanner types into the
// field and presses Enter (keyboard wedge); phones and tablets also scan
// with the camera. Each number is checked at once: 15 digits with the Luhn
// check digit, not an IMEISV, not twice, and by the caller's [ImeiChecker]
// (already in stock, sold…). With «Два IMEI» every phone takes two scans
// (IMEI 2 may be skipped with an empty Enter).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database.dart';
import '../../core/db/imei_state.dart';
import '../../core/design/design.dart';
import '../../core/money.dart';
import '../../core/providers.dart';
import '../../core/hardware/camera/camera_scan.dart';
import '../../core/hardware/hid_scan_listener.dart' show HidScanZone;
import '../../core/widgets/product_hooks.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../../modules/m06_stock/application/imei_providers.dart';
import 'imei_card.dart';
import 'imei_ui.dart';

/// What the scan dialog gave: the phones' numbers, or «Без IMEI».
class ImeiCaptureResult {
  const ImeiCaptureResult(this.imeis, {this.skipped = false});
  final List<ImeiPair> imeis;
  final bool skipped;
}

/// The verdict on one phone's numbers: [error] refuses them, [info]
/// accepts them with a note, [confirm] accepts them only when the user says
/// so (the question; refused otherwise); [unitId] = the phone the message
/// is about («Подробнее» opens its card).
class ImeiCheck {
  const ImeiCheck.ok([this.info]) : error = null, unitId = null, confirm = null;
  const ImeiCheck.error(String this.error, {this.unitId}) : info = null, confirm = null;
  const ImeiCheck.confirm(String this.confirm, {this.unitId}) : error = null, info = null;
  final String? error;
  final String? info;
  final String? confirm;
  final String? unitId;
}

typedef ImeiChecker = Future<ImeiCheck> Function(ImeiPair numbers);

/// Opens the scan dialog for [total] phones of [productName] ([single]:
/// one phone, the dialog closes on the first good scan). [initial] phones
/// are already scanned; [taken] numbers belong to other lines of the
/// document. Null when closed without «Готово» / «Без IMEI».
Future<ImeiCaptureResult?> showImeiCapture(
  BuildContext context, {
  required String productName,
  required int total,
  required ImeiChecker check,
  List<ImeiPair> initial = const [],
  Set<String> taken = const {},
  String? hint,
  String? title,
  bool single = false,
  bool allowSkip = false,
  String? skipHint,
}) =>
    showFormDialog<ImeiCaptureResult>(
      context,
      title: title ?? context.l10n.imeiScanTitle,
      width: 560,
      child: ImeiCaptureView(
        productName: productName,
        total: total,
        check: check,
        initial: initial,
        taken: taken,
        hint: hint,
        single: single,
        allowSkip: allowSkip,
        skipHint: skipHint,
      ),
    );

class ImeiCaptureView extends ConsumerStatefulWidget {
  const ImeiCaptureView({
    super.key,
    required this.productName,
    required this.total,
    required this.check,
    this.initial = const [],
    this.taken = const {},
    this.hint,
    this.single = false,
    this.allowSkip = false,
    this.skipHint,
  });
  final String productName;
  final int total;
  final ImeiChecker check;
  final List<ImeiPair> initial;
  final Set<String> taken;
  final String? hint;
  final bool single;
  final bool allowSkip;
  final String? skipHint;

  @override
  ConsumerState<ImeiCaptureView> createState() => _ImeiCaptureViewState();
}

class _ImeiCaptureViewState extends ConsumerState<ImeiCaptureView> {
  final _field = TextEditingController();
  final _focus = FocusNode();
  late final List<ImeiPair> _rows = [...widget.initial];
  bool _dual = false;

  /// IMEI 1 of the phone whose IMEI 2 is awaited («Два IMEI»).
  String? _first;
  String? _error;
  String? _info;
  String? _errorUnit;
  bool _busy = false;

  @override
  void dispose() {
    _field.dispose();
    _focus.dispose();
    super.dispose();
  }

  Set<String> get _used => {...widget.taken, for (final r in _rows) ...r.keys, ?_first};

  void _show({String? error, String? info, String? unit}) => setState(() {
        _error = error;
        _info = info;
        _errorUnit = unit;
      });

  /// Takes one scanned / typed code; returns the error (null: accepted).
  Future<String?> _accept(String raw) async {
    final l = context.l10n;
    final text = raw.trim();
    if (_first != null && ImeiNumber.strip(text).isEmpty) {
      // «Enter без IMEI 2»
      return _add(ImeiPair(_first!));
    }
    if (text.isEmpty) {
      if (!widget.single && _rows.length == widget.total) _done();
      return null;
    }
    final problem = imeiProblemText(text, l);
    if (problem != null) return problem;
    final digits = ImeiNumber.strip(text);
    if (_first != null) {
      if (digits == _first) return l.errImeiSame;
      if (_used.contains(digits)) return l.imeiAlreadyInDoc(digits);
      return _add(ImeiPair(_first!, digits));
    }
    if (_used.contains(digits)) return widget.single ? l.imeiInCart(digits) : l.imeiAlreadyInDoc(digits);
    if (!widget.single && _rows.length >= widget.total) return l.imeiAllScanned('${widget.total}');
    if (_dual && !widget.single) {
      final c = await _confirmed(await widget.check(ImeiPair(digits)), digits);
      if (!mounted) return null;
      if (c.error != null) {
        _show(error: c.error, unit: c.unitId);
        return c.error;
      }
      setState(() {
        _first = digits;
        _error = null;
        _info = c.info;
      });
      return null;
    }
    return _add(ImeiPair(digits));
  }

  /// [c], or — for a [ImeiCheck.confirm] — the user's answer: accepted
  /// with that note, or refused.
  Future<ImeiCheck> _confirmed(ImeiCheck c, String digits) async {
    final question = c.confirm;
    if (question == null || !mounted) return c;
    final l = context.l10n;
    final ok = await confirm(context,
        title: l.imeiSameElsewhereTitle, message: question, ok: l.imeiSameElsewhereOk, cancel: l.commonCancel);
    return ok ? ImeiCheck.ok(question) : ImeiCheck.error(l.imeiSameElsewhereRefused(digits), unitId: c.unitId);
  }

  Future<String?> _add(ImeiPair pair) async {
    final c = await _confirmed(await widget.check(pair), pair.imei1);
    if (!mounted) return null;
    if (c.error != null) {
      _show(error: c.error, unit: c.unitId);
      return c.error;
    }
    setState(() {
      _first = null;
      _rows.add(pair);
      _error = null;
      _errorUnit = null;
      _info = c.info;
    });
    if (widget.single) Navigator.of(context).pop(ImeiCaptureResult([pair]));
    return null;
  }

  Future<void> _submit(String raw) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final err = await _accept(raw);
      if (!mounted) return;
      if (err != null) {
        _show(error: err, unit: _errorUnit);
        _field.selection = TextSelection(baseOffset: 0, extentOffset: _field.text.length);
      } else {
        _field.clear();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (mounted) _focus.requestFocus();
  }

  /// Camera, continuous mode: the same check, the result on the scanner.
  Future<ScanFeedback> _onCamera(String code) async {
    final l = context.l10n;
    final err = await _accept(code);
    if (!mounted) return ScanFeedback.error(l.imeiScanTitle);
    if (err != null) return ScanFeedback.error(err);
    if (_first != null) return ScanFeedback.ok(l.imeiScanSecondHint('${_rows.length + 1}'));
    return ScanFeedback.ok(l.imeiScanProgress('${_rows.length}', '${widget.total}'));
  }

  void _done() => Navigator.of(context).pop(ImeiCaptureResult([..._rows]));

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    final t = dd.type;
    final camera = ref.watch(cameraScanSupportProvider);
    final complete = _rows.length >= widget.total && _first == null;
    final fieldHint = _first != null ? l.imeiScanSecondHint('${_rows.length + 1}') : l.imeiScanFieldHint;
    final details = _errorUnit;

    final field = HidScanZone.input(
      child: DdTextField(
        fieldKey: const ValueKey('imei-field'),
        controller: _field,
        focusNode: _focus,
        autofocus: true,
        mono: true,
        label: _first != null ? l.imeiImei2 : l.imeiScanFieldLabel,
        hint: fieldHint,
        errorText: _error,
        errorMaxLines: 3,
        helper: _error == null ? _info : null,
        helperMaxLines: 3,
        keyboardType: TextInputType.number,
        textInputAction: TextInputAction.done,
        onSubmitted: _submit,
      ),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(DdSpace.s24, DdSpace.s4, DdSpace.s24, DdSpace.s16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.productName, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.bodyStrong.copyWith(color: c.textPrimary)),
          if (widget.hint != null) ...[
            const SizedBox(height: DdSpace.s4),
            Text(widget.hint!, style: t.bodySm.copyWith(color: c.textSecondary)),
          ],
          if (!widget.single) ...[
            const SizedBox(height: DdSpace.s12),
            Row(children: [
              Expanded(
                child: Text(
                  l.imeiScanProgress('${_rows.length}', '${widget.total}'),
                  key: const ValueKey('imei-progress'),
                  style: t.label.copyWith(color: complete ? c.successText : c.textPrimary),
                ),
              ),
              Flexible(
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Flexible(
                    child: Text(l.imeiDualSim,
                        maxLines: 2, textAlign: TextAlign.end, style: t.bodySm.copyWith(color: c.textSecondary)),
                  ),
                  const SizedBox(width: DdSpace.s8),
                  DdSwitch(
                    key: const ValueKey('imei-dual'),
                    value: _dual,
                    onChanged: _first != null ? null : (v) => setState(() => _dual = v),
                  ),
                ]),
              ),
            ]),
            const SizedBox(height: DdSpace.s8),
            ClipRRect(
              borderRadius: DdRadius.borderFull,
              child: LinearProgressIndicator(
                value: widget.total == 0 ? 0 : _rows.length / widget.total,
                minHeight: 4,
                backgroundColor: c.surface3,
                color: complete ? c.successText : c.primary,
              ),
            ),
          ],
          const SizedBox(height: DdSpace.s12),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: field),
            if (camera) ...[
              const SizedBox(width: DdSpace.s8),
              Padding(
                padding: const EdgeInsets.only(top: DdSpace.s24),
                child: widget.single
                    ? CameraScanButton(onCode: _submit, title: l.imeiScanTitle)
                    : CameraScanButton(onScan: _onCamera, title: l.imeiScanTitle),
              ),
            ],
          ]),
          if (details != null)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                key: const ValueKey('imei-error-details'),
                onPressed: () => openImeiCard(context, details),
                child: Text(l.imeiDetails),
              ),
            ),
          if (_rows.isNotEmpty && !widget.single) ...[
            const SizedBox(height: DdSpace.s8),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: _rows.length,
                itemBuilder: (_, i) {
                  final r = _rows[i];
                  return Container(
                    key: ValueKey('imei-row-$i'),
                    padding: const EdgeInsets.symmetric(vertical: DdSpace.s4),
                    decoration: BoxDecoration(border: Border(top: BorderSide(color: c.borderSubtle))),
                    child: Row(children: [
                      SizedBox(
                        width: DdSpace.s32,
                        child: Text('${i + 1}.', style: t.bodySm.copyWith(color: c.textTertiary)),
                      ),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(r.imei1, style: t.mono.copyWith(color: c.textPrimary)),
                          if (r.imei2 != null)
                            Text(l.imeiSecondOf(r.imei2!), style: t.monoSm.copyWith(color: c.textSecondary)),
                        ]),
                      ),
                      IconButton(
                        tooltip: l.imeiRemove,
                        onPressed: () => setState(() => _rows.removeAt(i)),
                        icon: DdIcon(DdIcons.x, size: DdSizesTokens.iconSm, color: c.textSecondary),
                      ),
                    ]),
                  );
                },
              ),
            ),
          ],
          if (widget.allowSkip && widget.skipHint != null) ...[
            const SizedBox(height: DdSpace.s12),
            Text(widget.skipHint!, style: t.bodySm.copyWith(color: c.textTertiary)),
          ],
          const SizedBox(height: DdSpace.s16),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: DdSpace.s8,
            runSpacing: DdSpace.s8,
            children: [
              if (widget.allowSkip)
                OutlinedButton(
                  key: const ValueKey('imei-skip'),
                  onPressed: () => Navigator.of(context).pop(const ImeiCaptureResult([], skipped: true)),
                  child: Text(l.imeiSkip),
                ),
              if (!widget.single)
                FilledButton(
                  key: const ValueKey('imei-done'),
                  onPressed: _first != null ? null : _done,
                  child: Text(l.commonDone),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ checks

/// A unit's sale as a short line («IMEI … уже продан 05.12.2026, чек №12»).
Future<String?> _soldText(WidgetRef ref, ImeiUnit u, AppLocalizations l) async {
  final card = await ref.read(imeiLookupProvider).card(u.id);
  final sold = card?.sold;
  if (sold == null) return null;
  return l.imeiSaleSoldAt(u.serialNo, formatDate(sold.at), sold.docNo ?? '—');
}

/// The goods receipt / «Добавить IMEI» check of one phone of [productId]:
/// not in stock already ([addToStock]: and not a phone that left the
/// stock — that one comes back by a receipt or a return). The same number
/// on a phone of ANOTHER product that is in stock is asked first (one phone
/// cannot be two products; v8 warns too, it does not refuse); one that
/// left is a note.
ImeiChecker imeiStockCheck(WidgetRef ref, String productId, {bool addToStock = false}) => (pair) async {
      final l = L.current;
      final lookup = ref.read(imeiLookupProvider);
      String? info;
      ImeiCheck? ask;
      for (final k in pair.keys) {
        for (final h in await lookup.find(k)) {
          if (h.unit.productId != productId) {
            if (h.unit.status == ImeiStatus.inStock) {
              ask ??= ImeiCheck.confirm(l.imeiSameElsewhereConfirm(k, h.productName), unitId: h.unit.id);
            } else {
              info ??= l.imeiSameElsewhere(h.productName);
            }
            continue;
          }
          if (h.unit.status == ImeiStatus.inStock) return ImeiCheck.error(l.errImeiDuplicate(k), unitId: h.unit.id);
          if (addToStock && h.unit.status != ImeiStatus.unknown) {
            return ImeiCheck.error(l.errImeiLeft(k), unitId: h.unit.id);
          }
        }
      }
      return ask ?? ImeiCheck.ok(info);
    };

/// The write-off check of one phone of [productId]: a phone of this product
/// that is in stock (blocked ones too: a stolen phone may be written off).
ImeiChecker imeiWriteoffCheck(WidgetRef ref, String productId) => (pair) async {
      final l = L.current;
      final key = pair.imei1;
      final hits = await ref.read(imeiLookupProvider).find(key);
      final own = hits.where((h) => h.unit.productId == productId).firstOrNull;
      if (own == null) {
        final other = hits.firstOrNull;
        return other == null
            ? ImeiCheck.error(l.errImeiNotInStock(key))
            : ImeiCheck.error(l.errImeiOtherProduct(key, other.productName), unitId: other.unit.id);
      }
      if (own.unit.status != ImeiStatus.inStock) {
        return ImeiCheck.error(
            '${l.errImeiNotInStock(key)}. ${l.imeiStatusLine(imeiStatusLabel(own.unit.status, l))}', unitId: own.unit.id);
      }
      return const ImeiCheck.ok();
    };

/// The till's check of one phone of [product]: its unit must be in stock
/// and not blocked; a number the product has no unit for is a phone from
/// before IMEIs, accepted while the product may have phones without an
/// IMEI — the sale's own rule ([imeiRoom]), counting the phones from before
/// IMEIs already in the receipt ([sameProduct]: IMEIs of its lines).
ImeiChecker imeiSaleCheck(WidgetRef ref, Product product, {Set<String> sameProduct = const {}}) => (pair) async {
      final l = L.current;
      final lookup = ref.read(imeiLookupProvider);
      final key = pair.imei1;
      final hits = await lookup.find(key);
      final own = hits.where((h) => h.unit.productId == product.id).firstOrNull;
      if (own != null) {
        final u = own.unit;
        if (u.isBlocked) return ImeiCheck.error(l.errImeiBlocked(key), unitId: u.id);
        if (u.status == ImeiStatus.sold) {
          return ImeiCheck.error(await _soldText(ref, u, l) ?? l.errImeiSold(key), unitId: u.id);
        }
        if (u.status != ImeiStatus.inStock) {
          return ImeiCheck.error(
              '${l.errImeiNotInStock(key)}. ${l.imeiStatusLine(imeiStatusLabel(u.status, l))}', unitId: u.id);
        }
        return const ImeiCheck.ok();
      }
      final other = hits.firstOrNull;
      if (other != null) return ImeiCheck.error(l.errImeiOtherProduct(key, other.productName), unitId: other.unit.id);
      final db = ref.read(databaseProvider);
      final p = await (db.select(db.products)..where((t) => t.id.equals(product.id))).getSingleOrNull() ?? product;
      // phones from before IMEIs already in the receipt
      var pending = 0;
      for (final k in sameProduct) {
        if (!(await lookup.find(k)).any((h) => h.unit.productId == p.id)) pending++;
      }
      final r = await imeiRoom(db, p);
      final room = r.room;
      if (room != null && room < pending + 1 - 1e-9) return ImeiCheck.error(l.errImeiNoUntracked(p.name, key));
      final left = (room ?? r.strict) - pending;
      return ImeiCheck.ok(l.imeiSaleNewUnit(key, Qty.format(left < 0 ? 0 : left)));
    };

// ------------------------------------------------------------------ till

/// [hits]: phones of different products with the IMEI [digits], all in
/// stock; the one the cashier picks (null: closed).
Future<ImeiHit?> _pickProductOfImei(BuildContext context, String digits, List<ImeiHit> hits) {
  final l = context.l10n;
  return showFormDialog<ImeiHit>(
    context,
    title: l.imeiPickTitle,
    width: 520,
    child: Builder(builder: (c) {
      final dd = c.dd;
      return Padding(
        padding: const EdgeInsets.fromLTRB(DdSpace.s24, DdSpace.s4, DdSpace.s24, DdSpace.s16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(l.imeiPickMessage(digits), style: dd.type.body.copyWith(color: dd.colors.textSecondary)),
          const SizedBox(height: DdSpace.s12),
          for (final (i, h) in hits.indexed)
            ListTile(
              key: ValueKey('imei-pick-$i'),
              contentPadding: const EdgeInsets.symmetric(horizontal: DdSpace.s4),
              title: Text(h.productName, maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: Text([h.unit.serialNo, ?h.unit.serialNo2].join(' · '),
                  style: dd.type.monoSm.copyWith(color: dd.colors.textSecondary)),
              trailing: DdIcon(DdIcons.chevronRight, size: DdSizesTokens.iconSm, color: dd.colors.textTertiary),
              onTap: () => Navigator.of(c).pop(h),
            ),
        ]),
      );
    }),
  );
}

/// The goods receipt's «Сканируйте IMEI» for [total] phones of [product]
/// (the hook [ImeiHooks.askAtReceipt]: receiving a purchase order).
Future<ImeiScanned?> askImeiAtReceipt(BuildContext context, WidgetRef ref, Product product,
    {required int total, List<(String, String?)> initial = const [], Set<String> taken = const {}}) async {
  final r = await showImeiCapture(
    context,
    productName: product.name,
    total: total,
    initial: [for (final (a, b) in initial) ImeiPair(a, b)],
    taken: taken,
    allowSkip: true,
    skipHint: context.l10n.imeiReceiptSkipHint,
    check: imeiStockCheck(ref, product.id),
  );
  if (r == null) return null;
  return (imeis: [for (final p in r.imeis) (p.imei1, p.imei2)], skipped: r.skipped);
}

/// The till's «Сканируйте IMEI» for one phone of [product] (the hook
/// [ImeiHooks.askAtSale]).
Future<ImeiAtSale?> askImeiAtSale(BuildContext context, WidgetRef ref, Product product,
    {required bool mandatory, Set<String> taken = const {}, Set<String> sameProduct = const {}}) async {
  final l = context.l10n;
  final r = await showImeiCapture(
    context,
    productName: product.name,
    total: 1,
    single: true,
    taken: taken,
    hint: mandatory ? l.imeiSaleRequiredHint : l.imeiSaleOfferHint,
    allowSkip: !mandatory,
    check: imeiSaleCheck(ref, product, sameProduct: sameProduct),
  );
  if (r == null) return null;
  if (r.skipped) return (imei: null, skipped: true);
  // IMEI 2 (or a former number) of a phone of this product: its IMEI 1, so
  // the receipt holds each phone once.
  final digits = r.imeis.first.imei1;
  final own = (await ref.read(imeiLookupProvider).find(digits)).where((h) => h.unit.productId == product.id);
  return (imei: own.isEmpty ? digits : own.first.unit.serialKey, skipped: false);
}

/// An IMEI scanned into the till's search field (the hook
/// [ImeiHooks.scanAtSale]): its phone when it is in stock here; a clear
/// warning (sold — when and with which receipt, written off, blocked…) with
/// «Подробнее» otherwise; nothing when no unit has that number.
Future<ImeiScanAtSale> scanImeiAtSale(BuildContext context, WidgetRef ref, String digits,
    {Set<String> taken = const {}}) async {
  final l = context.l10n;
  final lookup = ref.read(imeiLookupProvider);
  final hits = await lookup.find(digits);
  if (hits.isEmpty) return (product: null, imei: null, handled: false);
  if (taken.contains(digits) || hits.any((h) => taken.contains(h.unit.serialKey))) {
    if (context.mounted) showError(context, l.imeiInCart(digits));
    return (product: null, imei: null, handled: true);
  }
  final candidates = hits.where((h) => h.unit.status == ImeiStatus.inStock && !h.unit.isBlocked).toList();
  // One number on phones of several products (a receipt mistake): the
  // cashier says which one is sold.
  final ImeiHit? sellable = candidates.length > 1
      ? (context.mounted ? await _pickProductOfImei(context, digits, candidates) : null)
      : candidates.firstOrNull;
  if (candidates.length > 1 && sellable == null) return (product: null, imei: null, handled: true);
  if (sellable != null) {
    final db = ref.read(databaseProvider);
    final Product? p =
        await (db.select(db.products)..where((t) => t.id.equals(sellable.unit.productId))).getSingleOrNull();
    if (p != null && p.deletedAt == null) return (product: p, imei: sellable.unit.serialKey, handled: false);
  }
  final u = hits.first.unit;
  final String message;
  if (u.isBlocked) {
    message = l.errImeiBlocked(digits);
  } else if (u.status == ImeiStatus.sold) {
    message = await _soldText(ref, u, l) ?? l.errImeiSold(digits);
  } else {
    message = '${l.errImeiNotInStock(digits)}. ${l.imeiStatusLine(imeiStatusLabel(u.status, l))}';
  }
  if (!context.mounted) return (product: null, imei: null, handled: true);
  final open = await confirm(context, title: l.imeiSaleWarnTitle, message: '${hits.first.productName}\n$message', ok: l.imeiDetails, cancel: l.commonClose);
  if (open && context.mounted) await openImeiCard(context, u.id);
  return (product: null, imei: null, handled: true);
}
