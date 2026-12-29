import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/data/one_step.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/transactions/data/ledger.dart';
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
abstract interface class AccountOwner {
  /// Pasa la cuenta [id] de [from] a [to], con [movements] (sus ids). O quedan
  /// los dos cambios o ninguno. Con [from] y [to] al revés, lo deshace.
  Future<void> change(
    String id, {
    required Ownership from,
    required Ownership to,
    Set<String> movements,
  });
}

/// Sin servidor son dos pasos: la cuenta y sus movimientos.
class LocalAccountOwner implements AccountOwner {
  const LocalAccountOwner({required this.accounts, required this.ledger});

  final AccountsRepository accounts;
  final LocalLedger ledger;

  @override
  Future<void> change(
    String id, {
    required Ownership from,
    required Ownership to,
    Set<String> movements = const {},
  }) => ledger.inOneStep((step) async {
    await _setOwner(id, to);
    try {
      // Como están ahora: entre el cambio y "Deshacer" pudo cambiar otra cosa
      // de ellos (la categoría, una nota) y eso no se pierde.
      await step.editAll(movements, (t) => t.copyWith(ownership: to));
    } on Object {
      await _setOwner(id, from);
      rethrow;
    }
  });

  /// Si solo se pierde la respuesta, la cuenta ya cambió: sus movimientos
  /// tienen que cambiar con ella.
  Future<void> _setOwner(String id, Ownership owner) => askOnce(
    () => accounts.setOwnership(id, owner),
    done: () async =>
        (await currentOf(accounts.watch()))
            .any((a) => a.id == id && a.ownership == owner),
  );
}

final accountOwnerProvider = Provider<AccountOwner>(
  (ref) => LocalAccountOwner(
    accounts: ref.watch(accountsRepositoryProvider),
    ledger: ref.watch(localLedgerProvider),
  ),
);
