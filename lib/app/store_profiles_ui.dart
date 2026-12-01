// Store profiles UI (platform-plus R5b): «Сменить магазин» / «Добавить
// магазин» on the login screen, «Вернуться к …» in the onboarding of a store
// added on this device, and the list in Settings → Данные. The logic lives
// in modules/m22_data/application/store_profiles.dart.
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/db/store_profiles.dart';
import '../core/design/design.dart';
import '../core/providers.dart';
import '../core/widgets/widgets.dart';
import '../features/settings/settings_widgets.dart' show InfoBanner, copyToClipboard;
import '../l10n/l10n.dart';
import '../modules/m22_data/application/store_profiles.dart';

/// Name of [e] in the lists: its label; the open store's own name while it
/// has none; «Магазин N» otherwise.
String storeProfileName(AppLocalizations l, StoreProfilesState s, StoreProfile e, {String? openStoreName}) {
  final label = e.label;
  if (label != null) return label;
  final open = openStoreName?.trim();
  if (e.id == s.registry.active && open != null && open.isNotEmpty) return open;
  return l.profilesUnnamed('${s.registry.profiles.indexOf(e) + 1}');
}

/// «Магазин 2 из 3» when this device holds several stores; null otherwise.
String? storePositionText(AppLocalizations l, StoreProfilesState s) {
  if (!s.available || !s.registry.hasChoice) return null;
  final reg = s.registry;
  return l.profilesPosition('${reg.positionOf(reg.active)}', '${reg.visible.length}');
}

/// Login screen: «Сменить магазин» (several stores) or «Добавить магазин».
/// Nothing where profiles are not available (web, iOS, tests).
class StoreSwitchButton extends ConsumerWidget {
  const StoreSwitchButton({super.key, this.enabled = true});
  final bool enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(storeProfilesProvider);
    if (!s.available) return const SizedBox.shrink();
    final dd = context.dd;
    final l = context.l10n;
    return TextButton.icon(
      key: const ValueKey('login-stores'),
      onPressed: enabled ? () => showStoreProfilesDialog(context) : null,
      icon: const DdIcon(DdIcons.store, size: DdSizesTokens.iconSm),
      label: Text(s.registry.hasChoice ? l.profilesSwitch : l.profilesAdd),
      style: TextButton.styleFrom(
        foregroundColor: dd.colors.textSecondary,
        textStyle: dd.type.bodySm,
        minimumSize: const Size(0, DdSizesTokens.controlSm),
      ),
    );
  }
}

/// Small line under the store name on the login bar: «Магазин 2 из 3»
/// (only with several stores).
class StorePositionLabel extends ConsumerWidget {
  const StorePositionLabel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = storePositionText(context.l10n, ref.watch(storeProfilesProvider));
    if (text == null) return const SizedBox.shrink();
    final dd = context.dd;
    return Text(
      text,
      key: const ValueKey('login-store-position'),
      maxLines: 1,
      style: dd.type.caption.copyWith(color: dd.colors.primaryText),
    );
  }
}

/// Why this start did not open the store chosen last time; empty otherwise.
class StoreProfileNotice extends ConsumerWidget {
  const StoreProfileNotice({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(storeProfilesProvider);
    final l = context.l10n;
    final text = switch (s.notice) {
      ProfileNotice.none => null,
      ProfileNotice.registryUnreadable => l.profilesNoticeUnreadable,
      ProfileNotice.profileMissing => l.profilesNoticeMissing,
    };
    if (text == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: DdSpace.s16),
      child: InfoBanner(
        key: const ValueKey('login-profile-notice'),
        tone: DdTone.warning,
        lucide: DdIcons.alertTriangle,
        text: text,
      ),
    );
  }
}

/// The stores of this device: switch to one or add a new one.
Future<void> showStoreProfilesDialog(BuildContext context) =>
    showDdDialog<void>(context: context, barrierDismissible: true, builder: (_) => const _StoresDialog());

class _StoresDialog extends ConsumerWidget {
  const _StoresDialog();

  Future<void> _switch(BuildContext context, WidgetRef ref, String name, String id) async {
    final l = context.l10n;
    final ok = await confirm(context,
        title: l.profilesSwitchTitle(name), message: l.profilesSwitchText, ok: l.profilesSwitchOk);
    if (!ok || !context.mounted) return;
    await runGuarded(context, () => ref.read(storeProfilesProvider.notifier).switchTo(id));
  }

  Future<void> _add(BuildContext context, WidgetRef ref, String openName) => addStore(context, ref, openName);

