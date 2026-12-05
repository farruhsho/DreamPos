// «Платформа DreamPOS» (route /platform, D-027, docs/specs/platform-admin.md):
// outside the shop's PIN session. Cloud sign-in only (SyncSignInForm without
// registration: the owner asked on 2026-12-04 to keep only the sign-in here;
// a cloud account is created in the setup wizard's «Подключиться к
// существующему магазину», or in Settings → Синхронизация of a till that is
// not connected yet), then by the account's access: «Регистрация владельца платформы» when the
// platform is unclaimed, «нет доступа» for an account that is not a platform
// admin, otherwise the console (platform_shell.dart: Обзор · Клиенты ·
// Деньги · Платформа).
//
// The console session lives in memory only (platformSessionProvider) and is
// dropped when the screen is left, so a register left on the login screen
// never keeps an open console.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/platform/platform_providers.dart';
import '../../core/providers.dart';
import '../../core/design/design.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../settings/sync_widgets.dart';
import 'platform_claim.dart';
import 'platform_shell.dart';
import 'platform_widgets.dart';
import '../../app/routes.dart' show AppRoutes;

class PlatformScreen extends ConsumerStatefulWidget {
  const PlatformScreen({super.key});

  @override
  ConsumerState<PlatformScreen> createState() => _PlatformScreenState();
}

class _PlatformScreenState extends ConsumerState<PlatformScreen> {
  late final PlatformSessionNotifier _session;
  final _console = GlobalKey<PlatformConsoleState>();

  @override
  void initState() {
    super.initState();
    _session = ref.read(platformSessionProvider.notifier);
  }

  @override
  void dispose() {
    // Leaving the console signs it out (tokens are dropped from memory).
    final s = _session;
    Future.microtask(() async {
      try {
        await s.signOut();
      } catch (_) {}
    });
    super.dispose();
  }

  void _leave() => leavePlatform(context, ref);

  Future<void> _signOut() async {
    await _session.signOut();
  }

  PreferredSizeWidget _appBar(PlatformSessionState st, {PreferredSizeWidget? bottom, List<Widget> actions = const []}) =>
      platformAppBar(
        context,
        leading: IconButton(
          key: const ValueKey('platform-leave'),
          tooltip: context.l10n.platformLeave,
          icon: const DdIcon(DdIcons.arrowLeft),
          onPressed: _leave,
        ),
        crumb: context.isCompact ? context.l10n.platformTitleShort : context.l10n.platformTitle,
        email: st.signedIn ? st.session?.email : null,
        signedIn: st.signedIn,
        onSignOut: _signOut,
        actions: actions,
        bottom: bottom,
      );

  @override
  Widget build(BuildContext context) {
    final st = ref.watch(platformSessionProvider);
    final access = st.access;
    // Android back (and Esc-free desktop back gestures) = «Выйти из
    // консоли»: never closes the app from the console (R4 exit paths). In
    // the console it first closes the menu or what was opened in a section.
    // A phone's console dialogs use the width (platformPhoneDialogTheme).
    final phone = DdLayout.of(context).isPhone;
    Widget guard(Widget child) => PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            if (_console.currentState?.handleBack() ?? false) return;
            _leave();
          },
          child: phone ? Theme(data: platformPhoneDialogTheme(Theme.of(context)), child: child) : child,
        );
    if (st.signedIn && access != null && access.claimed && access.isAdmin) {
      return guard(PlatformConsole(key: _console, access: access, onSignOut: _signOut, onLeave: _leave));
    }
    final Widget body;
    if (!st.signedIn) {
      body = const _SignInView();
    } else if (access == null) {
      body = const _AccessGate();
    } else if (!access.claimed) {
      body = const PlatformClaimView();
    } else {
      body = _NoAccessView(access: access, email: st.session?.email ?? '');
    }
    return guard(Scaffold(backgroundColor: context.dd.colors.canvas, appBar: _appBar(st), body: body));
  }
}

/// Leaves the console: back to the screen it was opened from (settings with
/// a PIN session), else to the shop's login screen, or to the setup wizard
/// on a device without a store (the router sends `/auth/pin` there). The
/// console session is signed out when the screen goes away.
void leavePlatform(BuildContext context, WidgetRef ref) {
  if (ref.read(sessionProvider) != null && context.canPop()) {
    context.pop();
  } else {
    context.go(AppRoutes.authPin);
  }
}

/// A visible way out on every console card that is not the console itself
/// (sign-in, claim, no access, access error): the app bar arrow alone was
/// easy to miss on a phone.
class PlatformBackToShopButton extends ConsumerWidget {
  const PlatformBackToShopButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final setUp = ref.watch(setupDoneProvider).value ?? true;
    return TextButton.icon(
      key: const ValueKey('platform-back-to-shop'),
      onPressed: () => leavePlatform(context, ref),
      icon: const DdIcon(DdIcons.arrowLeft, size: DdSizesTokens.iconSm),
      label: Text(setUp ? l.platformBackToLogin : l.platformBackToSetup),
    );
  }
}

