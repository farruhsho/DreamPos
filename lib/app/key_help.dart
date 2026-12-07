import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../core/design/design.dart';
import '../core/permissions.dart';
import '../core/providers.dart' show Session;
import '../l10n/l10n.dart';
import 'routes.dart';
import 'shell_kbd.dart';

/// Keyboard help SCR-SYS-13 (Ctrl+/ in the till and the back office;
/// canvas `sys/SYS-13-hotkeys`). Lists only the keys the app handles today
/// (CSI §3.3 rows marked [ЕСТЬ]); a «Касса / Бэк‑офис» switch, the current
/// mode first. Printing the cheat sheet is not in v7 (owner question Q6).

/// One `sg-keyrow`: alternative combinations ([combos], joined by «или»),
/// what it does and where (screens) it works.
class KeyHelpRow {
  const KeyHelpRow(this.combos, this.label, {this.suffix, this.where});
  final List<List<String>> combos;
  final String label;

  /// Text after the keys (`3 *` «и скан»).
  final String? suffix;

  /// Screens the keys work on; null = the whole group's context.
  final String? where;
}

/// One `sg-keygroup`.
class KeyHelpGroup {
  const KeyHelpGroup(this.title, this.rows);
  final String title;
  final List<KeyHelpRow> rows;
}

/// The till's keys (`pos_screen.dart` `_onKey`, payment and sale result
/// dialogs, the shell).
List<KeyHelpGroup> tillKeyGroups(AppLocalizations l) => [
      KeyHelpGroup(l.appKeysGroupCart, [
        KeyHelpRow([const ['F2']], l.appKeysSearchScan),
        KeyHelpRow([const ['F4']], l.appKeysCustomer),
        KeyHelpRow([const ['↑', '↓']], l.appKeysSelectLine),
        KeyHelpRow([const ['+', '−']], l.appKeysQty),
        KeyHelpRow([const ['Del']], l.appKeysDeleteLine),
        KeyHelpRow([const ['3', '*']], l.appKeysMultiply, suffix: l.appKeysAndScan),
        KeyHelpRow([const ['Esc']], l.appKeysClearSearch),
        KeyHelpRow([const ['Ctrl', 'T']], l.posKeyViewHelp),
      ]),
      KeyHelpGroup(l.appKeysGroupOps, [
        KeyHelpRow([const ['F12'], const ['Ctrl', 'Enter']], l.appKeysPay),
        KeyHelpRow([const ['Shift', 'F12']], l.posPreCheck),
        KeyHelpRow([const ['F8']], l.appKeysPark),
        KeyHelpRow([const ['F9']], l.appKeysParked),
      ]),
      KeyHelpGroup(l.appKeysGroupPayment, [
        KeyHelpRow([const ['Enter']], l.appKeysPayConfirm),
        KeyHelpRow([const ['Enter']], l.appKeysNewSale),
      ]),
    ];

/// The till's global keys (`sg-strip`).
List<KeyHelpRow> tillKeyStrip(AppLocalizations l) => [
      KeyHelpRow([const ['Ctrl', 'K']], l.appKeysTillMenu),
      KeyHelpRow([const ['Ctrl', 'L']], l.appKeysLock),
      KeyHelpRow([const ['Ctrl', '/']], l.appKeysHelp),
      KeyHelpRow([const ['Esc']], l.appKeysCloseWindow),
      KeyHelpRow([const ['F1']], l.appKeysF1OnTill),
    ];

/// The back office's keys for [s]: shell keys, then the screens' own
/// (products, customers, notifications, editors, settings), only on screens
/// the session may open.
List<KeyHelpGroup> backOfficeKeyGroups(AppLocalizations l, Session? s) {
  bool can(String route) => routeAllowed(s, route);
  String where(List<String> routes) => [
        for (final r in routes)
          if (can(r)) metaFor(r)!.labelOf(l),
      ].join(' · ');
  final canCreate = (s?.can(Perm.editProducts) ?? false) || (s?.can(Perm.editCustomers) ?? false);
  final createWhere = [
    if (s?.can(Perm.editProducts) ?? false) AppRoutes.catalogProducts,
    if (s?.can(Perm.editCustomers) ?? false) AppRoutes.customers,
  ];
  final listWhere = where([AppRoutes.catalogProducts, AppRoutes.customers]);
  final saveWhere = where([AppRoutes.catalogProducts, AppRoutes.customers, AppRoutes.promotions, AppRoutes.settings]);
  return [
    KeyHelpGroup(l.appKeysGroupGlobal, [
      if (can(AppRoutes.pos)) KeyHelpRow([const ['F1']], l.appOpenPos),
      if (can(AppRoutes.salesReceipts)) KeyHelpRow([const ['F2']], l.navSales),
      KeyHelpRow([const ['Ctrl', 'K']], l.appPaletteTitle),
      KeyHelpRow([const ['Ctrl', 'L']], l.appLockSwitch),
      KeyHelpRow([const ['Ctrl', '/']], l.appKeysHelp),
    ]),
    KeyHelpGroup(l.appKeysGroupLists, [
      if (listWhere.isNotEmpty) KeyHelpRow([const ['Ctrl', 'F']], l.appKeysListSearch, where: listWhere),
      // Browsers keep Ctrl+N (new window): the web build uses Alt+N.
      if (canCreate)
        KeyHelpRow(kIsWeb ? [const ['Alt', 'N']] : [const ['Ctrl', 'N']], l.appKeysNewItem, where: where(createWhere)),
      if (can(AppRoutes.catalogProducts))
        KeyHelpRow([const ['Esc']], l.appKeysCloseCard, where: where([AppRoutes.catalogProducts])),
      KeyHelpRow([const ['F5']], l.appKeysRefreshNotifications, where: where([AppRoutes.notifications])),
    ]),
    KeyHelpGroup(l.appKeysGroupForms, [
      if (saveWhere.isNotEmpty) KeyHelpRow([const ['Ctrl', 'S']], l.appKeysSave, where: saveWhere),
      KeyHelpRow([const ['Ctrl', 'Enter']], l.appKeysMainAction),
      KeyHelpRow([const ['Esc']], l.appKeysCloseWindow),
    ]),
  ];
}

