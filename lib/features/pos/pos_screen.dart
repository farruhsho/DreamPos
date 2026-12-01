// POS / Касса — the main selling screen.
//
// Wide (>=1000px): product area on the left, cart panel (420px) on the right.
// Narrow: product area + bottom bar with the total; the cart opens as a page.
// The scanner field keeps focus on desktop: scanners type digits + Enter.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database.dart';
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
import 'widgets/pos_ui.dart';
import 'widgets/product_area.dart';

const _kSideCartMinWidth = 900.0;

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
  bool _busy = false;
  final _scanQueue = <String>[];

  static bool get _isDesktop => switch (defaultTargetPlatform) {
    TargetPlatform.windows || TargetPlatform.linux || TargetPlatform.macOS => true,
    _ => false,
  };

  @override
  void initState() {
    super.initState();
    PosActions.scannerRefocus = _refocus;
    if (widget.openParked) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _actions(context).showParked();
      });
    }
  }

  @override
  void dispose() {
    if (PosActions.scannerRefocus == _refocus) PosActions.scannerRefocus = null;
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
    _searchFocus.requestFocus();
  }

  /// Enter in the scanner field. The field is cleared at once and codes are
  /// queued, so a fast scanner never glues two barcodes together while the
  /// previous lookup is still running.
  Future<void> _onSubmitted(String v) async {
    final text = v.trim();
    if (text.isEmpty) {
      _searchFocus.requestFocus();
      return;
    }
    _debounce?.cancel();
    _search.clear();
    _scanQueue.add(text);
    if (_busy) return;
    setState(() {
      _busy = true;
      _scanError = null;
    });
    while (_scanQueue.isNotEmpty) {
      final code = _scanQueue.removeAt(0);
      ScanOutcome outcome;
      try {
        outcome = await _actions(context).submitSearch(code);
      } catch (e) {
        if (mounted) showError(context, e);
        outcome = ScanOutcome.failed;
      }
      if (!mounted) return;
      if (outcome == ScanOutcome.added) continue;
      // Put the text back (selected) unless the cashier already typed or
      // scanned something new: the next scan simply replaces it.
      if (_search.text.isEmpty && _scanQueue.isEmpty) {
        _search.text = code;
        _search.selection = TextSelection(baseOffset: 0, extentOffset: code.length);
        _query = code;
      }
      if (outcome == ScanOutcome.notFound) {
        _scanError = context.l10n.posNotFound(code);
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
    _searchFocus.requestFocus();
  }

  /// Text typed/scanned while the sale-success dialog was open.
  void _onForwardedScan(ScanForward? f) {
    if (f == null) return;
    Future.microtask(() => ref.read(posScanForwardProvider.notifier).consumed());
    if (!mounted) return;
    if (f.submit) {
      _onSubmitted(f.text);
    } else {
      _search.text = f.text;
      _search.selection = TextSelection.collapsed(offset: f.text.length);
      _onSearchChanged(f.text);
      _searchFocus.requestFocus();
    }
  }

  Future<void> _onTapProduct(Product p) async {
    await _actions(context).addProduct(p);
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
    // keep settings (currency!) loaded
    ref.watch(settingsProvider);
    ref.listen(posScanForwardProvider, (_, next) => _onForwardedScan(next));

    return Focus(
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
            ),
            filter: (query: _query, categoryId: _categoryId),
            onCategory: (id) {
              setState(() => _categoryId = id);
              _refocus();
            },
            onTapProduct: _onTapProduct,
            onClearSearch: _clearSearch,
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
            bottomNavigationBar: wide ? null : _CartBottomBar(onOpen: _openCartPage),
          );
        },
      ),
    );
  }

  Future<void> _openCartPage() async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const _CartPage()));
    _refocus();
  }
}

// ------------------------------------------------------------------ parts

/// Catalog column (`sh-catalog`): tools (search, category rail), the tile
/// grid and, on desktop, the key hints strip (`sh-hints`).
class _ProductArea extends StatelessWidget {
  const _ProductArea({
    required this.search,
    required this.filter,
    required this.onCategory,
    required this.onTapProduct,
    required this.onClearSearch,
    required this.showHints,
  });

  final Widget search;
  final ProductFilter filter;
  final ValueChanged<String?> onCategory;
  final ValueChanged<Product> onTapProduct;
  final VoidCallback onClearSearch;
  final bool showHints;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final compact = context.isCompact;
    final l = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            DdSpace.s16,
            compact ? DdSpace.s12 : DdSpace.s16,
            DdSpace.s16,
            compact ? DdSpace.s4 : DdSpace.s8,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              search,
              SizedBox(height: compact ? DdSpace.s8 : DdSpace.s12),
              CategoryChips(selected: filter.categoryId, onSelected: onCategory),
            ],
          ),
        ),
        Expanded(
          child: ProductGrid(filter: filter, onTap: onTapProduct, onClearSearch: onClearSearch),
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
                PosKeyHint(keys: const ['Del'], label: l.posHintDelete),
                PosKeyHint(keys: const ['+', '−'], label: l.posHintQty),
                PosKeyHint(keys: const ['↑↓'], label: l.posHintSelect),
                PosKeyHint(keys: const ['Esc'], label: l.posHintClear),
                PosKeyHint(keys: [l.posHintMultiplyKey], label: l.posHintMultiply),
                PosKeyHint(keys: const ['Ctrl+K'], label: l.posHintMenu),
              ],
            ),
          ),
      ],
    );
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
/// sum, and the «Чек» button that opens the receipt page.
class _CartBottomBar extends ConsumerWidget {
  const _CartBottomBar({required this.onOpen});
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dd = context.dd;
    final c = dd.colors;
    final cart = ref.watch(cartProvider);
    final quote = ref.watch(cartQuoteProvider).value;
    final total = quote?.total ?? cart.grossTotal;
    return Material(
      color: c.surface,
      shape: Border(top: BorderSide(color: c.borderDefault)),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(DdSpace.s8, DdSpace.s8, DdSpace.s12, DdSpace.s8),
          child: Row(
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
                size: DdButtonSize.pos,
                onPressed: onOpen,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Phone receipt page (POS-10-phone-cart): back, «Чек» + positions,
/// parked receipts and the receipt menu.
class _CartPage extends ConsumerWidget {
  const _CartPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dd = context.dd;
    final c = dd.colors;
    final cart = ref.watch(cartProvider);
    final l = context.l10n;
    final parked = ref.watch(parkedCartsProvider).value?.length ?? 0;
    final a = PosActions(
      context,
      ref,
      onSold: () {
        if (context.mounted) Navigator.of(context).maybePop();
      },
    );
    return Scaffold(
      backgroundColor: c.surface,
      appBar: AppBar(
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        shape: Border(bottom: BorderSide(color: c.borderDefault)),
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(l.commonReceipt, style: dd.type.heading3.copyWith(color: c.textPrimary)),
            Text(
              cart.isEmpty ? l.posCartEmpty : l.posPositions('${cart.lines.length}'),
              style: dd.type.caption.copyWith(color: c.textTertiary),
            ),
          ],
        ),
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
      body: SafeArea(
        child: CartPanel(
          showHeader: false,
          onSold: () {
            if (context.mounted) Navigator.of(context).maybePop();
          },
        ),
      ),
    );
  }
}
