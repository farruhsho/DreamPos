// «Сканируйте IMEI» (phone shops): the IMEIs of N phones of one product —
// the goods receipt (N = the line's quantity), «Добавить IMEI» for phones
// already in stock, and one phone at the till. A USB scanner types into the
// field and presses Enter (keyboard wedge); phones and tablets also scan
// with the camera. Each number is checked at once: 15 digits with the Luhn
// check digit, not an IMEISV, not twice, and by the caller's [ImeiChecker]
// (already in stock, sold…). With «Два IMEI» every phone takes two scans
// (IMEI 2 may be skipped with an empty Enter).
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/barcode/scan_label.dart';
import '../../core/db/database.dart';
import '../../core/db/imei_state.dart';
import '../../core/design/design.dart';
import '../../core/money.dart';
import '../../core/providers.dart';
import '../../core/hardware/camera/camera_scan.dart';
import '../../core/hardware/hid_scan_listener.dart' show HidScanZone;
import '../../core/widgets/pickers.dart' show findByCode;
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
/// is about («Подробнее» opens its card). [phone]: the phone (unit id) an
/// accepted number belongs to, when the check knows it (a write-off): two
/// rows of one phone — IMEI 1 and IMEI 2 scanned as two phones — are
/// refused.
class ImeiCheck {
  const ImeiCheck.ok([this.info]) : error = null, unitId = null, confirm = null, phone = null;
  const ImeiCheck.okPhone(String this.phone) : error = null, unitId = null, confirm = null, info = null;
  const ImeiCheck.error(String this.error, {this.unitId}) : info = null, confirm = null, phone = null;
  const ImeiCheck.confirm(String this.confirm, {this.unitId}) : error = null, info = null, phone = null;
  final String? error;
  final String? info;
  final String? confirm;
  final String? unitId;
  final String? phone;
}

typedef ImeiChecker = Future<ImeiCheck> Function(ImeiPair numbers);

/// Opens the scan dialog for [total] phones of [productName] ([single]:
/// one phone, the dialog closes on the first good scan). [initial] phones
/// are already scanned; [taken] numbers belong to other lines of the
/// document. [productId]: the product the phones are of — a product
/// barcode scanned into the dialog (the neighbour of the IMEI on the box)
/// is checked against it instead of refused as a bad IMEI. [prefill]: a
/// number read already (the camera saw the box's IMEI with its barcode),
/// checked at once. Null when closed without «Готово» / «Без IMEI».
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
  String? productId,
  String? prefill,
  bool dualFromProduct = true,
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
        productId: productId,
        prefill: prefill,
        dualFromProduct: dualFromProduct,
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
    this.productId,
    this.prefill,
    this.dualFromProduct = true,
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
  final String? productId;
  final String? prefill;

  /// «Два IMEI» starts on when phones of [productId] already have IMEI 2
  /// (receipts, «Добавить IMEI»); off for a write-off, where one number
  /// finds the phone.
  final bool dualFromProduct;

  @override
  ConsumerState<ImeiCaptureView> createState() => _ImeiCaptureViewState();
}

class _ImeiCaptureViewState extends ConsumerState<ImeiCaptureView> {
  final _field = TextEditingController();
  final _focus = FocusNode();
  late final List<ImeiPair> _rows = [...widget.initial];

  /// On when the phones already listed have IMEI 2 (a line the receipt
  /// form or a box label filled in pairs): the switch shows what the rows
  /// show, and the next phone is asked for both numbers too.
  late bool _dual = !widget.single && widget.initial.any((r) => r.imei2 != null);

  /// IMEI 1 of the phone whose IMEI 2 is awaited («Два IMEI»).
  String? _first;

  /// A number refused because every phone had its IMEI, of the last
  /// phone's model: «Это IMEI 2 телефона N» takes it as that one's IMEI 2.
  String? _offer;
  String? _error;
  String? _info;
  String? _errorUnit;
  bool _busy = false;

