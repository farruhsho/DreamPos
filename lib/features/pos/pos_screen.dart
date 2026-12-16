// POS / Касса — the main selling screen.
//
// Wide (>=1000px): product area on the left, cart panel (420px) on the right.
// Narrow: product area + bottom bar with the total; the cart opens as a page.
// A keyboard-wedge scanner is caught wherever the focus is (PICKER_SPEC
// §7.5, [HidScanListener]): no click into the search field first. The field
// still keeps focus on desktop for typing names and codes by hand; the
// indicator at its right says the scanner is ready (or that the window is
// not active, so scans go elsewhere).
// Phone (Android, iOS, a phone browser with a camera): the camera is the
// main input — a button in the search field, a large «Сканировать» in the
// cart bar and on the receipt page. It stays open; plain products go into the
// receipt at once, codes that need a question are asked after it closes
// ([PosActions.cameraScan]). The search field never takes the focus by
// itself there (no keyboard popping up).
import 'dart:async';

import 'package:flutter/foundation.dart' hide Category;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database.dart';
import '../../core/hardware/camera/camera_scan.dart';
import '../../core/hardware/hid_scan_listener.dart';
import '../../core/hardware/scan_config.dart';
import '../../core/hardware/scan_tone.dart';
import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../core/design/design.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../../modules/m08_pos/application/cart_controller.dart';
import '../../modules/m08_pos/application/parked_carts.dart';
import 'pos_actions.dart';
import 'pos_providers.dart';
import 'widgets/cart_panel.dart';
import 'widgets/category_nav.dart';
import 'widgets/picker_toolbar.dart';
import 'widgets/pos_dialogs.dart' show askQty;
import 'widgets/pos_ui.dart';
import 'widgets/product_area.dart';
import 'widgets/sale_success_dialog.dart';

const _kSideCartMinWidth = 900.0;

/// How long «✓ Скан … → +1» stays under the scanner indicator (§7.5 п. 7).
const _kLastScanShown = Duration(seconds: 2);

/// Inactive longer than this with sales open: on return the cashier is told
/// that scans did not reach the till meanwhile (§7.5 п. 8).
const _kInactiveNotice = Duration(seconds: 3);

/// «5*» typed into the search field before a scan: the scan's quantity
/// (the `N*код` syntax of [parseScanInput]).
// Cyrillic х/Х: the multiplier typed on a Russian layout (not UI text).
final _pendingMultiplier = RegExp(r'^\d+(?:[.,]\d+)?\s*[*xXхХ×]$'); // l10n-ignore

class PosScreen extends ConsumerStatefulWidget {
  const PosScreen({super.key, this.openParked = false});

  /// Opens the parked receipts list on arrival (the close-shift check,
  /// POS-42 «Проверки»).
  final bool openParked;

  @override
  ConsumerState<PosScreen> createState() => _PosScreenState();
}

class _PosScreenState extends ConsumerState<PosScreen> {
  final _search = TextEditingController();
  final _searchFocus = FocusNode(debugLabel: 'pos-search');
  Timer? _debounce;
  Timer? _errorTimer;
  String _query = '';
  String? _categoryId;
  String? _scanError;

  /// The scan queue is running (Enter / scanner).
  bool _busy = false;

  /// Codes waiting for their turn; `fromField`: Enter in the search field
  /// (the field is focused again afterwards), not the scanner hook; `scan`:
  /// read by the scanner (shown under the indicator), not typed; `camera`:
  /// read by the phone camera and left for after it closed (a weight, an
  /// IMEI, a choice): a code that matches several products stays in the
  /// search field, unfocused, so the picker shows what it found.
  final _scanQueue = <_ScanItem>[];

  /// The phone camera is open (one at a time).
  bool _cameraOpen = false;

  /// Window-level scanner hook: scans with the focus anywhere (§7.5).
  late final _scanner = HidScanListener(active: _scannerActive, onScan: _onScan);

  /// The text Enter put back into the search after «not found».
  String? _putBack;

  /// The app window has the keyboard (desktop and browser; §7.5 п. 8).
  bool _windowActive = true;
  late final AppLifecycleListener _life;
  Timer? _inactiveTimer;
  bool _inactiveLong = false;

  /// The last accepted scan under the indicator, for [_kLastScanShown].
  ({String code, String qty})? _lastScan;
  Timer? _lastScanTimer;

  /// «В наличии» quick filter of the picker.
  bool _inStock = false;

  /// Products whose add from the picker is running (one at a time each).
  final _adding = <String>{};

  static bool get _isDesktop => switch (defaultTargetPlatform) {
    TargetPlatform.windows || TargetPlatform.linux || TargetPlatform.macOS => true,
    _ => false,
  };

