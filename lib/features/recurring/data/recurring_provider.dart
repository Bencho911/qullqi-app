import 'package:flutter_riverpod/flutter_riverpod.dart';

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

/// Cobros que se repiten cada mes, detectados en tus movimientos.
///
/// Sin los que la persona descartó y sin los que ya están entre los pagos
/// fijos: el arriendo no puede salir, sumar y avisar dos veces.
final recurringProvider = Provider<AsyncValue<List<RecurringCharge>>>((ref) {
  final txs = ref.watch(transactionsProvider);
  final now = ref.watch(nowProvider);
  final dismissed = ref.watch(dismissedChargesProvider);
  final fixed = ref.watch(commitmentsProvider).value ?? const [];
  return txs.whenData((list) {
    final found = detectRecurring(
      list,
      now,
    ).where((c) => !dismissed.contains(c.id)).toList();
    return [
      for (final c in found)
        if (!fixed.any(
          (f) =>
              f.ownership == c.ownership &&
              samePayee(recurringKey(f.title), c.key),
        ))
          c,
    ];
  });
});
