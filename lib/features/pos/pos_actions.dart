// User intents of the POS screen. Kept in one place so that the wide layout,
// the narrow cart page and the keyboard shortcuts all behave identically.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database.dart';
import '../../domain/errors.dart';
import '../../core/db/imei_state.dart' show ImeiStatus;
import '../../core/barcode/scan_label.dart' show looksLikeSerial;
import '../../core/hardware/camera/camera_scan.dart' show ScanFeedback, ScanFeedbackKind, ScanLabel;
import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../core/widgets/pickers.dart';
import '../../core/widgets/product_hooks.dart';
import '../../core/widgets/widgets.dart';
import '../../modules/m08_pos/domain/sale_service.dart';
import '../../l10n/l10n.dart';
import '../marketing/gift_sale_dialog.dart' as gift;
import '../../modules/m08_pos/application/cart_controller.dart';
import '../../modules/m06_stock/application/imei_providers.dart';
import '../../modules/m22_data/application/subscription_providers.dart' show phoneShopProvider;
import '../../modules/m08_pos/application/parked_carts.dart';
import 'pos_providers.dart';
import '../../app/approval_dialog.dart';
import 'widgets/payment_dialog.dart';
import 'widgets/pos_dialogs.dart';
import 'widgets/sale_success_dialog.dart';
import '../../modules/m08_pos/application/pre_check.dart';
import '../../modules/m08_pos/application/providers.dart';
import '../../core/registries/audit_codes.g.dart';
import '../../core/registries/effect_kinds.g.dart' show DocTypes;
import '../../core/registries/permission_catalog.g.dart';
import '../../modules/m03_access/application/providers.dart';
import '../../domain/posting/command_context.dart';
import '../../modules/m03_access/domain/access_rules.dart';
import '../../modules/m03_access/domain/approval_service.dart' show approvedByDetails;
import '../../modules/m03_access/domain/permission_guard.dart';

/// Whether selling is currently possible (open shift or shift not required).
bool posCanSell(WidgetRef ref) => ref.read(posCanSellProvider);

/// Visible reason under the POS menu item «Продать сертификат» (D-023), or
/// null when a sale is possible. Without a shift the item stays tappable:
/// [PosActions.sellGiftCard] explains and offers to open one.
String? giftSaleMenuHint({required bool canSell, required bool hasShift, AppLocalizations? l}) => !canSell
    ? (l ?? L.current).posNoSellPerm
    : !hasShift
    ? (l ?? L.current).posNeedOpenShift
    : null;

/// Outcome of Enter in the scanner field; [several]: a text matching
/// several products (the cashier picks one in the list).
enum ScanOutcome { added, notFound, failed, cancelled, several }

/// What a code read by the phone camera did ([PosActions.cameraScan]): the
/// answer for the scanner page, and whether the [code] waits until the
/// camera closes (`later`: it needs a question; `choice`: a choice between
/// several products, made in the till's list); [imei]: the IMEI read with
/// it (a box label), offered when the phone's IMEI is asked.
typedef PosCameraScan = ({ScanFeedback feedback, bool later, bool choice, String code, String? imei});

class PosActions {
  PosActions(this.context, this.ref, {this.refocus, this.onSold});
  final BuildContext context;
  final WidgetRef ref;
  final VoidCallback? refocus;

  /// Puts focus back on the till's scanner field; set by the open till
  /// screen (null when none is open). Used by the till menu, which is opened
  /// from the shell bar and has no direct handle on the screen.
  static VoidCallback? scannerRefocus;

  /// Called after a completed sale (the phone cart page closes itself).
  final VoidCallback? onSold;

  /// The quantity the last add of this instance put into the receipt.
  double? lastAdded;

  /// One payment flow at a time for the whole till: a double F12 / double
  /// tap must never open two payment dialogs for the same basket.
  static bool _paying = false;
  static bool get paying => _paying;

  /// The till's scan queue is looking codes up (set by the till screen):
  /// F12 / «Оплатить» waits for it, so a scan made just before the payment
  /// is in the receipt that is paid — never added behind the payment dialog
  /// and wiped unpaid with it.
  static Completer<void>? _scanRun;
  static bool _payWaiting = false;
  static void scanQueueStarted() => _scanRun ??= Completer<void>();
  static void scanQueueEnded() {
    final c = _scanRun;
    _scanRun = null;
    if (c != null && !c.isCompleted) c.complete();
  }

  /// What the last camera code did, for the camera session of the till:
  /// [cameraPhoneProduct] — a phone of this product went in by its IMEI;
  /// [laterImeiProduct] — a barcode of this IMEI product waits for the
  /// camera to close (its IMEI is asked then); [unknownImei] — an IMEI no
  /// phone has (a phone from before IMEIs: it may go with the barcode).
  String? cameraPhoneProduct;
  ({String id, String name})? laterImeiProduct;
  String? unknownImei;

  /// [submitSearch] found nothing because the code is the S/N of a phone
  /// box (the field says so, as the notification does).
  bool notFoundIsSerial = false;

  /// The label also carried the product barcode of the phone found by its
  /// IMEI (added now, or in the receipt already): that box's barcode is
  /// accounted for.
  String? cameraBoxProduct;

  /// The label repeats a box barcode handled a moment ago
  /// ([ScanLabel.repeatsPrimary]): its IMEIs complete that box.
  bool cameraRepeat = false;

  /// The product of the phone [_cameraPhone] found in the receipt already.
  String? _inCartProduct;

  CartController get _cart => ref.read(cartProvider.notifier);
  CartState get _state => ref.read(cartProvider);
  Session? get _session => ref.read(sessionProvider);
  AppDatabase get _db => ref.read(databaseProvider);

