// Module providers (SA §2.4 RP‑2): moved from lib/core/providers.dart in E3.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../domain/gift_card_service.dart';

final giftCardServiceProvider = Provider((ref) => GiftCardService(ref.watch(databaseProvider)));
