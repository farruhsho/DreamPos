// «Платформа DreamPOS» (route /platform, D-027, docs/specs/platform-admin.md):
// outside the shop's PIN session. Cloud sign-in / sign-up (SyncSignInForm),
// then by the account's access: «Регистрация владельца платформы» when the
// platform is unclaimed, «нет доступа» for an account that is not a platform
// admin, otherwise the console (Обзор / Магазины / Пользователи /
// Администраторы).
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
import '../../core/theme.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import '../settings/settings_widgets.dart' show InfoBanner;
import '../settings/sync_widgets.dart';
import 'platform_claim.dart';
import 'platform_console.dart';
import 'platform_widgets.dart';

class PlatformScreen extends ConsumerStatefulWidget {
  const PlatformScreen({super.key});

  @override
  ConsumerState<PlatformScreen> createState() => _PlatformScreenState();
}

class _PlatformScreenState extends ConsumerState<PlatformScreen> {
  late final PlatformSessionNotifier _session;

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

  void _leave() {
    if (ref.read(sessionProvider) != null && context.canPop()) {
      context.pop();
    } else {
      context.go('/login');
    }
  }

  Future<void> _signOut() async {
    await _session.signOut();
  }

  PreferredSizeWidget _appBar(PlatformSessionState st, {PreferredSizeWidget? bottom, List<Widget> actions = const []}) {
    final l = context.l10n;
    final email = st.session?.email;
    return AppBar(
      leading: IconButton(
        key: const ValueKey('platform-leave'),
        tooltip: l.platformLeave,
        icon: const Icon(Icons.arrow_back),
        onPressed: _leave,
      ),
      // Phone: the short title fits next to the actions.
      title: Text(context.isCompact ? l.platformTitleShort : l.platformTitle,
          maxLines: 1, overflow: TextOverflow.ellipsis),
      actions: [
        ...actions,
        if (st.signedIn) ...[
          if (email != null && !context.isCompact)
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 260),
                child: Text(
                  email,
                  key: const ValueKey('platform-account'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
            ),
          IconButton(
            key: const ValueKey('platform-sign-out'),
            tooltip: email == null ? l.platformSignOut : '${l.platformSignOut} ($email)',
            icon: const Icon(Icons.logout),
            onPressed: _signOut,
          ),
        ],
        const SizedBox(width: DdSpace.s8),
      ],
      bottom: bottom,
    );
  }

