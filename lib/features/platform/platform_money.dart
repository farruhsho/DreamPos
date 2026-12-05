// «Оплаты» (ADM-18) and «Поступления» (ADM-21) of the platform console. STUB: the money page agent builds it (see the console gap list).
import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import 'platform_widgets.dart';

class PlatformPaymentsPage extends StatelessWidget {
  const PlatformPaymentsPage({super.key});

  @override
  Widget build(BuildContext context) =>
      PlatformScrollPage(children: [PlatformHead(title: context.l10n.platformNavPayments)]);
}

class PlatformIncomePage extends StatelessWidget {
  const PlatformIncomePage({super.key});

  @override
  Widget build(BuildContext context) =>
      PlatformScrollPage(children: [PlatformHead(title: context.l10n.platformNavIncome)]);
}
