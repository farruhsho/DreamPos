// Module providers (SA §2.4 RP‑2): moved from lib/core/providers.dart in E3.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../domain/sale_service.dart';
import 'receipt.dart';

final saleServiceProvider = Provider((ref) => SaleService(ref.watch(databaseProvider)));

/// «Поделиться чеком» (phones): the receipt PDF in the share sheet. Tests
/// override it (no share sheet in a widget test).
final receiptSharerProvider = Provider<ReceiptSharer>((_) => shareReceipt);