  @override
  Widget build(BuildContext context) {
    final st = ref.watch(platformSessionProvider);
    final access = st.access;
    if (st.signedIn && access != null && access.claimed && access.isAdmin) {
      return PlatformConsole(
        access: access,
        appBar: (bottom, actions) => _appBar(st, bottom: bottom, actions: actions),
      );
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
    return Scaffold(appBar: _appBar(st), body: body);
  }
}

/// A card in the middle of the screen (sign-in, claim, no access).
class PlatformCenterCard extends StatelessWidget {
  const PlatformCenterCard({super.key, required this.icon, required this.title, required this.children});
  final IconData icon;
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final compact = context.isCompact;
    return SingleChildScrollView(
      padding: EdgeInsets.all(compact ? DdSpace.s12 : DdSpace.s24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Card(
            child: Padding(
              padding: EdgeInsets.all(compact ? DdSpace.s16 : DdSpace.s24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(DdSpace.s8),
                        decoration: BoxDecoration(
                          color: t.colorScheme.primary.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(icon, color: t.colorScheme.primary),
                      ),
                      const SizedBox(width: DdSpace.s12),
                      Expanded(
                        child: Text(title, style: t.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600)),
                      ),
                    ],
                  ),
                  const SizedBox(height: DdSpace.s16),
                  ...children,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SignInView extends ConsumerWidget {
  const _SignInView();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final available = ref.watch(platformApiFactoryProvider) != null;
    final prefill = ref.watch(syncPrefillProvider);
    final session = ref.read(platformSessionProvider.notifier);
    return PlatformCenterCard(
      icon: Icons.admin_panel_settings_outlined,
      title: l.platformSignInTitle,
      children: [
        Text(l.platformSignInIntro),
        const SizedBox(height: DdSpace.s16),
        if (!available) ...[
          InfoBanner(color: AppColors.warning, text: l.syncUnavailable),
          const SizedBox(height: DdSpace.s16),
        ],
        if (prefill.isLoading)
          const Padding(padding: EdgeInsets.all(DdSpace.s16), child: Center(child: CircularProgressIndicator()))
        else
          SyncSignInForm(
            key: const ValueKey('platform-sign-in-form'),
            prefill: prefill.value,
            signUpModeLabel: l.platformSignUpMode,
            signUpIntro: l.platformSignUpIntro,
            onSignIn: (e, email, pw) => session.signIn(endpoint: e, email: email, password: pw),
            onSignUp: (e, email, pw) => session.signUp(endpoint: e, email: email, password: pw),
          ),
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
    if (error == null) return const LoadingView();
    return EmptyState(
      key: const ValueKey('platform-access-error'),
      icon: Icons.error_outline,
      title: l.platformAccessError,
      message: errorText(error),
      action: Wrap(
        spacing: DdSpace.s8,
        runSpacing: DdSpace.s8,
        alignment: WrapAlignment.center,
        children: [
          OutlinedButton.icon(
            onPressed: () => ref.read(platformSessionProvider.notifier).signOut(),
            icon: const Icon(Icons.logout),
            label: Text(l.platformSignOut),
          ),
          FilledButton.icon(
            key: const ValueKey('platform-access-retry'),
            onPressed: _busy ? null : _load,
            icon: const Icon(Icons.refresh),
            label: Text(l.commonRetry),
          ),
        ],
      ),
    );
  }
}

/// «Нет доступа»: the account is not (or no longer) a platform admin.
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
    final session = ref.read(platformSessionProvider.notifier);
    final verified = ref.watch(platformSessionProvider).api?.emailVerified ?? false;
    final reason = widget.access.deactivatedReason;
    return PlatformCenterCard(
      key: const ValueKey('platform-no-access'),
      icon: Icons.lock_outline,
      title: l.platformNoAccessTitle,
      children: [
        Text(widget.access.deactivated
            ? l.platformNoAccessDeactivated(widget.email)
            : l.platformNoAccessMessage(widget.email)),
        if (widget.access.deactivated && (reason ?? '').isNotEmpty) ...[
          const SizedBox(height: DdSpace.s8),
          Text(l.platformReasonValue(reason!), key: const ValueKey('platform-no-access-reason')),
        ],
        // A super admin is appointed only with a verified e-mail (the rules
        // check it): the account sends itself the letter here.
        if (!verified) ...[
          const SizedBox(height: DdSpace.s16),
          InfoBanner(
            key: const ValueKey('platform-verify-banner'),
            icon: Icons.mark_email_unread_outlined,
            color: AppColors.warning,
            text: l.platformVerifyHint(widget.email),
          ),
          const SizedBox(height: DdSpace.s8),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: OutlinedButton.icon(
              key: const ValueKey('platform-verify-send'),
              onPressed: busy ? null : _sendVerification,
              icon: const Icon(Icons.forward_to_inbox_outlined),
              label: Text(l.platformVerifySend),
            ),
          ),
        ],
        const SizedBox(height: DdSpace.s24),
        Wrap(
          spacing: DdSpace.s8,
          runSpacing: DdSpace.s8,
          alignment: WrapAlignment.end,
          children: [
            OutlinedButton.icon(
              key: const ValueKey('platform-no-access-sign-out'),
              onPressed: busy ? null : session.signOut,
              icon: const Icon(Icons.logout),
              label: Text(l.platformSignInOther),
            ),
            FilledButton.icon(
              key: const ValueKey('platform-no-access-retry'),
              onPressed: busy ? null : () => runPlatform(session.refreshAccess),
              icon: busy
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.refresh),
              label: Text(l.platformCheckAgain),
            ),
          ],
        ),
      ],
    );
  }
}

/// Opens the console from the login screen or the settings.
void openPlatform(BuildContext context) => unawaited(context.push('/platform'));
