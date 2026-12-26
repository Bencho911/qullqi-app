import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/data/one_step.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

/// Los movimientos que cuentan en la misma parte que su cuenta: los que
/// quedarían del otro lado si solo cambiara ella.
///
/// Uno que ya se había pasado aparte (un gasto del negocio pagado con la cuenta
/// personal) no entra: esa decisión fue de la persona.
List<Transaction> movementsWith(Account account, Iterable<Transaction> all) => [
  for (final t in all)
    if (t.accountId == account.id && t.ownership == account.ownership) t,
];

/// Cambia de quién es una cuenta, sola o con los movimientos que ya tiene.
class AccountOwner {
  const AccountOwner({required this.accounts, required this.transactions});

  final AccountsRepository accounts;
  final TransactionsRepository transactions;

  /// Pasa la cuenta [id] de [from] a [to], con [movements] (sus ids). O quedan
  /// los dos cambios o ninguno. Con [from] y [to] al revés, lo deshace.
  Future<void> change(
    String id, {
    required Ownership from,
    required Ownership to,
    Set<String> movements = const {},
  }) async {
    await accounts.setOwnership(id, to);
    if (movements.isEmpty) return;
    try {
      // Como están ahora: entre el cambio y "Deshacer" pudo cambiar otra cosa
      // de ellos (la categoría, una nota) y eso no se pierde.
      final now = await currentOf(transactions.watch());
      await transactions.updateAll([
        for (final t in now)
          if (movements.contains(t.id)) t.copyWith(ownership: to),
      ]);
    } on Object {
      await accounts.setOwnership(id, from);
      rethrow;
    }
  }
}

final accountOwnerProvider = Provider<AccountOwner>(
  (ref) => AccountOwner(
    accounts: ref.watch(accountsRepositoryProvider),
    transactions: ref.watch(transactionsRepositoryProvider),
  ),
);
