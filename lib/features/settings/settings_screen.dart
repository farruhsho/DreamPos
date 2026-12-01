import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/design.dart';
import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../core/widgets/widgets.dart';
import '../../l10n/l10n.dart';
import 'sections/about_section.dart';
import 'sections/appearance_section.dart';
import 'sections/backup_section.dart';
import 'sections/currency_section.dart';
import 'sections/data_section.dart';
import 'sections/devices_section.dart';
import 'sections/loyalty_section.dart';
import 'sections/sales_section.dart';
import 'sections/store_section.dart';
import 'sections/sync_section.dart';
import 'sections/web_backup_section.dart';
import 'settings_providers.dart';
import 'settings_widgets.dart';

enum SettingsSection {
  store(DdIcons.store),
  currency(DdIcons.coins),
  sales(DdIcons.receiptText),
  loyalty(DdIcons.gift),
  devices(DdIcons.monitor),
  sync(DdIcons.refresh),
  appearance(DdIcons.globe),
  backup(DdIcons.archive),
  data(DdIcons.database),
  about(DdIcons.info);

  const SettingsSection(this.icon);

  /// Lucide icon of the section (nav item and phone list tile).
  final DdIconData icon;

  /// Sections after which the navigation starts a new group.
  bool get endsGroup => this == loyalty || this == appearance;

  String labelIn(AppLocalizations l) => switch (this) {
    store => l.settingsSecStore,
    currency => l.settingsSecCurrency,
    sales => l.settingsSecSales,
    loyalty => l.settingsSecLoyalty,
    devices => l.settingsSecDevices,
    sync => l.settingsSecSync,
    appearance => l.settingsSecAppearance,
    backup => l.settingsSecBackup,
    data => l.settingsSecData,
    about => l.settingsSecAbout,
  };

  String hintIn(AppLocalizations l) => switch (this) {
    store => l.settingsSecStoreHint,
    currency => l.settingsSecCurrencyHint,
    sales => l.settingsSecSalesHint,
    loyalty => l.settingsSecLoyaltyHint,
    devices => l.settingsSecDevicesHint,
    sync => l.settingsSecSyncHint,
    appearance => l.settingsSecAppearanceHint,
    backup => l.settingsSecBackupHint,
    data => l.settingsSecDataHint,
    about => l.settingsSecAboutHint,
  };

  String get label => labelIn(L.current);
  String get hint => hintIn(L.current);

