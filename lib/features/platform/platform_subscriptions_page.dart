// «Подписки» of the platform console (ADM-14). STUB: the subscriptions page agent builds it (see the console gap list).
import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import 'platform_widgets.dart';

class PlatformSubscriptionsPage extends StatelessWidget {
  const PlatformSubscriptionsPage({super.key});

  @override
  Widget build(BuildContext context) =>
      PlatformScrollPage(children: [PlatformHead(title: context.l10n.platformNavSubscriptions)]);
}