  @override
  void initState() {
    super.initState();
    PosActions.scannerRefocus = _refocus;
    _scanner
      ..configure(ref.read(scanConfigProvider))
      ..attach();
    _life = AppLifecycleListener(onStateChange: _onLifecycle);
    final now = WidgetsBinding.instance.lifecycleState;
    _windowActive = !_windowMatters || now == null || now == AppLifecycleState.resumed;
    if (widget.openParked) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _actions(context).showParked();
      });
    }
  }

  @override
  void dispose() {
    if (PosActions.scannerRefocus == _refocus) PosActions.scannerRefocus = null;
    _scanner.detach();
    _life.dispose();
    _inactiveTimer?.cancel();
    _lastScanTimer?.cancel();
    _debounce?.cancel();
    _errorTimer?.cancel();
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  PosActions _actions(BuildContext context) => PosActions(context, ref, refocus: _refocus);

  /// Returns focus to the scanner field (desktop only: on touch devices it
  /// would pop up the on-screen keyboard after every tap).
  void _refocus() {
    if (!mounted || !_isDesktop) return;
    // only when no dialog/route is on top of us
    if (ModalRoute.of(context)?.isCurrent == false) return;
    _searchFocus.requestFocus();
  }

  void _onSearchChanged(String v) {
    if (_scanError != null) setState(() => _scanError = null);
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 220), () {
      if (mounted && _query != v.trim()) setState(() => _query = v.trim());
    });
  }

  void _clearSearch() {
    _debounce?.cancel();
    _search.clear();
    setState(() {
      _query = '';
      _scanError = null;
    });
    // not on a phone: the keyboard would pop up
    if (_isDesktop) _searchFocus.requestFocus();
  }

  /// Enter in the scanner field. The field is cleared at once and codes are
  /// queued, so a fast scanner never glues two barcodes together while the
  /// previous lookup is still running.
  Future<void> _onSubmitted(String v, {bool scan = false}) async {
    final text = v.trim();
    if (text.isEmpty) {
      _searchFocus.requestFocus();
      return;
    }
    _debounce?.cancel();
    _search.clear();
    await _runQueue((text: text, fromField: true, scan: scan, camera: false, imei: null));
  }

  // ------------------------------------------------------------ scanner

  /// Whether the scanner hook catches keys now. Not while the sale-success
  /// window collects the next scan itself (CSI POS-30) and not in a field
  /// that expects a code (it gets the scan as typed input, §7.5 п. 3).
  bool _scannerActive() {
    if (!mounted || SaleSuccessDialog.isOpen) return false;
    return HidScanZone.atFocus()?.input != true;
  }

  /// A scan caught by the hook, with the focus anywhere. On the till (or a
  /// [PosTillPart] above it: the phone receipt page, the category sheet) it
  /// joins the scan queue; a «5*» typed into the search field before it is
  /// its quantity. Above the till another window is open (payment, a
  /// quantity, a PIN…): the scan is refused and the receipt does not change
  /// (§7.5 п. 4).
  void _onScan(String code) {
    if (!mounted) return;
    final onTill = _onTop(ModalRoute.of(context)) || PosTillPart.routes.any(_onTop);
    if (!onTill || PosActions.paying) {
      _refuseScan();
      return;
    }
    final typed = _search.text.trim();
    final multiplier = _pendingMultiplier.hasMatch(typed);
    // the search keeps what the cashier is looking for; only a quantity or a
    // code put back after «not found» (replaced by the next scan, as before)
    // is taken out
    if (multiplier || (_putBack != null && _search.text == _putBack)) {
      _debounce?.cancel();
      _search.clear();
      setState(() => _query = '');
    }
    _putBack = null;
    _runQueue((text: multiplier ? '$typed$code' : code, fromField: false, scan: true, camera: false, imei: null));
  }

  /// Whether [route] is the top route of its navigator and of every
  /// navigator above it (the till's dialogs open in the root navigator,
  /// above the till's own one).
  static bool _onTop(Route<dynamic>? route) {
    var r = route;
    while (r != null) {
      if (!r.isCurrent) return false;
      final navContext = r.navigator?.context;
      r = navContext == null ? null : ModalRoute.of(navContext);
    }
    return true;
  }

  void _refuseScan() {
    final l = context.l10n;
    // the focus may be on the payment window itself, not inside its content
    final title = HidScanZone.atFocus()?.title ?? (PosActions.paying ? l.commonPayment : null);
    playScanRefusal();
    HapticFeedback.heavyImpact();
    ddShowToast(
      context,
      message: title == null ? l.posScanRefused : l.posScanRefusedIn(title),
      tone: DdTone.warning,
      duration: const Duration(seconds: 3),
    );
  }

  /// A keyboard-wedge scanner types into the active window of the system:
  /// another window in front (or the till minimised, or another browser
  /// tab) gets the codes instead (§7.5 п. 8). Matters where the window can
  /// lose the keyboard: desktop and the browser.
  static bool get _windowMatters => kIsWeb || _isDesktop;

  void _onLifecycle(AppLifecycleState state) {
    if (!_windowMatters || !mounted) return;
    final active = state == AppLifecycleState.resumed;
    if (active == _windowActive) return;
    setState(() => _windowActive = active);
    _inactiveTimer?.cancel();
    if (!active) {
      _inactiveLong = false;
      _inactiveTimer = Timer(_kInactiveNotice, () => _inactiveLong = true);
      return;
    }
    // scans meanwhile went to another window: nobody knows whether any came
    if (_inactiveLong && ref.read(posCanSellProvider)) {
      ddShowToast(
        context,
        message: context.l10n.posScanMissedInactive,
        tone: DdTone.warning,
        duration: const Duration(seconds: 6),
      );
    }
    _inactiveLong = false;
  }

  /// «✓ Скан … → +N» under the indicator for [_kLastScanShown].
  void _showLastScan(String text, double qty) {
    _lastScanTimer?.cancel();
    setState(() => _lastScan = (code: parseScanInput(text)?.code ?? text, qty: Qty.format(qty)));
    _lastScanTimer = Timer(_kLastScanShown, () {
      if (mounted) setState(() => _lastScan = null);
    });
  }

  /// Looks the codes up one at a time. A scan from the hook leaves the focus
  /// where it is (no on-screen keyboard) and the search field as it is.
  Future<void> _runQueue(_ScanItem item) async {
    _scanQueue.add(item);
    if (_busy) return;
    setState(() {
      _busy = true;
      _scanError = null;
    });
    // F12 meanwhile waits for these codes (they belong to this receipt)
    PosActions.scanQueueStarted();
    try {
      await _drainQueue();
    } finally {
      PosActions.scanQueueEnded();
    }
  }

  Future<void> _drainQueue() async {
    var refocus = false;
    while (_scanQueue.isNotEmpty) {
      final (:text, :fromField, :scan, :camera, :imei) = _scanQueue.removeAt(0);
      refocus |= fromField;
      ScanOutcome outcome;
      final actions = fromField ? _actions(context) : PosActions(context, ref);
      try {
        outcome = await actions.submitSearch(text, imei: imei);
      } catch (e) {
        if (mounted) showError(context, e);
        outcome = ScanOutcome.failed;
      }
      if (!mounted) return;
      if (outcome == ScanOutcome.added) {
        if (scan) _showLastScan(text, actions.lastAdded ?? 1);
        continue;
      }
      // Put the text back (selected) unless the cashier already typed or
      // scanned something new: the next scan simply replaces it. A camera
      // code only when the list has to show what it found (several
      // products; the camera runs those last): the till comes forward.
      final choose = camera && outcome == ScanOutcome.several;
      if ((fromField || choose) && _search.text.isEmpty && _scanQueue.isEmpty) {
        _search.text = _putBack = text;
        _search.selection = TextSelection(baseOffset: 0, extentOffset: text.length);
        _query = text;
        if (choose) _showTill();
      }
      if (outcome == ScanOutcome.notFound) {
        _scanError = actions.notFoundIsSerial ? context.l10n.posNotFoundSerial(text) : context.l10n.posNotFound(text);
        _errorTimer?.cancel();
        _errorTimer = Timer(const Duration(seconds: 3), () {
          if (mounted) setState(() => _scanError = null);
        });
      }
    }
    setState(() {
      _busy = false;
      if (_search.text.isEmpty) _query = '';
    });
    if (refocus) _searchFocus.requestFocus();
  }

  /// Closes the till's own pages above it (the phone receipt page, the
  /// category sheet), so its list is in front; never anything else.
  void _showTill() {
    final till = ModalRoute.of(context);
    if (till == null || till.isCurrent) return;
    Navigator.of(context).popUntil((r) => r == till || !PosTillPart.routes.contains(r));
  }

  /// Text typed/scanned while the sale-success dialog was open.
  void _onForwardedScan(ScanForward? f) {
    if (f == null) return;
    Future.microtask(() => ref.read(posScanForwardProvider.notifier).consumed());
    if (!mounted) return;
    if (f.submit) {
      // A scan: on a touch device it must not focus the field (no on-screen
      // keyboard); on desktop the field takes the focus back as before.
      if (_isDesktop) {
        _onSubmitted(f.text, scan: true);
      } else if (f.text.trim().isNotEmpty) {
        _runQueue((text: f.text.trim(), fromField: false, scan: true, camera: false, imei: null));
      }
    } else {
      _search.text = f.text;
      _search.selection = TextSelection.collapsed(offset: f.text.length);
      _onSearchChanged(f.text);
      _searchFocus.requestFocus();
    }
  }

  // ------------------------------------------------------------ camera

  /// The phone camera, continuous: each plain product goes into the receipt
  /// while it stays open; codes that need a question are asked after it
  /// closes, one by one through the scan queue (never a dialog on top of the
  /// camera); a choice between products last, as it stays in the search
  /// field. Not while paying; not without an open shift when one is
  /// required (the toast says why and offers to open it).
  Future<void> _openCamera() async {
    if (_cameraOpen || !mounted) return;
    final l = context.l10n;
    if (PosActions.paying) {
      _refuseScan();
      return;
    }
    if (!ref.read(posCanSellProvider)) {
      final canOpen = ref.read(sessionProvider)?.can(Perm.openCloseShift) ?? false;
      playScanRefusal();
      ddShowToast(
        context,
        message: canOpen ? l.posShiftNotOpenSell : l.posShiftNotOpenAskManager,
        tone: DdTone.warning,
        duration: const Duration(seconds: 4),
        actionLabel: canOpen ? l.posOpenShift : null,
        onAction: canOpen ? () => _actions(context).openShift() : null,
      );
      return;
    }
    final session = PosCameraSession();
    _cameraOpen = true;
    try {
      // several codes in view (a phone box): the product's barcode, or the
      // IMEI of a phone in stock — that very phone is sold
      await ref.read(cameraScannerProvider).scanLabels(
        context,
        title: l.posCameraTitle,
        expect: ScanExpect.product,
        onLabel: (label) async {
          if (!mounted) return ScanFeedback.error(l.posScanRefused);
          final a = PosActions(context, ref);
          final r = await a.cameraScanLabel(label);
          return session.take(a, r, l);
        },
      );
    } finally {
      _cameraOpen = false;
    }
    if (!mounted) return;
    for (final x in session.queued) {
      _runQueue((text: x.code, fromField: false, scan: true, camera: true, imei: x.imei));
    }
  }

  /// Android back on the till with lines in the receipt: the receipt is
  /// parked (nothing lost; F9 / «Отложенные» brings it back) once the
  /// cashier confirms leaving — never closed with the app silently.
  Future<void> _onBackWithCart() async {
    if (!await confirmLeaveTill(context, ref)) return;
    if (!mounted) return;
    final cart = ref.read(cartProvider);
    if (cart.isNotEmpty) {
      try {
        await ref
            .read(parkedCartsProvider.notifier)
            .park(cart, note: context.l10n.posAutoParked, cashierName: ref.read(sessionProvider)?.user.name);
        ref.read(cartProvider.notifier).clear();
      } catch (e) {
        if (mounted) showError(context, e);
        return;
      }
    }
    await SystemNavigator.pop();
  }

  /// A tap on a picker item adds it; [askQuantity] (right click, long press)
  /// asks the quantity first. A short «Добавлено» toast confirms it (scans
  /// do not show one); on a phone it opens the receipt.
  Future<void> _onTapProduct(Product p, {bool askQuantity = false}) async {
    if (_adding.contains(p.id)) return;
    setState(() => _adding.add(p.id));
    try {
      double? qty;
      if (askQuantity) {
        qty = await askQty(context, title: p.name, unit: p.unit);
        if (qty == null || !mounted) {
          _refocus();
          return;
        }
      }
      final ok = await _actions(context).addProduct(p, qty: qty);
      if (ok && mounted) {
        final phone = MediaQuery.sizeOf(context).width < _kSideCartMinWidth;
        ddShowToast(
          context,
          message: context.l10n.posAdded(p.name),
          tone: DdTone.success,
          duration: const Duration(milliseconds: 1800),
          position: DdToastPosition.topCenter,
          actionLabel: phone ? context.l10n.posOpenCart : null,
          onAction: phone ? _openCartPage : null,
        );
      }
    } finally {
      if (mounted) setState(() => _adding.remove(p.id));
    }
  }

  void _onCategory(String? id) {
    setState(() => _categoryId = id);
    _refocus();
  }

  /// Ctrl+T: grid ↔ table (a table too narrow for its columns shows as the list).
  void _toggleView() {
    final n = ref.read(posPickerViewProvider.notifier);
    n.set(ref.read(posPickerViewProvider) == PosPickerView.table ? PosPickerView.grid : PosPickerView.table);
  }

  // ------------------------------------------------------------ keyboard

  bool _editingOtherText() {
    final f = FocusManager.instance.primaryFocus;
    if (f == null || f == _searchFocus) return false;
    final ctx = f.context;
    if (ctx == null) return false;
    return ctx.widget is EditableText || ctx.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    final hw = HardwareKeyboard.instance;
    final a = _actions(context);
    final cart = ref.read(cartProvider);
    final ctl = ref.read(cartProvider.notifier);
    final searchFocused = _searchFocus.hasFocus;
    final searchEmpty = _search.text.isEmpty;

    if (e is KeyDownEvent) {
      if (k == LogicalKeyboardKey.f2) {
        _searchFocus.requestFocus();
        _search.selection = TextSelection(baseOffset: 0, extentOffset: _search.text.length);
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.f4) {
        a.attachCustomer();
        return KeyEventResult.handled;
      }
      // Shift+F12: pre-check (before F12 below, which pays)
      if (k == LogicalKeyboardKey.f12 && hw.isShiftPressed) {
        a.preCheck();
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.f8) {
        a.park();
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.f9) {
        a.showParked();
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.f12 ||
          ((k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter) && hw.isControlPressed)) {
        if (ref.read(posCanSellProvider)) {
          a.pay();
        } else {
          showError(context, context.l10n.posShiftNotOpenSell);
        }
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.escape && searchFocused && !searchEmpty) {
        _clearSearch();
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.keyT && hw.isControlPressed && !_editingOtherText()) {
        _toggleView();
        return KeyEventResult.handled;
      }
    }

    if (_editingOtherText()) return KeyEventResult.ignored;
    final sel = cart.selected;
    if (sel == null) return KeyEventResult.ignored;
    // while something is typed into the search box, keys belong to it
    if (searchFocused && !searchEmpty) return KeyEventResult.ignored;

    if (k == LogicalKeyboardKey.delete && e is KeyDownEvent) {
      a.removeLine(sel);
      return KeyEventResult.handled;
    }
    final ch = e.character;
    if (k == LogicalKeyboardKey.numpadAdd || ch == '+') {
      ctl.changeQty(sel.key, 1);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.numpadSubtract || ch == '-') {
      ctl.changeQty(sel.key, -1);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowUp) {
      ctl.selectNext(-1);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowDown) {
      ctl.selectNext(1);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  // ------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    final canSell = ref.watch(posCanSellProvider);
    final session = ref.watch(sessionProvider);
    final camera = ref.watch(cameraScanSupportProvider);
    // keep settings (currency!) loaded
    ref.watch(settingsProvider);
    ref.listen(posScanForwardProvider, (_, next) => _onForwardedScan(next));
    ref.listen(scanConfigProvider, (_, c) => _scanner.configure(c));

    final androidBack = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    final cartEmpty = ref.watch(cartProvider.select((c) => c.isEmpty));
    return PopScope(
      canPop: !androidBack || cartEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && androidBack) _onBackWithCart();
      },
      child: Focus(
      onKeyEvent: _onKey,
      child: LayoutBuilder(
        builder: (context, c) {
          // Side-by-side from ~900px of content: a 1024px landscape tablet
          // (the till is full screen, no rail) gets the cart next to the grid.
          final wide = c.maxWidth >= _kSideCartMinWidth;
          final productArea = _ProductArea(
            search: PosSearchBar(
              controller: _search,
              focusNode: _searchFocus,
              onChanged: _onSearchChanged,
              onSubmitted: _onSubmitted,
              onClear: _clearSearch,
              error: _scanError,
              busy: _busy,
              scanner: PosScanIndicator(windowActive: _windowActive, last: _lastScan),
              onCamera: camera ? _openCamera : null,
            ),
            filter: posFilter(
              query: _query,
              categoryId: _categoryId,
              inStock: _inStock,
              sort: ref.watch(posPickerSortProvider),
            ),
            onCategory: _onCategory,
            onInStock: (v) => setState(() => _inStock = v),
            onResetFilters: () {
              setState(() {
                _categoryId = null;
                _inStock = false;
              });
              _refocus();
            },
            onTapProduct: _onTapProduct,
            onQtyProduct: (p) => _onTapProduct(p, askQuantity: true),
            onClearSearch: _clearSearch,
            refocus: _refocus,
            adding: Set.unmodifiable(_adding),
            showHints: wide && _isDesktop,
          );
          final dc = context.dd.colors;
          return Scaffold(
            backgroundColor: dc.canvas,
            body: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!canSell)
                  _ShiftBanner(
                    canOpen: session?.can(Perm.openCloseShift) ?? false,
                    onOpen: () => _actions(context).openShift(),
                  ),
                Expanded(
                  child: wide
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(child: productArea),
                            // cart aside: surface with a border-default rule
                            // (`dd-pos__cart`); 420 wide, also on a 1024
                            // tablet (shell-pos-tablet: three tile columns)
                            Container(
                              width: DdSizesTokens.cartWidth,
                              decoration: BoxDecoration(border: Border(left: BorderSide(color: dc.borderDefault))),
                              child: CartPanel(refocus: _refocus),
                            ),
                          ],
                        )
                      : productArea,
                ),
              ],
            ),
            bottomNavigationBar: wide
                ? null
                : _CartBottomBar(onOpen: _openCartPage, onCamera: camera ? _openCamera : null),
          );
        },
      ),
      ),
    );
  }

  Future<void> _openCartPage() async {
    final camera = ref.read(cameraScanSupportProvider);
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => _CartPage(onCamera: camera ? _openCamera : null)));
    _refocus();
  }
}

