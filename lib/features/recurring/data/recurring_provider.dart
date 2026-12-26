import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderBase;

import 'package:inti/core/async/combine.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/storage/stored_set.dart';
import 'package:inti/features/commitments/data/commitments_repository.dart';
import 'package:inti/features/recurring/domain/recurring.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';

/// Cobros que la persona dijo que no son fijos (ver [RecurringCharge.id]).
final dismissedChargesProvider =
    NotifierProvider<DismissedChargesNotifier, Set<String>>(
      DismissedChargesNotifier.new,
    );

class DismissedChargesNotifier extends StoredSet {
  DismissedChargesNotifier() : super('recurring_dismissed');
}

/// De dónde salen los cobros que se repiten (para reintentar si algo falla).
final List<ProviderBase<Object?>> recurringSources = [
  transactionsProvider,
  commitmentsProvider,
];

/// Cobros que se repiten cada mes, detectados en tus movimientos.
///
/// Sin los que la persona descartó y sin los que ya están entre los pagos
/// fijos: el arriendo no puede salir, sumar y avisar dos veces. Por eso espera
/// también los pagos fijos: sin ellos, el total al mes saldría inflado.
final recurringProvider = Provider<AsyncValue<List<RecurringCharge>>>((ref) {
  final txs = ref.watch(transactionsProvider);
  final fixed = ref.watch(commitmentsProvider);
  final now = ref.watch(nowProvider);
  final dismissed = ref.watch(dismissedChargesProvider);
  return combineAsync(
    [txs, fixed],
    () => [
      for (final c in detectRecurring(txs.requireValue, now))
        if (!dismissed.contains(c.id) &&
            !fixed.requireValue.any(
              (f) =>
                  f.ownership == c.ownership &&
                  samePayee(recurringKey(f.title), c.key),
            ))
          c,
    ],
  );
});