  /// Confirms, then adds an empty store profile and restarts into it.
  static Future<void> addStore(BuildContext context, WidgetRef ref, String openName) async {
    final l = context.l10n;
    final ok = await confirm(context,
        title: l.profilesAddTitle, message: l.profilesAddText(openName), ok: l.profilesAddOk);
    if (!ok || !context.mounted) return;
    await runGuarded(context, () => ref.read(storeProfilesProvider.notifier).addStore());
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(storeProfilesProvider);
    final storeName = ref.watch(settingProvider('store_name'));
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    final reg = s.registry;
    final openName = storeProfileName(l, s, reg.current, openStoreName: storeName);
    return DdDialog(
      title: l.profilesTitle,
      closeTooltip: l.commonClose,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          style: TextButton.styleFrom(foregroundColor: c.textPrimary),
          child: Text(l.commonClose),
        ),
        FilledButton.icon(
          key: const ValueKey('profiles-add'),
          onPressed: s.available ? () => _add(context, ref, openName) : null,
          icon: const DdIcon(DdIcons.plus, size: DdSizesTokens.iconSm),
          label: Text(l.profilesAdd),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l.profilesLead, style: dd.type.body.copyWith(color: c.textSecondary)),
          const SizedBox(height: DdSpace.s16),
          for (final e in reg.visible) ...[
            _StoreTile(
              key: ValueKey('profile-${e.id}'),
              name: storeProfileName(l, s, e, openStoreName: storeName),
              open: e.id == reg.active,
              onTap: e.id == reg.active
                  ? null
                  : () => _switch(context, ref, storeProfileName(l, s, e, openStoreName: storeName), e.id),
            ),
            const SizedBox(height: DdSpace.s8),
          ],
        ],
      ),
    );
  }
}

