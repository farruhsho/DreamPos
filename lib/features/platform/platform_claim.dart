// «Регистрация владельца платформы» (D-027): the signed-in account claims the
// unclaimed platform with the one-time owner code it received from the
// developer. The code is shown in groups of five (XXXXX-XXXXX-…), accepts a
// pasted code with spaces, dashes or line breaks, and is confirmed before it
// is sent once. It lives only in this widget's controller (never stored).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/platform/platform_providers.dart';
import '../../modules/m22_data/data/transport.dart';
import '../../core/design/design.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import 'platform_screen.dart' show PlatformBackToShopButton, PlatformCenterCard, PlatformLead;
import 'platform_widgets.dart' show PlatformButtonSpinner, PlatformErrorBox;

/// Characters of the code without separators (spaces, dashes, line breaks).
String platformCodeChars(String input) => input.replaceAll(RegExp(r'[\s\-‐-―]'), '');

/// The code in groups of five: `ABCDE-FGHIJ-KLMNO`.
String formatPlatformCode(String input) {
  final c = platformCodeChars(input);
  final b = StringBuffer();
  for (var i = 0; i < c.length; i++) {
    if (i > 0 && i % 5 == 0) b.write('-');
    b.write(c[i]);
  }
  return b.toString();
}

/// Forms of the entered code the claim tries, in order: as shown (groups
/// with dashes), then without separators. The rules compare the SHA-256 of
/// the exact string, and the code may have been issued in either form; a
/// wrong form is refused without any effect.
List<String> platformCodeCandidates(String input) {
  final grouped = formatPlatformCode(input);
  final plain = platformCodeChars(input);
  return {grouped, plain}.where((c) => c.isNotEmpty).toList();
}

/// Shortest code accepted (PlatformApi.claimPlatform checks 8..200).
const platformCodeMinChars = 8;

/// Keeps the code grouped while typing or pasting.
class PlatformCodeFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final text = formatPlatformCode(newValue.text);
    if (text == newValue.text) return newValue;
    // Cursor: after the same number of code characters as before.
    final end = newValue.selection.end.clamp(0, newValue.text.length);
    final before = platformCodeChars(newValue.text.substring(0, end)).length;
    var pos = 0, seen = 0;
    while (pos < text.length && seen < before) {
      if (text[pos] != '-') seen++;
      pos++;
    }
    return TextEditingValue(text: text, selection: TextSelection.collapsed(offset: pos));
  }
}

class PlatformClaimView extends ConsumerStatefulWidget {
  const PlatformClaimView({super.key});

  @override
  ConsumerState<PlatformClaimView> createState() => _PlatformClaimViewState();
}

class _PlatformClaimViewState extends ConsumerState<PlatformClaimView> {
  final _form = GlobalKey<FormState>();
  final _code = TextEditingController();
  bool _busy = false;
  Object? _error;