// ------------------------------------------------------------------ parts

/// Catalog column (`sh-catalog`) after the OptomStroy picker: the scanner
/// field (fixed), then — in one scroll view — the title, the subcategory
/// ribbon (or the chip strips of narrow windows), the pinned toolbar and the
/// products; on wide windows the category column on the left; on desktop
/// the key hints strip (`sh-hints`).
class _ProductArea extends ConsumerWidget {
  const _ProductArea({
    required this.search,
    required this.filter,
    required this.onCategory,
    required this.onInStock,
    required this.onResetFilters,
    required this.onTapProduct,
    required this.onQtyProduct,
    required this.onClearSearch,
    required this.refocus,
    required this.adding,
    required this.showHints,
  });

  final Widget search;
  final ProductFilter filter;
  final ValueChanged<String?> onCategory;
  final ValueChanged<bool> onInStock;
  final VoidCallback onResetFilters;
  final ValueChanged<Product> onTapProduct;
  final ValueChanged<Product> onQtyProduct;
  final VoidCallback onClearSearch;
  final VoidCallback refocus;
  final Set<String> adding;
  final bool showHints;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dd = context.dd;
    final l = context.l10n;
    return LayoutBuilder(builder: (context, box) {
      final layout = PickerLayout.of(box.maxWidth, box.maxHeight);
      final column = layout.mode == PickerMode.column;
      final tree = ref.watch(posCategoryTreeProvider).value;
      final root = posSelectedRoot(tree, filter.categoryId);
      final rootCat = root == null || root == kFavorites ? null : tree?.byId[root];
      final children = rootCat == null ? const <Category>[] : tree!.childrenOf(rootCat.id);
      const pad = EdgeInsets.symmetric(horizontal: DdSpace.s16);
      final toolbar = SliverPersistentHeader(
        pinned: true,
        delegate: PickerToolbarDelegate(
          child: Padding(
            padding: pad,
            child: PickerToolbar(
              filter: filter,
              inStock: filter.inStock,
              onInStock: onInStock,
              onCategory: onCategory,
              refocus: refocus,
              showTitle: layout.short || !column,
              forceList: layout.forceList,
              quickFavorites: column,
            ),
          ),
        ),
      );
      final headers = <Widget>[
        if (column) ...[
          if (!layout.short)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(DdSpace.s16, DdSpace.s4, DdSpace.s16, DdSpace.s8),
              sliver: SliverToBoxAdapter(child: PickerHeader(filter: filter)),
            ),
          if (rootCat != null && children.isNotEmpty)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(DdSpace.s16, DdSpace.s4, DdSpace.s16, DdSpace.s8),
              sliver: SliverToBoxAdapter(
                child: PosSubcategoryRibbon(
                  key: ValueKey('pos-ribbon-${rootCat.id}'),
                  root: rootCat,
                  children: children,
                  selected: filter.categoryId,
                  onSelected: onCategory,
                  compact: layout.short,
                ),
              ),
            ),
        ] else ...[
          SliverPadding(
            padding: pad,
            sliver: SliverToBoxAdapter(child: CategoryChips(selected: filter.categoryId, onSelected: onCategory)),
          ),
          SliverPadding(
            padding: pad,
            sliver: SliverToBoxAdapter(child: SubcategoryChips(selected: filter.categoryId, onSelected: onCategory)),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: DdSpace.s4)),
        ],
        toolbar,
      ];
      final grid = ProductGrid(
        filter: filter,
        onTap: onTapProduct,
        onQty: onQtyProduct,
        onClearSearch: onClearSearch,
        onResetFilters: onResetFilters,
        headerSlivers: headers,
        layout: layout,
        areaWidth: box.maxWidth,
        adding: adding,
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
              DdSpace.s16,
              layout.phone ? DdSpace.s12 : DdSpace.s16,
              DdSpace.s16,
              DdSpace.s8,
            ),
            child: search,
          ),
          Expanded(
            child: column
                ? Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    PosCategoryColumn(selected: filter.categoryId, onSelected: onCategory, refocus: refocus),
                    Expanded(child: grid),
                  ])
                : grid,
          ),
          if (showHints)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s8),
              decoration: BoxDecoration(
                color: dd.colors.surface2,
                border: Border(top: BorderSide(color: dd.colors.borderDefault)),
              ),
              child: Wrap(
                spacing: DdSpace.s20,
                runSpacing: DdSpace.s6,
                children: [
                  PosKeyHint(keys: const ['F2'], label: l.posHintSearch),
                  PosKeyHint(keys: const ['F4'], label: l.posHintCustomer),
                  PosKeyHint(keys: const ['F8'], label: l.posHintPark),
                  PosKeyHint(keys: const ['F9'], label: l.posHintParked),
                  PosKeyHint(keys: const ['F12', 'Ctrl+Enter'], label: l.posHintPay),
                  PosKeyHint(keys: const ['Shift+F12'], label: l.posHintPreCheck),
                  PosKeyHint(keys: const ['Del'], label: l.posHintDelete),
                  PosKeyHint(keys: const ['+', '−'], label: l.posHintQty),
                  PosKeyHint(keys: const ['↑↓'], label: l.posHintSelect),
                  PosKeyHint(keys: const ['Esc'], label: l.posHintClear),
                  PosKeyHint(keys: [l.posHintMultiplyKey], label: l.posHintMultiply),
                  PosKeyHint(keys: const ['Ctrl+T'], label: l.posKeyView),
                  PosKeyHint(keys: const ['Ctrl+K'], label: l.posHintMenu),
                ],
              ),
            ),
        ],
      );
    });
  }
}