class _StoreTile extends StatelessWidget {
  const _StoreTile({super.key, required this.name, required this.open, this.onTap});
  final String name;
  final bool open;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    return Semantics(
      button: !open,
      selected: open,
      child: Material(
        color: c.surface,
        shape: RoundedRectangleBorder(
          borderRadius: DdRadius.borderLg,
          side: BorderSide(color: open ? c.primary : c.borderDefault, width: open ? 2 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(DdSpace.s12),
            child: Row(
              children: [
                DdIcon(DdIcons.store, size: DdSizesTokens.iconMd, color: open ? c.primaryText : c.textSecondary),
                const SizedBox(width: DdSpace.s12),
                Expanded(
                  child: Text(
                    name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: dd.type.bodyStrong.copyWith(color: c.textPrimary),
                  ),
                ),
                if (open) DdStatusPill(label: context.l10n.profilesCurrent, tone: DdTone.success),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// «Добавить магазин» outside the stores dialog: the onboarding left by an
/// interrupted join (R4: that store cannot be joined again — deleted, or the
/// account lost access — and no local store may be created on top of its
/// rows): the device starts a NEW store in its own folder, the rows already
/// pulled stay untouched in theirs. Nothing where profiles are not available.
class StoreAddButton extends ConsumerWidget {
  const StoreAddButton({super.key, this.enabled = true});
  final bool enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(storeProfilesProvider);
    if (!s.available) return const SizedBox.shrink();
    final l = context.l10n;
    final dd = context.dd;
    return Padding(
      padding: const EdgeInsets.only(top: DdSpace.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l.profilesLeftoverHint,
            key: const ValueKey('setup-leftover-hint'),
            textAlign: TextAlign.center,
            style: dd.type.bodySm.copyWith(color: dd.colors.textSecondary),
          ),
          const SizedBox(height: DdSpace.s8),
          Center(
            child: OutlinedButton.icon(
              key: const ValueKey('setup-add-store'),
              onPressed: enabled
                  ? () {
                      final name = storeProfileName(l, s, s.registry.current,
                          openStoreName: ref.read(settingProvider('store_name')));
                      _StoresDialog.addStore(context, ref, name);
                    }
                  : null,
              icon: const DdIcon(DdIcons.plus, size: DdSizesTokens.iconSm),
              label: Text(l.profilesAdd),
            ),
          ),
        ],
      ),
    );
  }
}

/// Onboarding of a store added on this device: «Вернуться к «X»» (restarts
/// into the store it was added from). Nothing otherwise.
class StoreReturnButton extends ConsumerWidget {
  const StoreReturnButton({super.key, this.enabled = true});
  final bool enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(storeProfilesProvider);
    final target = s.returnTarget;
    if (target == null) return const SizedBox.shrink();
    final l = context.l10n;
    final dd = context.dd;
    final name = storeProfileName(l, s, target);
    return Padding(
      padding: const EdgeInsets.only(top: DdSpace.s8),
      child: Center(
        child: TextButton.icon(
          key: const ValueKey('setup-back-to-profile'),
          onPressed: !enabled
              ? null
              : () async {
                  final setupDone = ref.read(setupDoneProvider).value ?? false;
                  await runGuarded(
                      context, () => ref.read(storeProfilesProvider.notifier).returnBack(setupDone: setupDone));
                },
          icon: const DdIcon(DdIcons.arrowLeft, size: DdSizesTokens.iconSm),
          label: Text(l.profilesReturn(name), maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center),
          style: TextButton.styleFrom(foregroundColor: dd.colors.textSecondary, textStyle: dd.type.bodySm),
        ),
      ),
    );
  }
}

/// Settings → Данные: the stores of this device (rename in the list, hide /
/// show, copy the folder path). Switching happens on the login screen.
/// Browser build: one store per browser, so only the reason is shown
/// (l10n `webStoresOneHint`).
class StoreProfilesSettingsGroup extends ConsumerWidget {
  const StoreProfilesSettingsGroup({super.key, this.web = kIsWeb});

  /// The browser build (tests set it).
  final bool web;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (web) {
      return Padding(
        padding: const EdgeInsets.only(bottom: DdSpace.s24),
        child: InfoBanner(
          key: const ValueKey('settings-profiles-web'),
          tone: DdTone.info,
          lucide: DdIcons.store,
          text: context.l10n.webStoresOneHint,
        ),
      );
    }
    final s = ref.watch(storeProfilesProvider);
    if (!s.available) return const SizedBox.shrink();
    final storeName = ref.watch(settingProvider('store_name'));
    final ctl = ref.read(storeProfilesProvider.notifier);
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    final reg = s.registry;

    Future<void> rename(StoreProfile e, String name) async {
      final v = await promptText(context, title: l.profilesRenameTitle, initial: name, required: false);
      if (v == null || !context.mounted) return;
      await runGuarded(context, () => ctl.rename(e.id, v));
    }

    Widget row(StoreProfile e) {
      final name = storeProfileName(l, s, e, openStoreName: storeName);
      final open = e.id == reg.active;
      final folder = ctl.folderOf(e.id);
      return Padding(
        key: ValueKey('settings-profile-${e.id}'),
        padding: const EdgeInsets.symmetric(vertical: DdSpace.s8),
        child: Row(
          children: [
            DdIcon(DdIcons.store, size: DdSizesTokens.iconMd, color: e.hidden ? c.textDisabled : c.textSecondary),
            const SizedBox(width: DdSpace.s12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: dd.type.bodyStrong.copyWith(color: e.hidden ? c.textTertiary : c.textPrimary)),
                  if (open || e.hidden)
                    Text(open ? l.profilesCurrent : l.profilesHidden,
                        style: dd.type.caption.copyWith(color: open ? c.successText : c.textTertiary)),
                ],
              ),
            ),
            IconButton(
              key: ValueKey('settings-profile-rename-${e.id}'),
              tooltip: l.profilesRename,
              icon: const DdIcon(DdIcons.pencil, size: DdSizesTokens.iconSm),
              onPressed: () => rename(e, name),
            ),
            if (folder != null)
              IconButton(
                tooltip: l.settingsCopyPath,
                icon: const DdIcon(DdIcons.folder, size: DdSizesTokens.iconSm),
                onPressed: () => copyToClipboard(context, folder, message: l.settingsPathCopied),
              ),
            if (!open && !e.isDefault)
              IconButton(
                key: ValueKey('settings-profile-hide-${e.id}'),
                tooltip: e.hidden ? l.profilesShow : l.profilesHide,
                icon: DdIcon(e.hidden ? DdIcons.eye : DdIcons.eyeOff, size: DdSizesTokens.iconSm),
                onPressed: () => runGuarded(context, () => ctl.setHidden(e.id, !e.hidden)),
              ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: DdSpace.s24),
      child: Column(
        key: const ValueKey('settings-profiles'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l.profilesTitle, style: dd.type.heading3.copyWith(color: c.textPrimary)),
          const SizedBox(height: DdSpace.s4),
          Text(
            reg.hasChoice
                ? '${l.profilesPosition('${reg.positionOf(reg.active)}', '${reg.visible.length}')} · ${l.profilesSwitchWhere}'
                : l.profilesSwitchWhere,
            style: dd.type.bodySm.copyWith(color: c.textSecondary),
          ),
          const SizedBox(height: DdSpace.s12),
          DdCard(
            padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s8),
            child: Column(children: [for (final e in reg.profiles) row(e)]),
          ),
        ],
      ),
    );
  }
}