  @override
  void dispose() {
    _code.clear();
    _code.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text == null || !mounted) return;
    final v = formatPlatformCode(text);
    _code.value = TextEditingValue(text: v, selection: TextSelection.collapsed(offset: v.length));
    setState(() => _error = null);
  }

  Future<void> _submit() async {
    if (_busy) return;
    if (!(_form.currentState?.validate() ?? false)) return;
    final l = context.l10n;
    final email = ref.read(platformSessionProvider).session?.email ?? '';
    final ok = await confirm(
      context,
      title: l.platformClaimConfirmTitle,
      message: l.platformClaimConfirmMessage(email),
      ok: l.platformClaimSubmit,
    );
    if (!ok || !mounted || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final session = ref.read(platformSessionProvider.notifier);
    try {
      SyncException? last;
      for (final c in platformCodeCandidates(_code.text)) {
        try {
          await session.claim(c);
          last = null;
          break;
        } on SyncException catch (e) {
          last = e;
          if (e.kind != SyncErrorKind.platformCodeInvalid) break;
        }
      }
      if (last != null) throw last;
      if (mounted) showSuccess(context, context.l10n.platformClaimDone);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final email = ref.watch(platformSessionProvider).session?.email ?? '';
    final error = _error;
    final dd = context.dd;
    final phone = DdLayout.of(context).isPhone;
    final submit = FilledButton.icon(
      key: const ValueKey('platform-claim-submit'),
      onPressed: _busy ? null : _submit,
      style: FilledButton.styleFrom(minimumSize: const Size(0, DdSizesTokens.controlLg)),
      icon: _busy ? const PlatformButtonSpinner() : const DdIcon(DdIcons.shieldCheck),
      label: Text(l.platformClaimSubmit),
    );
    return PlatformCenterCard(
      key: const ValueKey('platform-claim'),
      icon: DdIcons.shieldCheck,
      title: l.platformClaimTitle,
      children: [
        PlatformLead(l.platformClaimIntro(email)),
        const SizedBox(height: DdSpace.s16),
        DdBanner(variant: DdBannerVariant.warning, message: l.platformClaimOnce),
        const SizedBox(height: DdSpace.s20),
        Form(
          key: _form,
          child: DdTextField(
            fieldKey: const ValueKey('platform-code'),
            controller: _code,
            enabled: !_busy,
            autofocus: true,
            autocorrect: false,
            enableSuggestions: false,
            keyboardType: TextInputType.visiblePassword,
            textInputAction: TextInputAction.done,
            inputFormatters: [PlatformCodeFormatter()],
            // IBM Plex Mono 16 (`ty.mono`), spaced: the code is read off a
            // letter character by character. A phone uses the small mono:
            // the whole code (29 characters) then fits the field, its start
            // never scrolled out of view, the hint never cut.
            mono: true,
            style: phone
                ? dd.type.monoSm.copyWith(color: dd.colors.textPrimary)
                : dd.type.mono.copyWith(color: dd.colors.textPrimary, fontSize: dd.type.heading3.fontSize, letterSpacing: 1),
            label: l.platformCode,
            hint: 'XXXXX-XXXXX-XXXXX-XXXXX-XXXXX',
            hintStyle: phone
                ? dd.type.monoSm.copyWith(color: dd.colors.textTertiary)
                : dd.type.mono.copyWith(color: dd.colors.textTertiary, fontSize: dd.type.heading3.fontSize, letterSpacing: 1),
            helper: l.platformCodeHelp,
            helperMaxLines: 3,
            errorMaxLines: 2,
            height: DdSizesTokens.controlPos,
            suffixIcon: IconButton(
              key: const ValueKey('platform-code-paste'),
              tooltip: l.platformCodePaste,
              // Pastes (a clipboard, not the «copy» squares).
              icon: const DdIcon(DdIcons.clipboardList),
              onPressed: _busy ? null : _paste,
            ),
            validator: (v) {
              final n = platformCodeChars(v ?? '').length;
              if (n == 0) return l.commonRequired;
              return n < platformCodeMinChars ? l.platformCodeTooShort : null;
            },
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            onSubmitted: (_) => _submit(),
          ),
        ),
        if (error != null) ...[
          const SizedBox(height: DdSpace.s12),
          PlatformErrorBox(error),
        ],
        const SizedBox(height: DdSpace.s24),
        if (phone) submit else Align(alignment: AlignmentDirectional.centerEnd, child: submit),
        const SizedBox(height: DdSpace.s16),
        // Ways out (R4): another account, or back to the shop.
        Wrap(
          spacing: DdSpace.s8,
          runSpacing: DdSpace.s4,
          children: [
            const PlatformBackToShopButton(),
            TextButton.icon(
              key: const ValueKey('platform-claim-sign-out'),
              onPressed: _busy ? null : () => ref.read(platformSessionProvider.notifier).signOut(),
              icon: const DdIcon(DdIcons.logOut, size: DdSizesTokens.iconSm),
              label: Text(l.platformSignInOther),
            ),
          ],
        ),
      ],
    );
  }
}