/// «Смена не открыта» strip (`dd-banner--warning --strip`) with the open
/// shift button for those who may open it.
class _ShiftBanner extends StatelessWidget {
  const _ShiftBanner({required this.canOpen, required this.onOpen});
  final bool canOpen;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: context.isCompact ? DdSpace.s16 : DdSpace.s24,
        vertical: DdSpace.s8,
      ),
      decoration: BoxDecoration(
        color: c.warningSubtle,
        border: Border(bottom: BorderSide(color: c.warningBorder)),
      ),
      child: Row(
        children: [
          DdIcon(DdIcons.lock, size: DdSizesTokens.iconMd, color: c.warningText),
          const SizedBox(width: DdSpace.s12),
          Expanded(
            child: Text(
              canOpen ? context.l10n.posShiftNotOpenBanner : context.l10n.posShiftNotOpenAskManager,
              style: dd.type.posBodyStrong.copyWith(color: c.textPrimary),
            ),
          ),
          if (canOpen) ...[
            const SizedBox(width: DdSpace.s12),
            DdButton(
              key: const Key('pos-open-shift'),
              label: context.l10n.posOpenShift,
              size: DdButtonSize.pos,
              onPressed: onOpen,
            ),
          ],
        ],
      ),
    );
  }
}

/// Phone cart bar (`pm-cartbar`): receipt icon with count, positions and
/// sum, and the «Чек» button that opens the receipt page; with a camera a
/// full-width «Сканировать» under them (the phone's main input, at the
/// thumb).
class _CartBottomBar extends ConsumerWidget {
  const _CartBottomBar({required this.onOpen, this.onCamera});
  final VoidCallback onOpen;

