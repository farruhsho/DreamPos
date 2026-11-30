// Module providers (SA §2.4 RP‑2): moved from lib/core/providers.dart in E3.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../domain/stock_service.dart';

final stockServiceProvider = Provider((ref) => StockService(ref.watch(databaseProvider)));