  Widget build() => switch (this) {
    store => const StoreSection(),
    currency => const CurrencySection(),
    sales => const SalesSection(),
    loyalty => const LoyaltySection(),
    devices => const DevicesSection(),
    sync => const SyncSection(),
    appearance => const AppearanceSection(),
    backup => kIsWeb ? const WebBackupSection() : const BackupSection(),
    data => const DataSection(),
    about => const AboutSection(),
  };
}

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  SettingsSection _selected = SettingsSection.store;
  final _dirty = ValueNotifier<bool>(false);

  @override
  void initState() {
    super.initState();
    // Starts the trial clock on first open (sets `installed_at` if missing).
    ref.read(installedAtProvider);
    final asked = ref.read(settingsRequestedSectionProvider);
    if (asked != null) {
      _selected = _sectionNamed(asked) ?? _selected;
      WidgetsBinding.instance.addPostFrameCallback((_) => _takeRequest(asked));
    }
  }

  static SettingsSection? _sectionNamed(String name) {
    for (final s in SettingsSection.values) {
      if (s.name == name) return s;
    }
    return null;
  }

  /// Opens the section another screen asked for (wide: selects it; phone:
  /// pushes its page) and clears the request.
  void _takeRequest(String name) {
    if (!mounted) return;
    ref.read(settingsRequestedSectionProvider.notifier).request(null);
    final s = _sectionNamed(name);
    if (s == null) return;
    if (context.isWide) {
      _select(s);
    } else {
      _open(s);
    }
  }

  @override
  void dispose() {
    _dirty.dispose();
    super.dispose();
  }

  Future<void> _select(SettingsSection s) async {
    if (s == _selected) return;
    if (_dirty.value && !await confirmDiscard(context)) return;
    _dirty.value = false;
    if (mounted) setState(() => _selected = s);
  }

  void _open(SettingsSection s) {
    final dirty = ValueNotifier<bool>(false);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (c) => SettingsDirtyScope(
          dirty: dirty,
          child: _SectionPage(section: s, dirty: dirty),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final session = ref.watch(sessionProvider);
    ref.listen<String?>(settingsRequestedSectionProvider, (_, next) {
      if (next != null) WidgetsBinding.instance.addPostFrameCallback((_) => _takeRequest(next));
    });
    if (session == null || !session.can(Perm.manageSettings)) {
      return PageScaffold(
        title: l.settingsTitle,
        body: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: DdSizesTokens.formMax),
            child: SettingsCard(
              child: DdEmptyState(
                kind: DdEmptyKind.noAccess,
                title: l.settingsNoAccess,
                message: l.settingsNoAccessMessage,
              ),
            ),
          ),
        ),
      );
    }
    final settings = ref.watch(settingsProvider);
    final wide = context.isWide;
    Widget body() => AsyncView(
      value: settings,
      onRetry: () => ref.invalidate(settingsProvider),
      data: (_) => wide ? _wide(context) : _narrow(context),
    );
    // Wide: the settings nav carries the «Настройки» title (`set-nav`), so the
    // page has no header of its own.
    if (wide) {
      return Scaffold(backgroundColor: context.dd.colors.canvas, body: body());
    }
    return PageScaffold(title: l.settingsTitle, padding: EdgeInsets.zero, body: body());
  }

  Widget _wide(BuildContext context) {
    final dd = context.dd;
    final l = context.l10n;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // `set-nav`: 264 wide, surface, right border.
        Container(
          width: DdSizesTokens.sidebarWidth + DdSpace.s16,
          decoration: BoxDecoration(
            color: dd.colors.surface,
            border: Border(right: BorderSide(color: dd.colors.borderDefault)),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(DdSpace.s12, DdSpace.s20, DdSpace.s12, DdSpace.s24),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(DdSpace.s8, 0, DdSpace.s8, DdSpace.s12),
                  child: Semantics(
                    header: true,
                    child: Text(l.settingsTitle, style: dd.type.heading3.copyWith(color: dd.colors.textPrimary)),
                  ),
                ),
                for (final s in SettingsSection.values) ...[
                  _NavItem(
                    key: ValueKey('nav-${s.name}'),
                    section: s,
                    selected: s == _selected,
                    onTap: () => _select(s),
                  ),
                  if (s.endsGroup)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: DdSpace.s8, vertical: DdSpace.s8),
                      child: Divider(height: 1, thickness: 1, color: dd.colors.borderSubtle),
                    )
                  else
                    const SizedBox(height: DdSpace.s2),
                ],
              ],
            ),
          ),
        ),
        Expanded(
          child: SettingsDirtyScope(
            dirty: _dirty,
            child: KeyedSubtree(key: ValueKey(_selected), child: _selected.build()),
          ),
        ),
      ],
    );
  }

  /// Phone / tablet list (`set-plist`): one card per group of sections.
  Widget _narrow(BuildContext context) {
    final groups = <List<SettingsSection>>[[]];
    for (final s in SettingsSection.values) {
      groups.last.add(s);
      if (s.endsGroup) groups.add([]);
    }
    final gutter = ddPageGutter(context);
    return ListView(
      padding: EdgeInsets.fromLTRB(gutter, DdSpace.s8, gutter, DdSpace.s24),
      children: [
        for (final (i, g) in groups.where((g) => g.isNotEmpty).indexed) ...[
          if (i > 0) const SizedBox(height: DdSpace.s16),
          SettingsCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (j, s) in g.indexed) ...[
                  if (j > 0) Divider(height: 1, thickness: 1, color: context.dd.colors.borderSubtle),
                  _ListItem(key: ValueKey('nav-${s.name}'), section: s, onTap: () => _open(s)),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// `dd-nav-item` in the settings nav: 32 high, 16 icon, 13/18 w500.
class _NavItem extends StatelessWidget {
  const _NavItem({super.key, required this.section, required this.selected, required this.onTap});
  final SettingsSection section;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final fg = selected ? c.primaryText : c.textSecondary;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? c.primarySubtle : Colors.transparent,
        borderRadius: DdRadius.borderMd,
        child: InkWell(
          onTap: onTap,
          borderRadius: DdRadius.borderMd,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: DdSizesTokens.controlSm),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: DdSpace.s8, vertical: DdSpace.s6),
              child: Row(
                children: [
                  DdIcon(section.icon, size: DdSizesTokens.iconSm, color: selected ? c.primaryText : c.textTertiary),
                  const SizedBox(width: DdSpace.s8),
                  Expanded(
                    child: Text(
                      section.labelIn(context.l10n),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: dd.type.label.copyWith(color: fg),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Phone list row (`set-plist` item): icon tile, title, hint, chevron.
class _ListItem extends StatelessWidget {
  const _ListItem({super.key, required this.section, required this.onTap});
  final SettingsSection section;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final l = context.l10n;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: DdSizesTokens.touchMin),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s12),
          child: Row(
            children: [
              SettingsIcon(section.icon),
              const SizedBox(width: DdSpace.s12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(section.labelIn(l), style: dd.type.bodyStrong.copyWith(color: dd.colors.textPrimary)),
                    const SizedBox(height: DdSpace.s2),
                    Text(section.hintIn(l), style: dd.type.caption.copyWith(color: dd.colors.textTertiary)),
                  ],
                ),
              ),
              const SizedBox(width: DdSpace.s8),
              // Material glyph kept: the settings test finds it by icon.
              Icon(Icons.chevron_right, size: DdSizesTokens.iconSm, color: dd.colors.textTertiary),
            ],
          ),
        ),
      ),
    );
  }
}

/// Section pushed as its own page on phones/tablets.
class _SectionPage extends StatelessWidget {
  const _SectionPage({required this.section, required this.dirty});
  final SettingsSection section;
  final ValueNotifier<bool> dirty;

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) async {
      if (didPop) return;
      if (dirty.value && !await confirmDiscard(context)) return;
      dirty.value = false;
      if (context.mounted) Navigator.of(context).pop();
    },
    child: PageScaffold(title: section.labelIn(context.l10n), padding: EdgeInsets.zero, body: section.build()),
  );
}