  AppLocalizations get _l => context.mounted ? context.l10n : L.current;

  void _done() => refocus?.call();

  void _err(Object e) {
    if (context.mounted) showError(context, e);
  }

  // ------------------------------------------------------------ adding

  /// Adds a product; weighted goods ask for weight unless [qty] is given.
  Future<bool> addProduct(Product p, {double? qty}) async =>
      await _add(p, qty: qty) == ScanOutcome.added;

  /// What the till asks about the IMEI of [p] (phone shops; none without
  /// the IMEI screens wired).
  Future<ImeiPrompt> _imeiPrompt(Product p) async {
    if (ref.read(imeiHooksProvider) == null || !ref.read(phoneShopProvider)) return ImeiPrompt.none;
    return ImeiRules.atSale(
      phoneShop: true,
      tracked: await ref.read(imeiLookupProvider).isTracked(p.id),
      looksLikePhone: ref.read(phoneNameReaderProvider)?.call(p.name) != null,
    );
  }

  /// Phones of [p]: «Сканируйте IMEI» for each of [count] (one line per
  /// IMEI); «Без IMEI» (when not required) puts the rest on one line.
  Future<ScanOutcome> _addPhones(Product p, int count, ImeiPrompt prompt, {String? prefill}) async {
    final hooks = ref.read(imeiHooksProvider)!;
    var added = 0;
    for (var i = 0; i < count; i++) {
      if (!context.mounted) break;
      final r = await hooks.askAtSale(context, ref, p,
          mandatory: prompt == ImeiPrompt.required,
          taken: _state.imeis,
          sameProduct: _state.imeisOf(p.id),
          prefill: i == 0 ? prefill : null);
      if (r == null) break;
      final err = r.skipped
          ? _cart.addProduct(p, qty: (count - i).toDouble(), imeiSkipped: true)
          : _cart.addProduct(p, imei: r.imei);
      if (err != null) {
        _err(err);
        break;
      }
      if (r.skipped) {
        added += count - i;
        break;
      }
      added++;
    }
    _done();
    if (added == 0) return ScanOutcome.cancelled;
    lastAdded = added.toDouble();
    return ScanOutcome.added;
  }

  Future<ScanOutcome> _add(Product p, {double? qty, String? imei, String? prefill}) async {
    if (_paying) {
      // the payment dialog charges the receipt as it was: nothing joins it
      _err(_l.posScanRefusedIn(_l.commonPayment));
      return ScanOutcome.failed;
    }
    if (!p.isActive || p.deletedAt != null) {
      _err(_l.posProductInactive(p.name));
      return ScanOutcome.failed;
    }
    if (imei != null) {
      final err = _cart.addProduct(p, imei: imei);
      if (err != null) {
        _err(err);
        return ScanOutcome.failed;
      }
      lastAdded = 1;
      _done();
      return ScanOutcome.added;
    }
    final prompt = await _imeiPrompt(p);
    if (!context.mounted) return ScanOutcome.cancelled;
    if (prompt != ImeiPrompt.none && !Qty.isFractional(p.unit)) {
      final n = (qty ?? 1).round();
      return _addPhones(p, n < 1 ? 1 : (n > 50 ? 50 : n), prompt, prefill: prefill);
    }
    var q = qty;
    if (q == null && Qty.isFractional(p.unit)) {
      q = await askQty(context, title: p.name, unit: p.unit);
      if (q == null) {
        _done();
        return ScanOutcome.cancelled;
      }
    }
    final err = _cart.addProduct(p, qty: q ?? 1);
    if (err != null) {
      _err(err);
      return ScanOutcome.failed;
    }
    lastAdded = q ?? 1;
    _done();
    return ScanOutcome.added;
  }

  /// Handles Enter in the search field (scanner or keyboard); [imei]: the
  /// IMEI read with the code (a box label seen by the camera), offered when
  /// the phone's IMEI is asked.
  Future<ScanOutcome> submitSearch(String text, {String? imei}) async {
    final raw = text.trim();
    if (raw.isEmpty) return ScanOutcome.cancelled;
    final input = parseScanInput(raw);
    if (input == null) {
      _err(_l.posBadMultiplier);
      return ScanOutcome.failed;
    }
    // A phone's IMEI (phone shops): that phone, on a line of its own; a
    // phone that is not in stock here is explained (sold when, …).
    final hooks = ref.read(imeiHooksProvider);
    final phoneShop = hooks != null && ref.read(phoneShopProvider);
    final scanned = phoneShop && ImeiNumber.isValid(input.code) ? ImeiNumber.strip(input.code) : null;
    if (scanned != null) {
      final r = await hooks!.scanAtSale(context, ref, scanned, taken: _state.imeis);
      if (!context.mounted) return ScanOutcome.cancelled;
      if (r.product != null) return _add(r.product!, imei: r.imei);
      if (r.handled) {
        _done();
        return ScanOutcome.failed;
      }
    }
    final byCode = await findByCode(_db, input.code);
    if (!context.mounted) return ScanOutcome.cancelled;
    if (byCode != null) {
      // a product whose barcode is an IMEI: the scanned number is the IMEI
      // asked for (checked at once), not asked again
      return _add(byCode, qty: input.hasMultiplier ? input.qty : null, prefill: scanned ?? imei);
    }
    if (scanned != null) {
      _err(_l.imeiSaleNotFound(scanned));
      return ScanOutcome.notFound;
    }
    if (!looksLikeBarcode(input.code)) {
      final found = await searchProducts(_db, input.code, limit: 2);
      if (!context.mounted) return ScanOutcome.cancelled;
      if (found.length == 1) {
        return _add(found.first, qty: input.hasMultiplier ? input.qty : null);
      }
      if (found.length > 1) {
        _err(_l.posMultipleFound);
        return ScanOutcome.several;
      }
    }
    // the S/N of a phone box (its neighbour on the label): say what to scan
    final serial = phoneShop && looksLikeSerial(input.code);
    if (serial) notFoundIsSerial = true;
    _err(serial ? _l.posScanIsSerial(input.code) : _l.posProductNotFound(input.code));
    return ScanOutcome.notFound;
  }

