// Module providers (SA §2.4 RP‑2): moved from lib/core/providers.dart in E3.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../domain/shift_service.dart';

final shiftServiceProvider = Provider((ref) => ShiftService(ref.watch(databaseProvider)));
