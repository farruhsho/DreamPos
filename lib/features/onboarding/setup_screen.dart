import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/env/app_env.dart';
import '../../modules/m02_onboarding/application/store_setup.dart';
import '../../core/money.dart';
import '../../core/providers.dart';
import '../../modules/m01_tenancy/domain/settings_logic.dart' show newStoreSettings;
import '../../modules/m03_access/domain/pin.dart';
import '../../core/design/design.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../settings/sync_widgets.dart' show syncConnectedProvider, syncHasBusinessDataProvider, syncJoinAbortedProvider;
import 'package:go_router/go_router.dart';

import '../../app/routes.dart' show AppRoutes;
import '../../app/store_profiles_ui.dart' show StoreAddButton, StoreReturnButton;
import 'setup_join.dart';
import '../../modules/m22_data/application/providers.dart';

/// First-run wizard: store → currency → owner account → finish.
class SetupScreen extends ConsumerStatefulWidget {
  const SetupScreen({super.key});
  @override
  ConsumerState<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends ConsumerState<SetupScreen> {
  int _step = 0;
  final _storeKey = GlobalKey<FormState>();
  final _ownerKey = GlobalKey<FormState>();
  final _store = TextEditingController();
  final _address = TextEditingController();
  final _phone = TextEditingController();
  final _taxId = TextEditingController();
  final _owner = TextEditingController();
  final _pin = TextEditingController();
  final _pin2 = TextEditingController();
  CurrencyConfig _currency = CurrencyConfig.presets.first;
  bool _demo = false;
  bool _busy = false;

  /// «Подключиться к существующему магазину» instead of creating a store.
  bool _joining = false;

  Future<void> _finish() async {
    // a second Enter / click while the store is being created
    if (_busy) return;
    setState(() => _busy = true);
    final db = ref.read(databaseProvider);
    try {
      // A connected database belongs to its store: creating a local store
      // here would push a second owner and these settings to every register.
      if (await ref.read(syncServiceProvider).isConnected()) {
        ref.invalidate(syncConnectedProvider);
        return;
      }
      // a production build never seeds demo data (pilot, owner decision 2026-12-01)
      final demo = _demo && ref.read(appEnvProvider).environment != AppEnvironment.prod;
      final s = <String, String>{
        'store_name': _store.text.trim(),
        'store_address': _address.text.trim(),
        'store_phone': _phone.text.trim(),
        'store_tax_id': _taxId.text.trim(),
        'currency_code': _currency.code,
        'currency_symbol': _currency.symbol,
        'currency_decimals': '${_currency.decimals}',
        'currency_symbol_before': _currency.symbolBefore ? '1' : '0',
        'require_shift': '1',
        'allow_negative_stock': '0',
        'return_days': '14',
        'loyalty_enabled': '0',
        'loyalty_earn_percent': '2',
        'loyalty_max_redeem_percent': '50',
        'receipt_footer': L.current.setupDefaultReceiptFooter,
        // receipts start in the language chosen in the wizard (footer matches)
        'receipt_locale': L.current.localeName,
        'demo_mode': demo ? '1' : '0',
        // A new store signs in through employee tiles (UR §7.1 ПР-U07).
        ...newStoreSettings,
      };
      // one transaction: a failure (a taken PIN, a full disk) leaves nothing
      // behind, so the next try does not add a second owner or catalog
      final user = await createLocalStore(db,
          ownerName: _owner.text, pin: _pin.text, settings: s, currency: _currency, demo: demo);
      Money.currency = _currency;
      ref.read(sessionProvider.notifier).login(user);
      ref.invalidate(setupDoneProvider);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _next() {
    if (_busy) return;
    if (_step == 0 && !_storeKey.currentState!.validate()) return;
    if (_step == 2) {
      if (!_ownerKey.currentState!.validate()) return;
      _finish();
      return;
    }
    setState(() => _step++);
  }

  // Look: the onboarding wizard `au-wiz` (ONB-01-company, ONB-04-currency,
  // ONB-06-owner-pin): side column with progress and steps on a desktop,
  // breadcrumbs, step head, the step card and a footer bar. Joining an
  // existing store uses the `au-frame` of AUTH-03 (bar + centred card).
  final _joinKey = GlobalKey<SetupJoinPanelState>();

  /// «Отключиться от магазина» after an interrupted join: back to the start
  /// (or, with downloaded data left, to the join panel).
  void _onJoinAborted() {
    if (mounted) setState(() => _joining = false);
  }

  @override
  Widget build(BuildContext context) {
    final connected = ref.watch(syncConnectedProvider).value ?? false;
    // An interrupted join that was disconnected: only that store can be
    // joined again (no local store on top of the rows already pulled).
    final leftover = !connected && (ref.watch(syncJoinAbortedProvider).value ?? false);
    final Widget page;
    if (connected) {
      page = _joinFrame(context, SetupJoinPanel(resume: true, onBack: () {}, onAborted: _onJoinAborted));
    } else if (leftover) {
      // R4: when that store cannot be joined again (deleted, access lost),
      // the platform console and «Добавить магазин» (a new store in its own
      // folder; the rows already pulled stay in theirs) are the way out.
      page = _joinFrame(context, SetupJoinPanel(canCreate: false, onBack: () {}),
          extra: [const StoreAddButton(), _platformLink()]);
    } else if (_joining) {
      page = _joinFrame(context, SetupJoinPanel(key: _joinKey, onBack: () => setState(() => _joining = false)));
    } else {
      page = _wizard(context);
    }
    // Android back (R4): previous step / back from «Подключиться»; on the
    // first step it closes the app as usual.
    return PopScope(
      canPop: connected || leftover || (!_joining && _step == 0),
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_joining) {
          _joinKey.currentState?.handleBack();
        } else if (_step > 0 && !_busy) {
          setState(() => _step--);
        }
      },
      child: page,
    );
  }

  Widget _wizard(BuildContext context) {
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    final layout = DdLayout.of(context);
    final phone = layout.isPhone;
    final desktop = layout.atLeast(DdLayout.desktop);
    final names = _stepNames(l);
    final leads = [l.setupIntro, l.setupStepCurrencySub, l.setupStepOwnerSub];

    final stepHead = Padding(
      padding: const EdgeInsets.only(bottom: DdSpace.s24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l.setupStepOf('${_step + 1}', '${_steps.length}'),
            style: dd.type.caption.copyWith(color: c.primaryText, fontWeight: FontWeight.w600),
          ),
          if (phone) ...[const SizedBox(height: DdSpace.s8), _Progress(step: _step, total: _steps.length)],
          const SizedBox(height: DdSpace.s6),
          Semantics(
            header: true,
            child: Text(
              names[_step],
              style: (phone ? dd.type.heading2 : dd.type.heading1).copyWith(color: c.textPrimary),
            ),
          ),
          const SizedBox(height: DdSpace.s6),
          Text(leads[_step], style: dd.type.body.copyWith(color: c.textSecondary)),
        ],
      ),
    );