  // ------------------------------------------------------------ camera

  /// A code read by the phone camera, which stays open (continuous scanning,
  /// the goods receipt does the same). A plain product — one match, whole
  /// units, no IMEI to ask — goes into the receipt at once (+1, or N with
  /// «N*код»); the scanner page beeps and shows it with «+1» / «Кол-во…».
  /// So does the IMEI of a phone in stock here (its own line). A code that
  /// needs a question (a weight, an IMEI, a choice between products) never
  /// opens a dialog on top of the camera: `later` is true and the till runs
  /// it through [submitSearch] after the camera closes (`choice`: last, in
  /// the till's list). Refused while a payment is open and when a shift is
  /// required but not open (the page says why).
  Future<PosCameraScan> cameraScan(String code) async {
    final l = _l;
    PosCameraScan now(ScanFeedback fb) => (feedback: fb, later: false, choice: false, code: code, imei: null);
    PosCameraScan later(String message, {bool choice = false}) =>
        (feedback: ScanFeedback(ScanFeedbackKind.info, message), later: true, choice: choice, code: code, imei: null);
    if (_paying) return now(ScanFeedback.error(l.posScanRefusedIn(l.commonPayment)));
    if (!posCanSell(ref)) return now(ScanFeedback.error(l.posShiftNotOpenSell));
    final input = parseScanInput(code);
    if (input == null) return now(ScanFeedback.error(l.posBadMultiplier));
    // a phone's IMEI (phone shops): the phone in stock here at once; sold?
    // which product? — asked afterwards
    if (ref.read(imeiHooksProvider) != null && ref.read(phoneShopProvider) && ImeiNumber.isValid(input.code)) {
      final digits = ImeiNumber.strip(input.code);
      final phone = await _cameraPhone(digits);
      if (phone != null) return now(phone);
      // no phone has it and no product has it as a barcode: said now, with
      // what to do (the barcode first, then this IMEI)
      final known = (await ref.read(imeiLookupProvider).find(digits)).isNotEmpty ||
          await findByCode(_db, input.code) != null;
      if (!known) {
        unknownImei = digits;
        return now(ScanFeedback.error(l.imeiSaleNotFound(digits)));
      }
      return later(l.posCameraLaterCode(digits));
    }
    var p = await findByCode(_db, input.code);
    if (p == null && !looksLikeBarcode(input.code)) {
      final found = await searchProducts(_db, input.code, limit: 2);
      if (found.length > 1) return later(l.posCameraLaterChoice(input.code), choice: true);
      p = found.firstOrNull;
    }
    if (p == null) return now(ScanFeedback.unknown(l.posProductNotFound(input.code)));
    if (!p.isActive || p.deletedAt != null) return now(ScanFeedback.error(l.posProductInactive(p.name)));
    final fractional = Qty.isFractional(p.unit);
    if (!fractional && await _imeiPrompt(p) != ImeiPrompt.none) {
      laterImeiProduct = (id: p.id, name: p.name);
      return later(l.posCameraLaterImei(p.name));
    }
    if (fractional && !input.hasMultiplier) return later(l.posCameraLaterWeight(p.name));
    return now(_cameraAdd(p, input.qty));
  }

  /// What the camera read at once ([ScanLabel]; the scanner page took the
  /// product's code of a box label, or its IMEIs when there is no product
  /// code). A phone in stock here with one of the label's IMEIs goes into
  /// the receipt at once — that very phone; otherwise the code goes on as
  /// [cameraScan], and when the phone's IMEI is asked after the camera
  /// closes, the label's IMEI is offered (checked at once).
  Future<PosCameraScan> cameraScanLabel(ScanLabel label) async {
    if (!label.isLabel) return cameraScan(label.primary);
    final code = label.product ?? label.primary;
    cameraRepeat = label.repeatsPrimary;
    final phoneShop = ref.read(imeiHooksProvider) != null && ref.read(phoneShopProvider);
    if (phoneShop && !_paying && posCanSell(ref)) {
      for (final d in label.imeis) {
        final fb = await _cameraPhone(d);
        if (fb != null) {
          // the box's own barcode came with it (not the one handled a
          // moment ago): that box is accounted for
          if (label.product != null && !label.repeatsPrimary) cameraBoxProduct = cameraPhoneProduct ?? _inCartProduct;
          return (feedback: fb, later: false, choice: false, code: d, imei: null);
        }
      }
    }
    final r = await cameraScan(code);
    final imei = phoneShop && r.later && code != label.imeis.firstOrNull ? label.imeis.firstOrNull : null;
    return (feedback: r.feedback, later: r.later, choice: r.choice, code: r.code, imei: imei);
  }