/// A card in the middle of the screen (`au-card`: sign-in, claim, no
/// access): an icon disc, the title, then [children].
class PlatformCenterCard extends StatelessWidget {
  const PlatformCenterCard({
    super.key,
    required this.icon,
    required this.title,
    required this.children,
    this.maxWidth = DdSizesTokens.dialogMd,
    this.danger = false,
  });
  final DdIconData icon;
  final String title;
  final List<Widget> children;
  final double maxWidth;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final phone = DdLayout.of(context).isPhone;
    return SingleChildScrollView(
      padding: EdgeInsets.symmetric(
        horizontal: phone ? DdSpace.s16 : DdSpace.s24,
        vertical: phone ? DdSpace.s16 : DdSpace.s40,
      ),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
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
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Container(
                    width: DdSizesTokens.avatarXl,
                    height: DdSizesTokens.avatarXl,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: danger ? c.dangerSubtle : c.primarySubtle,
                      shape: BoxShape.circle,
                    ),
                    child: DdIcon(icon, size: DdSizesTokens.iconLg, color: danger ? c.dangerText : c.primaryText),
                  ),
                ),
                const SizedBox(height: DdSpace.s16),
                Semantics(
                  header: true,
                  child: Text(title,
                      style: (phone ? dd.type.heading2 : dd.type.heading1).copyWith(color: c.textPrimary)),
                ),
                const SizedBox(height: DdSpace.s12),
                ...children,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Lead paragraph of a center card (`body`, secondary).
class PlatformLead extends StatelessWidget {
  const PlatformLead(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) =>
      Text(text, style: context.dd.type.body.copyWith(color: context.dd.colors.textSecondary));
}

/// «Вход в консоль платформы» (ADM-01): on a desktop a split frame with the
/// console facts on the left and the sign-in card; narrower, the card alone.
class _SignInView extends ConsumerWidget {
  const _SignInView();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final available = ref.watch(platformApiFactoryProvider) != null;
    final prefill = ref.watch(syncPrefillProvider);
    final session = ref.read(platformSessionProvider.notifier);
    final split = DdLayout.of(context).atLeast(DdLayout.desktop);
    final card = PlatformCenterCard(
      icon: DdIcons.shieldCheck,
      title: l.platformSignInTitle,
      maxWidth: DdSizesTokens.dialogSm + DdSpace.s40,
      children: [
        if (!split) ...[
          PlatformLead(l.platformSignInIntro),
          const SizedBox(height: DdSpace.s20),
        ] else
          const SizedBox(height: DdSpace.s8),
        if (!available) ...[
          DdBanner(variant: DdBannerVariant.warning, message: l.syncUnavailable),
          const SizedBox(height: DdSpace.s16),
        ],
        if (prefill.isLoading)
          const Padding(
            padding: EdgeInsets.all(DdSpace.s16),
            child: Center(
              child: SizedBox.square(
                  dimension: DdSizesTokens.iconLg, child: CircularProgressIndicator(strokeWidth: 2.5)),
            ),
          )
        else
          SyncSignInForm(
            key: const ValueKey('platform-sign-in-form'),
            prefill: prefill.value,
            onSignIn: (e, email, pw) => session.signIn(endpoint: e, email: email, password: pw),
          ),
        const SizedBox(height: DdSpace.s12),
        const Align(alignment: AlignmentDirectional.centerStart, child: PlatformBackToShopButton()),
      ],
    );
    if (!split) return card;
    final dd = context.dd;
    final c = dd.colors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          width: 480,
          padding: const EdgeInsets.fromLTRB(DdSpace.s32, DdSpace.s32, DdSpace.s32, DdSpace.s24),
          decoration: BoxDecoration(color: c.surface2, border: Border(right: BorderSide(color: c.borderDefault))),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('DREAM DEV', style: dd.type.heading2.copyWith(color: c.textPrimary, letterSpacing: 0.36)),
              Text('Console', style: dd.type.bodySm.copyWith(color: c.textTertiary)),
              const SizedBox(height: DdSpace.s32),
              Text(l.platformTitle, style: dd.type.heading3.copyWith(color: c.textPrimary)),
              const SizedBox(height: DdSpace.s16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: DdSpace.s2),
                    child: DdIcon(DdIcons.shieldCheck, size: DdSizesTokens.iconSm, color: c.primaryText),
                  ),
                  const SizedBox(width: DdSpace.s12),
                  Expanded(
                    child: Text(l.platformSignInIntro, style: dd.type.body.copyWith(color: c.textSecondary)),
                  ),
                ],
              ),
            ],
          ),
        ),
        Expanded(child: card),
      ],
    );
  }
}

/// Signed in, but the access could not be read yet: reads it (retry on
/// failure).
class _AccessGate extends ConsumerStatefulWidget {
  const _AccessGate();

  @override
  ConsumerState<_AccessGate> createState() => _AccessGateState();
}

