import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../modules/m22_data/data/transport.dart';
import '../../core/design/design.dart';
import '../../core/widgets/widgets.dart';
import '../../domain/errors.dart';
import '../../l10n/l10n.dart';
import '../platform/platform_screen.dart' show openPlatform;
import '../settings/sync_widgets.dart';
import '../../modules/m03_access/application/providers.dart';
import '../../modules/m22_data/application/providers.dart';

/// PIN login / lock screen. PINs are unique per user, so PIN alone
/// identifies the cashier (fast shift change at the till).
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});
  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  String? _error;
  bool _busy = false;
  late DateTime _now = DateTime.now();
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(
      const Duration(seconds: 20),
      (_) => setState(() => _now = DateTime.now()),
    );
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  Future<void> _login(String pin) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final u = await ref.read(authServiceProvider).loginWithPin(pin);
      ref.read(sessionProvider.notifier).login(u);
    } on BusinessException catch (e) {
      setState(() => _error = e.message);
    } catch (e) {
      setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // Layout: the till frame of AUTH-12-pin-quick-offline (POS bar on top, the
  // PIN column in the middle, the key hints at the bottom); the phone frame
  // of AUTH-12-pin-demo-phone. The same screen is the lock (AUTH-14).
  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    final layout = DdLayout.of(context);
    final phone = layout.isPhone;
    final store = ref.watch(settingProvider('store_name')) ?? 'DreamPOS';
    final demo = ref.watch(settingProvider('demo_mode')) == '1';
    final testStore = ref.watch(syncStatusProvider).isTestStore;
    final numeric = const [FontFeature.tabularFigures()];

    Widget vsep() => Container(
          width: 1,
          height: DdSizesTokens.iconLg,
          margin: const EdgeInsets.symmetric(horizontal: DdSpace.s12),
          color: c.borderDefault,
        );

    // `sh-pos-bar`: register tile and store, then the clock and the language.
    final bar = Container(
      height: phone ? DdSizesTokens.topbarHeight : DdSizesTokens.controlPosLg,
      padding: EdgeInsets.symmetric(horizontal: phone ? DdSpace.s12 : DdSpace.s16),
      decoration: BoxDecoration(color: c.surface, border: Border(bottom: BorderSide(color: c.borderDefault))),
      child: Row(children: [
        if (!phone) ...[
          Container(
            width: DdSizesTokens.avatarLg,
            height: DdSizesTokens.avatarLg,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: c.primarySubtle, borderRadius: DdRadius.borderMd),
            child: DdIcon(DdIcons.cart, size: DdSizesTokens.iconMd, color: c.primaryText),
          ),
          const SizedBox(width: DdSpace.s12),
        ],
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(store,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: dd.type.heading3.copyWith(color: c.textPrimary)),
              if (phone)
                Text('${formatTime(_now)} · ${formatDate(_now)}',
                    maxLines: 1,
                    style: dd.type.caption.copyWith(color: c.textTertiary, fontFeatures: numeric)),
            ],
          ),
        ),
        if (!phone) ...[
          // `sh-clock`: time over date.
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(formatTime(_now), style: dd.type.heading3.copyWith(color: c.textPrimary, fontFeatures: numeric)),
              Text(formatDate(_now), style: dd.type.caption.copyWith(color: c.textTertiary, fontFeatures: numeric)),
            ],
          ),
          vsep(),
        ] else
          const SizedBox(width: DdSpace.s8),
        const UiLanguageChip(),
      ]),
    );

    final column = ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 360),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (demo || testStore) ...[
            Wrap(
              alignment: WrapAlignment.center,
              spacing: DdSpace.s8,
              runSpacing: DdSpace.s4,
              children: [
                if (demo) DdStatusPill(label: l.authDemoMode, tone: DdTone.warning),
                // Connected to a `test` cloud store (D-025).
                if (testStore) SyncEnvBadge(StoreEnvironment.test, key: const ValueKey('login-test-store')),
              ],
            ),
            SizedBox(height: phone ? DdSpace.s16 : DdSpace.s24),
          ],
          Semantics(
            header: true,
            child: Text(l.authEnterPin,
                textAlign: TextAlign.center, style: dd.type.posHeading.copyWith(color: c.textPrimary)),
          ),
          const SizedBox(height: DdSpace.s6),
          Text(l.authQuickPinLead,
              textAlign: TextAlign.center, style: dd.type.posBody.copyWith(color: c.textSecondary)),
          SizedBox(height: phone ? DdSpace.s16 : DdSpace.s24),
          PinPad(onCompleted: _login, error: _error, busy: _busy),
          const SizedBox(height: DdSpace.s16),
          Text(l.authForgotPin,
              textAlign: TextAlign.center, style: dd.type.posLabel.copyWith(color: c.textTertiary)),
          const SizedBox(height: DdSpace.s12),
          // D-027: the platform console (owner / super admins).
          TextButton.icon(
            key: const ValueKey('login-platform'),
            onPressed: _busy ? null : () => openPlatform(context),
            icon: const DdIcon(DdIcons.shieldCheck, size: DdSizesTokens.iconSm),
            label: Text(l.platformEntryLink),
            style: TextButton.styleFrom(
              foregroundColor: c.textSecondary,
              textStyle: dd.type.bodySm,
              minimumSize: const Size(0, DdSizesTokens.controlSm),
            ),
          ),
        ],
      ),
    );

    return Scaffold(
      backgroundColor: c.canvas,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            bar,
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) => SingleChildScrollView(
                  padding: EdgeInsets.symmetric(
                    horizontal: phone ? DdSpace.s16 : DdSpace.s32,
                    vertical: phone ? DdSpace.s16 : DdSpace.s24,
                  ),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: (box.maxHeight - (phone ? 2 * DdSpace.s16 : 2 * DdSpace.s24)).clamp(0, double.infinity),
                    ),
                    child: Align(alignment: phone ? Alignment.topCenter : Alignment.center, child: column),
                  ),
                ),
              ),
            ),
            if (layout.atLeast(DdLayout.desktop)) const _KeyHints(),
          ],
        ),
      ),
    );
  }
}

/// `sh-hints`: the keys of the PIN pad (no Esc: the pad has no reset key).
class _KeyHints extends StatelessWidget {
  const _KeyHints();

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    final text = dd.type.bodySm.copyWith(color: c.textSecondary);
    Widget kbd(String k) => Container(
          padding: const EdgeInsets.symmetric(horizontal: DdSpace.s4),
          decoration: BoxDecoration(
            color: c.surface,
            border: Border.all(color: c.borderDefault),
            borderRadius: DdRadius.borderXs,
          ),
          child: Text(k, style: dd.type.monoSm.copyWith(color: c.textSecondary)),
        );
    Widget item(List<Widget> keys, String label) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (i, k) in keys.indexed) ...[if (i > 0) const SizedBox(width: DdSpace.s4), k],
            const SizedBox(width: DdSpace.s6),
            Text(label, style: text),
          ],
        );
    return ExcludeSemantics(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s8),
        decoration: BoxDecoration(color: c.surface2, border: Border(top: BorderSide(color: c.borderDefault))),
        child: Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: DdSpace.s24,
          runSpacing: DdSpace.s4,
          children: [
            item([kbd('0'), Text('–', style: text), kbd('9')], l.authHintDigits),
            item([kbd('Enter')], l.authHintEnter),
            item([kbd('Backspace')], l.authHintErase),
          ],
        ),
      ),
    );
  }
}
