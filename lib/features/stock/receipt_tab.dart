import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/barcode/scan_label.dart';
import '../../core/db/database.dart';
import '../../core/db/sync_tables.dart' show deviceCodeSettingKey;
import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../core/design/design.dart';
import '../../core/doc_number.dart';
import '../../core/hardware/camera/camera_scan.dart';
import '../../core/widgets/pickers.dart';
import '../../core/widgets/product_hooks.dart';
import '../../core/widgets/widgets.dart';
import '../../domain/posting/command_context.dart';
import '../../modules/m06_stock/application/imei_providers.dart';
import '../../modules/m06_stock/application/inventory_logic.dart';
import '../../modules/m07_purchasing/application/invoice_import.dart';
import '../../modules/m07_purchasing/domain/invoice/receipt_draft.dart';
import '../../modules/m22_data/application/providers.dart' show syncServiceProvider;
import '../../modules/m22_data/application/subscription_providers.dart' show phoneShopProvider;
import 'imei_capture.dart';
import 'imei_ui.dart';
import 'receipt_document.dart';
import 'receipt_documents_view.dart';
import 'receipt_drafts_view.dart';
import 'stock_phone.dart' show receiptInboxProvider;
import 'stock_ui.dart';
import '../../l10n/l10n.dart';

class _Line {
  _Line(this.product)
    : qty = TextEditingController(text: '1'),
      cost = TextEditingController(text: Money.toInput(product.costPrice)),
      price = TextEditingController();
  final Product product;
  final TextEditingController qty;
  final TextEditingController cost;
  final TextEditingController price;
  final key = UniqueKey();

  /// IMEIs scanned for the phones of this line (phone shops): one per unit.
  List<ImeiPair> imeis = const [];

  /// «Без IMEI» chosen for this line (audited with the receipt).
  bool imeiSkipped = false;

  double? get q => QtyField.parse(qty.text);

  /// Units the line needs IMEIs for (the quantity, whole).
  int get units => (q ?? 0) <= 0 ? 0 : q!.round();
  int? get c => Money.parse(cost.text);
  int? get newPrice => price.text.trim().isEmpty ? null : Money.parse(price.text);
  int get total => (q ?? 0) <= 0 || c == null ? 0 : lineValue(q!, c!);

  void dispose() {
    qty.dispose();
    cost.dispose();
    price.dispose();
  }
}

enum _ReceiptView { form, drafts, documents }

/// «Приход»: new goods receipt (no purchase order) and the journal of
/// receipt documents, switched by a segmented control. Both views stay alive
/// so a half-filled receipt survives a look at the documents.
class ReceiptTab extends ConsumerStatefulWidget {
  const ReceiptTab({super.key});
  @override
  ConsumerState<ReceiptTab> createState() => _ReceiptTabState();
}

class _ReceiptTabState extends ConsumerState<ReceiptTab> {
  _ReceiptView _view = _ReceiptView.form;

  @override
  Widget build(BuildContext context) {
    final compact = context.isCompact;
    final l = context.l10n;
    // A draft opened from the list (or the review page) shows the form.
    ref.listen(receiptDraftToOpenProvider, (_, d) {
      if (d != null && _view != _ReceiptView.form) setState(() => _view = _ReceiptView.form);
    });
    final drafts = ref.watch(openReceiptDraftsProvider).length;
    // Phones reach the drafts from the «Склад» tiles; the segment is for
    // the till.
    final views = [_ReceiptView.form, if (!compact) _ReceiptView.drafts, _ReceiptView.documents];
    final view = views.contains(_view) ? _view : _ReceiptView.form;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // dd-segmented view switcher (text only), left-aligned from 600.
        Align(
          alignment: compact ? Alignment.center : AlignmentDirectional.centerStart,
          child: SegmentedButton<_ReceiptView>(
            showSelectedIcon: false,
            style: const ButtonStyle(visualDensity: VisualDensity.compact),
            segments: [
              ButtonSegment(value: _ReceiptView.form, label: Text(l.invNewReceipt)),
              if (!compact)
                ButtonSegment(
                  value: _ReceiptView.drafts,
                  label: Text(l.invDraftsSegment('$drafts'), key: const ValueKey('receipt-drafts-segment')),
                ),
              ButtonSegment(value: _ReceiptView.documents, label: Text(l.invDocuments)),
            ],
            selected: {view},
            onSelectionChanged: (v) => setState(() => _view = v.first),
          ),
        ),
        const SizedBox(height: DdSpace.s16),
        Expanded(
          child: IndexedStack(
            index: view.index,
            sizing: StackFit.expand,
            children: [
              const _ReceiptForm(),
              if (!compact) const ReceiptDraftsList() else const SizedBox.shrink(),
              const ReceiptDocumentsView(),
            ],
          ),
        ),
      ],
    );
  }
}

/// New goods receipt document without a purchase order.
class _ReceiptForm extends ConsumerStatefulWidget {
  const _ReceiptForm();
  @override
  ConsumerState<_ReceiptForm> createState() => _ReceiptFormState();
}

class _ReceiptFormState extends ConsumerState<_ReceiptForm> {
  /// Command id of this form (plan_engine §7): kept across retries until it
  /// posts, so a repeated press finds the document the first one posted.
  String _commandId = newId();
  final _formKey = GlobalKey<FormState>();
  final _lines = <_Line>[];
  final _scan = TextEditingController();
  final _scanFocus = FocusNode();
  final _note = TextEditingController();
  final _invoice = TextEditingController();
  String? _supplierId;
  bool _busy = false;

  /// The line the last scan / add went to (an IMEI scanned next goes there).
  _Line? _lastLine;

  /// The draft this form was loaded from (plan_final §5), if any.
  ReceiptDraft? _draft;