    final card = DdCard(
      padding: EdgeInsets.all(phone ? DdSpace.s20 : DdSpace.s24),
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 200),
        child: switch (_step) {
          0 => _storeStep(),
          1 => _currencyStep(),
          _ => _ownerStep(),
        },
      ),
    );

    final bodyPadding = phone
        ? const EdgeInsets.all(DdSpace.s16)
        : desktop
        ? const EdgeInsets.fromLTRB(DdSpace.s40, DdSpace.s32, DdSpace.s40, DdSpace.s40)
        : const EdgeInsets.all(DdSpace.s24);

    final main = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _topBar(context, names[_step]),
        Expanded(
          child: SingleChildScrollView(
            padding: bodyPadding,
            child: Align(
              alignment: desktop ? Alignment.topLeft : Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: DdSizesTokens.formMax),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!phone && !desktop) ...[_Steps(step: _step, names: names), const SizedBox(height: DdSpace.s24)],
                    stepHead,
                    card,
                    if (_step == 0 && _canJoin()) _joinOffer(),
                    if (_step == 0) _platformLink(),
                    // R5b: a store added on this device can go back to the
                    // store it was added from (exit path).
                    if (_step == 0) StoreReturnButton(enabled: !_busy),
                  ],
                ),
              ),
            ),
          ),
        ),
        _footer(context),
      ],
    );

    return Scaffold(
      backgroundColor: c.canvas,
      body: SafeArea(
        child: desktop
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _WizardSide(step: _step, names: names, subs: _stepSubs(l)),
                  Expanded(child: main),
                ],
              )
            : main,
      ),
    );
  }

  static const _steps = [0, 1, 2];

  List<String> _stepNames(AppLocalizations l) => [l.setupStepStore, l.setupStepCurrency, l.setupStepOwner];
  List<String> _stepSubs(AppLocalizations l) => [l.setupStepStoreSub, l.setupStepCurrencySub, l.setupStepOwnerSub];

  /// Topbar of the wizard: «Добро пожаловать в DreamPOS › step» (only the
  /// welcome on a phone).
  Widget _topBar(BuildContext context, String step) {
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    final phone = DdLayout.of(context).isPhone;
    return Container(
      height: DdSizesTokens.topbarHeight,
      padding: EdgeInsets.symmetric(horizontal: phone ? DdSpace.s16 : DdSpace.s24),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(bottom: BorderSide(color: c.borderDefault)),
      ),
      child: Row(
        children: [
          Flexible(
            child: Text(
              l.setupWelcome,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: phone
                  ? dd.type.heading3.copyWith(color: c.textPrimary)
                  : dd.type.body.copyWith(color: c.textSecondary),
            ),
          ),
          if (!phone) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: DdSpace.s8),
              child: DdIcon(DdIcons.chevronRight, size: DdSizesTokens.iconSm, color: c.textTertiary),
            ),
            Text(step, style: dd.type.bodyStrong.copyWith(color: c.textPrimary)),
          ],
        ],
      ),
    );
  }

  /// `au-wiz__foot`: Back on the left, Next / Start on the right.
  Widget _footer(BuildContext context) {
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    final layout = DdLayout.of(context);
    final phone = layout.isPhone;
    final back = OutlinedButton.icon(
      onPressed: _busy ? null : () => setState(() => _step--),
      icon: const DdIcon(DdIcons.arrowLeft),
      label: Text(l.commonBack),
    );
    final next = FilledButton.icon(
      onPressed: _busy ? null : _next,
      style: FilledButton.styleFrom(minimumSize: Size(112, dd.sizes.controlDefault)),
      iconAlignment: IconAlignment.end,
      icon: _busy
          ? const SizedBox.square(dimension: DdSizesTokens.iconSm, child: CircularProgressIndicator(strokeWidth: 2))
          : const DdIcon(DdIcons.arrowRight),
      label: Text(_step == 2 ? l.setupStart : l.commonNext),
    );
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: phone ? DdSpace.s16 : (layout.atLeast(DdLayout.desktop) ? DdSpace.s40 : DdSpace.s24),
        vertical: DdSpace.s12,
      ),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(top: BorderSide(color: c.borderDefault)),
      ),
      child: phone
          ? Row(
              children: [
                if (_step > 0) ...[Expanded(child: back), const SizedBox(width: DdSpace.s8)],
                Expanded(flex: 2, child: next),
              ],
            )
          : Row(children: [if (_step > 0) back, const Spacer(), next]),
    );
  }

  /// `au-frame`: the DreamPOS bar and a centred card holding [panel].
  Widget _joinFrame(BuildContext context, Widget panel, {List<Widget> extra = const []}) {
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    final phone = DdLayout.of(context).isPhone;
    return Scaffold(
      backgroundColor: c.canvas,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              height: DdSizesTokens.topbarHeight,
              padding: EdgeInsets.symmetric(horizontal: phone ? DdSpace.s16 : DdSpace.s32),
              decoration: BoxDecoration(
                color: c.surface,
                border: Border(bottom: BorderSide(color: c.borderDefault)),
              ),
              child: Row(
                children: [
                  if (!phone) ...[
                    const _Brand(),
                    Container(
                      width: 1,
                      height: DdSizesTokens.iconLg,
                      margin: const EdgeInsets.symmetric(horizontal: DdSpace.s16),
                      color: c.borderDefault,
                    ),
                  ],
                  Flexible(
                    child: Text(
                      l.setupWelcome,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: (phone ? dd.type.heading3 : dd.type.bodyStrong).copyWith(color: c.textPrimary),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: EdgeInsets.symmetric(
                  horizontal: phone ? DdSpace.s16 : DdSpace.s24,
                  vertical: phone ? DdSpace.s16 : DdSpace.s40,
                ),
                child: Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: DdSizesTokens.dialogMd),
                    child: Container(
                      padding: phone
                          ? const EdgeInsets.symmetric(horizontal: DdSpace.s20, vertical: DdSpace.s24)
                          : const EdgeInsets.fromLTRB(DdSpace.s40, DdSpace.s32, DdSpace.s40, DdSpace.s40),
                      decoration: BoxDecoration(
                        color: c.surface,
                        borderRadius: phone ? DdRadius.borderLg : DdRadius.borderXl,
                        border: Border.all(color: c.borderDefault),
                        boxShadow: phone ? null : dd.shadows.sm,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [panel, ...extra, const StoreReturnButton()],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Joining is offered only on a fresh, empty database with a transport.
  bool _canJoin() =>
      ref.watch(syncTransportFactoryProvider) != null && ref.watch(syncHasBusinessDataProvider).value == false;

  /// «или» and «Подключиться к существующему магазину» under the first step.
  Widget _joinOffer() {
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    final caption = dd.type.caption.copyWith(color: c.textTertiary);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: DdSpace.s24),
        Row(
          children: [
            Expanded(child: Divider(color: c.borderSubtle, height: 1)),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: DdSpace.s12),
              child: Text(l.setupOr, style: caption),
            ),
            Expanded(child: Divider(color: c.borderSubtle, height: 1)),
          ],
        ),
        const SizedBox(height: DdSpace.s16),
        OutlinedButton.icon(
          key: const ValueKey('setup-join'),
          onPressed: _busy ? null : () => setState(() => _joining = true),
          style: OutlinedButton.styleFrom(minimumSize: const Size(0, DdSizesTokens.controlLg)),
          icon: const DdIcon(DdIcons.download),
          label: Text(l.setupJoinStore, textAlign: TextAlign.center),
        ),
        const SizedBox(height: DdSpace.s8),
        Text(l.setupJoinStoreHint, textAlign: TextAlign.center, style: caption),
      ],
    );
  }

  /// R4: the platform owner can open the console on a fresh install (a new
  /// laptop) without creating a store first.
  Widget _platformLink() {
    final dd = context.dd;
    return Padding(
      padding: const EdgeInsets.only(top: DdSpace.s16),
      child: Center(
        child: TextButton.icon(
          key: const ValueKey('setup-platform'),
          // The route, not features/platform (features stay isolated, SA §2.7).
          onPressed: _busy ? null : () => context.push(AppRoutes.platform),
          icon: const DdIcon(DdIcons.shieldCheck, size: DdSizesTokens.iconSm),
          label: Text(context.l10n.platformEntryLink),
          style: TextButton.styleFrom(foregroundColor: dd.colors.textSecondary, textStyle: dd.type.bodySm),
        ),
      ),
    );
  }

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(bottom: DdSpace.s8),
    child: Text(text, style: context.dd.type.label.copyWith(color: context.dd.colors.textPrimary)),
  );

  Widget _storeStep() {
    final l = context.l10n;
    final phone = DdLayout.of(context).isPhone;
    final phoneField = DdTextField(controller: _phone, keyboardType: TextInputType.phone, label: l.commonPhone);
    final taxField = DdTextField(controller: _taxId, label: l.setupTaxId, mono: true);
    return Form(
      key: _storeKey,
      child: Column(
        key: const ValueKey(0),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _label(l.coreUiLanguage),
          const UiLanguagePicker(),
          const SizedBox(height: DdSpace.s20),
          DdTextField(
            controller: _store,
            autofocus: true,
            label: l.setupStoreName,
            validator: (v) => (v ?? '').trim().isEmpty ? l.setupEnterStoreName : null,
          ),
          const SizedBox(height: DdSpace.s16),
          DdTextField(controller: _address, label: l.commonAddress),
          const SizedBox(height: DdSpace.s16),
          if (phone) ...[
            phoneField,
            const SizedBox(height: DdSpace.s16),
            taxField,
          ] else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: phoneField),
                const SizedBox(width: DdSpace.s16),
                Expanded(child: taxField),
              ],
            ),
        ],
      ),
    );
  }

  Widget _currencyStep() {
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    return Column(
      key: const ValueKey(1),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _label(l.setupCurrency),
        Wrap(
          spacing: DdSpace.s8,
          runSpacing: DdSpace.s8,
          children: [
            for (final cur in CurrencyConfig.presets)
              ChoiceChip(
                label: Text('${cur.code} · ${cur.symbol}'),
                selected: _currency.code == cur.code,
                showCheckmark: false,
                onSelected: (_) => setState(() => _currency = cur),
              ),
          ],
        ),
        const SizedBox(height: DdSpace.s20),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s12),
          decoration: BoxDecoration(
            color: c.surface2,
            borderRadius: DdRadius.borderMd,
            border: Border.all(color: c.borderSubtle),
          ),
          child: Text(
            l.setupCurrencyExample(Money.format(1234500 * _currency.factor ~/ 1, c: _currency)),
            style: dd.type.numericStrong.copyWith(color: c.textPrimary),
          ),
        ),
        const SizedBox(height: DdSpace.s16),
        DdBanner(variant: DdBannerVariant.warning, message: l.setupCurrencyWarning),
      ],
    );
  }

  Widget _ownerStep() {
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    final phone = DdLayout.of(context).isPhone;
    final keyIcon = Center(
      widthFactor: 1,
      heightFactor: 1,
      child: DdIcon(DdIcons.key, size: DdSizesTokens.iconSm, color: c.textTertiary),
    );
    final pin = DdTextField(
      controller: _pin,
      obscureText: true,
      keyboardType: TextInputType.number,
      maxLength: 8,
      label: l.setupPin,
      counterText: '',
      prefixIcon: keyIcon,
      mono: true,
      validator: (v) => PinHasher.validate(v ?? ''),
    );
    final pin2 = DdTextField(
      controller: _pin2,
      obscureText: true,
      keyboardType: TextInputType.number,
      maxLength: 8,
      label: l.setupPinRepeat,
      counterText: '',
      prefixIcon: keyIcon,
      mono: true,
      validator: (v) => v != _pin.text ? l.setupPinMismatch : null,
    );
    return Form(
      key: _ownerKey,
      child: Column(
        key: const ValueKey(2),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DdTextField(
            controller: _owner,
            autofocus: true,
            label: l.setupOwnerName,
            validator: (v) => (v ?? '').trim().isEmpty ? l.commonEnterName : null,
          ),
          const SizedBox(height: DdSpace.s16),
          if (phone) ...[
            pin,
            const SizedBox(height: DdSpace.s16),
            pin2,
          ] else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: pin),
                const SizedBox(width: DdSpace.s12),
                Expanded(child: pin2),
              ],
            ),
          // `au-inset`: the demo data choice; never in a production build
          // (a real shop starts empty, owner decision 2026-12-01).
          if (ref.watch(appEnvProvider).environment != AppEnvironment.prod) ...[
            const SizedBox(height: DdSpace.s16),
            Container(
              decoration: BoxDecoration(
                color: c.surface2,
                borderRadius: DdRadius.borderMd,
                border: Border.all(color: c.borderSubtle),
              ),
              padding: const EdgeInsets.symmetric(horizontal: DdSpace.s8, vertical: DdSpace.s4),
              child: CheckboxListTile(
                value: _demo,
                onChanged: (v) => setState(() => _demo = v ?? false),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(l.setupDemo, style: dd.type.bodyStrong.copyWith(color: c.textPrimary)),
                subtitle: Text(l.setupDemoHint, style: dd.type.bodySm.copyWith(color: c.textSecondary)),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The product mark and the «DreamPOS / by Dream Dev» wordmark.
class _Brand extends StatelessWidget {
  const _Brand({this.sub = 'by Dream Dev'});
  final String sub;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const DdBrandMark(key: ValueKey('setup-brand-mark'), size: DdSizesTokens.avatarMd),
        const SizedBox(width: DdSpace.s12),
        Flexible(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('DreamPOS',
                  maxLines: 1, style: dd.type.heading3.copyWith(color: dd.colors.textPrimary, height: 1.2)),
              Text(sub,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: dd.type.caption.copyWith(color: dd.colors.textTertiary)),
            ],
          ),
        ),
      ],
    );
  }
}