  /// The phone of IMEI [digits] read by the camera, when it needs no
  /// question (as [submitSearch] would add it without a dialog): one unit,
  /// in stock here, not blocked, of a product still sold. Its own line
  /// (quantity locked: no «+1» / «Кол-во…»). Already in the receipt: said at
  /// once. Null: asked after the camera closes (sold, blocked, on several
  /// products, unknown — [submitSearch] explains or lets choose).
  Future<ScanFeedback?> _cameraPhone(String digits) async {
    final l = _l;
    final hits = await ref.read(imeiLookupProvider).find(digits);
    if (hits.isEmpty) return null;
    final taken = _state.imeis;
    if (taken.contains(digits) || hits.any((h) => taken.contains(h.unit.serialKey))) {
      // the same phone seen again (its other IMEI, the label still in view):
      // nothing wrong, nothing added
      _inCartProduct = hits.firstWhere((h) => taken.contains(h.unit.serialKey), orElse: () => hits.first).unit.productId;
      return ScanFeedback(ScanFeedbackKind.info, l.imeiInCart(digits));
    }
    final sellable = hits.where((h) => h.unit.status == ImeiStatus.inStock && !h.unit.isBlocked).toList();
    if (sellable.length != 1) return null;
    final unit = sellable.single.unit;
    final p = await productById(_db, unit.productId);
    if (p == null || p.deletedAt != null) return null;
    if (!p.isActive) return ScanFeedback.error(l.posProductInactive(p.name));
    if (_paying) return ScanFeedback.error(l.posScanRefusedIn(l.commonPayment));
    final err = _cart.addProduct(p, imei: unit.serialKey);
    if (err != null) return ScanFeedback.error(err);
    lastAdded = 1;
    cameraPhoneProduct = p.id;
    final inCart = _state.lines.where((x) => x.productId == p.id).fold<double>(0, (sum, x) => sum + x.qty);
    return ScanFeedback.ok(l.posCameraAdded(Qty.format(1), p.name, Qty.format(inCart, p.unit, l)));
  }

  /// Adds [qty] of [p] for the camera and describes its line.
  ScanFeedback _cameraAdd(Product p, double qty) {
    if (_paying) return ScanFeedback.error(_l.posScanRefusedIn(_l.commonPayment));
    final err = _cart.addProduct(p, qty: qty);
    if (err != null) return ScanFeedback.error(err);
    lastAdded = qty;
    return _cameraLine(p, added: qty);
  }

  /// The receipt line of [p] for the scanner page: «+1 Хлеб · в чеке 3 шт»
  /// ([added]) or «Хлеб · в чеке 3 шт», with «+1» and «Кол-во…».
  ScanFeedback _cameraLine(Product p, {double? added}) {
    final l = _l;
    final line = _state.lines.where((x) => x.productId == p.id && x.imei == null && !x.imeiSkipped).firstOrNull;
    if (line == null) return ScanFeedback.error(l.posLineNotFound);
    final total = Qty.format(line.qty, p.unit, l);
    return ScanFeedback.ok(
      added == null ? l.posCameraInCart(p.name, total) : l.posCameraAdded(Qty.format(added), p.name, total),
      qty: line.qty,
      unit: p.unit,
      // «+1» of a weighed product would be a kilogram: «Кол-во…» only
      onPlusOne: Qty.isFractional(p.unit) ? null : () async => _cameraAdd(p, 1),
      onSetQty: (q) async {
        if (_paying) return ScanFeedback.error(_l.posScanRefusedIn(_l.commonPayment));
        final err = _cart.setQty(line.key, q);
        return err != null ? ScanFeedback.error(err) : _cameraLine(p);
      },
    );
  }

  // ------------------------------------------------------------ lines

  Future<void> editQty(CartLine line) async {
    if (line.qtyLocked) {
      _err(_l.imeiQtyLocked);
      return _done();
    }
    final q = await askQty(context, title: line.name, unit: line.unit, initial: line.qty);
    if (q != null) {
      final err = _cart.setQty(line.key, q);
      if (err != null) _err(err);
    }
    _done();
  }

  /// «× price» of a line. With `editPrices` the user sets the price (the
  /// checkout re-checks its limits). A cashier without it may still enter a
  /// price: POS-13 asks a manager's PIN for `pos.price.override` at once
  /// (ROADMAP §7.1 row 14, PW ПР-POS-06, D-018) and the grant stays in the
  /// cart for the checkout command to consume (§22 #1/#14); an expired grant
  /// is asked again at payment.
  Future<void> editPrice(CartLine line) async {
    final s = _session;
    if (s == null) return;
    final own = s.can(Perm.editPrices);
    if (!own && !s.can(Perm.sell)) {
      _err(_l.posNoPricePerm);
      return;
    }
    final price = await askPrice(context, line);
    if (price == null || price == line.unitPrice || !context.mounted) return _done();
    var grants = const <String>[];
    String? approverId;
    final base = line.basePrice;
    if (!own && price != base) {
      final values = <String, Object>{
        if (price < base && base > 0) 'max_decrease_pct': (base - price) * 100 / base,
        'allow_increase': price > base,
      };
      final d = await PermissionGuard.forDb(_db)
          .decide(CommandContext(Actor.user(s.user.id)), PermKeys.posPriceOverride, values: values);
      if (d is Denied) {
        _err(_l.posNoPricePerm);
        return _done();
      }
      if (d is NeedsApproval) {
        final registerId = await resolveDeviceRegisterId(_db);
        if (!context.mounted) return;
        final ids = await showApprovalDialog(
          context,
          bases: [ApprovalBasis(PermKeys.posPriceOverride, docType: DocTypes.sales, values: values)],
          reasons: [
            _l.posApprovalPriceReason(line.name, Money.format(line.unitPrice), Money.format(price)),
          ],
          registerId: registerId,
        );
        if (ids == null || ids.isEmpty) return _done();
        grants = ids;
        approverId = ref.read(approvalServiceProvider).grant(ids.first)?.approverId;
      }
    }
    final err = _cart.setPrice(line.key, price, by: s.user.id);
    if (err != null) {
      _err(err);
    } else {
      if (grants.isNotEmpty) _cart.addGrants(grants);
      // Audit details are stored DB text: kept in Russian (spec «Not translated»).
      await _db.audit(AuditCodes.posPriceEdit,
          userId: s.user.id,
          entity: 'product',
          entityId: line.productId,
          details: '${line.name}: ${line.unitPrice} -> $price (прайс ${line.basePrice})' // l10n-ignore
              '${approvedByDetails([?approverId])}');
    }
    _done();
  }

