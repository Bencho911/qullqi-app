import 'package:flutter/foundation.dart' show immutable;

import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/transactions/domain/transaction.dart';
import 'package:inti/features/transactions/domain/transaction_filter.dart';

/// De dónde salió y a dónde llegó un posible traslado.
@immutable
class TransferGuess {
  const TransferGuess({required this.from, required this.to});

  /// La otra cuenta es la que dijo la persona o Inti. Si no se sabe, el banco
  /// solo manda un texto ("De Bancolombia a Nequi", "Pago tarjeta Visa") y es
  /// la que ese texto nombra.
  factory TransferGuess.of(Transaction t, List<Account> accounts) {
    final own = accounts.where((a) => a.id == t.accountId).firstOrNull;
    final text = normalizeForSearch(t.title);
    final other = t.counterpartId != null
        ? accounts.where((a) => a.id == t.counterpartId).firstOrNull
        : accounts
              .where((a) => a.id != t.accountId)
              .where((a) => text.contains(normalizeForSearch(_nameOf(a))))
              .firstOrNull;
    return t.comesIn
        ? TransferGuess(from: other, to: own)
        : TransferGuess(from: own, to: other);
  }

  /// `null` si no se reconoce la cuenta.
  final Account? from;
  final Account? to;

  /// La cuenta del otro lado de la de [t].
  Account? otherThan(Transaction t) => t.comesIn ? from : to;

  /// Una tarjeta se reconoce por su nombre ("Visa"): la cuenta de ese banco
  /// también lleva el del banco.
  static String _nameOf(Account a) =>
      a.isCard ? a.nickname ?? a.institution : a.institution;
}

/// Cómo se llama un movimiento en una lista.
///
/// Un traslado que se anotó a mano como gasto, sin decir dónde fue, no sigue
/// llamándose "Gasto" ni "Mercado": dice de dónde a dónde pasó la plata. Lo que
/// escribió el banco o la persona se queda ("Retiro cajero Calle 72").
String movementName(Transaction t, List<Account> accounts) {
  if (!t.isTransfer || t.source != TransactionSource.manual) return t.title;
  final written =
      !Categories.all.any((c) => c.name == t.title) &&
      ![
        for (final kind in [TransactionKind.expense, TransactionKind.income])
          for (final cash in [false, true])
            Transaction.untitled(kind, cash: cash),
      ].contains(t.title);
  if (written) return t.title;
  final TransferGuess(:from, :to) = TransferGuess.of(t, accounts);
  return from == null || to == null
      ? t.kind.label
      : 'De ${from.shortName} a ${to.shortName}';
}

/// Lo que queda al responder si fue un traslado, con [other] del otro lado si
/// se sabe. Si no lo fue, vuelve a contar como lo que era: un ingreso si la
/// plata llegó, un gasto si salió. [categoryId] es la que tenía antes de
/// marcarlo, si se sabe.
Transaction resolveTransfer(
  Transaction t, {
  required bool isTransfer,
  Account? other,
  String? categoryId,
}) {
  if (isTransfer) {
    return t.copyWith(
      needsReview: false,
      kind: TransactionKind.transfer,
      categoryId: Categories.internal.id,
      incoming: t.comesIn,
      counterpartId: () => other?.id,
    );
  }
  return t.kind == TransactionKind.transfer
      ? t.copyWith(
          needsReview: false,
          kind: t.incoming ? TransactionKind.income : TransactionKind.expense,
          categoryId: categoryId ?? Categories.other.id,
          incoming: false,
          counterpartId: () => null,
        )
      : t.copyWith(needsReview: false);
}