class _AccessGateState extends ConsumerState<_AccessGate> {
  Object? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    if (_busy || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(platformSessionProvider.notifier).refreshAccess();
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final error = _error;
    if (error == null) {
      return const Center(
        child: SizedBox.square(dimension: DdSizesTokens.iconLg, child: CircularProgressIndicator(strokeWidth: 2.5)),
      );
    }
    return SingleChildScrollView(
      child: PlatformEmpty(
        key: const ValueKey('platform-access-error'),
        icon: DdIcons.alertTriangle,
        danger: true,
        title: l.platformAccessError,
        message: errorText(error),
        action: Wrap(
          spacing: DdSpace.s8,
          runSpacing: DdSpace.s8,
          alignment: WrapAlignment.center,
          children: [
            const PlatformBackToShopButton(),
            OutlinedButton.icon(
              key: const ValueKey('platform-access-sign-out'),
              onPressed: () => ref.read(platformSessionProvider.notifier).signOut(),
              icon: const DdIcon(DdIcons.logOut),
              label: Text(l.platformSignOut),
            ),
            FilledButton.icon(
              key: const ValueKey('platform-access-retry'),
              onPressed: _busy ? null : _load,
              icon: const DdIcon(DdIcons.refresh),
              label: Text(l.commonRetry),
            ),
          ],
        ),
      ),
    );
  }
}

/// «Нет доступа» (ADM-00): the account is not (or no longer) a platform
/// admin.
class _NoAccessView extends ConsumerStatefulWidget {
  const _NoAccessView({required this.access, required this.email});
  final PlatformAccess access;
  final String email;

  @override
  ConsumerState<_NoAccessView> createState() => _NoAccessViewState();
}

class _NoAccessViewState extends ConsumerState<_NoAccessView> with PlatformBusy {
  Future<void> _sendVerification() async {
    final l = context.l10n;
    final api = ref.read(platformSessionProvider.notifier).api;
    await runPlatform(api.sendEmailVerification, success: l.platformVerifySent(widget.email));
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    final session = ref.read(platformSessionProvider.notifier);
    final verified = ref.watch(platformSessionProvider).api?.emailVerified ?? false;
    final reason = widget.access.deactivatedReason;
    return SingleChildScrollView(
      key: const ValueKey('platform-no-access'),
      padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s40),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: DdSizesTokens.dialogMd),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: DdSizesTokens.emptyDisc,
                height: DdSizesTokens.emptyDisc,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: c.surface3, shape: BoxShape.circle),
                child: DdIcon(DdIcons.lock, size: DdSizesTokens.iconLg, color: c.textTertiary),
              ),
              const SizedBox(height: DdSpace.s16),
              Semantics(
                header: true,
                child: Text(l.platformNoAccessTitle,
                    textAlign: TextAlign.center, style: dd.type.heading2.copyWith(color: c.textPrimary)),
              ),
              const SizedBox(height: DdSpace.s8),
              Text(
                widget.access.deactivated
                    ? l.platformNoAccessDeactivated(widget.email)
                    : l.platformNoAccessMessage(widget.email),
                textAlign: TextAlign.center,
                style: dd.type.body.copyWith(color: c.textSecondary),
              ),
              if (widget.access.deactivated && (reason ?? '').isNotEmpty) ...[
                const SizedBox(height: DdSpace.s12),
                DdBadge(key: const ValueKey('platform-no-access-reason'), label: l.platformReasonValue(reason!)),
              ],
              // A super admin is appointed only with a verified e-mail (the
              // rules check it): the account sends itself the letter here.
              if (!verified) ...[
                const SizedBox(height: DdSpace.s20),
                DdBanner(
                  key: const ValueKey('platform-verify-banner'),
                  variant: DdBannerVariant.info,
                  message: l.platformVerifyHint(widget.email),
                ),
              ],
              // One centred column of actions in the order they are used:
              // the letter (when the e-mail is not verified), «Проверить
              // снова», then the two ways out — not a right-aligned button,
              // two links and the main action last.
              const SizedBox(height: DdSpace.s24),
              Column(
                key: const ValueKey('platform-no-access-actions'),
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!verified) ...[
                    OutlinedButton.icon(
                      key: const ValueKey('platform-verify-send'),
                      onPressed: busy ? null : _sendVerification,
                      icon: const DdIcon(DdIcons.mail),
                      label: Text(l.platformVerifySend, textAlign: TextAlign.center),
                    ),
                    const SizedBox(height: DdSpace.s8),
                  ],
                  FilledButton.icon(
                    key: const ValueKey('platform-no-access-retry'),
                    onPressed: busy ? null : () => runPlatform(session.refreshAccess),
                    icon: busy ? const PlatformButtonSpinner() : const DdIcon(DdIcons.refresh),
                    label: Text(l.platformCheckAgain),
                  ),
                  const SizedBox(height: DdSpace.s12),
                  Wrap(
                    spacing: DdSpace.s8,
                    runSpacing: DdSpace.s8,
                    alignment: WrapAlignment.center,
                    children: [
                      const PlatformBackToShopButton(),
                      TextButton.icon(
                        key: const ValueKey('platform-no-access-sign-out'),
                        onPressed: busy ? null : session.signOut,
                        icon: const DdIcon(DdIcons.logOut),
                        label: Text(l.platformSignInOther),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Opens the console from the login screen or the settings.
void openPlatform(BuildContext context) => unawaited(context.push(AppRoutes.platform));
