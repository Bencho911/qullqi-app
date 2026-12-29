import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/api/api_config.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/data/latency.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/move_money/domain/move.dart';
import 'package:inti/features/transactions/data/ledger.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

/// Mueve plata entre cuentas propias. La versión real usará la iniciación
/// de pagos de Open Finance del banco de origen; la app solo depende de
/// esta interfaz.
abstract interface class MoneyMover {
  /// Manda la orden. Con el mismo [requestId] el banco la ejecuta una sola
  /// vez, aunque se mande de nuevo.
  ///
  /// Lanza [MoveNotSent] si no alcanzó a salir. Cualquier otro error es que se
  /// perdió la respuesta: no se sabe si la plata se movió.
  Future<MoveResult> move({
    required Account from,
    required Account to,
    required int amount,
    String? requestId,
  });
}

final moneyMoverProvider = Provider<MoneyMover>(
  (ref) => ref.watch(apiBaseUrlProvider) != null
      ? const NoMoneyMover()
      : MockMoneyMover(
          accounts: ref.watch(accountsRepositoryProvider),
          transactions: ref.watch(transactionsRepositoryProvider),
          ledger: ref.watch(ledgerProvider),
          now: ref.watch(clockProvider),
          latency: ref.watch(mockLatencyProvider),
        ),
);

/// Con el servidor no hay conexión con los bancos: de aquí no sale ninguna
/// orden, y decir que salió sería mentir.
class NoMoneyMover implements MoneyMover {
  const NoMoneyMover();

  @override
  Future<MoveResult> move({
    required Account from,
    required Account to,
    required int amount,
    String? requestId,
  }) async => throw const MoveNotSent();
}

/// Simulación con las reglas del producto:
/// - Nequi y Daviplata confirman al instante.
/// - Los bancos tradicionales quedan "en proceso" (llega hoy).
/// - Montos terminados en 13 se rechazan, en 14 pierden la respuesta después
///   de mover y en 15 no alcanzan a salir (para probar cada resultado).
class MockMoneyMover implements MoneyMover {
  MockMoneyMover({
    required this.accounts,
    required this.transactions,
    required this.ledger,
    required this.now,
    required this.latency,
  });

  final AccountsRepository accounts;
  final TransactionsRepository transactions;
  final Ledger ledger;
  final DateTime Function() now;
  final Duration latency;

  static const _instant = {'nequi', 'daviplata'};

  /// Lo ya ejecutado, por `requestId`: repetir la orden devuelve lo mismo.
  final Map<String, MoveResult> _executed = {};

  @override
  Future<MoveResult> move({
    required Account from,
    required Account to,
    required int amount,
    String? requestId,
  }) async {
    // A lo que se lleva a mano no llega ningún banco: ni se manda la orden.
    if (from.isManual || to.isManual) throw const MoveNotSent();
    await Future<void>.delayed(latency * 2);
    if (_executed[requestId] case final done?) return done;
    if (amount % 100 == 15) throw const MoveNotSent();
    final when = now();
    final reference = 'QL${when.millisecondsSinceEpoch % 100000000}';

    if (amount % 100 == 13) {
      return MoveResult(
        status: MoveStatus.rejected,
        reference: reference,
        when: when,
        reason: '${from.institution} no autorizó la operación.',
      );
    }

    final result = MoveResult(
      status: _instant.contains(from.id) ? MoveStatus.done : MoveStatus.pending,
      reference: reference,
      when: when,
    );

    // Se descuenta del origen y se suma al destino (o baja la deuda).
    await accounts.applyDelta(from.id, -amount);
    await accounts.applyDelta(to.id, amount);
    final title = to.isCard
        ? 'Pago ${to.shortName}'
        : 'De ${from.shortName} a ${to.shortName}';
    await transactions.add(
      Transaction(
        id: ledger.newId('mv'),
        title: title,
        amount: amount,
        kind: TransactionKind.transfer,
        accountId: from.id,
        categoryId: Categories.internal.id,
        ownership: from.ownership,
        date: when,
        note: 'Comprobante $reference',
        source: TransactionSource.inti,
        counterpartId: to.id,
        pending: result.status == MoveStatus.pending,
      ),
    );
    if (requestId != null) _executed[requestId] = result;
    if (amount % 100 == 14) throw TimeoutException('Sin respuesta del banco');
    return result;
  }
}
