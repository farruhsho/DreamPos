import '../l10n/l10n.dart';
import 'routes.dart';

/// Main navigation: the [routeMetas] listed in the menu, in their order
/// (sidebar, rail, drawer and the till menu filter them by permission).
final List<RouteMeta> navItems = [
  for (final m in routeMetas)
    if (m.showInNav) m,
];

/// Caption of a sidebar section ([RouteMeta.group]).
String navGroupLabel(AppLocalizations l, int group) => switch (group) {
      0 => l.appGroupOperations,
      1 => l.appGroupManagement,
      _ => l.appGroupAdmin,
    };
