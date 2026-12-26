import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/async/combine.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/features/anomalies/domain/anomalies.dart';
import 'package:inti/features/notifications/data/dismissed_notices.dart';
import 'package:inti/features/notifications/domain/notice.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';

/// Cobros que conviene mirar dos veces, detectados en tus movimientos. Sin los
/// que la persona ya aclaró ("fueron dos compras").
final anomaliesProvider = Provider<AsyncValue<List<Anomaly>>>((ref) {
  final txs = ref.watch(transactionsProvider);
  final now = ref.watch(nowProvider);
  final dismissed = ref.watch(dismissedNoticesProvider);
  return combineAsync(
    [txs],
    () => [
      for (final a in detectAnomalies(txs.requireValue, now))
        if (!dismissed.contains(anomalyNoticeId(a))) a,
    ],
  );
});