/// Thin progress bar of the wizard (4 px, `primary` on `surface-3`).
class _Progress extends StatelessWidget {
  const _Progress({required this.step, required this.total});
  final int step;
  final int total;

  @override
  Widget build(BuildContext context) {
    final c = context.dd.colors;
    return ClipRRect(
      borderRadius: DdRadius.borderFull,
      child: LinearProgressIndicator(
        value: step / total,
        minHeight: DdSpace.s4,
        color: c.primary,
        backgroundColor: c.surface3,
      ),
    );
  }
}

/// Step marker (24): done = check on primary, current = primary ring with
/// the number, future = border with the number.
class _Marker extends StatelessWidget {
  const _Marker({required this.index, required this.step});
  final int index;
  final int step;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final done = index < step;
    final current = index == step;
    return Container(
      width: DdSizesTokens.avatarSm,
      height: DdSizesTokens.avatarSm,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: done ? c.primary : c.surface,
        shape: BoxShape.circle,
        border: done ? null : Border.all(color: current ? c.primary : c.borderDefault, width: current ? 1.5 : 1),
      ),
      child: done
          ? DdIcon(DdIcons.check, size: DdSizesTokens.iconXs, color: c.onPrimary, strokeWidth: 2.5)
          : Text(
              '${index + 1}',
              style: dd.type.caption.copyWith(
                color: current ? c.primaryText : c.textTertiary,
                fontWeight: FontWeight.w600,
              ),
            ),
    );
  }
}

