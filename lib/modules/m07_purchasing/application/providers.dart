// Module providers (SA §2.4 RP‑2): moved from lib/core/providers.dart in E3.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../../m06_stock/application/providers.dart';
import '../domain/receipt_service.dart';
import '../domain/supplier_service.dart';

final supplierLedgerServiceProvider = Provider((ref) => SupplierLedgerService(ref.watch(databaseProvider)));
final receiptServiceProvider = Provider((ref) => ReceiptService(
      ref.watch(databaseProvider),
      ref.watch(stockServiceProvider),
      ref.watch(supplierLedgerServiceProvider),
    ));