  /// Opens the camera; null: no camera scanner here.
  final VoidCallback? onCamera;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dd = context.dd;
    final c = dd.colors;
    final cart = ref.watch(cartProvider);
    final quote = ref.watch(cartQuoteProvider).value;
    final total = quote?.total ?? cart.grossTotal;
    final camera = onCamera;
    return Material(
      color: c.surface,
      shape: Border(top: BorderSide(color: c.borderDefault)),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(DdSpace.s8, DdSpace.s8, DdSpace.s12, DdSpace.s8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: onOpen,
                      borderRadius: DdRadius.borderLg,
                      child: SizedBox(
                        height: DdSizesTokens.touchPos,
                        child: Row(
                          children: [
                            const SizedBox(width: DdSpace.s8),
                            Stack(
                              clipBehavior: Clip.none,
                              children: [
                                Container(
                                  width: DdSizesTokens.avatarLg,
                                  height: DdSizesTokens.avatarLg,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(color: c.surface2, borderRadius: DdRadius.borderMd),
                                  child: DdIcon(DdIcons.receiptText, size: DdSizesTokens.iconMd, color: c.textSecondary),
                                ),
                                if (cart.isNotEmpty)
                                  PositionedDirectional(
                                    top: -DdSpace.s6,
                                    end: -DdSpace.s6,
                                    child: PosCountBadge(cart.lines.length),
                                  ),
                              ],
                            ),
                            const SizedBox(width: DdSpace.s12),
                            Expanded(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    cart.isEmpty
                                        ? context.l10n.posCartEmpty
                                        : context.l10n.posTotalPositions('${cart.lines.length}'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: dd.type.caption.copyWith(color: c.textTertiary),
                                  ),
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: AlignmentDirectional.centerStart,
                                    child: Text(
                                      Money.format(total),
                                      key: const Key('bottom-total'),
                                      style: dd.type.posPrice.copyWith(color: c.textPrimary),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            DdIcon(DdIcons.chevronUp, size: DdSizesTokens.iconMd, color: c.textTertiary),
                            const SizedBox(width: DdSpace.s8),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: DdSpace.s8),
                  DdButton(
                    key: const Key('pos-open-cart'),
                    label: context.l10n.commonReceipt,
                    // the camera is the filled one when there is one
                    variant: camera == null ? DdButtonVariant.primary : DdButtonVariant.secondary,
                    size: DdButtonSize.pos,
                    onPressed: onOpen,
                  ),
                ],
              ),
              if (camera != null) ...[
                const SizedBox(height: DdSpace.s8),
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: DdSpace.s4),
                  child: DdButton(
                    key: const Key('pos-camera-bar'),
                    label: context.l10n.posCameraScan,
                    ddIcon: DdIcons.camera,
                    size: DdButtonSize.pos,
                    block: true,
                    onPressed: camera,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Phone receipt page (POS-10-phone-cart): back, «Чек» + positions,
/// «Сканировать» (with a camera), parked receipts and the receipt menu.
/// The camera button keeps its label only where it fits next to the whole
/// «Чек» (a narrow phone or a large Android font: the camera icon alone).
class _CartPage extends ConsumerWidget {
  const _CartPage({this.onCamera});

  /// Opens the till's camera; null: no camera scanner here.
  final VoidCallback? onCamera;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dd = context.dd;
    final c = dd.colors;
    final cart = ref.watch(cartProvider);
    final canSell = ref.watch(posCanSellProvider);
    final l = context.l10n;
    final parked = ref.watch(parkedCartsProvider).value?.length ?? 0;
    final a = PosActions(
      context,
      ref,
      onSold: () {
        if (context.mounted) Navigator.of(context).maybePop();
      },
    );
    final titleStyle = dd.type.heading3.copyWith(color: c.textPrimary);
    // the AppBar's own header semantics, around the texts only
    final heading = Semantics(
      header: true,
      namesRoute: switch (Theme.of(context).platform) {
        TargetPlatform.iOS || TargetPlatform.macOS => null,
        _ => true,
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // one line each: «Сканировать» leaves little room on a 360 phone
          Text(l.commonReceipt, maxLines: 1, overflow: TextOverflow.ellipsis, style: titleStyle),
          Text(
            cart.isEmpty ? l.posCartEmpty : l.posPositions('${cart.lines.length}'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: dd.type.caption.copyWith(color: c.textTertiary),
          ),
        ],
      ),
    );
    return Scaffold(
      backgroundColor: c.surface,
      appBar: AppBar(
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        shape: Border(bottom: BorderSide(color: c.borderDefault)),
        titleSpacing: 0,
        // the header is «Чек» and its positions, not the camera beside them
        excludeHeaderSemantics: true,
        // the camera (the phone's main input) at the end of the title: its
        // room is what the back button and the actions leave
        title: switch (onCamera) {
          null => heading,
          final camera => LayoutBuilder(
            builder: (context, box) => Row(
              children: [
                Expanded(child: heading),
                const SizedBox(width: DdSpace.s8),
                _CartCameraButton(
                  onPressed: camera,
                  labelled: _CartCameraButton.labelFits(
                    context,
                    box.maxWidth - DdSpace.s12,
                    l.commonReceipt,
                    titleStyle,
                  ),
                ),
                const SizedBox(width: DdSpace.s4),
              ],
            ),
          ),
        },
        // Two clear targets instead of four look-alike icons: parked carts
        // (with a count) and a labelled menu for the rarer actions.
        actions: [
          PosIconButton(
            icon: DdIcons.clock,
            tooltip: l.posParkedReceipts,
            onPressed: a.showParked,
            badge: parked,
            size: DdSizesTokens.controlLg,
          ),
          PosCartMenu(key: const Key('pos-cart-menu'), actions: a, includeParked: false),
          const SizedBox(width: DdSpace.s4),
        ],
      ),
      // the receipt is still the till: a scan adds to it here
      body: PosTillPart(
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // «Оплатить» is grey without a shift: the reason and «Открыть
              // смену» here too (the till's own banner is under this page)
              if (!canSell)
                _ShiftBanner(
                  canOpen: ref.watch(sessionProvider)?.can(Perm.openCloseShift) ?? false,
                  onOpen: a.openShift,
                ),
              Expanded(
                child: CartPanel(
                  showHeader: false,
                  onSold: () {
                    if (context.mounted) Navigator.of(context).maybePop();
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// «Сканировать» of the receipt page: filled, with its label, or the camera
/// icon alone (the label as its tooltip) where the label does not fit.
class _CartCameraButton extends StatelessWidget {
  const _CartCameraButton({required this.onPressed, required this.labelled});
  final VoidCallback onPressed;
  final bool labelled;

  static const _size = DdButtonSize.lg;

  /// Whether the labelled button and the whole [title] fit in [width] at
  /// the text scale of [context].
  static bool labelFits(BuildContext context, double width, String title, TextStyle titleStyle) {
    final m = DdButtonMetrics.of(_size.height);
    final tp = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    );
    double measure(String text, TextStyle style) {
      tp
        ..text = TextSpan(text: text, style: style)
        ..layout();
      return tp.width;
    }

    final label = measure(context.l10n.posCameraScan, m.textStyle(context.dd.type));
    final heading = measure(title, titleStyle);
    tp.dispose();
    return heading + m.padding * 2 + m.icon + m.gap + label <= width;
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    if (labelled) {
      return DdButton(
        key: const Key('pos-cart-camera'),
        label: l.posCameraScan,
        ddIcon: DdIcons.camera,
        size: _size,
        onPressed: onPressed,
      );
    }
    final c = context.dd.colors;
    final m = DdButtonMetrics.of(_size.height);
    return IconButton.filled(
      key: const Key('pos-cart-camera'),
      tooltip: l.posCameraScan,
      onPressed: onPressed,
      iconSize: m.icon,
      icon: DdIcon(DdIcons.camera, size: m.icon),
      style: IconButton.styleFrom(
        fixedSize: Size.square(_size.height),
        minimumSize: Size.square(_size.height),
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
        backgroundColor: c.primary,
        foregroundColor: c.onPrimary,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(m.radius)),
      ),
    );
  }
}

/// A code waiting in the till's scan queue; [imei]: the IMEI read with it
/// (a box label seen by the camera), offered when the phone's IMEI is asked.
typedef _ScanItem = ({String text, bool fromField, bool scan, bool camera, String? imei});