/// `au-wiz__side`: brand, progress and the step list (not clickable).
class _WizardSide extends StatelessWidget {
  const _WizardSide({required this.step, required this.names, required this.subs});
  final int step;
  final List<String> names;
  final List<String> subs;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    final percent = (step / names.length * 100).round();
    return Container(
      width: 288,
      padding: const EdgeInsets.symmetric(horizontal: DdSpace.s12, vertical: DdSpace.s16),
      decoration: BoxDecoration(
        color: c.surface2,
        border: Border(right: BorderSide(color: c.borderDefault)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: DdSpace.s8),
            child: _Brand(sub: l.setupWizardTitle),
          ),
          const SizedBox(height: DdSpace.s20),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: DdSpace.s8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        l.setupStepOf('${step + 1}', '${names.length}'),
                        style: dd.type.bodyStrong.copyWith(color: c.textPrimary),
                      ),
                    ),
                    Text('$percent %', style: dd.type.numeric.copyWith(color: c.textTertiary)),
                  ],
                ),
                const SizedBox(height: DdSpace.s8),
                _Progress(step: step, total: names.length),
              ],
            ),
          ),
          const SizedBox(height: DdSpace.s20),
          for (var i = 0; i < names.length; i++) ...[
            if (i > 0) const SizedBox(height: DdSpace.s2),
            Container(
              constraints: const BoxConstraints(minHeight: DdSizesTokens.rowPos),
              padding: const EdgeInsets.symmetric(horizontal: DdSpace.s8, vertical: DdSpace.s6),
              decoration: i == step
                  ? BoxDecoration(
                      color: c.surface,
                      borderRadius: DdRadius.borderMd,
                      border: Border.all(color: c.borderDefault),
                      boxShadow: dd.shadows.xs,
                    )
                  : null,
              child: Row(
                children: [
                  _Marker(index: i, step: step),
                  const SizedBox(width: DdSpace.s12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          names[i],
                          style: dd.type.body.copyWith(
                            color: i <= step ? c.textPrimary : c.textSecondary,
                            fontWeight: i == step ? FontWeight.w600 : FontWeight.w500,
                          ),
                        ),
                        Text(subs[i], style: dd.type.caption.copyWith(color: c.textTertiary)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Horizontal step header of the wizard on a tablet.
class _Steps extends StatelessWidget {
  const _Steps({required this.step, required this.names});
  final int step;
  final List<String> names;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    return Row(
      children: [
        for (var i = 0; i < names.length; i++) ...[
          _Marker(index: i, step: step),
          const SizedBox(width: DdSpace.s8),
          Text(
            names[i],
            style: dd.type.label.copyWith(
              color: i <= step ? c.textPrimary : c.textTertiary,
              fontWeight: i == step ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
          if (i < names.length - 1)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: DdSpace.s12),
                child: Divider(color: i < step ? c.primary : c.borderDefault, height: 1),
              ),
            ),
        ],
      ],
    );
  }
}
