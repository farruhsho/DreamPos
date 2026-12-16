import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/barcode/scan_code.dart';
import '../../core/barcode/scan_label.dart' show imeiDigitsOf;
import '../../core/db/database.dart';
import '../../core/hardware/camera/camera_scan.dart';
import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../core/design/design.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../../modules/m01_tenancy/domain/settings_logic.dart' show SettingKeys;
import '../../modules/m22_data/application/subscription_providers.dart' show phoneShopProvider;
import 'categories_dialog.dart';
import 'phone_specs_ui.dart';
import 'product_photo_field.dart';
import '../../modules/m04_catalog/domain/phone_name_convert.dart' show proposePhoneName;
import '../../modules/m04_catalog/domain/phone_specs.dart';
import '../../modules/m04_catalog/domain/product_logic.dart';
import '../../modules/m04_catalog/domain/spec_card.dart';
import 'product_ui.dart';
import 'product_widgets.dart';
import 'similar_products.dart';
import '../../modules/m04_catalog/data/products_repo.dart';

/// Opens the product editor: dialog on wide screens, full page on phones.
/// [product] edits an existing product; [copyOf] pre-fills a new one;
/// [name] / [barcode] pre-fill a new one (an invoice line, a scan).
/// [variant] with [copyOf]: «Добавить вариант» of a phone (the same model
/// with other memory or colour, [ProductEditor.variant]).
/// Returns the saved product id or null when cancelled. For a new product
/// the user may instead pick an existing one in the «похожий товар» warning
/// («Это он»): its id is returned then.
Future<String?> openProductEditor(BuildContext context,
    {Product? product, Product? copyOf, bool variant = false, String? categoryId, String? barcode, String? name}) {
  final editor = ProductEditor(
      product: product,
      copyOf: copyOf,
      variant: variant,
      categoryId: categoryId,
      initialBarcode: barcode,
      initialName: name);
  if (context.isCompact || MediaQuery.sizeOf(context).height < 560) {
    return Navigator.of(context).push<String>(
        MaterialPageRoute(fullscreenDialog: true, builder: (_) => editor));
  }
  return showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (c) => Dialog(
      insetPadding: const EdgeInsets.all(DdSpace.s16),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 820, maxHeight: MediaQuery.sizeOf(c).height * 0.92),
        child: editor,
      ),
    ),
  );
}

class ProductEditor extends ConsumerStatefulWidget {
  const ProductEditor(
      {super.key,
      this.product,
      this.copyOf,
      this.variant = false,
      this.categoryId,
      this.initialBarcode,
      this.initialName})
      : assert(!variant || copyOf != null, 'a variant is a copy');
  final Product? product;
  final Product? copyOf;

  /// «Добавить вариант» (the owner, 2026-12-05: the same model with other
  /// memory → another barcode): a copy of [copyOf] with the phone chips on
  /// (the whole name is the model when it was not written by the chips),
  /// barcode, SKU and stock empty, the price kept, the focus on the memory
  /// chips. The «похожий товар» check still tells 128 from 256 GB.
  final bool variant;
  final String? categoryId;
  /// Pre-filled barcode for a new product (e.g. scanned but not found).
  final String? initialBarcode;
  /// Pre-filled name for a new product (e.g. the name printed on an invoice).
  final String? initialName;

  @override
  ConsumerState<ProductEditor> createState() => _ProductEditorState();
}

class _ProductEditorState extends ConsumerState<ProductEditor> {
  final _form = GlobalKey<FormState>();

  /// The editor's own [Scaffold] (under its own [ScaffoldMessenger] in the
  /// dialog): messages about the form show inside the editor, not on the
  /// page under the modal barrier.
  final _scaffold = GlobalKey<ScaffoldState>();
  late final ProductDraft d;
  late final TextEditingController _name;
  late final TextEditingController _desc;
  late final TextEditingController _barcode;
  late final TextEditingController _sku;
  late final TextEditingController _minStock;
  late final TextEditingController _initStock;
  late final TextEditingController _warranty;
  late final TextEditingController _vatOther;
  String? _barcodeError;
  String? _skuHint;
  bool _dirty = false;
  bool _saving = false;
  /// VAT chosen by the user; until then a brand-new product follows the
  /// `default_vat_percent` setting (which may arrive after initState).
  bool _vatTouched = false;
  /// Photo change, stored after the product is saved.
  PhotoEdit? _photo;

  /// Phone specs on: the name field is the model, memory / RAM / colour come
  /// from chips and are added to the name ([composePhoneName]).
  bool _phone = false;
  final PhoneSpecs _specs = PhoneSpecs();
  late final TextEditingController _otherColor;

  /// Language the phone name is written in: the one it was read in
  /// ([readPhoneName]), else the UI language.
  PhoneSpecLabels? _phoneLabels;

  /// The product's name was written by the chips: it opens with them even
  /// where «Магазин телефонов» is off (nothing is lost on editing).
  bool _namedByChips = false;

  /// The phone switch was turned on or off by hand for this product: the
  /// store's «Магазин телефонов» no longer changes it.
  bool _phoneTouched = false;

  /// «Добавить вариант»: the memory chip that takes the focus.
  ({FocusNode node, int gb})? _variantFocus;

  /// «Похожий товар» (new products only): the catalogue index, the current
  /// matches and the products the user already chose to create anyway.
  SimilarCatalog? _similarCatalog;
  Future<SimilarCatalog>? _similarLoad;
  List<SimilarHit> _similar = const [];
  Timer? _similarTimer;
  final Set<String> _createdAnyway = {};

  bool get _isNew => widget.product == null;

