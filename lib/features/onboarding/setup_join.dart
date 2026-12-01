// Setup wizard, first step: «Подключиться к существующему магазину» (D-025,
// spec §10). A fresh install signs in to the cloud (or registers the owner
// account there: «Нет аккаунта? Зарегистрироваться»), picks a store, registers
// as the next register, pulls everything (users included) and lands on the
// login screen. Only offered for an empty database. When a join was
// interrupted (network, app closed) the wizard reopens this panel in its
// «resume» state: the database is already connected, so only the download is
// repeated.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../modules/m22_data/data/sync_service.dart';
import '../../modules/m22_data/data/transport.dart';
import '../../core/design/design.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../settings/sync_widgets.dart';
import '../../modules/m22_data/application/providers.dart';

class SetupJoinPanel extends ConsumerStatefulWidget {
  const SetupJoinPanel({super.key, required this.onBack, this.resume = false, this.canCreate = true, this.onAborted});

  /// Back to creating a new local store.
  final VoidCallback onBack;

  /// The database is already connected (an earlier join did not finish):
  /// «Повторить загрузку», or «Отключиться от магазина» ([onAborted]);
  /// never back to a local store.
  final bool resume;

  /// False when an interrupted join left store data on this device (it was
  /// disconnected with «Отключиться от магазина»): a new local store must
  /// not be created on top of it, only the join can be repeated.
  final bool canCreate;

  /// Called after «Отключиться от магазина» in the resume state.
  final VoidCallback? onAborted;

  @override
  ConsumerState<SetupJoinPanel> createState() => SetupJoinPanelState();
}

class SetupJoinPanelState extends ConsumerState<SetupJoinPanel> {
  String? _email;

  /// The account was just registered here (it has no stores yet).
  bool _newAccount = false;
  AsyncValue<List<StoreInfo>> _stores = const AsyncLoading();
  String? _storeId;
  bool _busy = false;
  Object? _error;

  /// Connected, but the first download failed: retry with syncNow.
  late bool _partial = widget.resume;

  /// Resuming needs a new sign-in (the stored session was rejected).
  bool _needSignIn = false;

  /// The sign-in form is signing in or registering (no way back meanwhile:
  /// the account would be created behind the closed panel).
  bool _authBusy = false;

  /// The sign-in form shows registration (its banner replaces the intro).
  bool _registerMode = false;

  /// Just registered and the account has no stores: nothing to join, the
  /// only way on is a new local store.
  bool get _newAccountWithoutStores {
    if (_stores case AsyncData(:final value)) return _newAccount && value.isEmpty;
    return false;
  }

  void _onAuthBusy(bool v) {
    if (mounted && v != _authBusy) setState(() => _authBusy = v);
  }

  void _onRegisterMode(bool v) {
    if (mounted && v != _registerMode) setState(() => _registerMode = v);
  }

  SyncService get _svc => ref.read(syncServiceProvider);

  /// Whether «Создать новый магазин» (and the Android back button) may leave
  /// the panel now.
  bool get _canGoBack => widget.canCreate && !_busy && !_partial && !_authBusy;

  /// Android back: same as the back link. Returns true when handled.
  bool handleBack() {
    if (!_canGoBack) return false;
    widget.onBack();
    return true;
  }

  /// «Сменить аккаунт»: back to the sign-in form (a wrong account, or an
  /// account without access to the store).
  void _switchAccount() {
    if (_busy || _partial) return;
    setState(() {
      _email = null;
      _newAccount = false;
      _storeId = null;
      _stores = const AsyncLoading();
      _error = null;
    });
  }