  /// Decides whether the manual discounts of [next] (the cart as it would
  /// be after the change) are allowed for the session user. Both the single
  /// discount ([requestPercent] of its own base) and the cumulative manual
  /// share of the whole cart (as `SaleService.checkout` measures it) must fit
  /// the user's limit; otherwise a live `pos.discount.manual` grant of the
  /// cart must cover them, or POS-13 asks a manager's PIN for a new one
  /// (§22 #1: the grant is consumed by the checkout command itself).
  /// Returns (ok, approverId, new grant ids) — approverId is null when no
  /// approval is needed. [what] names the change in a given language: the
  /// UI language in the PIN dialog, Russian in the audit log (stored DB
  /// text is not translated).
  Future<(bool, String?, List<String>)> _authorize(
      CartState next, double requestPercent, String Function(AppLocalizations l) what) async {
    const none = <String>[];
    final s = _session;
    if (s == null) return (false, null, none);
    double cumulative;
    int amount;
    try {
      (cumulative, amount) = await cartManualDiscount(ref.read(saleServiceProvider), next);
    } catch (e) {
      _err(e);
      return (false, null, none);
    }
    final need = requestPercent > cumulative ? requestPercent : cumulative;
    if (need <= 0 || withinDiscountLimit(need, s.user.maxDiscountPercent)) return (true, null, none);
    final values = <String, Object>{'max_pct': need, 'manual_amount': amount};

    // a grant already given for this cart may still cover it
    final approvals = ref.read(approvalServiceProvider);
    for (final id in next.grantIds) {
      final g = approvals.grant(id);
      if (g == null || g.key != PermKeys.posDiscountManual || !approvals.isLive(id, actorId: s.user.id)) continue;
      final covered = values.entries.every((e) {
        final approved = g.values[e.key];
        return approved != null && !exceeds(e.key, approved, e.value);
      });
      if (covered) return (true, g.approverId, none);
    }
    if (!context.mounted) return (false, null, none);
    final registerId = await resolveDeviceRegisterId(_db);
    if (!context.mounted) return (false, null, none);
    final ids = await showApprovalDialog(
      context,
      bases: [ApprovalBasis(PermKeys.posDiscountManual, docType: DocTypes.sales, values: values)],
      reasons: [
        _l.posApprovalDiscountReason(what(_l), need.toStringAsFixed(1), s.user.maxDiscountPercent.toStringAsFixed(0)),
      ],
      registerId: registerId,
    );
    if (ids == null || ids.isEmpty) return (false, null, none);
    final approverId = approvals.grant(ids.first)!.approverId;
    final approver = await (_db.select(_db.users)..where((t) => t.id.equals(approverId))).getSingleOrNull();
    // Audit details are stored DB text: kept in Russian (spec «Not translated»).
    await _db.audit(LegacyAuditCodes.discountApprove,
        userId: approverId,
        entity: 'user',
        entityId: s.user.id,
        details: '${what(L.of('ru'))}; ${need.toStringAsFixed(2)}%; кассир ${s.user.name}; ' // l10n-ignore
            'подтвердил ${approver?.name ?? approverId}'); // l10n-ignore
    return (true, approverId, ids);
  }

  Future<void> lineDiscount(CartLine line) async {
    final s = _session;
    if (s == null) return;
    final res = await askDiscount(
      context,
      title: _l.posLineDiscount,
      base: line.gross,
      limitPercent: s.user.maxDiscountPercent,
      currentAmount: line.discountAmount,
      currentPercent: line.discountPercent,
    );
    if (res == null || !context.mounted) return _done();
    final pct = res.percent > 0 ? res.percent : discountPercentOf(res.amount, line.gross);
    final next = _state.withLineDiscount(line.key, amount: res.amount, percent: res.percent);
    final (ok, approver, grants) = await _authorize(next, pct, (l) => l.posLineDiscountFor(line.name));
    if (!ok) return _done();
    final err = _cart.setLineDiscount(line.key,
        amount: res.amount, percent: res.percent, approvedBy: approver);
    if (err != null) {
      _err(err);
    } else if (approver != null) {
      _cart.setApprover(approver);
      _cart.addGrants(grants);
    }
    _done();
  }

  Future<void> orderDiscount() async {
    final s = _session;
    if (s == null) return;
    final st = _state;
    if (st.isEmpty) return _err(_l.posCartEmpty);
    // base: amount after line discounts (before order-level discounts)
    final quote = ref.read(cartQuoteProvider).value;
    final base = quote == null
        ? st.grossTotal
        : quote.lines.fold<int>(
            0, (a, l) => a + l.line.gross - l.autoDiscount - l.manualDiscount);
    final res = await askDiscount(
      context,
      title: _l.posOrderDiscount,
      base: base,
      limitPercent: s.user.maxDiscountPercent,
      currentAmount: st.orderDiscountAmount,
      currentPercent: st.orderDiscountPercent,
    );
    if (res == null || !context.mounted) return _done();
    final pct = res.percent > 0 ? res.percent : discountPercentOf(res.amount, base);
    final next = _state.withOrderDiscount(amount: res.amount, percent: res.percent);
    final (ok, approver, grants) = await _authorize(next, pct, (l) => l.posOrderDiscount);
    if (!ok) return _done();
    final err =
        _cart.setOrderDiscount(amount: res.amount, percent: res.percent, approvedBy: approver);
    if (err != null) {
      _err(err);
    } else if (approver != null) {
      _cart.setApprover(approver);
      _cart.addGrants(grants);
    }
    _done();
  }

