import 'dart:math' as math;

import 'package:inti/features/accounts/domain/account.dart';

/// Cuánto pagar de una tarjeta, a un toque.
enum CardAmount {
  /// Lo que pide la tarjeta este mes.
  total('Total', 'Pago total'),

  /// Lo menos que recibe.
  minimum('Mínimo', 'Pago mínimo'),

  /// Lo de este mes y lo que viene después.
  everything('Todo lo que debes', 'Todo lo que debes'),

  /// Lo que escriba la persona.
  other('Otro valor', 'Otro valor');

  CardAmount(this.label, this.spoken);

  final String label;

  /// Nombre completo, para el lector de pantalla.
  final String spoken;
}

/// Las opciones de [card] con su valor en pesos. No salen las que no aplican:
/// un mínimo igual al total, o "todo" cuando este mes ya lo pide todo.
Map<CardAmount, int> cardAmounts(Account card) {
  final total = math.min(card.statementBalance ?? card.debt, card.debt);
  final minimum = math.min(card.minimumPayment ?? 0, total);
  return {
    if (total > 0) CardAmount.total: total,
    if (minimum > 0 && minimum < total) CardAmount.minimum: minimum,
    if (card.debt > total) CardAmount.everything: card.debt,
  };
}