  /// Retail prices proposed in [_draft] (product id → price, G6): applied
  /// only when the posting user may edit prices and ticks them.
  Map<String, int> _proposed = const {};
  bool _applyProposed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _takeInbox();
      _takeDraft();
    });
  }

  /// A draft sent here by «Открыть» / «Создать черновик прихода».
  Future<void> _takeDraft() async {
    if (!mounted) return;
    final d = ref.read(receiptDraftToOpenProvider.notifier).take();
    if (d == null) return;
    final l = context.l10n;
    if (_lines.isNotEmpty && _draft?.id != d.id) {
      final ok = await confirm(context, title: l.invDraftReplaceTitle, message: l.invDraftReplaceMessage, ok: l.invDraftOpen);
      if (!ok || !mounted) return;
    }
    final db = ref.read(databaseProvider);
    final lines = <_Line>[];
    final proposed = <String, int>{};
    var missing = 0;
    // A receipt holds one line per product (the poster rejects repeats), so
    // draft lines of one product are joined here. Their costs may differ
    // (D3 keeps such invoice lines apart): the joined line then takes the
    // quantity-weighted average cost, so the receipt sum stays the invoice
    // sum, and the user is told which products were joined.
    final sums = <String, ({double qty, int value})>{};
    final averaged = <String>[];
    for (final dl in d.lines) {
      final p = dl.productId == null ? null : await productById(db, dl.productId!);
      if (p == null || p.deletedAt != null) {
        missing++;
        continue;
      }
      final value = dl.qty <= 0 ? 0 : lineValue(dl.qty, dl.unitCost);
      final existing = lines.where((x) => x.product.id == p.id).firstOrNull;
      if (existing != null) {
        final prev = sums[p.id]!;
        final qty = prev.qty + dl.qty;
        final total = prev.value + value;
        sums[p.id] = (qty: qty, value: total);
        existing.qty.text = Qty.format(qty);
        if (dl.unitCost != existing.c) {
          existing.cost.text = Money.toInput(averageUnitCost(total, qty));
          if (!averaged.contains(p.name)) averaged.add(p.name);
        }
        if (dl.newPrice != null && d.pricesBy != null) proposed.putIfAbsent(p.id, () => dl.newPrice!);
        continue;
      }
      sums[p.id] = (qty: dl.qty, value: value);
      final line = _Line(p);
      line.qty.text = Qty.format(dl.qty);
      line.cost.text = Money.toInput(dl.unitCost);
      lines.add(line);
      if (dl.newPrice != null && d.pricesBy != null) proposed[p.id] = dl.newPrice!;
    }
    final code = (await db.deviceCode()) ?? ref.read(settingsProvider).value?[deviceCodeSettingKey];
    if (!mounted) {
      for (final x in lines) {
        x.dispose();
      }
      return;
    }
    setState(() {
      for (final x in _lines) {
        x.dispose();
      }
      _lines
        ..clear()
        ..addAll(lines);
      _supplierId = d.supplierId;
      _invoice.text = d.invoiceNo ?? '';
      _note.text = d.note ?? '';
      _draft = d;
      _proposed = proposed;
      _applyProposed = false;
      // G1: the receipt id is derived from the draft and this device, so a
      // retry here finds the same receipt and another device makes its own.
      _commandId = derivedReceiptId(d.id, code);
    });
    if (missing > 0) showError(context, l.invDraftMissingProducts('$missing'));
    if (averaged.isNotEmpty && mounted) showError(context, l.invDraftLinesAveraged(averaged.join(', ')));
  }

  void _setApplyProposed(bool v) => setState(() {
        _applyProposed = v;
        for (final line in _lines) {
          final p = _proposed[line.product.id];
          if (p != null) line.price.text = v ? Money.toInput(p) : '';
        }
      });

  void _unlinkDraft() => setState(() {
        _draft = null;
        _proposed = const {};
        _applyProposed = false;
        _commandId = newId();
      });

  /// Products sent here by «В приход» (product lookup): +1 each.
  void _takeInbox() {
    if (!mounted) return;
    for (final p in ref.read(receiptInboxProvider.notifier).take()) {
      _add(p);
    }
  }

  @override
  void dispose() {
    for (final l in _lines) {
      l.dispose();
    }
    _scan.dispose();
    _scanFocus.dispose();
    _note.dispose();
    _invoice.dispose();
    super.dispose();
  }

  void _add(Product p) {
    setState(() {
      final existing = _lines.where((l) => l.product.id == p.id).firstOrNull;
      if (existing != null) {
        final q = (existing.q ?? 0) + 1;
        existing.qty.text = Qty.format(q);
        _lastLine = existing;
      } else {
        _lines.add(_lastLine = _Line(p));
      }
    });
  }

  // ------------------------------------------------------------------ IMEI

  Set<String> get _tracked => ref.read(imeiTrackedProductsProvider).value ?? const {};

  /// What the form asks about the IMEIs of [p] (phone shops only).
  ImeiPrompt _imeiPrompt(Product p) => ImeiRules.atReceipt(
        phoneShop: ref.read(phoneShopProvider),
        tracked: _tracked.contains(p.id),
        looksLikePhone: ref.read(phoneNameReaderProvider)?.call(p.name) != null,
      );

  /// A line whose IMEIs block the posting: a tracked phone (the shop
  /// records its IMEIs) or a line scanned only partly, without «Без IMEI».
  bool _imeiMissing(_Line x) {
    if (x.imeiSkipped || _imeiPrompt(x.product) == ImeiPrompt.none) return false;
    final required = _tracked.contains(x.product.id);
    return (required || x.imeis.isNotEmpty) && x.imeis.length != x.units;
  }

  /// IMEIs of the other lines of this receipt.
  Set<String> _takenBesides(_Line line) => {
        for (final x in _lines)
          if (x != line) for (final p in x.imeis) ...p.keys,
      };

  /// «Сканировать IMEI» of [line]: the scan dialog for its quantity.
  Future<void> _scanImeis(_Line line) async {
    final l = context.l10n;
    final total = line.units < 1 ? 1 : line.units;
    final r = await showImeiCapture(
      context,
      productName: line.product.name,
      productId: line.product.id,
      total: total,
      initial: line.imeis.take(total).toList(),
      taken: _takenBesides(line),
      allowSkip: true,
      skipHint: l.imeiReceiptSkipHint,
      check: imeiStockCheck(ref, line.product.id),
    );
    if (r == null || !mounted) return;
    setState(() {
      _lastLine = line;
      line.imeiSkipped = r.skipped;
      line.imeis = r.skipped ? const [] : r.imeis;
    });
  }

  /// An IMEI scanned into the form's scan field (USB scanner or camera):
  /// it goes to the last phone line still waiting for IMEIs. The error, or
  /// null when it was taken; [handled] false when no line waits for one.
  /// IMEIs scanned before the box's barcode (a USB scanner over the label
  /// in any order): they go to the phone line the next product scan adds.
  List<String> _pending = const [];

  /// A number of the last phone's model when no phone waits for an IMEI:
  /// «Это IMEI 2?» (set by [_attachImeis], asked by the caller).
  ({_Line line, ImeiPair pair, String digits})? _joinOffer;

  bool _waits(_Line x) => !x.imeiSkipped && _imeiPrompt(x.product) != ImeiPrompt.none && x.imeis.length < x.units;

  /// One phone's numbers (IMEI 1 and the optional IMEI 2, any order) for the
  /// line that waits for them ([into], else the last line scanned, else the
  /// first that waits). With no line waiting, a single number of the model
  /// of the last phone scanned is that phone's IMEI 2 (the box's second
  /// barcode). Not handled: no phone line for them.
  Future<({bool handled, String? error, _Line? line})> _attachImeis(List<String> numbers, {_Line? into}) async {
    final l = context.l10n;
    final digits = <String>[for (final n in numbers) ImeiNumber.strip(n)];
    final last = _lastLine;
    final target = into ?? (last != null && _lines.contains(last) && _waits(last) ? last : _lines.where(_waits).firstOrNull);
    // a number already in the document: the other one of a box label joins
    // its phone; else refused
    ImeiPair? inDoc(String d) {
      for (final x in _lines) {
        for (final p in x.imeis) {
          if (p.keys.contains(d)) return p;
        }
      }
      return null;
    }

    _Line? lineOf(ImeiPair p) => _lines.where((x) => x.imeis.contains(p)).firstOrNull;
    for (final d in digits) {
      final p = inDoc(d);
      if (p == null) continue;
      final others = digits.where((x) => x != d).toList();
      if (p.imei2 == null && others.length == 1 && inDoc(others.single) == null) {
        return _joinSecond(lineOf(p)!, p, others.single);
      }
      return (handled: true, error: l.imeiAlreadyInDoc(d), line: lineOf(p));
    }
    if (target == null) {
      // every phone has its IMEI 1: the next number of the last phone
      // (consecutive, same model) is its IMEI 2; another number of that
      // model is asked ([_joinOffer]: it may be one box too many)
      final p = last != null && _lines.contains(last) ? last.imeis.lastOrNull : null;
      if (digits.length == 1 && p != null && p.imei2 == null) {
        // the next number joins silently only for a model known to have two
        // (single-IMEI phones and tablets of one batch follow each other too:
        // that is the next box, scanned IMEI first)
        if (consecutiveImeis(p.imei1, digits.single) && await _dualModel(last!)) {
          if (!mounted) return (handled: true, error: null, line: last);
          return _joinSecond(last, p, digits.single);
        }
        if (!mounted) return (handled: true, error: null, line: last);
        if (sameImeiPhone(p.imei1, digits.single)) _joinOffer = (line: last!, pair: p, digits: digits.single);
      }
      return (handled: false, error: null, line: null);
    }
    for (final d in digits) {
      final err = await _stockProblem(target.product.id, d);
      if (!mounted) return (handled: true, error: null, line: target);
      if (err != null) return (handled: true, error: err, line: target);
    }
    final ImeiPair pair;
    if (digits.length >= 2) {
      final (a, b) = orderImeiPair(digits[0], digits[1]);
      pair = ImeiPair(a, b);
    } else {
      pair = ImeiPair(digits.single);
    }
    setState(() {
      target.imeis = [...target.imeis, pair];
      target.imeiSkipped = false;
      _lastLine = target;
    });
    return (handled: true, error: null, line: target);
  }

  /// The phones of [line]'s product have two IMEIs: one of this receipt
  /// has IMEI 2, or one in the database does.
  Future<bool> _dualModel(_Line line) async {
    if (_lines.any((x) => x.product.id == line.product.id && x.imeis.any((p) => p.imei2 != null))) return true;
    try {
      final db = ref.read(databaseProvider);
      final q = db.select(db.imeiUnits)
        ..where((t) => t.productId.equals(line.product.id))
        ..where((t) => t.serialKey2.isNotNull())
        ..where((t) => t.deletedAt.isNull())
        ..limit(1);
      return (await q.get()).isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// Why [d] cannot come in as a phone of [productId] (in stock already…);
  /// the same number on a phone of another product in stock is asked
  /// first. Null: fine.
  Future<String?> _stockProblem(String productId, String d) async {
    final l = context.l10n;
    final c = await imeiStockCheck(ref, productId)(ImeiPair(d));
    if (!mounted) return null;
    if (c.error != null) return c.error;
    if (c.confirm == null) return null;
    final ok = await confirm(context,
        title: l.imeiSameElsewhereTitle, message: c.confirm!, ok: l.imeiSameElsewhereOk, cancel: l.commonCancel);
    return ok ? null : l.imeiSameElsewhereRefused(d);
  }

  /// [digits] as IMEI 2 of the phone [pair] of [line].
  Future<({bool handled, String? error, _Line? line})> _joinSecond(_Line line, ImeiPair pair, String digits) async {
    final err = await _stockProblem(line.product.id, digits);
    if (!mounted) return (handled: true, error: null, line: line);
    if (err != null) return (handled: true, error: err, line: line);
    final (a, b) = orderImeiPair(pair.imei1, digits);
    setState(() {
      line.imeis = [for (final p in line.imeis) p == pair ? ImeiPair(a, b) : p];
      _lastLine = line;
    });
    return (handled: true, error: null, line: line);
  }

  /// A product scanned: +1 on its line, and the IMEIs scanned before it
  /// (any order on the box) go to that line. Returns the error of the IMEIs.
  Future<String?> _addScanned(Product p) async {
    _add(p);
    final pending = _pending;
    if (pending.isEmpty) return null;
    _pending = const [];
    final line = _lines.where((x) => x.product.id == p.id).firstOrNull;
    if (line == null || _imeiPrompt(p) == ImeiPrompt.none) return null;
    final r = await _attachImeis(pending, into: _waits(line) ? line : null);
    return r.error;
  }

  /// An IMEI no phone line waits for: kept for the next product scan (one
  /// phone: the next number of the same model joins it). Returns the
  /// number it replaced (another box's IMEI whose barcode never came).
  String? _keepPending(String code) {
    final d = ImeiNumber.strip(code);
    final was = _pending;
    if (was.length == 1 && consecutiveImeis(was.single, d)) {
      _pending = [was.single, d];
      return null;
    }
    _pending = [d];
    return was.isEmpty || was.contains(d) ? null : was.first;
  }

  Future<void> _onScan(String code) async {
    if (code.trim().isEmpty) return;
    final l = context.l10n;
    final p = await findByCode(ref.read(databaseProvider), code);
    if (!mounted) return;
    if (p == null) {
      _joinOffer = null;
      final imei = looksLikeImei(code) ? await _attachImeis([code]) : null;
      if (!mounted) return;
      final offer = _joinOffer;
      _joinOffer = null;
      if (offer != null) {
        ddShowToast(context,
            message: l.invImeiJoinAsk(offer.digits, offer.line.product.name),
            tone: DdTone.warning,
            duration: const Duration(seconds: 6),
            actionLabel: l.invImeiJoinYes,
            onAction: () async {
              final r = await _joinSecond(offer.line, offer.pair, offer.digits);
              if (r.error != null && mounted) showError(context, r.error!);
            });
      } else if (imei != null && !imei.handled && ref.read(phoneShopProvider)) {
        final dropped = _keepPending(code);
        ddShowToast(context,
            message: dropped == null
                ? l.invImeiPending(ImeiNumber.strip(code))
                : l.invImeiPendingReplaced(ImeiNumber.strip(code), dropped),
            tone: dropped == null ? DdTone.info : DdTone.warning);
      } else if (imei == null || !imei.handled) {
        showError(context,
            looksLikeSerial(code.trim()) && ref.read(phoneShopProvider) ? l.imeiScanIsSerial(code.trim()) : l.invScanNotFound(code.trim()));
      } else if (imei.error != null) {
        showError(context, imei.error!);
      }
    } else {
      final err = await _addScanned(p);
      if (err != null && mounted) showError(context, err);
    }
    _scan.clear();
    _scanFocus.requestFocus();
  }

  /// Camera (continuous): the same +1 as a hardware scan, with the result
  /// on the scanner page; an unknown code offers «Создать товар» (only with
  /// the right to edit products, [productCreatorProvider]). A box label
  /// (the product's barcode with IMEI 1 / IMEI 2) is one phone: +1 on the
  /// phone line (unless it already waits for an IMEI) with both numbers.
  Future<ScanFeedback> _onCameraLabel(ScanLabel label) async {
    final l = context.l10n;
    final code = label.product;
    if (!label.isLabel || label.imeis.isEmpty || code == null) {
      if (label.isLabel && code == null && label.imeis.isNotEmpty) return _onCameraImeis(label.imeis);
      return _onCameraCode(label.isLabel ? (code ?? label.primary) : label.primary);
    }
    final p = await findByCode(ref.read(databaseProvider), code);
    if (!mounted) return ScanFeedback.error(l.invScanNotFound(code));
    if (p == null || _imeiPrompt(p) == ImeiPrompt.none) return label.repeatsPrimary ? ScanFeedback.nothing : _onCameraCode(code);
    // two numbers of the model that do not follow each other: maybe two
    // boxes side by side — asked; «Нет» takes the box without IMEIs
    if (!label.imeisSure && !await askSamePhone(context, label.imeis[0], label.imeis[1])) {
      if (!mounted) return ScanFeedback.error(l.invScanNotFound(code));
      return label.repeatsPrimary ? ScanFeedback(ScanFeedbackKind.info, l.imeiPairRefused) : _onCameraCode(code);
    }
    if (!mounted) return ScanFeedback.error(l.invScanNotFound(code));
    final line = _lines.where((x) => x.product.id == p.id).firstOrNull;
    final known = label.imeis.any((d) => _lines.any((x) => x.imeis.any((q) => q.keys.contains(d))));
    // the box's barcode taken a moment ago (read alone, then with its
    // IMEIs): its line got the +1 then — the IMEIs complete it
    final grow = !known && (line == null || (!label.repeatsPrimary && !_waits(line)));
    if (grow) _add(p);
    final target = _lines.where((x) => x.product.id == p.id).first;
    final r = await _attachImeis(label.imeis, into: known ? null : target);
    if (!mounted) return ScanFeedback.error(l.invScanNotFound(code));
    if (r.error != null) {
      // the box is not taken: the +1 goes back
      if (grow) setState(() => target.qty.text = Qty.format((target.q ?? 1) - 1));
      if (grow && (target.q ?? 0) <= 0) _remove(target);
      return ScanFeedback.error(r.error!);
    }
    final x = r.line ?? target;
    final pair = x.imeis.lastOrNull;
    return ScanFeedback.ok([
      '${x.product.name}: ${l.imeiLineProgress('${x.imeis.length}', '${x.units}')}',
      if (pair != null) pair.toString(),
    ].join(' · '));
  }

  /// IMEIs without the product's barcode: to the phone line waiting.
  Future<ScanFeedback> _onCameraImeis(List<String> imeis) async {
    final l = context.l10n;
    if (imeis.length == 2 && !consecutiveImeis(imeis[0], imeis[1]) && !await askSamePhone(context, imeis[0], imeis[1])) {
      return ScanFeedback(ScanFeedbackKind.info, l.imeiPairRefused);
    }
    if (!mounted) return ScanFeedback.error(l.invScanNotFound(imeis.first));
    _joinOffer = null;
    final r = await _attachImeis(imeis);
    if (!mounted) return ScanFeedback.error(l.invScanNotFound(imeis.first));
    final offer = _joinOffer;
    _joinOffer = null;
    if (offer != null) return ScanFeedback.error(l.invImeiJoinAsk(offer.digits, offer.line.product.name));
    if (r.error != null) return ScanFeedback.error(r.error!);
    if (r.handled) {
      final x = r.line!;
      return ScanFeedback.ok('${x.product.name}: ${l.imeiLineProgress('${x.imeis.length}', '${x.units}')}');
    }
    if (ref.read(phoneShopProvider)) {
      _pending = imeis.length == 2 ? [imeis[0], imeis[1]] : [imeis.first];
      return ScanFeedback(ScanFeedbackKind.info, l.invImeiPending(imeis.first));
    }
    return ScanFeedback.unknown(l.invScanNotFound(imeis.first));
  }

  /// Camera, one code: as a hardware scan.
  Future<ScanFeedback> _onCameraCode(String code) async {
    final l = context.l10n;
    final c = code.trim();
    final p = await findByCode(ref.read(databaseProvider), c);
    if (!mounted) return ScanFeedback.error(l.invScanNotFound(c));
    if (p != null) {
      final err = await _addScanned(p);
      if (!mounted) return ScanFeedback.error(l.invScanNotFound(c));
      if (err != null) return ScanFeedback.error(err);
      return _lineFeedback(p);
    }
    if (looksLikeImei(c)) return _onCameraImeis([ImeiNumber.strip(c)]);
    // a phone box's S/N is never a new product's barcode
    final serial = looksLikeSerial(c) && ref.read(phoneShopProvider);
    final creator = serial ? null : ref.read(productCreatorProvider);
    return ScanFeedback.unknown(
      serial ? l.imeiScanIsSerial(c) : l.invScanNotFound(c),
      onCreate: creator == null
          ? null
          : (scanner) async {
              final id = await creator(scanner, barcode: c);
              if (id == null || !mounted) return null;
              final created = await productById(ref.read(databaseProvider), id);
              if (created == null || !mounted) return null;
              return _addFeedback(created);
            },
    );
  }

  /// Adds one [p] (+1 on its line) and describes the line for the scanner.
  ScanFeedback _addFeedback(Product p) {
    _add(p);
    return _lineFeedback(p);
  }

  ScanFeedback _lineFeedback(Product p) {
    final l = context.l10n;
    final line = _lines.where((x) => x.product.id == p.id).firstOrNull;
    if (line == null) return ScanFeedback.error(l.invScanNotFound(p.name));
    final q = line.q ?? 0;
    return ScanFeedback.ok(
      '${p.name}: ${Qty.format(q, p.unit, l)}',
      qty: q,
      unit: p.unit,
      onPlusOne: () async => mounted ? _addFeedback(p) : null,
      onSetQty: (v) async {
        if (!mounted) return null;
        final err = validateQty(v, p.unit);
        if (err != null) return ScanFeedback.error(err);
        setState(() => line.qty.text = Qty.format(v));
        return _lineFeedback(p);
      },
    );
  }

  Future<void> _pick() async {
    final p = await pickProduct(context, title: context.l10n.invAddToReceipt);
    if (p != null) _add(p);
  }

  /// The line's delete button: a line with scanned IMEIs is asked first
  /// (a toast above it may take the tap meant for its button).
  Future<void> _removeAsked(_Line line) async {
    if (line.imeis.isNotEmpty) {
      final l = context.l10n;
      final ok = await confirm(context,
          title: l.commonDelete,
          message: l.invReceiptRemovePhones(line.product.name, '${line.imeis.length}'),
          ok: l.commonDelete,
          cancel: l.commonCancel);
      if (!ok || !mounted || !_lines.contains(line)) return;
    }
    _remove(line);
  }

  void _remove(_Line l) => setState(() {
    _lines.remove(l);
    if (_lastLine == l) _lastLine = null;
    l.dispose();
  });

  Future<void> _clear() async {
    if (_lines.isEmpty) return;
    final l = context.l10n;
    final ok = await confirm(
      context,
      title: l.invClearDocTitle,
      message: l.invClearDocMessage,
      ok: l.commonClear,
      destructive: true,
    );
    if (!ok) return;
    setState(() {
      for (final l in _lines) {
        l.dispose();
      }
      _lines.clear();
      _lastLine = null;
      _note.clear();
      _invoice.clear();
      _supplierId = null;
      _draft = null;
      _proposed = const {};
      _applyProposed = false;
      _commandId = newId();
    });
  }

  int get _total => _lines.fold(0, (s, l) => s + l.total);

  Future<void> _post(List<Supplier> suppliers) async {
    if (_busy) return;
    final l = context.l10n;
    if (_lines.isEmpty) {
      showError(context, l.invAddAtLeastOneLine);
      return;
    }
    if (!_formKey.currentState!.validate()) {
      showError(context, l.invCheckFields);
      return;
    }
    // Phones: every IMEI scanned, or «Без IMEI» chosen for the line.
    final missing = _lines.where(_imeiMissing).toList();
    if (missing.isNotEmpty) {
      final scan = await confirm(
        context,
        title: l.imeiPostMissingTitle,
        message: l.imeiPostMissingMessage(missing.map((x) => x.product.name).join(', ')),
        ok: l.imeiLineScan,
        cancel: l.commonClose,
      );
      if (scan && mounted) await _scanImeis(missing.first);
      return;
    }
    final sup = suppliers.where((s) => s.id == _supplierId).firstOrNull;
    final total = _total;
    final draft = _draft;
    // A draft: fetch what other devices did first (G1), then make sure it
    // was not posted anywhere yet.
    var checkedOnline = true;
    if (draft != null) {
      checkedOnline = await _syncBeforePost();
      if (!mounted) return;
      final drafts = ref.read(receiptDraftServiceProvider);
      final fresh = await drafts.get(draft.id);
      final elsewhere = await drafts.postedElsewhere(draft.id);
      if (!mounted) return;
      if (elsewhere != null || (fresh != null && fresh.status == DraftStatus.posted)) {
        showError(
          context,
          l.invDraftAlreadyPosted(
            elsewhere?.deviceCode ?? fresh?.postedDevice ?? '—',
            elsewhere == null ? '—' : docNo(elsewhere.number, elsewhere.deviceCode),
          ),
        );
        return;
      }
    }
    // D1 / D1b: the supplier's invoice is already in a receipt.
    final invoiceNo = _invoice.text.trim();
    final hits = await ref.read(invoiceDuplicateCheckerProvider).check(
          supplierId: _supplierId,
          invoiceNo: invoiceNo.isEmpty ? null : invoiceNo,
          invoiceDate: draft?.invoiceDate,
          total: total,
          excludeDraftId: draft?.id,
        );
    if (!mounted) return;
    final override =
        await resolveInvoiceDuplicates(context, ref, hits, posting: true, initialReason: draft?.overrideReason);
    if (override == null || !mounted) return;
    final ok = await confirm(
      context,
      title: l.invPostReceiptTitle,
      message: [
        l.invPostReceiptMessage('${_lines.length}', Money.format(total)),
        if (sup != null) l.invPostReceiptDebt(sup.name, Money.format(total)),
        if (draft != null && !checkedOnline) l.invDraftOfflineCheck,
      ].join('\n\n'),
      ok: l.invPost,
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    final canPrices = ref.read(sessionProvider)?.can(Perm.editPrices) ?? false;
    final lines = [
      for (final l in _lines)
        ReceiptLine(
          product: l.product,
          qty: l.q!,
          unitCost: l.c!,
          newPrice: canPrices ? l.newPrice : null,
          imeis: l.imeis.length == l.units ? l.imeis : const [],
          imeiSkipped: l.imeiSkipped,
        ),
    ];
    PostedReceipt? posted;
    final invoice = _invoice.text.trim();
    final done = await runGuarded(
      context,
      () async => posted = await ref
          .read(inventoryRepoProvider)
          .postReceiptDoc(
            lines: lines,
            supplierId: _supplierId,
            userId: ref.read(sessionProvider)?.user.id,
            note: _note.text,
            supplierInvoice: invoice.isEmpty ? null : invoice,
            canEditPrices: canPrices,
            duplicateOverride: override.isEmpty ? null : override,
            ctx: CommandContext.of(ref.read(sessionProvider)?.user.id, commandId: _commandId),
          ),
    );
    if (!mounted) return;
    if (done && posted != null) {
      if (draft != null) {
        await runGuarded(
          context,
          () => ref.read(receiptDraftServiceProvider).markPosted(draft.id, posted!.id,
              userId: ref.read(sessionProvider)?.user.id, overrideReason: override.isEmpty ? null : override),
        );
        if (!mounted) return;
      }
      showReceiptPosted(context, posted!, details: l.invLinesFor('${lines.length}', Money.format(posted!.total)));
    }
    setState(() {
      _busy = false;
      if (done) {
        // The next receipt of this form is a new command.
        _commandId = newId();
        _draft = null;
        _proposed = const {};
        _applyProposed = false;
        for (final l in _lines) {
          l.dispose();
        }
        _lines.clear();
        _lastLine = null;
        _note.clear();
        _invoice.clear();
      }
    });
  }

  /// Sync-then-recheck before posting a draft (G1). False when sync is
  /// configured but could not run (offline): duplicates were then checked
  /// only against this device's data.
  Future<bool> _syncBeforePost() async {
    try {
      final sync = ref.read(syncServiceProvider);
      if (!sync.status.configured) return true;
      await sync.syncNow().timeout(const Duration(seconds: 20));
      return true;
    } catch (_) {
      return false;
    }
  }

  Widget _postButton(List<Supplier> suppliers) {
    final l = context.l10n;
    final c = context.dd.colors;
    return FilledButton.icon(
      onPressed: _lines.isEmpty || _busy ? null : () => _post(suppliers),
      icon: _busy
          ? SizedBox.square(
              dimension: DdSizesTokens.iconSm,
              child: CircularProgressIndicator(strokeWidth: 2, color: c.onPrimary),
            )
          : const DdIcon(DdIcons.check, size: DdSizesTokens.iconSm),
      label: Text(l.invPostReceipt),
    );
  }

  /// Phones: total on its own line, then two full-width buttons (2 : 3).
  Widget _compactFooter(List<Supplier> suppliers) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(l.invTotalLine(Money.format(_total)), style: t.heading3.copyWith(color: c.textPrimary)),
            ),
            Text(l.invPositionsLower('${_lines.length}'), style: t.bodySm.copyWith(color: c.textSecondary)),
          ],
        ),
        const SizedBox(height: DdSpace.s8),
        Row(
          children: [
            Expanded(
              flex: 2,
              child: OutlinedButton(onPressed: _lines.isEmpty || _busy ? null : _clear, child: Text(l.commonClear)),
            ),
            const SizedBox(width: DdSpace.s8),
            Expanded(flex: 3, child: _postButton(suppliers)),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    final session = ref.watch(sessionProvider);
    final canPrices = session?.can(Perm.editPrices) ?? false;
    final suppliers = ref.watch(invSuppliersProvider).value ?? const <Supplier>[];
    final narrowScreen = context.width < 700;
    // IMEI prompts follow the store feature and the tracked products.
    ref.watch(phoneShopProvider);
    ref.watch(imeiTrackedProductsProvider);
    final sup = DdField(
      label: l.commonSupplier,
      helper: l.invSupplierHelper,
      helperMaxLines: 2,
      child: DropdownButtonFormField<String?>(
        key: ValueKey('sup$_supplierId${suppliers.length}'),
        initialValue: suppliers.any((s) => s.id == _supplierId) ? _supplierId : null,
        isExpanded: true,
        icon: DdIcon(DdIcons.chevronDown, size: DdSizesTokens.iconSm, color: c.textTertiary),
        items: [
          DropdownMenuItem(value: null, child: Text(l.invNoSupplier)),
          for (final s in suppliers)
            DropdownMenuItem(
              value: s.id,
              child: Text(s.name, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (v) => setState(() => _supplierId = v),
      ),
    );
    // Shorter labels on phones, where the long ones were cut off.
    final invoice = DdTextField(
      label: narrowScreen ? l.invInvoiceNoShort : l.invInvoiceNoLong,
      controller: _invoice,
      maxLength: 60,
      mono: true,
    );
    final note = DdTextField(label: l.commonComment, controller: _note);
    final scan = DdTextField(
      controller: _scan,
      focusNode: _scanFocus,
      autofocus: true,
      hint: narrowScreen ? l.invScanShort : l.invScanLong,
      semanticLabel: narrowScreen ? l.invScanShort : l.invScanLong,
      prefixIcon: DdIcon(DdIcons.scan, size: DdSizesTokens.iconSm, color: c.textTertiary),
      onSubmitted: _onScan,
    );

    ref.listen(receiptInboxProvider, (_, next) {
      if (next.isNotEmpty) WidgetsBinding.instance.addPostFrameCallback((_) => _takeInbox());
    });
    ref.listen(receiptDraftToOpenProvider, (_, next) {
      if (next != null) WidgetsBinding.instance.addPostFrameCallback((_) => _takeDraft());
    });
    final users = _draft == null ? const <String, String>{} : ref.watch(invUserNamesProvider).value ?? const {};
    final draftBanner = _draft == null
        ? null
        : DdBanner(
            key: const ValueKey('receipt-draft-banner'),
            variant: DdBannerVariant.info,
            title: l.invDraftLoaded(users[_draft!.createdBy] ?? '—',
                formatDateTime(_draft!.updatedAt ?? _draft!.createdAt ?? DateTime.now())),
            message: _proposed.isEmpty
                ? l.invDraftLoadedHint
                : (canPrices
                    ? l.invDraftPricesProposed('${_proposed.length}', users[_draft!.pricesBy] ?? '—')
                    : l.invDraftPricesNoRight('${_proposed.length}')),
            actions: [
              if (_proposed.isNotEmpty && canPrices)
                DdBannerAction(
                  label: _applyProposed ? l.invDraftPricesUnapply : l.invDraftPricesApply,
                  onPressed: () => _setApplyProposed(!_applyProposed),
                ),
              DdBannerAction(label: l.invDraftUnlink, onPressed: _unlinkDraft),
            ],
          );
    final cameraScan = ref.watch(cameraScanSupportProvider);
    final camera = CameraScanButton(onScanLabel: _onCameraLabel, title: l.invReceipt, expect: ScanExpect.product);

    // Card «Реквизиты» (STK-05): supplier, invoice №, comment.
    final requisites = DdCard(
      title: l.invDocRequisites,
      child: LayoutBuilder(
        builder: (context, box) {
          if (box.maxWidth < 560) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                sup,
                const SizedBox(height: DdSpace.s12),
                Row(
                  children: [
                    Expanded(child: invoice),
                    const SizedBox(width: DdSpace.s8),
                    Expanded(child: note),
                  ],
                ),
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 3, child: sup),
              const SizedBox(width: DdSpace.s16),
              Expanded(flex: 2, child: invoice),
              const SizedBox(width: DdSpace.s16),
              Expanded(flex: 3, child: note),
            ],
          );
        },
      ),
    );

    var units = 0.0;
    for (final ln in _lines) {
      units += ln.q ?? 0;
    }
    final supName = suppliers.where((s) => s.id == _supplierId).firstOrNull?.name;
    // Aside «Итого» (340): total in `dd-stat__value`, then positions/units.
    final aside = DdCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(l.commonTotal, style: t.label.copyWith(color: c.textSecondary)),
          const SizedBox(height: DdSpace.s4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(Money.format(_total), style: t.kpi.copyWith(color: c.textPrimary)),
          ),
          const SizedBox(height: DdSpace.s8),
          DdKvList(
            rows: [
              (l.invPositionsHeader, '${_lines.length}'),
              (l.commonQty, Qty.format(units)),
              (l.commonSupplier, supName ?? l.invNoSupplier),
            ],
          ),
        ],
      ),
    );

    // Card «Позиции · N»: scan + add product, then the lines.
    final positions = DdListCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DdFilterBar(
            border: _lines.isNotEmpty,
            child: LayoutBuilder(
              builder: (context, box) {
                final title = Text(
                  '${l.invPositionsTitle} · ${_lines.length}',
                  style: t.heading3.copyWith(color: c.textPrimary),
                );
                if (box.maxWidth < 700) {
                  // Scan field and the add button share a row (icon-only on
                  // phones) so the document lines start higher on the screen.
                  final compactPick = IconButton.outlined(
                    tooltip: l.invAddProduct,
                    onPressed: _pick,
                    icon: const DdIcon(DdIcons.plus),
                    style: IconButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      shape: const RoundedRectangleBorder(borderRadius: DdRadius.borderMd),
                      side: BorderSide(color: context.dd.colors.borderDefault),
                    ),
                  );
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      title,
                      const SizedBox(height: DdSpace.s12),
                      Row(
                        children: [
                          Expanded(child: scan),
                          const SizedBox(width: DdSpace.s8),
                          if (cameraScan) ...[camera, const SizedBox(width: DdSpace.s8)],
                          compactPick,
                        ],
                      ),
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: title),
                    const SizedBox(width: DdSpace.s12),
                    Flexible(
                      flex: 2,
                      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 380), child: scan),
                    ),
                    const SizedBox(width: DdSpace.s8),
                    if (cameraScan) ...[camera, const SizedBox(width: DdSpace.s8)],
                    OutlinedButton.icon(
                      onPressed: _pick,
                      icon: const DdIcon(DdIcons.plus, size: DdSizesTokens.iconSm),
                      label: Text(l.invAddProduct),
                    ),
                  ],
                );
              },
            ),
          ),
          if (_lines.isEmpty)
            DdEmptyState(title: l.invEmptyDoc, message: l.invEmptyDocMessage)
          else
            LayoutBuilder(
              builder: (context, box) {
                final table = box.maxWidth >= _LineRow.tableWidth;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (table)
                      DdTableHeadRow(
                        trailingWidth: _LineRow.wRemove,
                        cells: [
                          DdHeadCell(l.commonProduct),
                          DdHeadCell(l.invQtyShort, width: _LineRow.wQty, numeric: true),
                          DdHeadCell(l.invPurchasePrice, width: _LineRow.wCost, numeric: true),
                          DdHeadCell(l.commonAmount, width: _LineRow.wTotal, numeric: true),
                          DdHeadCell(l.invNewPrice, width: _LineRow.wPrice, numeric: true),
                        ],
                      ),
                    for (var i = 0; i < _lines.length; i++)
                      _LineRow(
                        key: _lines[i].key,
                        index: i + 1,
                        line: _lines[i],
                        canPrices: canPrices,
                        table: table,
                        last: i == _lines.length - 1 && !table,
                        imei: _imeiPrompt(_lines[i].product) != ImeiPrompt.none,
                        imeiMissing: _imeiMissing(_lines[i]),
                        onImei: () => _scanImeis(_lines[i]),
                        onChanged: () => setState(() {}),
                        onRemove: () => _removeAsked(_lines[i]),
                      ),
                    if (table)
                      Container(
                        constraints: const BoxConstraints(minHeight: DdSizesTokens.rowComfortable),
                        padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s8),
                        color: c.surface2,
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${l.commonTotal} · ${l.invPositionsLower('${_lines.length}')}',
                                style: t.bodyStrong.copyWith(color: c.textSecondary),
                              ),
                            ),
                            DdNumCell(Qty.format(units), width: _LineRow.wQty, strong: true),
                            const SizedBox(width: _LineRow.wCost + DdSpace.s12),
                            DdNumCell(Money.format(_total), width: _LineRow.wTotal, strong: true),
                            const SizedBox(width: _LineRow.wPrice + DdSpace.s12 + _LineRow.wRemove),
                          ],
                        ),
                      ),
                  ],
                );
              },
            ),
        ],
      ),
    );

    final gap = context.isCompact ? DdSpace.s16 : DdSpace.s24;
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ListView(
              children: [
                if (draftBanner != null) ...[draftBanner, SizedBox(height: gap)],
                LayoutBuilder(
                  builder: (context, box) {
                    if (box.maxWidth >= 1000) {
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: requisites),
                          SizedBox(width: gap),
                          SizedBox(width: 340, child: aside),
                        ],
                      );
                    }
                    return requisites;
                  },
                ),
                SizedBox(height: gap),
                positions,
                SizedBox(height: gap),
              ],
            ),
          ),
          // Footer bar: total on the left, Clear + «Провести приход».
          Container(
            padding: const EdgeInsets.only(top: DdSpace.s12),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: c.borderDefault)),
            ),
            child: context.isCompact
                ? _compactFooter(suppliers)
                : Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: DdSpace.s12,
                    runSpacing: DdSpace.s8,
                    children: [
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: l.invTotalLine(Money.format(_total)),
                              style: t.heading3.copyWith(color: c.textPrimary),
                            ),
                            TextSpan(
                              text: '  ·  ${l.invPositionsLower('${_lines.length}')}',
                              style: t.body.copyWith(color: c.textSecondary),
                            ),
                          ],
                        ),
                      ),
                      Wrap(
                        spacing: DdSpace.s8,
                        children: [
                          OutlinedButton(
                            onPressed: _lines.isEmpty || _busy ? null : _clear,
                            child: Text(l.commonClear),
                          ),
                          _postButton(suppliers),
                        ],
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _LineRow extends StatelessWidget {
  const _LineRow({
    super.key,
    required this.index,
    required this.line,
    required this.canPrices,
    required this.table,
    required this.last,
    required this.onChanged,
    required this.onRemove,
    this.imei = false,
    this.imeiMissing = false,
    this.onImei,
  });
  final int index;
  final _Line line;
  final bool canPrices;
  final bool table;
  final bool last;
  final VoidCallback onChanged;
  final VoidCallback onRemove;

  /// The line asks for IMEIs (a phone of a phone shop): «IMEI: 3 из 5».
  final bool imei;

  /// Its IMEIs block the posting (warning tone).
  final bool imeiMissing;
  final VoidCallback? onImei;

  static const double wQty = 96;
  static const double wCost = 132;
  static const double wTotal = 130;
  static const double wPrice = 140;
  static const double wRemove = 40;
  static const double tableWidth = 860;

  /// «IMEI: 3 из 5» / «Без IMEI» / «Сканировать IMEI»: opens the scan dialog.
  Widget _imeiButton(BuildContext context) {
    final l = context.l10n;
    final c = context.dd.colors;
    final done = line.imeis.length;
    final total = line.units;
    final complete = total > 0 && done == total;
    final label = line.imeiSkipped
        ? l.imeiLineSkipped
        : (done == 0 && !imeiMissing ? l.imeiLineScan : l.imeiLineProgress('$done', '$total'));
    final color = line.imeiSkipped
        ? c.textSecondary
        : complete
            ? c.successText
            : (imeiMissing ? c.warningText : c.primaryText);
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: TextButton.icon(
        key: ValueKey('receipt-imei-$index'),
        onPressed: onImei,
        style: TextButton.styleFrom(
          foregroundColor: color,
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: DdSpace.s4),
        ),
        icon: DdIcon(complete ? DdIcons.checkCircle : DdIcons.scan, size: DdSizesTokens.iconSm, color: color),
        label: Text(label),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.dd.colors;
    final t = context.dd.type;
    final p = line.product;
    // Inline `dd-input--sm` cells in the table: hint instead of a label
    // (the label stays the field's semantics label).
    Widget numField(
      String label, {
      required TextEditingController controller,
      required FormFieldValidator<String> validator,
      String? suffix,
      String? hint,
      String? helper,
      Color? helperColor,
      bool enabled = true,
    }) => DdTextField(
      controller: controller,
      label: table ? null : label,
      semanticLabel: label,
      hint: table ? (hint ?? label) : hint,
      dense: table,
      numeric: true,
      enabled: enabled,
      textAlign: table ? TextAlign.end : TextAlign.start,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      suffixText: suffix,
      helper: helper,
      helperColor: helperColor,
      onChanged: (_) => onChanged(),
      validator: validator,
    );
    final qty = numField(
      l.invQtyShort,
      controller: line.qty,
      suffix: table ? null : Qty.unitLabel(p.unit, l),
      validator: (v) => validateQty(QtyField.parse(v ?? ''), p.unit),
    );
    final cost = numField(
      l.invPurchasePrice,
      controller: line.cost,
      suffix: table ? null : Money.currency.symbol,
      validator: (v) {
        if ((v ?? '').trim().isEmpty) return l.invSpecifyPurchasePrice;
        final m = Money.parse(v!);
        if (m == null) return l.commonInvalidAmount;
        if (m < 0) return l.commonCannotBeNegative;
        return null;
      },
    );
    final np = line.newPrice;
    // «было X · +N %» under a changed retail price (presentational).
    String? priceNote;
    if (np != null && np != p.price && p.price > 0) {
      final pct = (np - p.price) * 100 / p.price;
      priceNote = '${l.invWasPrice(Money.format(p.price))} · ${pct >= 0 ? '+' : ''}${pct.toStringAsFixed(0)}%';
    }
    final price = numField(
      l.invNewPrice,
      controller: line.price,
      enabled: canPrices,
      hint: Money.toInput(p.price),
      suffix: table ? null : Money.currency.symbol,
      helper: canPrices ? priceNote : l.invNoPricePermission,
      helperColor: canPrices ? c.infoText : c.textTertiary,
      validator: (v) {
        if ((v ?? '').trim().isEmpty) return null;
        final m = Money.parse(v!);
        if (m == null || m <= 0) return l.invInvalidPrice;
        return null;
      },
    );
    final margin = line.c != null && line.c! > 0 ? ((line.newPrice ?? p.price) - line.c!) * 100 / line.c! : null;
    final total = Text(Money.format(line.total), style: t.numericStrong.copyWith(color: c.textPrimary));
    final remove = IconButton(
      onPressed: onRemove,
      icon: DdIcon(DdIcons.trash, size: DdSizesTokens.iconSm, color: c.textSecondary),
      tooltip: l.invDeleteLine,
    );
    final title = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$index. ${p.name}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: t.bodyStrong.copyWith(color: c.textPrimary),
        ),
        Text(
          [
            l.invLineInfo(Qty.format(p.stockQty, p.unit), Money.format(p.price)),
            if (margin != null) l.invMarkupPart(margin.toStringAsFixed(0)),
          ].join(' · '),
          style: t.bodySm.copyWith(color: margin != null && margin < 0 ? c.dangerText : c.textTertiary),
        ),
        if (imei) _imeiButton(context),
      ],
    );
    if (table) {
      Widget cell(double w, Widget child) => Padding(
        padding: const EdgeInsetsDirectional.only(start: DdSpace.s12),
        child: SizedBox(width: w, child: child),
      );
      return DdTableRow(
        minHeight: DdSizesTokens.rowPos,
        divider: true,
        children: [
          Expanded(child: title),
          cell(wQty, qty),
          cell(wCost, cost),
          cell(wTotal, Align(alignment: AlignmentDirectional.centerEnd, child: total)),
          cell(wPrice, price),
          SizedBox(width: wRemove, child: remove),
        ],
      );
    }
    final body = LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth >= 520) {
          // Tablet: title on top, all inputs + line total in one row.
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: title),
                  remove,
                ],
              ),
              const SizedBox(height: DdSpace.s8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 2, child: qty),
                  const SizedBox(width: DdSpace.s8),
                  Expanded(flex: 3, child: cost),
                  const SizedBox(width: DdSpace.s8),
                  Expanded(flex: 3, child: price),
                  const SizedBox(width: DdSpace.s12),
                  SizedBox(
                    width: 120,
                    child: Padding(
                      padding: const EdgeInsets.only(top: DdSpace.s12),
                      child: Align(alignment: AlignmentDirectional.centerEnd, child: total),
                    ),
                  ),
                ],
              ),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: title),
                remove,
              ],
            ),
            const SizedBox(height: DdSpace.s8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: qty),
                const SizedBox(width: DdSpace.s8),
                Expanded(child: cost),
              ],
            ),
            const SizedBox(height: DdSpace.s8),
            Row(
              children: [
                Expanded(child: price),
                const SizedBox(width: DdSpace.s12),
                total,
              ],
            ),
          ],
        );
      },
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s12),
      decoration: BoxDecoration(
        border: last ? null : Border(bottom: BorderSide(color: c.borderSubtle)),
      ),
      child: body,
    );
  }
}
