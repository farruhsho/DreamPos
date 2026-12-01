import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/db/web_db.dart';
import '../core/design/design.dart';
import '../core/platform/browser_storage.dart';
import '../features/settings/settings_providers.dart' show webStoragePersistedProvider;
import '../l10n/l10n.dart';

/// How the browser keeps the data of this session (docs/WEB.md, risk 1).
enum WebStorageRisk {
  /// Durable storage the browser promised to keep (or cannot tell).
  none,

  /// Only in the page's memory: a reload or a closed tab loses everything.
  lost,

  /// IndexedDB without the multi-tab safety (`unsafeIndexedDb`).
  unsafe,

  /// The browser may evict the site data (no `persist()` grant; Safari
  /// without «На экран Домой» deletes it after 7 days unused).
  notPersisted,
}

/// The risk of drift [storage] with the `persist()` answer [persisted].
WebStorageRisk webStorageRisk({required String? storage, required bool? persisted}) {
  if (storage == 'inMemory') return WebStorageRisk.lost;
  if (storage == 'unsafeIndexedDb') return WebStorageRisk.unsafe;
  if (persisted == false) return WebStorageRisk.notPersisted;
  return WebStorageRisk.none;
}

/// A dismissed warning stays hidden this long ([webStorageRisk] other than
/// `lost`, which is never dismissible).
const webStorageWarningSnooze = Duration(days: 7);

/// Whether a warning dismissed at [dismissedIso] is still hidden at [now].
bool webStorageWarningSnoozed(String? dismissedIso, DateTime now) {
  final at = dismissedIso == null ? null : DateTime.tryParse(dismissedIso);
  if (at == null) return false;
  final d = now.difference(at);
  return !d.isNegative && d < webStorageWarningSnooze;
}

const _dismissedKey = 'dreampos.storageWarnDismissed';

/// Web build: a banner above every screen (setup, PIN, till, back office)
/// when the browser does not keep the data safely. `lost` is a red bar that
/// cannot be closed; the other risks are a warning that can be hidden for
/// [webStorageWarningSnooze]. Native builds return [child] unchanged.
class WebStorageBanner extends ConsumerStatefulWidget {
  const WebStorageBanner({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<WebStorageBanner> createState() => _WebStorageBannerState();
}

class _WebStorageBannerState extends ConsumerState<WebStorageBanner> {
  bool _hidden = webStorageWarningSnoozed(LocalKv.get(_dismissedKey), DateTime.now());

  void _dismiss() {
    LocalKv.set(_dismissedKey, DateTime.now().toIso8601String());
    setState(() => _hidden = true);
  }

  @override
  Widget build(BuildContext context) {
    if (!kIsWeb) return widget.child;
    final persisted = WebDb.storage == 'inMemory' ? null : ref.watch(webStoragePersistedProvider).value;
    final risk = webStorageRisk(storage: WebDb.storage, persisted: persisted);
    if (risk == WebStorageRisk.none || (risk != WebStorageRisk.lost && _hidden)) return widget.child;
    final l = context.l10n;
    final lost = risk == WebStorageRisk.lost;
    return Column(
      children: [
        Material(
          child: SafeArea(
            bottom: false,
            child: DdBanner(
              key: ValueKey('web-storage-${risk.name}'),
              variant: lost ? DdBannerVariant.danger : DdBannerVariant.warning,
              message: switch (risk) {
                WebStorageRisk.lost => l.webStorageLostBanner,
                WebStorageRisk.unsafe => l.webStorageUnsafeBanner,
                _ => l.webStorageNotPersistedBanner,
              },
              onDismiss: lost ? null : _dismiss,
              dismissTooltip: lost ? null : l.commonClose,
            ),
          ),
        ),
        Expanded(child: MediaQuery.removePadding(context: context, removeTop: true, child: widget.child)),
      ],
    );
  }
}