  /// Removes [line]; the journal keeps it (`pos.line_delete`: what, how
  /// many, at which price, the IMEI) — a line removed after a pre-check is
  /// visible to the owner.
  void removeLine(CartLine line) {
    _cart.remove(line.key);
    final s = _session;
    if (s != null) {
      // Audit details are stored DB text: kept in Russian (spec «Not translated»).
      final details = '${line.name} × ${Qty.format(line.qty)} по ${Money.format(line.unitPrice)}' // l10n-ignore
          '${line.imei != null ? '; IMEI ${line.imei}' : ''}';
      unawaited(_db
          .audit(AuditCodes.posLineDelete, userId: s.user.id, entity: 'product', entityId: line.productId, details: details)
          .catchError((Object e) => debugPrint('pos.line_delete not journaled: $e')));
    }
    _done();
  }

  // ------------------------------------------------------------ cart level

  Future<void> attachCustomer() async {
    final c = await pickCustomer(context);
    if (c != null) _cart.setCustomer(c);
    _done();
  }

  void detachCustomer() {
    _cart.setCustomer(null);
    _done();
  }

  Future<void> enterPromo() async {
    final code = await promptText(context,
        title: _l.posPromoCode, label: _l.posCode, initial: _state.promoCode, required: false, scanInput: true);
    if (code != null) _cart.setPromoCode(code);
    _done();
  }

  Future<void> chooseSeller() async {
    final id = await pickSeller(context, current: _state.sellerId);
    if (id != null) _cart.setSeller(id.isEmpty ? null : id);
    _done();
  }

  Future<void> clearCart() async {
    if (_state.isEmpty) return;
    final ok = await confirm(context,
        title: _l.posClearCartQ,
        message: _l.posClearCartMessage('${_state.lines.length}'),
        ok: _l.commonClear,
        destructive: true);
    if (ok) {
      _cart.clear();
      final s = _session;
      if (s != null) await _db.audit(AuditCodes.posCartClear, userId: s.user.id);
    }
    _done();
  }

  // ------------------------------------------------------------ pre-check

  static bool _preChecking = false;

  /// «Пречек» (Shift+F12): prints what the customer is about to pay, priced
  /// as the payment will price it (`_pay`: the same quote, the same manual
  /// discount check, and the cash total). Nothing is posted and no number is
  /// taken. With [share] the PDF goes to the share sheet (a phone without a
  /// printer). Not while paying.
  Future<void> preCheck({bool share = false}) async {
    if (_paying) return;
    if (_preChecking) {
      _err(_l.posPreCheckBusy);
      return;
    }
    final s = _session;
    if (s == null) return;
    var st = _state;
    if (st.isEmpty) {
      _err(_l.posCartEmptyAdd);
      return;
    }
    _preChecking = true;
    try {
      if (st.promoCode != null) {
        final quote = await ref.read(saleServiceProvider).quote(st.toRequest(cashierId: s.user.id));
        if (quote.promoCodeValid != true) {
          _err(_l.posPromoInvalid(st.promoCode!));
          return;
        }
      }
      // as at the payment: the share of manual discounts may have grown since
      // they were given; the slip shows only a price the till will charge,
      // and the grant stays on the cart for F12
      if (st.hasManualDiscounts) {
        final (ok, approver, grants) = await _authorize(st, 0, (l) => l.posManualDiscounts);
        if (!ok) {
          _err(_l.posManualOverLimit);
          return;
        }
        if (approver != null && (approver != st.approverId || grants.isNotEmpty)) {
          _cart.setApprover(approver);
          _cart.addGrants(grants);
          st = _state;
        }
      }
      final data = await PreCheckData.load(_db, ref.read(saleServiceProvider), st,
          cashierId: s.user.id, cashierName: s.user.name);
      final done = await ref.read(preCheckOutputProvider)(data, share: share);
      if (!done) return;
      final lines = data.lines.map((l) => '${l.name} × ${Qty.format(l.qty)}').join('; ');
      final total = Money.format(data.total);
      final where = share ? 'окно «Поделиться» открыто' : 'отправлен на печать'; // l10n-ignore
      try {
        await _db.audit(AuditCodes.posPrecheckPrint,
            userId: s.user.id, details: '$lines; итого $total; $where'); // l10n-ignore
      } catch (e) {
        _err(e); // the slip went out; only the journal row failed
      }
    } on BusinessException catch (e) {
      _err(e);
    } catch (e) {
      _err(share ? _l.posPreCheckShareFailed(errorText(e)) : _l.posPreCheckPrintFailed(errorText(e)));
    } finally {
      _preChecking = false;
      _done();
    }
  }

  // ------------------------------------------------------------ parking

  Future<void> park() async {
    if (_state.isEmpty) {
      _err(_l.posNothingToPark);
      return;
    }
    final note = await promptText(context,
        title: _l.posPark, label: _l.posParkNote, required: false);
    if (note == null) return _done();
    try {
      await ref
          .read(parkedCartsProvider.notifier)
          .park(_state, note: note, cashierName: _session?.user.name);
      _cart.clear();
      if (context.mounted) showSuccess(context, _l.posParkedDone);
    } catch (e) {
      _err(e);
    }
    _done();
  }