  /// «Отключиться от магазина» while the first download keeps failing: the
  /// device leaves the store (data already downloaded stays here, nothing
  /// is deleted) and the wizard returns to the join step.
  Future<void> _abort() async {
    if (_busy) return;
    final l = context.l10n;
    final ok = await confirm(context,
        title: l.setupJoinAbortQ, message: l.setupJoinAbortMessage, ok: l.setupJoinAbort, destructive: true);
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      await _svc.abortJoin();
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        showError(context, e);
      }
      return;
    }
    if (!mounted) return;
    ref.invalidate(syncConnectedProvider);
    ref.invalidate(syncJoinAbortedProvider);
    ref.invalidate(syncHasBusinessDataProvider);
    widget.onAborted?.call();
  }

  Future<void> _signIn(SyncEndpoint endpoint, String email, String password) async {
    final s = await _svc.signIn(endpoint: endpoint, email: email, password: password);
    await _signedIn(s);
  }

  Future<void> _signUp(SyncEndpoint endpoint, String email, String password) async {
    final s = await _svc.signUp(endpoint: endpoint, email: email, password: password);
    await _signedIn(s, newAccount: true);
  }

  Future<void> _signedIn(SyncSession s, {bool newAccount = false}) async {
    if (!mounted) return;
    setState(() {
      _email = s.email;
      _newAccount = newAccount;
      _needSignIn = false;
    });
    if (_partial) {
      await _join();
    } else {
      unawaited(_loadStores());
    }
  }

  Future<void> _loadStores() async {
    setState(() => _stores = const AsyncLoading());
    try {
      final list = await _svc.listStores();
      if (!mounted) return;
      setState(() {
        _stores = AsyncData(list);
        if (list.length == 1) _storeId = list.first.id;
      });
    } catch (e, st) {
      if (mounted) setState(() => _stores = AsyncError(e, st));
    }
  }

  Future<void> _join() async {
    if (_busy || (_storeId == null && !_partial)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_partial) {
        await _svc.syncNow();
      } else {
        await _svc.joinStore(_storeId!);
      }
      if (!mounted) return;
      showSuccess(context, context.l10n.setupJoinDone);
      // setup_done was set by the engine after the full download: the router
      // now goes to the PIN login (users came from the cloud).
      ref.invalidate(setupDoneProvider);
    } catch (e) {
      final connected = await _svc.isConnected().catchError((_) => false);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e;
        _partial = connected;
        _needSignIn = connected &&
            e is SyncException &&
            (e.kind == SyncErrorKind.auth || e.kind == SyncErrorKind.notSignedIn);
      });
    }
  }

  // Look: the `au-card` of AUTH-03-sign-in (back link, head, sign-in form),
  // AUTH-08 store choice, AUTH-11 download / interrupted download. The
  // SetupScreen draws the frame (bar and card) around this panel.

  Widget _head(BuildContext context, {bool intro = true}) {
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    final phone = DdLayout.of(context).isPhone;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(l.coreUiLanguage, style: dd.type.label.copyWith(color: c.textPrimary)),
        const SizedBox(height: DdSpace.s8),
        const UiLanguagePicker(),
        const SizedBox(height: DdSpace.s24),
        Semantics(
          header: true,
          child: Text(l.setupJoinTitle,
              style: (phone ? dd.type.heading2 : dd.type.heading1).copyWith(color: c.textPrimary)),
        ),
        if (intro) ...[
          const SizedBox(height: DdSpace.s6),
          Text(l.setupJoinIntro,
              key: const ValueKey('setup-join-intro'), style: dd.type.body.copyWith(color: c.textSecondary)),
        ],
        const SizedBox(height: DdSpace.s24),
      ],
    );
  }

  /// Inline error (`dd-banner--danger`), keyed like the old SyncErrorBox.
  Widget _errorBanner(Object e) =>
      DdBanner(key: const ValueKey('sync-error'), variant: DdBannerVariant.danger, message: errorText(e));

  Widget _submit({required VoidCallback? onPressed, required String label}) {
    final button = FilledButton.icon(
      key: const ValueKey('setup-join-submit'),
      onPressed: onPressed,
      style: FilledButton.styleFrom(minimumSize: const Size(0, DdSizesTokens.controlLg)),
      icon: const DdIcon(DdIcons.download),
      label: Text(label),
    );
    if (DdLayout.of(context).isPhone) return button;
    return Align(alignment: AlignmentDirectional.centerEnd, child: button);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    final prefill = ref.watch(syncPrefillProvider);
    final signedIn = _email != null;
    if (_partial && (widget.resume || _needSignIn)) return _resumeView(context, prefill);
    final noStores = signedIn && _newAccountWithoutStores;
    return Column(
      key: const ValueKey('setup-join-panel'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!widget.canCreate) ...[
          DdBanner(
            key: const ValueKey('setup-join-leftover'),
            variant: DdBannerVariant.warning,
            message: l.setupJoinLeftover,
          ),
          const SizedBox(height: DdSpace.s16),
        ] else if (!noStores) ...[
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              key: const ValueKey('setup-join-back'),
              // Once connected the database belongs to the store: no way back.
              // Not while signing in / registering either.
              onPressed: _canGoBack ? widget.onBack : null,
              style: TextButton.styleFrom(
                foregroundColor: c.textSecondary,
                minimumSize: const Size(0, DdSizesTokens.controlSm),
                padding: const EdgeInsets.symmetric(horizontal: DdSpace.s8),
              ),
              icon: const DdIcon(DdIcons.arrowLeft, size: DdSizesTokens.iconSm),
              label: Text(l.setupJoinNewStore),
            ),
          ),
          const SizedBox(height: DdSpace.s16),
        ],
        // Registration has its own intro (what the wizard does next); the
        // join intro («войдите и выберите магазин») would contradict it.
        // (also after the registration: the new account has nothing to pick).
        _head(context, intro: !_registerMode && !noStores),
        if (!signedIn)
          switch (prefill) {
            AsyncData(:final value) => SyncSignInForm(
                prefill: value,
                onSignIn: _signIn,
                onSignUp: _signUp,
                authSwitch: SyncAuthSwitch.link,
                signUpIntro: l.setupJoinSignUpIntro,
                onBusyChanged: _onAuthBusy,
                onRegisterChanged: _onRegisterMode,
              ),
            AsyncError() => SyncSignInForm(
                onSignIn: _signIn,
                onSignUp: _signUp,
                authSwitch: SyncAuthSwitch.link,
                signUpIntro: l.setupJoinSignUpIntro,
                onBusyChanged: _onAuthBusy,
                onRegisterChanged: _onRegisterMode,
              ),
            _ => const Center(
                child: SizedBox.square(
                    dimension: DdSizesTokens.iconLg, child: CircularProgressIndicator(strokeWidth: 2.5)),
              ),
          }
        else ...[
          Row(
            children: [
              DdIcon(DdIcons.checkCircle, color: c.successText, size: DdSizesTokens.iconMd),
              const SizedBox(width: DdSpace.s8),
              Expanded(
                child: Text(
                  _newAccount ? l.syncAccountCreated(_email!) : l.syncSignedInAs(_email!),
                  key: const ValueKey('sync-signed-in-as'),
                  style: dd.type.body.copyWith(color: c.textPrimary),
                ),
              ),
              TextButton(
                key: const ValueKey('setup-join-switch-account'),
                onPressed: _busy || _partial ? null : _switchAccount,
                child: Text(l.setupJoinSwitchAccount),
              ),
            ],
          ),
          const SizedBox(height: DdSpace.s16),
          if (noStores) ...[
            // Nothing to choose or join: the next step is a new local store.
            DdBanner(
              key: const ValueKey('setup-join-new-account'),
              message: l.syncNewAccountNoStores,
            ),
            const SizedBox(height: DdSpace.s16),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: FilledButton.icon(
                key: const ValueKey('setup-join-new-store'),
                onPressed: widget.onBack,
                icon: const DdIcon(DdIcons.plus),
                label: Text(l.setupJoinNewStore),
              ),
            ),
            const SizedBox(height: DdSpace.s16),
            DdBanner(
              key: const ValueKey('sync-sign-up-disable-hint'),
              variant: DdBannerVariant.warning,
              message: l.syncSignUpDisableHint,
            ),
          ] else ...[
            Text(l.syncChooseStore, style: dd.type.label.copyWith(color: c.textPrimary)),
            const SizedBox(height: DdSpace.s8),
            SyncStorePicker(
              stores: _stores,
              selected: _storeId,
              enabled: !_busy && !_partial,
              onSelected: (id) => setState(() => _storeId = id),
              onRetry: _loadStores,
            ),
            if (_busy) SyncProgress(l.syncDownloading),
            if (_partial && !_busy) ...[
              const SizedBox(height: DdSpace.s12),
              DdBanner(variant: DdBannerVariant.warning, message: l.setupJoinPartial),
            ],
            if (_error != null) ...[
              const SizedBox(height: DdSpace.s12),
              _errorBanner(_error!),
            ],
            const SizedBox(height: DdSpace.s24),
            _submit(
              onPressed: _busy || _storeId == null || !_stores.hasValue ? null : _join,
              label: _partial ? l.setupJoinRetry : l.syncConnect,
            ),
            if (_partial) _abortButton(l),
          ],
        ],
      ],
    );
  }

  /// The database is connected but the download is not complete: retry it
  /// (signing in again first when the stored session was rejected).
  Widget _resumeView(BuildContext context, AsyncValue<SyncPrefill> prefill) {
    final l = context.l10n;
    return Column(
      key: const ValueKey('setup-join-panel'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        _head(context, intro: false),
        // AUTH-11-sync-interrupted.
        DdBanner(variant: DdBannerVariant.warning, message: l.setupJoinPartial),
        if (_needSignIn) ...[
          const SizedBox(height: DdSpace.s16),
          switch (prefill) {
            AsyncData(:final value) =>
              SyncSignInForm(prefill: value, lockEndpoint: value.projectId != null, onSignIn: _signIn),
            AsyncError() => SyncSignInForm(onSignIn: _signIn),
            _ => const Center(
                child: SizedBox.square(
                    dimension: DdSizesTokens.iconLg, child: CircularProgressIndicator(strokeWidth: 2.5)),
              ),
          },
        ],
        if (_busy) SyncProgress(l.syncDownloading),
        if (_error != null) ...[
          const SizedBox(height: DdSpace.s12),
          _errorBanner(_error!),
        ],
        if (!_needSignIn) ...[
          const SizedBox(height: DdSpace.s24),
          _submit(onPressed: _busy ? null : _join, label: l.setupJoinRetry),
        ],
        _abortButton(l),
      ],
    );
  }

  /// R4: never a dead end when the first download keeps failing.
  Widget _abortButton(AppLocalizations l) => Padding(
        padding: const EdgeInsets.only(top: DdSpace.s16),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            key: const ValueKey('setup-join-abort'),
            onPressed: _busy ? null : _abort,
            icon: const DdIcon(DdIcons.logOut, size: DdSizesTokens.iconSm),
            label: Text(l.setupJoinAbort),
          ),
        ),
      );
}
