import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/clock/clock.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/known_days.dart';

/// De qué días sabe Inti lo que pasó, según los movimientos y los bancos que
/// siguen conectados. Se usa al repartir un gasto entre días y al comparar un
/// periodo con otro.
final knownDaysProvider = Provider<KnownDays>(
  (ref) => KnownDays.of(
    ref.watch(transactionsProvider).value ?? const [],
    ref.watch(nowProvider),
    accounts: ref.watch(accountsProvider).value,
  ),
);