  Future<void> showParked() async {
    final p = await showParkedList(context);
    if (p == null) return _done();
    if (_state.isNotEmpty) {
      // never lose the current basket: park it in exchange
      try {
        await ref
            .read(parkedCartsProvider.notifier)
            .park(_state, note: _l.posAutoParked, cashierName: _session?.user.name);
      } catch (e) {
        // the current basket stays on the till; the receipt taken goes back
        // to the parked list (it is never lost between the two)
        try {
          await ref.read(parkedCartsProvider.notifier).park(p.cart, note: p.note, cashierName: p.cashierName);
        } catch (_) {
          // not written either: it stays in the list on screen (memory
          // only; the next write that works stores it)
          await ref.read(parkedCartsProvider.notifier).keepShown(p);
        }
        _err(e);
        return _done();
      }
    }
    var cart = p.cart;
    var repriced = 0;
    try {
      // catalogue prices may have changed while the receipt was parked
      final ids = cart.lines.map((l) => l.productId).toSet();
      final rows = await (_db.select(_db.products)..where((t) => t.id.isIn(ids))).get();
      (cart, repriced) = cart.withCatalogPrices({for (final r in rows) r.id: r});
    } catch (_) {
      // never lose the basket because of a lookup problem: restore as parked
    }
    _cart.restore(cart);
    if (context.mounted) {
      showSuccess(
          context,
          repriced > 0
              ? _l.posRestoredRepriced('$repriced')
              : _l.posRestored);
    }
    _done();
  }

  // ------------------------------------------------------------ gift cards

  /// «Продать сертификат» (D-023): the shared marketing dialog. An advance,
  /// not a receipt — the current basket is left untouched.
  Future<void> sellGiftCard() async {
    if (_paying) return;
    final s = _session;
    if (s == null || !s.can(Perm.sell)) {
      _err(_l.posNoSellPerm);
      return _done();
    }
    if (ref.read(currentShiftProvider).value == null) {
      // A gift card sale always needs a shift, even with require_shift = '0'
      // (D-023): explain it and offer to open one right here.
      if (!s.can(Perm.openCloseShift)) {
        _err(_l.posGiftNeedShift);
        return _done();
      }
      final open = await confirm(
        context,
        title: _l.posShiftNotOpen,
        message: _l.posGiftNeedShiftDot,
        ok: _l.posOpenShift,
      );
      if (open && context.mounted) await openShift();
      return _done();
    }
    await gift.sellGiftCard(context, ref);
    _done();
  }

  // ------------------------------------------------------------ shift & pay

  Future<void> openShift() async {
    final s = _session;
    if (s == null || !s.can(Perm.openCloseShift)) {
      _err(_l.posNoShiftPerm);
      return;
    }
    final ok = await showOpenShiftDialog(context);
    if (ok && context.mounted) showSuccess(context, _l.posShiftOpened);
    _done();
  }

  Future<void> pay() async {
    if (_paying || _payWaiting) return;
    // a scan still being looked up goes into the receipt first
    if (_scanRun != null) {
      _payWaiting = true;
      try {
        while (_scanRun != null) {
          await _scanRun!.future;
        }
      } finally {
        _payWaiting = false;
      }
      if (!context.mounted || _paying) return;
    }
    _paying = true;
    try {
      await _pay();
    } finally {
      _paying = false;
    }
  }

  Future<void> _pay() async {
    final s = _session;
    var st = _state;
    if (s == null) return;
    if (st.isEmpty) {
      _err(_l.posCartEmptyAdd);
      return;
    }
    if (!s.can(Perm.sell)) {
      _err(_l.posNoSellPerm);
      return;
    }
    if (!posCanSell(ref)) {
      _err(_l.posShiftNotOpenSell);
      return;
    }
    final shift = ref.read(currentShiftProvider).value;
    try {
      // fresh quote — exactly what checkout will charge
      final quote = await ref.read(saleServiceProvider).quote(st.toRequest(cashierId: s.user.id));
      if (st.promoCode != null && quote.promoCodeValid != true) {
        _err(_l.posPromoInvalid(st.promoCode!));
        return;
      }
      // The share of manual discounts may have grown after qty changes or
      // removed lines: re-check the cumulative limit now (manager PIN if
      // needed) instead of failing inside the payment dialog.
      if (st.hasManualDiscounts) {
        final (ok, approver, grants) = await _authorize(st, 0, (l) => l.posManualDiscounts);
        if (!ok) {
          _err(_l.posManualOverLimit);
          return;
        }
        if (approver != null && (approver != st.approverId || grants.isNotEmpty)) {
          _cart.setApprover(approver);
          _cart.addGrants(grants);
          st = _state;
        }
      }
      final registerId = await resolveDeviceRegisterId(_db);
      // what checkout charges when the whole receipt is paid in cash
      // (setting `cash_rounding`, D-015)
      final cashQuote = await ref.read(saleServiceProvider).quote(st.toRequest(
          cashierId: s.user.id,
          applyCashRounding: true,
          payments: [PaymentInput('cash', quote.total)]));
      final customer = st.customerId == null
          ? null
          : await (_db.select(_db.customers)..where((c) => c.id.equals(st.customerId!)))
              .getSingleOrNull();
      if (!context.mounted) return;
      final res = await showDialog<CheckoutResult>(
        context: context,
        barrierDismissible: false,
        builder: (_) => PaymentDialog(
          cart: st,
          total: quote.total,
          cashierId: s.user.id,
          shiftId: shift?.id,
          registerId: registerId,
          customer: customer,
          cashTotal: cashQuote.total,
          // a customer picked inside the dialog (debt row, F4) joins the
          // cart exactly as with F4 on the till; it stays after Esc
          onCustomerChanged: (c) => _cart.setCustomer(c),
        ),
      );
      if (res == null) return _done();
      _cart.clear();
      final typed = context.mounted ? await showSaleSuccess(context, res) : null;
      onSold?.call();
      // a barcode scanned while the success dialog was open: hand it to the
      // scanner field of the POS screen (it adds the product to the new sale)
      if (typed != null) {
        ref.read(posScanForwardProvider.notifier).forward(typed.text, submit: typed.submit);
      }
    } catch (e) {
      _err(e);
    }
    _done();
  }
}