  @override
  void initState() {
    super.initState();
    final src = widget.product ?? widget.copyOf;
    d = src == null ? ProductDraft(categoryId: widget.categoryId) : ProductDraft.fromProduct(src);
    if (widget.copyOf != null) {
      d
        ..name = L.current.prodCopySuffix(widget.copyOf!.name)
        ..barcode = null
        ..sku = null
        ..isActive = true;
    }
    if (_isNew && widget.initialBarcode != null) d.barcode = widget.initialBarcode;
    if (_isNew && widget.copyOf == null && (widget.initialName ?? '').trim().isNotEmpty) {
      d.name = widget.initialName!.trim();
    }
    // A phone written by the specs chips (in any UI language, read back
    // exactly) opens with its chips again; a copy of it keeps the model and
    // the specs instead of «… (копия)». Any other name stays as typed.
    final parsed = src == null ? null : readPhoneName(src.name, phoneSpecLabelSets(L.current));
    _namedByChips = parsed != null;
    if (parsed != null) {
      _phone = true;
      _phoneLabels = parsed.labels;
      d.name = parsed.model;
      _specs
        ..storageGb = parsed.specs.storageGb
        ..ramGb = parsed.specs.ramGb
        ..color = parsed.specs.color
        ..otherColor = parsed.specs.otherColor;
    }
    if (widget.variant) {
      _phone = true;
      if (parsed == null) {
        // A name typed by hand: read like «Привести телефоны к формату»
        // («Galaxy A15 128Gb» → the model «Galaxy A15» and the 128 GB chip),
        // so the variant does not repeat the memory in its model. A name
        // the converter is not sure of is the model as a whole (no
        // «(копия)»), and the chips start empty.
        final typed = widget.copyOf!.name.trim();
        final proposal = proposePhoneName(typed, phoneSpecLabels(L.current), formats: phoneSpecLabelSets(L.current));
        if (proposal != null && proposal.sure) {
          d.name = proposal.model;
          _specs
            ..storageGb = proposal.specs.storageGb
            ..ramGb = proposal.specs.ramGb
            ..color = proposal.specs.color
            ..otherColor = proposal.specs.otherColor;
        } else {
          d.name = typed;
        }
      }
      final focus = _variantFocus =
          (node: FocusNode(debugLabel: 'variant-storage'), gb: _specs.storageGb ?? phoneStorageGb.first);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        focus.node.requestFocus();
        final ctx = focus.node.context;
        // Scrolled to only when below the view (a phone keeps the hint and
        // the model in sight when the chips already show).
        if (ctx != null) {
          Scrollable.ensureVisible(ctx, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd);
        }
      });
    }
    _otherColor = TextEditingController(text: _specs.otherColor ?? '');
    _name = TextEditingController(text: d.name);
    _desc = TextEditingController(text: d.description ?? '');
    _barcode = TextEditingController(text: d.barcode ?? '');
    _sku = TextEditingController(text: d.sku ?? '');
    // Zero is an empty field with a «0» hint: typing replaces it instead of
    // writing after it («05») — owner, 2026-12-05. Empty saves as 0.
    _minStock = TextEditingController(text: d.minStock == 0 ? '' : Qty.format(d.minStock));
    _initStock = TextEditingController();
    _warranty = TextEditingController(text: d.warrantyMonths == 0 ? '' : d.warrantyMonths.toString());
    _vatOther = TextEditingController(
        text: vatPresets.contains(d.vatPercent) ? '' : formatPercent(d.vatPercent).replaceAll('%', ''));
    if (_isNew && widget.copyOf == null) {
      var inInit = true;
      ref.listenManual<AsyncValue<Map<String, String>>>(settingsProvider, (_, next) {
        final s = next.value;
        if (s == null || _vatTouched) return;
        final v = defaultVatFromSetting(s[SettingKeys.defaultVatPercent]);
        if (v == d.vatPercent) return;
        void apply() {
          d.vatPercent = v;
          _vatOther.text = vatPresets.contains(v) ? '' : formatPercent(v).replaceAll('%', '');
        }
        // fireImmediately runs inside initState: no setState there.
        inInit ? apply() : setState(apply);
      }, fireImmediately: true);
      inInit = false;
    }
    if (_isNew && src == null) {
      // A phone shop (the owner, 2026-12-07): every new product starts as a
      // phone; the switch turned off is for this product only. Listened,
      // not read once: «Магазин телефонов» may arrive after the editor
      // opened (the app still reading the store's state). A copy opens like
      // its source instead (D-040): chips only for a name the chips wrote.
      var inInit = true;
      ref.listenManual<bool>(phoneShopProvider, (_, on) {
        if (!on || _phone || _phoneTouched) return;
        inInit ? _startAsPhone() : setState(_startAsPhone);
      }, fireImmediately: true);
      inInit = false;
    }
    if (_isNew) {
      ref.read(productsRepoProvider).suggestSku().then((s) {
        if (mounted) setState(() => _skuHint = s);
      }).catchError((_) {});
      final load = _similarLoad = SimilarCatalog.load(ref.read(productsRepoProvider).productBriefs);
      load.then((cat) {
        if (!mounted) return;
        _similarCatalog = cat;
        _runSimilar();
      }).catchError((Object e) {
        debugPrint('Similar products not loaded: $e');
      });
      for (final c in [_name, _barcode, _sku]) {
        c.addListener(_scheduleSimilar);
      }
    }
    // The name preview under the chips follows the model field.
    _name.addListener(_onNameEdited);
  }

  void _onNameEdited() {
    if (_phone && mounted) setState(() {});
  }

  /// A new product of a phone shop starts with the specs on (not a change
  /// by the user: nothing to save yet).
  void _startAsPhone() {
    _readChips(L.current);
    _phone = true;
  }

  /// A chips-written name in the field becomes model + chips.
  void _readChips(AppLocalizations l) {
    final parsed = readPhoneName(_name.text.trim(), phoneSpecLabelSets(l));
    if (parsed == null) return;
    _phoneLabels = parsed.labels;
    _specs
      ..storageGb = parsed.specs.storageGb
      ..ramGb = parsed.specs.ramGb
      ..color = parsed.specs.color
      ..otherColor = parsed.specs.otherColor;
    _otherColor.text = parsed.specs.otherColor ?? '';
    _name.text = parsed.model;
  }

  /// Turning the specs on reads a chips-written name into model + chips;
  /// turning them off puts the whole name (with memory, RAM, colour) back
  /// into the field, so nothing is lost. For this product only: the next
  /// new product of a phone shop starts with them on again.
  void _setPhone(bool on) {
    _phoneTouched = true;
    setState(() {
      if (on) {
        _readChips(context.l10n);
      } else {
        _name.text = _composedName();
        _specs
          ..storageGb = null
          ..ramGb = null
          ..color = null
          ..otherColor = null;
        _otherColor.clear();
      }
      _phone = on;
      _dirty = true;
    });
    _scheduleSimilar();
  }

  /// The name that will be saved: the typed one, or the model with the
  /// phone specs.
  String _composedName() => _phone
      ? composePhoneName(_name.text, _specs, _phoneLabels ?? phoneSpecLabels(context.l10n))
      : _name.text.trim();

  /// Re-checks the similar products after a short pause in typing (the
  /// design system checks «не на каждый символ»).
  void _scheduleSimilar() {
    if (!_isNew) return;
    _similarTimer?.cancel();
    _similarTimer = Timer(const Duration(milliseconds: 350), () {
      if (mounted) _runSimilar();
    });
  }

  void _runSimilar() {
    final cat = _similarCatalog;
    if (!_isNew || cat == null) return;
    final hits = cat.find(_composedName(), codes: [_barcode.text, _sku.text]);
    setState(() => _similar = hits);
  }

  /// «Это он» in the warning: no new product; the existing one is returned
  /// (an archived one is restored, one without a barcode gets the typed
  /// barcode).
  Future<void> _pickExisting(SimilarHit hit) async {
    if (_saving) return;
    _saving = true;
    try {
      final done = await _useExisting(hit);
      if (!done && mounted) setState(() => _saving = false);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        showError(_toastContext, e);
      }
    }
  }

  /// Returns the existing product instead of creating one; true when the
  /// editor closed. An archived one is restored; one without a barcode gets
  /// the barcode typed (scanned) for the new one. The opening stock typed
  /// for the new product is not posted anywhere, so that is asked first.
  Future<bool> _useExisting(SimilarHit hit) async {
    final l = context.l10n;
    if ((parseDecimal(_initStock.text) ?? 0) > 0) {
      final ok = await confirm(context, title: l.prodCloseUnsavedQ, message: l.prodUnsavedLost, ok: l.prodSimilarUse);
      if (!ok || !mounted) return false;
    }
    final repo = ref.read(productsRepoProvider);
    final userId = ref.read(sessionProvider)?.user.id;
    final b = hit.brief;
    final bc = _barcode.text.trim();
    final messages = <String>[];
    if (!b.active) {
      await repo.setActive([b.id], true, userId: userId);
      messages.add(l.prodSimilarRestored(b.name));
    }
    if (canLinkBarcode(hit, bc, evenArchived: true)) {
      await repo.linkBarcode(b.id, bc, userId: userId);
      messages.add(l.prodSimilarLinked(bc, b.name));
    }
    if (messages.isEmpty) messages.add(l.prodSimilarChosen(b.name));
    if (!mounted) return true;
    showSuccess(context, messages.join('. '));
    Navigator.of(context).pop(b.id);
    return true;
  }

  @override
  void dispose() {
    _similarTimer?.cancel();
    _variantFocus?.node.dispose();
    for (final c in [_name, _desc, _barcode, _sku, _minStock, _initStock, _warranty, _vatOther, _otherColor]) {
      c.dispose();
    }
    super.dispose();
  }

  void _touch() {
    if (!_dirty) setState(() => _dirty = true);
  }

  /// «Шаблон телефона»: appends the usual phone keys the description does
  /// not have yet and puts the cursor after the first one.
  void _addPhoneTemplate() {
    final l = context.l10n;
    final r = appendSpecTemplate(_desc.text, [
      l.prodTplScreen,
      l.prodTplCpu,
      l.prodTplMainCamera,
      l.prodTplFrontCamera,
      l.prodTplBattery,
      l.prodTplSim,
      l.prodTplOs,
    ]);
    if (r.cursor == null) return;
    _desc.value = TextEditingValue(text: r.text, selection: TextSelection.collapsed(offset: r.cursor!));
    setState(() => _dirty = true);
  }

  Future<void> _generateBarcode() async {
    if (_barcode.text.trim().isNotEmpty) {
      final l = context.l10n;
      final ok = await confirm(context,
          title: l.prodReplaceBarcodeQ,
          message: l.prodReplaceBarcodeMessage(_barcode.text.trim()),
          ok: l.prodReplace);
      if (!ok) return;
    }
    final String code;
    try {
      code = await ref.read(productsRepoProvider).nextStoreBarcode();
    } catch (e) {
      if (mounted) showError(_toastContext, e);
      return;
    }
    if (!mounted) return;
    setState(() {
      d.generatedBarcode = code;
      _barcode.text = code;
      _barcodeError = null;
      _dirty = true;
    });
  }

  /// Camera (single): fills the barcode and checks at once that no other
  /// product has it. A GS1 marking code (DataMatrix) is stored as its
  /// retail GTIN, which hardware scanners also read.
  Future<void> _onCameraBarcode(String raw) async {
    final gtin = gs1Gtin(raw.trim());
    final code = gtin == null ? raw.trim() : (gtin.startsWith('0') ? gtin.substring(1) : gtin);
    final l = context.l10n;
    // one phone's IMEI is not the product's barcode (the manual entry of
    // the web scanner has no camera page to refuse it)
    if (imeiDigitsOf(code) != null) {
      showError(_toastContext, l.prodBarcodeIsImei(code));
      return;
    }
    final owner = await ref.read(productsRepoProvider).barcodeOwner(code, excludeId: widget.product?.id);
    if (!mounted) return;
    setState(() {
      _barcode.text = code;
      _barcodeError = owner == null ? null : l.prodBarcodeInUseBy(owner.name);
      _dirty = true;
    });
  }

  Future<void> _addCategory() async {
    final id = await showCategoryEditDialog(context);
    if (id != null && mounted) {
      setState(() {
        d.categoryId = id;
        _dirty = true;
      });
    }
  }

  Future<void> _close() async {
    if (_dirty) {
      final l = context.l10n;
      final ok = await confirm(context,
          title: l.prodCloseUnsavedQ,
          message: l.prodUnsavedLost,
          ok: l.commonClose,
          destructive: true);
      if (!ok) return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _save() async {
    // Guard the whole flow (barcode check + confirmations), not just the
    // write: a second Ctrl+S/Enter while awaiting would create a duplicate.
    if (_saving) return;
    _saving = true;
    try {
      final saved = await _doSave();
      if (!saved && mounted) setState(() => _saving = false);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        showError(_toastContext, e);
      }
    }
  }

  /// Context for messages shown while the editor stays open.
  BuildContext get _toastContext => _scaffold.currentContext ?? context;

  /// Scrolls to the topmost invalid field, focuses it and names it in the
  /// message: with the photo block the price section starts below the fold,
  /// and a red field out of sight looked like a frozen button.
  void _revealFirstInvalid(Set<FormFieldState<Object?>> invalid) {
    final l = context.l10n;
    FormFieldState<Object?>? first;
    var firstTop = double.infinity;
    for (final f in invalid) {
      final box = f.context.findRenderObject();
      if (box is! RenderBox || !box.attached) continue;
      final top = box.localToGlobal(Offset.zero).dy;
      if (top < firstTop) {
        firstTop = top;
        first = f;
      }
    }
    if (first == null) {
      showError(_toastContext, l.prodCheckFields);
      return;
    }
    final fieldContext = first.context;
    // Jump first, then focus. An animated scroll followed by the focus was
    // overridden by the text field's own caret reveal (a minimal scroll):
    // the field stopped at the bottom edge, under the toast, with its error
    // line cut off. With the field already near the top the caret is in
    // view and that reveal does not move anything.
    Scrollable.ensureVisible(fieldContext, alignment: 0.2);
    _focusNodeIn(fieldContext)?.requestFocus();
    final label = fieldContext.findAncestorWidgetOfExactType<DdTextField>()?.label?.replaceAll('*', '').trim();
    showError(_toastContext, label == null || label.isEmpty ? l.prodCheckFields : l.prodCheckFieldNamed(label));
  }

  /// Returns true when the product was saved and the editor closed.
  Future<bool> _doSave() async {
    setState(() => _barcodeError = null);
    final l = context.l10n;
    final invalid = _form.currentState!.validateGranularly();
    if (invalid.isNotEmpty) {
      _revealFirstInvalid(invalid);
      return false;
    }
    final session = ref.read(sessionProvider);
    if (session == null) return false;
    final repo = ref.read(productsRepoProvider);
    d
      ..name = _composedName()
      ..description = _desc.text
      ..barcode = _barcode.text.trim()
      ..sku = _sku.text.trim()
      ..minStock = parseDecimal(_minStock.text) ?? 0
      ..initialStock = _isNew ? (parseDecimal(_initStock.text) ?? 0) : 0
      ..warrantyMonths = int.tryParse(_warranty.text.trim()) ?? 0;

    final bc = d.barcode!;
    if (bc.isNotEmpty) {
      final owner = await repo.barcodeOwner(bc, excludeId: widget.product?.id);
      if (owner != null) {
        if (!mounted) return false;
        setState(() => _barcodeError = l.prodBarcodeInUseBy(owner.name));
        showError(_toastContext, l.prodBarcodeAssignedTo(bc, owner.name));
        return false;
      }
    }
    if (!mounted) return false;
    // «Похоже, такой товар уже есть»: the same code or (almost) the same
    // name. Asked once per product; «Это он» returns the existing one.
    if (_isNew && _similarCatalog == null && _similarLoad != null) {
      // Saved right after opening: wait for the index instead of skipping
      // the check.
      try {
        _similarCatalog = await _similarLoad;
      } catch (_) {}
      if (!mounted) return false;
    }
    if (_isNew && _similarCatalog != null) {
      _similarTimer?.cancel();
      _runSimilar();
      final strong = [for (final h in _similar) if (h.strong && !_createdAnyway.contains(h.brief.id)) h];
      if (strong.isNotEmpty) {
        final (choice, hit) = await askSimilar(context, strong, barcode: bc);
        if (!mounted) return false;
        switch (choice) {
          case SimilarChoice.cancel:
            return false;
          case SimilarChoice.useExisting:
            return _useExisting(hit!);
          case SimilarChoice.createAnyway:
            _createdAnyway.addAll(strong.map((h) => h.brief.id));
        }
      }
    }
    if (!mounted) return false;
    final priceTouched = _isNew || d.price != widget.product!.price || d.costPrice != widget.product!.costPrice;
    if (priceTouched && session.can(Perm.viewCost) && d.costPrice > 0 && d.price < d.costPrice) {
      final ok = await confirm(context,
          title: l.prodPriceBelowCost,
          message: l.prodPriceBelowCostMessage(Money.format(d.price), Money.format(d.costPrice)),
          ok: l.commonSave);
      if (!ok || !mounted) return false;
    }
    if (priceTouched && d.price == 0) {
      final ok = await confirm(context,
          title: l.prodZeroPrice,
          message: l.prodZeroPriceMessage,
          ok: l.commonSave);
      if (!ok || !mounted) return false;
    }
    setState(() {}); // shows the progress indicator on the save button
    final id = await repo.saveProduct(d,
        existing: widget.product,
        userId: session.user.id,
        canEditPrices: _isNew || session.can(Perm.editPrices));
    var photoFailed = false;
    if (_photo != null) {
      try {
        await applyPhotoEdit(ref, id, _photo);
      } catch (e) {
        // the product is saved; only the photo failed
        debugPrint('Product photo not saved: $e');
        photoFailed = true;
      }
    }
    if (!mounted) return true;
    // These two show after the editor closes: the page's messenger (the
    // editor's own one goes away with the dialog).
    if (photoFailed) {
      // one message, no success toast on top of it
      showError(context, l.prodPhotoErrSave(d.name));
    } else {
      showSuccess(context, _isNew ? l.prodCreated(d.name) : l.prodChangesSaved);
    }
    Navigator.of(context).pop(id);
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    if (session == null) return const SizedBox.shrink();
    ref.watch(settingsProvider); // keeps Money.currency fresh
    final canPrice = _isNew || session.can(Perm.editPrices);
    final canCost = session.can(Perm.viewCost);
    final compact = context.isCompact;
    final l = context.l10n;
    final title = !_isNew
        ? l.prodEditTitle
        : widget.variant
            ? l.prodVariantTitle
            : (widget.copyOf != null ? l.prodCopyTitle : l.prodNewProduct);

    final body = Form(
      key: _form,
      onChanged: _touch,
      // Not a lazy ListView: every section stays built, so validate() sees
      // every field (a lazily skipped stock or warranty field was saved
      // unchecked) and an invalid field can be scrolled to.
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(compact ? DdSpace.s16 : DdSpace.s24, DdSpace.s20, compact ? DdSpace.s16 : DdSpace.s24, DdSpace.s8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _basicSection(),
          _pricesSection(canPrice, canCost),
          _codesSection(),
          _stockSection(),
          _extraSection(),
        ]),
      ),
    );

    final dd = context.dd;
    final c = dd.colors;
    final saveBtn = PBtn(
      onPressed: _saving ? null : _save,
      loading: _saving,
      icon: DdIcons.check,
      hotkey: compact ? null : 'Ctrl S',
      label: _isNew ? l.prodCreateProduct : l.commonSave,
    );

    // The shortcuts sit ABOVE the editor's focus scope: a mouse click outside
    // a text field (photo button, footer, blank space) and the return from
    // the native file dialog leave the focus on the scope node itself, and
    // key events only travel up from the focused node.
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): _save,
        const SingleActivator(LogicalKeyboardKey.escape): _close,
      },
      child: FocusScope(
        autofocus: true,
        child: PopScope(
        canPop: !_dirty,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _close();
        },
        child: compact
            ? Scaffold(
                key: _scaffold,
                appBar: AppBar(
                  leading: IconButton(icon: const DdIcon(DdIcons.x), tooltip: l.commonClose, onPressed: _close),
                  title: Text(title),
                ),
                body: body,
                bottomNavigationBar: DecoratedBox(
                  decoration: BoxDecoration(
                    color: c.surface,
                    border: Border(top: BorderSide(color: c.borderDefault)),
                  ),
                  child: SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s12),
                      child: SizedBox(width: double.infinity, child: saveBtn),
                    ),
                  ),
                ),
              )
            // Own messenger + transparent scaffold: a toast (check the
            // fields, barcode in use, save error) shows inside the dialog,
            // above its footer, instead of under the modal barrier.
            : ScaffoldMessenger(
                child: Scaffold(
                  key: _scaffold,
                  backgroundColor: Colors.transparent,
                  body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    DecoratedBox(
                      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.borderSubtle))),
                      child: PDialogHead(
                        icon: DdIcons.package,
                        title: title,
                        subtitle: widget.product?.name,
                        onClose: _close,
                        closeTooltip: l.prodCloseEsc,
                      ),
                    ),
                    Expanded(child: body),
                  ]),
                  bottomNavigationBar: Container(
                    padding: const EdgeInsets.symmetric(horizontal: DdSpace.s24, vertical: DdSpace.s12),
                    decoration: BoxDecoration(
                      color: c.surface2,
                      border: Border(top: BorderSide(color: c.borderDefault)),
                    ),
                    child: Row(children: [
                      Expanded(
                        child: Text(l.prodEditorShortcuts, style: dd.type.caption.copyWith(color: c.textTertiary)),
                      ),
                      PBtn(variant: DdButtonVariant.ghost, onPressed: _close, label: l.commonCancel),
                      const SizedBox(width: DdSpace.s8),
                      saveBtn,
                    ]),
                  ),
                ),
              ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- sections

  Widget _basicSection() {
    final cats = ref.watch(productCategoriesProvider).value ?? const <Category>[];
    final hasCat = d.categoryId == null || cats.any((c) => c.id == d.categoryId);
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    // «Магазин телефонов» (the platform owner's switch for this store): the
    // phone switch, its chips and «Шаблон телефона». A name written by the
    // chips keeps them anyway, and chips on keep their switch.
    final phoneShop = ref.watch(phoneShopProvider);
    final phoneSwitch = phoneShop || _namedByChips || widget.variant || _phone;
    return FormSection(title: l.prodSectionBasic, children: [
      if (widget.variant)
        Text(l.prodVariantHint,
            key: const ValueKey('variant-hint'), style: dd.type.bodySm.copyWith(color: c.textSecondary)),
      DdTextField(
        key: const ValueKey('product-name'),
        label: _phone ? l.prodPhoneModel : l.prodNameRequired,
        hint: _phone ? l.prodPhoneModelHint : null,
        controller: _name,
        // A variant starts at the memory chips (the model is the same).
        autofocus: !widget.variant,
        maxLength: 200,
        textCapitalization: TextCapitalization.sentences,
        validator: (v) => (v ?? '').trim().isEmpty ? l.prodErrEnterName : null,
        // A phone's model is followed by its chips: Enter does not save yet.
        onSubmitted: _phone ? null : (_) => _save(),
      ),
      // Right under the name, above the chips: in view while typing.
      if (_isNew && _similar.isNotEmpty)
        SimilarProductsPanel(
          hits: _similar,
          onUse: _pickExisting,
          barcode: _barcode.text.trim(),
          enabled: !_saving,
        ),
      if (phoneSwitch)
        MergeSemantics(
          child: InkWell(
            borderRadius: DdRadius.borderMd,
            onTap: () => _setPhone(!_phone),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              DdSwitch(key: const ValueKey('phone-specs-switch'), value: _phone, onChanged: _setPhone),
              const SizedBox(width: DdSpace.s12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(l.prodPhoneSpecs, style: dd.type.bodyStrong.copyWith(color: c.textPrimary)),
                  Text(l.prodPhoneSpecsHint, style: dd.type.bodySm.copyWith(color: c.textTertiary)),
                ]),
              ),
            ]),
          ),
        ),
      if (_phone)
        PhoneSpecsFields(
          specs: _specs,
          labels: _phoneLabels ?? phoneSpecLabels(l),
          otherColor: _otherColor,
          storageFocus: _variantFocus,
          preview: _composedName(),
          onChanged: () {
            setState(() => _dirty = true);
            _scheduleSimilar();
          },
        ),
      FieldRow(children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: DdField(
              label: l.commonCategory,
              child: DropdownButtonFormField<String?>(
                key: ValueKey('cat-${d.categoryId}-${cats.length}'),
                initialValue: hasCat ? d.categoryId : null,
                isExpanded: true,
                items: [
                  DropdownMenuItem(value: null, child: Text(l.prodNoCategory)),
                  for (final c in cats)
                    DropdownMenuItem(
                      value: c.id,
                      child: Row(children: [
                        CategoryDot(color: c.color),
                        const SizedBox(width: DdSpace.s8),
                        Flexible(child: Text(c.name, overflow: TextOverflow.ellipsis)),
                      ]),
                    ),
                ],
                onChanged: (v) => setState(() {
                  d.categoryId = v;
                  _dirty = true;
                }),
              ),
            ),
          ),
          const SizedBox(width: DdSpace.s4),
          // The button lines up with the control, not with the label above.
          Padding(
            padding: const EdgeInsets.only(top: DdSpace.s24),
            child: PIconBtn(icon: DdIcons.folderPlus, tooltip: l.prodNewCategory, onPressed: _addCategory),
          ),
        ]),
        DdField(
          label: l.prodUnitLabel,
          helper: Qty.isFractional(d.unit) ? l.prodFractionalHint : null,
          child: DropdownButtonFormField<String>(
            initialValue: d.unit,
            items: [
              for (final u in Qty.units) DropdownMenuItem(value: u, child: Text(_unitName(u, l))),
            ],
            onChanged: (v) => setState(() {
              d.unit = v ?? 'pcs';
              _dirty = true;
            }),
          ),
        ),
      ]),
      // «Ключ: значение» lines become the table of the printed spec card.
      DdTextField(
        label: l.prodDescription,
        controller: _desc,
        helper: l.prodDescriptionHint,
        helperMaxLines: 2,
        minLines: 1,
        maxLines: 10,
      ),
      if (phoneShop)
        Align(
          alignment: Alignment.centerLeft,
          child: PChip(
            key: const ValueKey('desc-phone-template'),
            icon: DdIcons.smartphone,
            label: l.prodPhoneTemplate,
            tooltip: l.prodPhoneTemplateTip,
            active: false,
            onTap: _addPhoneTemplate,
          ),
        ),
      ProductPhotoField(
        productId: widget.product?.id,
        edit: _photo,
        onChanged: (e) => setState(() {
          _photo = e;
          _dirty = true;
        }),
      ),
      Wrap(spacing: DdSpace.s24, runSpacing: DdSpace.s8, children: [
        _switch(l.prodActiveSwitch, d.isActive, (v) => d.isActive = v),
        _switch(l.prodFavoriteSwitch, d.isFavorite, (v) => d.isFavorite = v),
      ]),
    ]);
  }

  Widget _switch(String label, bool value, void Function(bool) set) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          DdSwitch(
              value: value,
              onChanged: (v) => setState(() {
                    set(v);
                    _dirty = true;
                  })),
          const SizedBox(width: DdSpace.s8),
          // Flexible: long labels wrap on 360px phones instead of overflowing.
          Flexible(child: Text(label, style: context.dd.type.body.copyWith(color: context.dd.colors.textPrimary))),
        ],
      );

  Widget _pricesSection(bool canPrice, bool canCost) {
    final dd = context.dd;
    final c = dd.colors;
    final margin = marginPercent(d.price, d.costPrice);
    final markup = markupPercent(d.price, d.costPrice);
    final below = canCost && d.costPrice > 0 && d.price < d.costPrice;
    final l = context.l10n;
    return FormSection(title: l.prodSectionPrices, children: [
      FieldRow(children: [
        canPrice
            ? MoneyField(
                label: l.prodRetailPriceRequired,
                initial: d.price == 0 && _isNew && widget.copyOf == null ? null : d.price,
                required: true,
                onChanged: (v) => setState(() => d.price = v ?? 0),
                onSubmitted: (_) => _save(),
              )
            : ReadOnlyField(
                label: l.prodRetailPrice,
                value: Money.format(d.price),
                helper: l.prodNoPricePerm),
        if (canCost)
          canPrice
              ? MoneyField(
                  label: l.commonCost,
                  // New product: empty like the other price fields, not a bare "0".
                  initial: d.costPrice == 0 && _isNew && widget.copyOf == null ? null : d.costPrice,
                  helper: _isNew ? l.prodCostHintNew : l.prodCostHintAvg,
                  onChanged: (v) => setState(() => d.costPrice = v ?? 0),
                  onSubmitted: (_) => _save(),
                )
              : ReadOnlyField(label: l.commonCost, value: Money.format(d.costPrice)),
        canPrice
            ? MoneyField(
                label: l.prodWholesalePrice,
                initial: d.wholesalePrice,
                onChanged: (v) => setState(() => d.wholesalePrice = v),
                onSubmitted: (_) => _save(),
              )
            : ReadOnlyField(
                label: l.prodWholesalePrice,
                value: d.wholesalePrice == null ? '—' : Money.format(d.wholesalePrice!)),
      ]),
      if (canCost)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s12),
          decoration: BoxDecoration(
            color: below ? c.dangerSubtle : c.surface2,
            borderRadius: DdRadius.borderMd,
            border: Border.all(color: below ? c.dangerBorder : c.borderSubtle),
          ),
          child: DefaultTextStyle.merge(
            style: dd.type.bodySm.copyWith(color: c.textSecondary),
            child: Wrap(spacing: DdSpace.s24, runSpacing: DdSpace.s4, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text.rich(TextSpan(children: [
                TextSpan(text: l.prodMarginColon),
                TextSpan(text: formatPercent(margin), style: dd.type.numericStrong.copyWith(color: c.textPrimary)),
              ])),
              Text.rich(TextSpan(children: [
                TextSpan(text: l.prodMarkupColon),
                TextSpan(text: formatPercent(markup), style: dd.type.numericStrong.copyWith(color: c.textPrimary)),
              ])),
              Text.rich(TextSpan(children: [
                TextSpan(text: l.prodProfitPerUnitColon),
                TextSpan(
                    text: Money.format(d.price - d.costPrice),
                    style: dd.type.numericStrong
                        .copyWith(color: d.price < d.costPrice ? c.moneyNegative : c.textPrimary)),
              ])),
              if (below)
                Row(mainAxisSize: MainAxisSize.min, children: [
                  DdIcon(DdIcons.alertTriangle, color: c.dangerText, size: DdSizesTokens.iconSm),
                  const SizedBox(width: DdSpace.s6),
                  Flexible(
                    child: Text(l.prodPriceBelowCost, style: dd.type.label.copyWith(color: c.dangerText)),
                  ),
                ]),
            ]),
          ),
        ),
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(l.prodVatIncluded, style: dd.type.label.copyWith(color: c.textSecondary)),
        const SizedBox(height: DdSpace.s8),
        Wrap(spacing: DdSpace.s8, runSpacing: DdSpace.s8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          for (final v in vatPresets)
            pChoiceChip(
              context,
              label: v == 0 ? l.prodNoVat : '${v.toStringAsFixed(0)}%',
              selected: d.vatPercent == v,
              onSelected: !canPrice
                  ? null
                  : (_) => setState(() {
                        _vatTouched = true;
                        d.vatPercent = v;
                        _vatOther.clear();
                        _dirty = true;
                      }),
            ),
          SizedBox(
            width: 110,
            child: TextFormField(
              controller: _vatOther,
              enabled: canPrice,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
              decoration: InputDecoration(
                hintText: l.prodVatOther,
                suffixText: '%',
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: DdSpace.s12, vertical: DdSpace.s8),
              ),
              validator: (v) {
                if ((v ?? '').trim().isEmpty) return null;
                final x = parseDecimal(v);
                if (x == null || x < 0 || x > 100) return '0–100';
                return null;
              },
              onChanged: (v) {
                _vatTouched = true;
                if (v.trim().isEmpty) {
                  // Cleared custom value: fall back to "без НДС" rather than
                  // keeping an invisible custom rate.
                  if (!vatPresets.contains(d.vatPercent)) setState(() => d.vatPercent = 0);
                  return;
                }
                final x = parseDecimal(v);
                if (x != null && x >= 0 && x <= 100) setState(() => d.vatPercent = x);
              },
            ),
          ),
        ]),
      ]),
    ]);
  }

  Widget _codesSection() {
    final dd = context.dd;
    final c = dd.colors;
    final bc = _barcode.text.trim();
    final l = context.l10n;
    String? bcHelper;
    var bcInvalid = false;
    if (RegExp(r'^\d{13}$').hasMatch(bc)) {
      bcInvalid = !Ean13.isValid(bc);
      bcHelper = !bcInvalid
          ? (Ean13.isInternal(bc) ? l.prodInternalEan : 'EAN-13 ✓')
          : l.prodEan13BadCheck;
    }
    return FormSection(title: l.prodSectionCodes, children: [
      FieldRow(children: [
        // Generate sits inside the field as a suffix icon: the 13-digit code
        // keeps the full field width (a text button ate ~150px on phones).
        DdTextField(
          label: l.commonBarcode,
          controller: _barcode,
          mono: true,
          hint: l.prodScanOrType,
          errorText: _barcodeError,
          helper: bcHelper,
          helperMaxLines: 2,
          helperColor: bcInvalid ? c.warningText : null,
          prefixIcon: Padding(
            padding: const EdgeInsets.all(DdSpace.s12),
            child: DdIcon(DdIcons.scan, size: DdSizesTokens.iconSm, color: c.textTertiary),
          ),
          suffixIcon: Row(mainAxisSize: MainAxisSize.min, children: [
            CameraScanButton(onCode: _onCameraBarcode, outlined: false, title: l.commonBarcode, expect: ScanExpect.barcode),
            IconButton(
              key: const ValueKey('generate-barcode'),
              tooltip: l.prodGenerateBarcode,
              onPressed: _generateBarcode,
              icon: DdIcon(DdIcons.refresh, size: DdSizesTokens.iconMd, color: c.textSecondary),
            ),
          ]),
          onChanged: (_) => setState(() => _barcodeError = null),
          validator: (v) {
            final s = (v ?? '').trim();
            if (s.length > 64) return l.prodBarcodeTooLong;
            if (s.contains(' ')) return l.prodBarcodeNoSpaces;
            return null;
          },
          onSubmitted: (_) => _save(),
        ),
        DdTextField(
          label: l.prodSkuLabel,
          controller: _sku,
          mono: true,
          hint: _skuHint == null ? null : l.prodSkuFree(_skuHint!),
          suffixIcon: _skuHint == null
              ? null
              : IconButton(
                  tooltip: l.prodSkuUse(_skuHint!),
                  icon: DdIcon(DdIcons.sparkles, size: DdSizesTokens.iconMd, color: c.textSecondary),
                  onPressed: () => setState(() {
                    _sku.text = _skuHint!;
                    _dirty = true;
                  }),
                ),
          onSubmitted: (_) => _save(),
        ),
      ]),
    ]);
  }

  Widget _stockSection() {
    final p = widget.product;
    final l = context.l10n;
    return FormSection(title: l.prodSectionStock, children: [
      Wrap(spacing: DdSpace.s24, runSpacing: DdSpace.s8, children: [
        _switch(l.prodTrackStock, d.trackStock, (v) => d.trackStock = v),
        if (d.trackStock) _switch(l.prodAllowNegative, d.allowNegativeStock, (v) => d.allowNegativeStock = v),
      ]),
      if (d.trackStock)
        FieldRow(children: [
          DdTextField(
            label: l.prodMinStock,
            controller: _minStock,
            fieldKey: const ValueKey('product-min-stock'),
            hint: '0',
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
            suffixText: Qty.unitLabel(d.unit, l),
            helper: l.prodMinStockHint,
            validator: (v) {
              final x = parseDecimal((v ?? '').isEmpty ? '0' : v);
              if (x == null || x < 0) return l.prodEnterNonNegative;
              return null;
            },
            onSubmitted: (_) => _save(),
          ),
          if (_isNew)
            DdTextField(
              label: l.prodInitialStock,
              controller: _initStock,
              fieldKey: const ValueKey('product-initial-stock'),
              hint: '0',
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
              suffixText: Qty.unitLabel(d.unit, l),
              helper: l.prodInitialStockHint,
              validator: (v) {
                final x = parseDecimal((v ?? '').isEmpty ? '0' : v);
                if (x == null || x < 0) return l.prodEnterNonNegative;
                if (!Qty.isFractional(d.unit) && x != x.roundToDouble()) return l.commonIntegerOnly;
                return null;
              },
              onSubmitted: (_) => _save(),
            )
          else
            ReadOnlyField(
              label: l.prodCurrentStock,
              value: Qty.format(p!.stockQty, p.unit, l),
              helper: l.prodCurrentStockHint,
            ),
        ]),
    ]);
  }

  Widget _extraSection() {
    final suppliers = ref.watch(productSuppliersProvider).value ?? const <Supplier>[];
    final hasSup = d.supplierId == null || suppliers.any((s) => s.id == d.supplierId);
    final l = context.l10n;
    return FormSection(title: l.prodSectionWarranty, children: [
      FieldRow(children: [
        DdTextField(
          label: l.prodWarranty,
          controller: _warranty,
          fieldKey: const ValueKey('product-warranty'),
          hint: '0',
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          suffixText: l.prodMonthsSuffix,
          helper: l.prodWarrantyHint,
          validator: (v) {
            final x = int.tryParse((v ?? '').isEmpty ? '0' : v!);
            if (x == null || x < 0 || x > 240) return l.prodWarrantyRange;
            return null;
          },
          onSubmitted: (_) => _save(),
        ),
        DdField(
          label: l.commonSupplier,
          helper: suppliers.isEmpty ? l.prodSuppliersHint : null,
          child: DropdownButtonFormField<String?>(
            key: ValueKey('sup-${suppliers.length}'),
            initialValue: hasSup ? d.supplierId : null,
            isExpanded: true,
            items: [
              DropdownMenuItem(value: null, child: Text(l.prodNotSpecified)),
              for (final s in suppliers)
                DropdownMenuItem(value: s.id, child: Text(s.name, overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (v) => setState(() {
              d.supplierId = v;
              _dirty = true;
            }),
          ),
        ),
      ]),
    ]);
  }
}

/// The text input inside the form field at [field] (a [TextFormField] or a
/// [DdTextField]/[MoneyField] around one); null for a dropdown.
FocusNode? _focusNodeIn(BuildContext field) {
  FocusNode? found;
  void visit(Element e) {
    if (found != null) return;
    final w = e.widget;
    if (w is EditableText) {
      found = w.focusNode;
      return;
    }
    e.visitChildren(visit);
  }

  (field as Element).visitChildren(visit);
  return found;
}

String _unitName(String u, AppLocalizations l) => switch (u) {
      'pcs' => l.prodUnitNamePcs,
      'kg' => l.prodUnitNameKg,
      'g' => l.prodUnitNameG,
      'l' => l.prodUnitNameL,
      'm' => l.prodUnitNameM,
      'pack' => l.prodUnitNamePack,
      _ => u,
    };