/// Opens the keyboard help, starting on [mode] (the till or the back
/// office).
Future<void> showKeyHelp(BuildContext context, {required AppMode mode, required Session? session}) =>
    showDdDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (_) => KeyHelpDialog(mode: mode, session: session),
    );

/// The SYS-13 dialog.
class KeyHelpDialog extends StatefulWidget {
  const KeyHelpDialog({super.key, required this.mode, required this.session});
  final AppMode mode;
  final Session? session;

  @override
  State<KeyHelpDialog> createState() => _KeyHelpDialogState();
}

class _KeyHelpDialogState extends State<KeyHelpDialog> {
  late AppMode _mode = widget.mode == AppMode.pos ? AppMode.pos : AppMode.backOffice;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final dd = context.dd;
    final c = dd.colors;
    final pos = _mode == AppMode.pos;
    final groups = pos ? tillKeyGroups(l) : backOfficeKeyGroups(l, widget.session);
    return DdDialog(
      key: const Key('key-help'),
      title: l.appKeyHelp,
      width: DdDialogWidth.lg,
      closeTooltip: l.commonClose,
      actions: [
        DdButton(
          key: const Key('key-help-close'),
          label: l.commonClose,
          hotkey: MediaQuery.sizeOf(context).width >= DdBreakpoints.tablet ? 'Esc' : null,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: SegmentedButton<AppMode>(
              key: const Key('key-help-mode'),
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: AppMode.pos, label: Text(l.navPos)),
                ButtonSegment(value: AppMode.backOffice, label: Text(l.appKeysModeBackOffice)),
              ],
              selected: {_mode},
              onSelectionChanged: (v) => setState(() => _mode = v.first),
            ),
          ),
          const SizedBox(height: DdSpace.s20),
          LayoutBuilder(
            builder: (context, box) {
              final cols = box.maxWidth >= 560 ? 2 : 1;
              final w = ((box.maxWidth - DdSpace.s32 * (cols - 1)) / cols).floorToDouble();
              return Wrap(
                spacing: DdSpace.s32,
                runSpacing: DdSpace.s24,
                children: [
                  for (final g in groups)
                    if (g.rows.isNotEmpty) SizedBox(width: w, child: _Group(group: g)),
                ],
              );
            },
          ),
          if (pos) ...[
            const SizedBox(height: DdSpace.s20),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: DdSpace.s16, vertical: DdSpace.s12),
              decoration: BoxDecoration(color: c.surface2, borderRadius: DdRadius.borderMd),
              child: Wrap(
                spacing: DdSpace.s24,
                runSpacing: DdSpace.s8,
                children: [
                  for (final r in tillKeyStrip(l))
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ShellKeys(r.combos.first),
                        const SizedBox(width: DdSpace.s6),
                        Text(r.label, style: dd.type.bodySm.copyWith(color: c.textSecondary)),
                      ],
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

/// `sg-keygroup`: caption over a rule, then the rows.
class _Group extends StatelessWidget {
  const _Group({required this.group});
  final KeyHelpGroup group;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.only(bottom: DdSpace.s8),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.borderDefault))),
          child: Text(
            group.title,
            style: dd.type.caption.copyWith(color: c.textTertiary, fontWeight: FontWeight.w600),
          ),
        ),
        for (final r in group.rows) _Row(row: r),
      ],
    );
  }
}

/// `sg-keyrow`: label (and where) left, keys right; 36 px, subtle rule.
class _Row extends StatelessWidget {
  const _Row({required this.row});
  final KeyHelpRow row;

  @override
  Widget build(BuildContext context) {
    final dd = context.dd;
    final c = dd.colors;
    final l = context.l10n;
    final keys = <Widget>[];
    for (var i = 0; i < row.combos.length; i++) {
      if (i > 0) {
        keys.add(Padding(
          padding: const EdgeInsets.symmetric(horizontal: DdSpace.s6),
          child: Text(l.appKeysOr, style: dd.type.caption.copyWith(color: c.textTertiary)),
        ));
      }
      keys.add(ShellKeys(row.combos[i]));
    }
    if (row.suffix != null) {
      keys.add(Padding(
        padding: const EdgeInsets.only(left: DdSpace.s6),
        child: Text(row.suffix!, style: dd.type.caption.copyWith(color: c.textTertiary)),
      ));
    }
    return Container(
      constraints: const BoxConstraints(minHeight: DdSizesTokens.controlMd),
      padding: const EdgeInsets.symmetric(vertical: DdSpace.s4),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.borderSubtle))),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(row.label, style: dd.type.body.copyWith(color: c.textPrimary)),
                if (row.where != null && row.where!.isNotEmpty)
                  Text(row.where!, style: dd.type.caption.copyWith(color: c.textTertiary)),
              ],
            ),
          ),
          const SizedBox(width: DdSpace.s12),
          Row(mainAxisSize: MainAxisSize.min, children: keys),
        ],
      ),
    );
  }
}