/// One camera session of the till: what waits for the camera to close, and
/// how the codes of one box meet across frames. The box's barcode of an
/// IMEI phone read on its own waits (its IMEI is asked afterwards); that
/// phone going in by its IMEI in the same session settles it (no second
/// phone is asked for), in either order; an IMEI no phone has goes with
/// the barcode waiting (asked with it, filled in); a code already waiting
/// is not queued twice.
class PosCameraSession {
  final _later = <({String code, String? imei, String? productId, String? name})>[];
  final _choices = <({String code, String? imei})>[];

  /// Phones put in by their IMEI, per product, whose box barcode was not
  /// read (yet).
  final _phones = <String, int>{};

  /// The codes for the till's queue once the camera closed (choices last).
  List<({String code, String? imei})> get queued => [
        for (final x in _later) (code: x.code, imei: x.imei),
        ..._choices,
      ];

  /// The answer for the scanner page to [r], what [a] did with one camera
  /// code.
  ScanFeedback take(PosActions a, PosCameraScan r, AppLocalizations l) => takeResult(r, l,
      phoneProduct: a.cameraPhoneProduct,
      laterImeiProduct: a.laterImeiProduct,
      unknownImei: a.unknownImei,
      boxProduct: a.cameraBoxProduct,
      repeat: a.cameraRepeat);

  /// The box barcode waiting that the previous code added (an IMEI read
  /// right after it is that box's): its index in [_later].
  int? _justWaiting;

  /// [take] with what the till did spelled out: [phoneProduct] — a phone of
  /// this product went in by its IMEI; [laterImeiProduct] — this IMEI
  /// product's barcode waits; [unknownImei] — no phone has this IMEI;
  /// [boxProduct] — the label also carried the barcode of that phone's
  /// box; [repeat] — the label repeats the box barcode handled a moment ago.
  ScanFeedback takeResult(PosCameraScan r, AppLocalizations l,
      {String? phoneProduct,
      ({String id, String name})? laterImeiProduct,
      String? unknownImei,
      String? boxProduct,
      bool repeat = false}) {
    final just = _justWaiting;
    _justWaiting = null;
    final phone = phoneProduct;
    if (phone != null) {
      final i = _later.indexWhere((x) => x.productId == phone && x.imei == null);
      if (i >= 0) {
        _later.removeAt(i);
      } else if (boxProduct != phone) {
        // its box barcode not read yet: the barcode read later is this box
        _phones[phone] = (_phones[phone] ?? 0) + 1;
      }
      return r.feedback;
    }
    if (boxProduct != null) {
      // a phone in the receipt by its IMEI, now read with its box barcode
      final n = _phones[boxProduct] ?? 0;
      if (n > 0) _phones[boxProduct] = n - 1;
      return r.feedback;
    }
    final unknown = unknownImei;
    if (unknown != null) {
      // only the box barcode read just before it: an IMEI read after
      // another box (of another model, maybe) is not guessed onto it
      if (just == null || just >= _later.length || _later.any((x) => x.imei == unknown)) return r.feedback;
      final x = _later[just];
      if (x.productId == null || x.imei != null) return r.feedback;
      _later[just] = (code: x.code, imei: unknown, productId: x.productId, name: x.name);
      return ScanFeedback(ScanFeedbackKind.info, l.posCameraImeiFor(unknown, x.name ?? x.code));
    }
    if (!r.later) return r.feedback;
    final code = r.code.trim();
    if (r.choice) {
      if (!_choices.any((x) => x.code == code)) _choices.add((code: code, imei: r.imei));
      return r.feedback;
    }
    final box = laterImeiProduct;
    if (box != null) {
      final n = _phones[box.id] ?? 0;
      if (n > 0 && r.imei == null) {
        _phones[box.id] = n - 1;
        return ScanFeedback(ScanFeedbackKind.info, l.posCameraBoxInCart(box.name));
      }
      final imei = r.imei;
      if (imei != null && _later.any((x) => x.imei == imei)) {
        // the same box read again with more of its label in view
        return ScanFeedback(ScanFeedbackKind.info, l.posCameraLaterAlready(imei));
      }
      if (repeat) {
        // the box barcode read a moment ago, now with its IMEI: that box
        final i = _later.lastIndexWhere((x) => x.productId == box.id && x.imei == null);
        if (i >= 0) {
          if (imei != null) _later[i] = (code: _later[i].code, imei: imei, productId: box.id, name: box.name);
          return imei == null ? r.feedback : ScanFeedback(ScanFeedbackKind.info, l.posCameraImeiFor(imei, box.name));
        }
      }
      _later.add((code: code, imei: imei, productId: box.id, name: box.name));
      if (imei == null) _justWaiting = _later.length - 1;
      return r.feedback;
    }
    // an IMEI asked about afterwards (sold, on several products…): once
    if (ImeiNumber.isValid(code) && _later.any((x) => x.code == code)) {
      return ScanFeedback(ScanFeedbackKind.info, l.posCameraLaterAlready(code));
    }
    _later.add((code: code, imei: r.imei, productId: null, name: null));
    return r.feedback;
  }
}

/// Leaving the till with lines in the receipt (Android back): the receipt
/// is parked — asked first. True to go on.
Future<bool> confirmLeaveTill(BuildContext context, WidgetRef ref) {
  final l = context.l10n;
  final n = ref.read(cartProvider).lines.length;
  return confirm(
    context,
    title: l.appExitPendingTitle,
    message: l.posLeaveParks('$n'),
    ok: l.appExitAnyway,
  );
}
