import 'package:flutter/foundation.dart' show immutable;

import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/transactions/domain/transaction.dart';
import 'package:inti/features/transactions/domain/transaction_filter.dart';

/// De dónde salió y a dónde llegó un posible traslado.
@immutable
class TransferGuess {
  const TransferGuess({required this.from, required this.to});

  /// El banco solo manda un texto ("De Bancolombia a Nequi", "Pago tarjeta
  /// Visa"): la otra cuenta es la que ese texto nombra.
  factory TransferGuess.of(Transaction t, List<Account> accounts) {
    final own = accounts.where((a) => a.id == t.accountId).firstOrNull;
    final text = normalizeForSearch(t.title);
    final other = accounts
        .where((a) => a.id != t.accountId)
        .where((a) => text.contains(normalizeForSearch(_nameOf(a))))
        .firstOrNull;
    return t.kind == TransactionKind.income
        ? TransferGuess(from: other, to: own)
        : TransferGuess(from: own, to: other);
  }

  /// `null` si no se reconoce la cuenta.
  final Account? from;
  final Account? to;

  /// Una tarjeta se reconoce por su nombre ("Visa"): la cuenta de ese banco
  /// también lleva el del banco.
  static String _nameOf(Account a) =>
      a.isCard ? a.nickname ?? a.institution : a.institution;
}

/// Lo que queda al responder si fue un traslado. Si no lo fue, vuelve a contar
/// como lo que era; lo que el banco traía como traslado queda de gasto.
Transaction resolveTransfer(Transaction t, {required bool isTransfer}) {
  if (isTransfer) {
    return t.copyWith(
      needsReview: false,
      kind: TransactionKind.transfer,
      categoryId: Categories.internal.id,
    );
  }
  return t.kind == TransactionKind.transfer
      ? t.copyWith(
          needsReview: false,
          kind: TransactionKind.expense,
          categoryId: Categories.other.id,
        )
      : t.copyWith(needsReview: false);
}