  /// Scans that arrived while one was being checked (a USB scanner reads
  /// IMEI 1 and IMEI 2 faster than the database answers): taken in turn,
  /// never dropped.
  final _queue = <Future<String?> Function()>[];

  /// The dialog was closed (a phone taken in single mode, «Готово»): the
  /// scans still queued are dropped.
  bool _closed = false;

  /// The phone (unit id) of each row's IMEI 1, when the check told it.
  final _phones = <String, String>{};

  /// «Два IMEI» was set by the user (or by a label): the product's own
  /// default no longer applies.
  bool _dualTouched = false;

  /// A phone or tablet with a camera: the camera is the main input, so the
  /// field does not take the focus by itself (no on-screen keyboard over
  /// the dialog); a USB scanner on a desktop till keeps the focus.
  bool get _touchCamera =>
      ref.read(cameraScanSupportProvider) &&
      switch (defaultTargetPlatform) {
        TargetPlatform.windows || TargetPlatform.linux || TargetPlatform.macOS => false,
        _ => true,
      };

  @override
  void initState() {
    super.initState();
    _initDual();
    final pre = widget.prefill;
    if (pre != null && pre.trim().isNotEmpty) {
      _field.text = pre;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _submit(pre);
      });
    }
  }

  /// «Два IMEI» starts on for a product whose phones already have IMEI 2
  /// (almost every smartphone is dual-SIM: the second number is never
  /// taken for another phone because the switch was forgotten).
  Future<void> _initDual() async {
    final pid = widget.productId;
    if (pid == null || widget.single || !widget.dualFromProduct) return;
    try {
      final db = ref.read(databaseProvider);
      final q = db.select(db.imeiUnits)
        ..where((t) => t.productId.equals(pid))
        ..where((t) => t.serialKey2.isNotNull())
        ..where((t) => t.deletedAt.isNull())
        ..limit(1);
      final dual = (await q.get()).isNotEmpty;
      if (!mounted || !dual || _dualTouched || _first != null) return;
      setState(() => _dual = true);
    } catch (_) {
      // the default stays off
    }
  }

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

  /// The last two phones were scanned one number each, and the numbers
  /// follow each other (same TAC): maybe IMEI 1 and IMEI 2 of one phone —
  /// «Это IMEI 2» joins them.
  bool get _canJoinLast {
    if (widget.single || _dual || _first != null || _rows.length < 2) return false;
    final a = _rows[_rows.length - 2], b = _rows.last;
    return a.imei2 == null && b.imei2 == null && consecutiveImeis(a.imei1, b.imei1);
  }

  /// «Это IMEI 2 телефона N» for the refused [_offer].
  Future<void> _takeOffer() async {
    final d = _offer;
    if (d == null || _rows.isEmpty) return;
    await _run(() => _second(_rows.length - 1, d));
  }

  void _joinLast() {
    final l = context.l10n;
    final b = _rows.removeLast();
    final a = _rows.removeLast();
    final (x, y) = orderImeiPair(a.imei1, b.imei1);
    setState(() {
      _rows.add(ImeiPair(x, y));
      _dual = true;
      _dualTouched = true;
      _error = null;
      _errorUnit = null;
      _info = l.imeiPairJoined('${_rows.length}');
    });
    _focus.requestFocus();
  }

  /// A code that is not an IMEI: a product barcode (this phone's — fine,
  /// the IMEI is next; another product's — refused), a serial number, or a
  /// bad number. Null: nothing to say (an empty input).
  Future<({String? error, String? info})> _notImei(String text) async {
    final l = context.l10n;
    final problem = ImeiNumber.problemOf(text);
    if (problem == ImeiProblem.imeisv) return (error: imeiProblemText(text, l), info: null);
    final code = text.trim();
    final p = await findByCode(ref.read(databaseProvider), code);
    if (!mounted) return (error: null, info: null);
    if (p != null) {
      if (widget.productId == null || p.id == widget.productId) return (error: null, info: l.imeiScanProductOk(p.name));
      return (error: l.imeiScanOtherProduct(p.name), info: null);
    }
    if (isProductBarcode(code)) return (error: l.imeiScanIsBarcode(code), info: null);
    if (looksLikeSerial(code)) return (error: l.imeiScanIsSerial(code), info: null);
    return (error: imeiProblemText(text, l), info: null);
  }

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
    if (!ImeiNumber.isValid(text)) {
      final r = await _notImei(text);
      if (!mounted) return null;
      if (r.info != null) _show(info: r.info);
      return r.error;
    }
    final digits = ImeiNumber.strip(text);
    if (_first != null) {
      final first = _first!;
      if (digits == first) return l.errImeiSame;
      if (_used.contains(digits)) return l.imeiAlreadyInDoc(digits);
      // IMEI 2 of one phone has its IMEI 1's model (the first 8 digits): a
      // number of another model is most likely the next box — asked, never
      // paired silently
      if (!sameImeiPhone(first, digits)) {
        final ok = await confirm(context,
            title: l.imeiOtherModelTitle,
            message: l.imeiOtherModelMessage(digits, first, '${_rows.length + 1}'),
            ok: l.imeiOtherModelOk,
            cancel: l.commonCancel);
        if (!mounted) return null;
        if (!ok) return l.imeiOtherModelRefused(digits, '${_rows.length + 1}');
      } else if (!consecutiveImeis(first, digits)) {
        // the same model, but not the next number: as likely IMEI 1 of the
        // next box of this model (a USB scanner, one number per box) as
        // IMEI 2 of a maker that numbers them apart — asked
        final ok = await confirm(context,
            title: l.imeiOtherModelTitle,
            message: l.imeiSecondApartMessage(digits, first, '${_rows.length + 1}'),
            ok: l.imeiOtherModelOk,
            cancel: l.commonCancel);
        if (!mounted) return null;
        if (!ok) return l.imeiOtherModelRefused(digits, '${_rows.length + 1}');
      }
      return _add(ImeiPair(first, digits));
    }
    if (_used.contains(digits)) return widget.single ? l.imeiInCart(digits) : l.imeiAlreadyInDoc(digits);
    if (!widget.single && _rows.length >= widget.total) {
      // every phone has its IMEI: a number of the last phone's model may be
      // its IMEI 2 (the box's second barcode) — offered, never assumed (it
      // may as well be one box too many)
      final last = _rows.lastOrNull;
      if (last != null && last.imei2 == null && sameImeiPhone(last.imei1, digits)) _offer = digits;
      return l.imeiAllScanned('${widget.total}');
    }
    if (_dual && !widget.single) {
      final c = await _confirmed(await widget.check(ImeiPair(digits)), digits);
      if (!mounted) return null;
      if (c.error != null) {
        _show(error: c.error, unit: c.unitId);
        return c.error;
      }
      final same = _samePhone(c);
      if (same != null) return same;
      setState(() {
        _first = digits;
        _error = null;
        _info = c.info;
      });
      return null;
    }
    return _add(ImeiPair(digits));
  }

  /// [digits] as IMEI 2 of the phone in row [i] (checked like a phone of
  /// its own).
  Future<String?> _second(int i, String digits) async {
    final l = context.l10n;
    final c = await _confirmed(await widget.check(ImeiPair(digits)), digits);
    if (!mounted) return null;
    if (c.error != null) {
      _show(error: c.error, unit: c.unitId);
      return c.error;
    }
    final (a, b) = orderImeiPair(_rows[i].imei1, digits);
    setState(() {
      _rows[i] = ImeiPair(a, b);
      _dual = true;
      _dualTouched = true;
      _error = null;
      _errorUnit = null;
      _info = c.info ?? l.imeiPairJoined('${i + 1}');
    });
    return null;
  }

  /// What the camera read at once (a box label: the product barcode,
  /// IMEI 1, IMEI 2): the phone with both numbers. A barcode of another
  /// product refuses the label. Returns the error (null: accepted).
  Future<String?> _acceptLabel(ScanLabel label) async {
    final l = context.l10n;
    final pid = widget.productId;
    if (pid != null) {
      for (final code in label.products) {
        final p = await findByCode(ref.read(databaseProvider), code);
        if (!mounted) return null;
        if (p != null && p.id != pid) return l.imeiScanOtherProduct(p.name);
      }
    }
    final imeis = label.imeis;
    if (imeis.isEmpty) return _accept(label.isLabel ? (label.product ?? label.primary) : label.primary);
    if (imeis.length == 1) return _accept(imeis.single);
    final (a, b) = (imeis[0], imeis[1]);
    final first = _first;
    if (first != null) {
      // the other number goes through «IMEI 2» (asked there when unsure)
      if (first == a || first == b) return _accept(first == a ? b : a);
      return l.imeiScanSecondHint('${_rows.length + 1}');
    }
    // two numbers of one model that do not follow each other: one phone
    // (a maker that numbers them apart) or two boxes side by side — asked
    if (!label.imeisSure && !await askSamePhone(context, a, b)) {
      return mounted ? l.imeiPairRefused : null;
    }
    if (!mounted) return null;
    // one number of the phone is in already: the other joins it
    for (var i = 0; i < _rows.length; i++) {
      final r = _rows[i];
      final hasA = r.keys.contains(a), hasB = r.keys.contains(b);
      if (hasA && hasB) return widget.single ? l.imeiInCart(a) : l.imeiAlreadyInDoc(a);
      if (hasA || hasB) {
        final other = hasA ? b : a;
        if (r.imei2 != null || _used.contains(other)) return l.imeiAlreadyInDoc(other);
        return _second(i, other);
      }
    }
    for (final x in [a, b]) {
      if (_used.contains(x)) return widget.single ? l.imeiInCart(x) : l.imeiAlreadyInDoc(x);
    }
    if (!widget.single && _rows.length >= widget.total) return l.imeiAllScanned('${widget.total}');
    if (!widget.single) {
      setState(() {
        _dual = true;
        _dualTouched = true;
      });
    }
    return _add(ImeiPair(a, b));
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

  /// The refusal when the phone [c] found is already a row (its other
  /// number was scanned as a phone of its own); null otherwise.
  String? _samePhone(ImeiCheck c) {
    final phone = c.phone;
    if (phone == null) return null;
    for (var i = 0; i < _rows.length; i++) {
      if (_phones[_rows[i].imei1] == phone) return context.l10n.imeiSamePhoneAs('${i + 1}');
    }
    return null;
  }

  Future<String?> _add(ImeiPair pair) async {
    final c = await _confirmed(await widget.check(pair), pair.imei1);
    if (!mounted) return null;
    if (c.error != null) {
      _show(error: c.error, unit: c.unitId);
      return c.error;
    }
    final same = _samePhone(c);
    if (same != null) return same;
    if (c.phone != null) _phones[pair.imei1] = c.phone!;
    if (widget.single) _closed = true;
    setState(() {
      _first = null;
      _rows.add(pair);
      _error = null;
      _errorUnit = null;
      _info = c.info ?? (pair.imei2 != null && !widget.single ? context.l10n.imeiPairAdded('${_rows.length}') : null);
    });
    if (widget.single) Navigator.of(context).pop(ImeiCaptureResult([pair]));
    return null;
  }

  /// A scanned / typed code: the field is emptied at once (the next scan
  /// types into an empty field); a refused code comes back, selected.
  Future<void> _submit(String raw) {
    if (_field.text == raw) _field.clear();
    return _run(() => _accept(raw), text: raw);
  }

  Future<void> _submitLabel(ScanLabel label) => _run(() => _acceptLabel(label));

  Future<void> _run(Future<String?> Function() accept, {String? text}) async {
    _queue.add(() async {
      final err = await accept();
      if (err != null && mounted && text != null && _field.text.isEmpty && _queue.isEmpty) {
        _field.text = text;
        _field.selection = TextSelection(baseOffset: 0, extentOffset: text.length);
      }
      return err;
    });
    if (_busy) return;
    setState(() => _busy = true);
    try {
      while (_queue.isNotEmpty && mounted && !_closed) {
        final next = _queue.removeAt(0);
        setState(() => _offer = null);
        final err = await next();
        if (!mounted) return;
        if (err != null) _show(error: err, unit: _errorUnit);
      }
      _queue.clear();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (mounted && !_closed && (!_touchCamera || _focus.hasFocus)) _focus.requestFocus();
  }

  /// Camera, continuous mode: the same check, the result on the scanner.
  Future<ScanFeedback> _onCamera(ScanLabel label) async {
    final l = context.l10n;
    final before = _rows.length;
    final err = await _acceptLabel(label);
    if (!mounted) return ScanFeedback.error(l.imeiScanTitle);
    if (err != null) return ScanFeedback.error(err);
    if (_rows.length == before && _first == null && _info != null) {
      // a product barcode of this phone, or IMEI 2 joined to its phone
      return ScanFeedback(ScanFeedbackKind.info, '$_info · ${l.imeiScanProgress('${_rows.length}', '${widget.total}')}');
    }
    if (_first != null) return ScanFeedback.ok(l.imeiScanSecondHint('${_rows.length + 1}'));
    final last = _rows.lastOrNull;
    final progress = l.imeiScanProgress('${_rows.length}', '${widget.total}');
    return ScanFeedback.ok(last?.imei2 == null ? progress : '$progress · ${last!.imei1} / ${last.imei2}');
  }

  void _done() {
    _closed = true;
    Navigator.of(context).pop(ImeiCaptureResult([..._rows]));
  }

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
        autofocus: !_touchCamera,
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
        // Enter keeps the focus here: the scanner's next number (IMEI 2)
        // must not land outside the dialog
        onEditingComplete: () {},
      ),
    );

    // scrolls: on a phone the keyboard leaves little room, and the buttons
    // must stay reachable
    return SingleChildScrollView(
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
                    onChanged: _first != null
                        ? null
                        : (v) => setState(() {
                              _dual = v;
                              _dualTouched = true;
                            }),
                  ),
                ]),
              ),
            ]),
            const SizedBox(height: DdSpace.s8),
            ClipRRect(
              borderRadius: DdRadius.borderFull,
              child: LinearProgressIndicator(
                value: widget.total == 0 ? 0 : (_rows.length / widget.total).clamp(0.0, 1.0),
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
                    ? CameraScanButton(onLabel: _submitLabel, title: l.imeiScanTitle, expect: ScanExpect.imei)
                    : CameraScanButton(onScanLabel: _onCamera, title: l.imeiScanTitle, expect: ScanExpect.imei),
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
          if (_offer != null || _canJoinLast)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                key: const ValueKey('imei-join-last'),
                onPressed: _offer != null ? _takeOffer : _joinLast,
                icon: const DdIcon(DdIcons.merge, size: DdSizesTokens.iconSm),
                label: Text(l.imeiJoinLast('${_offer != null ? _rows.length : _rows.length - 1}')),
              ),
            ),
          if (_rows.isNotEmpty && !widget.single) ...[
            const SizedBox(height: DdSpace.s8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < _rows.length; i++)
                  Builder(builder: (_) {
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
                  }),
              ],
            ),
          ],
          // «без IMEI» says nothing once every phone has its IMEI
          if (widget.allowSkip && widget.skipHint != null && _rows.length < widget.total) ...[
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
/// [scanned]: the number the cashier scanned (IMEI 2 names IMEI 2).
Future<String?> _soldText(WidgetRef ref, ImeiUnit u, AppLocalizations l, {String? scanned}) async {
  final card = await ref.read(imeiLookupProvider).card(u.id);
  final sold = card?.sold;
  if (sold == null) return null;
  return l.imeiSaleSoldAt(scanned ?? u.serialNo, formatDate(sold.at), sold.docNo ?? '—');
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
      return ImeiCheck.okPhone(own.unit.id);
    };

/// The till's check of one phone of [product]: its unit must be in stock
/// and not blocked; a number the product has no unit for is a phone from
/// before IMEIs, accepted while the product may have phones without an
/// IMEI — the sale's own rule ([imeiRoom]), counting the phones from before
/// IMEIs already in the receipt ([sameProduct]: IMEIs of its lines).
ImeiChecker imeiSaleCheck(WidgetRef ref, Product product, {Set<String> sameProduct = const {}}) => (pair) async {
      final l = L.current;
      final lookup = ref.read(imeiLookupProvider);
      // either number of a box (IMEI 1 / IMEI 2, in any order) finds its
      // phone
      var key = pair.imei1;
      var hits = await lookup.find(key);
      var own = hits.where((h) => h.unit.productId == product.id).firstOrNull;
      for (final k in pair.keys.skip(1)) {
        if (own != null) break;
        final more = await lookup.find(k);
        final o = more.where((h) => h.unit.productId == product.id).firstOrNull;
        if (o != null || hits.isEmpty) (key, hits, own) = (k, more, o);
      }
      if (own != null) {
        final u = own.unit;
        if (u.isBlocked) return ImeiCheck.error(l.errImeiBlocked(key), unitId: u.id);
        if (u.status == ImeiStatus.sold) {
          return ImeiCheck.error(await _soldText(ref, u, l, scanned: key) ?? l.errImeiSold(key), unitId: u.id);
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
    productId: product.id,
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
/// [ImeiHooks.askAtSale]); [prefill]: the IMEI read with the product's
/// barcode (a box label seen by the camera), checked at once.
Future<ImeiAtSale?> askImeiAtSale(BuildContext context, WidgetRef ref, Product product,
    {required bool mandatory, Set<String> taken = const {}, Set<String> sameProduct = const {}, String? prefill}) async {
  final l = context.l10n;
  final r = await showImeiCapture(
    context,
    productName: product.name,
    productId: product.id,
    prefill: prefill,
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
  final pair = r.imeis.first;
  for (final k in pair.keys) {
    final own = (await ref.read(imeiLookupProvider).find(k)).where((h) => h.unit.productId == product.id);
    if (own.isNotEmpty) return (imei: own.first.unit.serialKey, skipped: false);
  }
  return (imei: pair.imei1, skipped: false);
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
  final u = sellable?.unit ?? hits.first.unit;
  final String message;
  if (sellable != null) {
    // in stock, not blocked — but its product card was deleted
    message = l.imeiProductDeleted(digits, sellable.productName);
  } else if (u.isBlocked) {
    message = l.errImeiBlocked(digits);
  } else if (u.status == ImeiStatus.sold) {
    message = await _soldText(ref, u, l, scanned: digits) ?? l.errImeiSold(digits);
  } else {
    message = '${l.errImeiNotInStock(digits)}. ${l.imeiStatusLine(imeiStatusLabel(u.status, l))}';
  }
  if (!context.mounted) return (product: null, imei: null, handled: true);
  final open = await confirm(context, title: l.imeiSaleWarnTitle, message: '${hits.first.productName}\n$message', ok: l.imeiDetails, cancel: l.commonClose);
  if (open && context.mounted) await openImeiCard(context, u.id);
  return (product: null, imei: null, handled: true);
}

/// «Это IMEI 1 и IMEI 2 одного телефона?» for two numbers [a], [b] of one
/// model read together that do not follow each other (see
/// [ScanLabel.imeisSure]). True: one phone.
Future<bool> askSamePhone(BuildContext context, String a, String b) {
  final l = context.l10n;
  return confirm(context,
      title: l.imeiPairAskTitle, message: l.imeiPairAskMessage(a, b), ok: l.imeiPairAskOk, cancel: l.imeiPairAskNo);
}
