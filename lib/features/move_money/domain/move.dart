import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/money/money.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/taxes/domain/tax_calendar.dart'
    show gmfPerThousand;

/// Lo más que se puede mover en un solo traslado desde Inti. Cuánto va en el
/// día lo cuenta el banco: aquí no se promete ese límite.
const int moveLimit = 5000000;

/// Monto desde el que se pide confirmación reforzada (PIN además de huella).
const int highAmountThreshold = 2000000;

/// Cuánto se espera la respuesta del banco. Después no se sabe si se movió:
/// la pantalla no se puede cerrar mientras tanto, así que tiene que terminar.
const Duration moveTimeout = Duration(seconds: 60);

/// Lo que el banco cobraría de 4x1000 por mover [amount], si la cuenta no está
/// exenta.
int gmfOf(int amount) => amount * gmfPerThousand ~/ 1000;

/// Lo más que se puede mover de una cuenta con [balance] dejando con qué pagar
/// el 4x1000.
int allButGmf(int balance) {
  var amount = balance * 1000 ~/ (1000 + gmfPerThousand);
  // El impuesto se redondea hacia abajo: a veces cabe un peso más.
  while (amount + 1 + gmfOf(amount + 1) <= balance) {
    amount++;
  }
  return amount;
}

/// Por qué no se puede mover la plata, antes de intentarlo.
enum MoveProblem {
  missingAccount,
  sameAccount,
  sourceIsCard,
  noAmount,
  insufficientFunds,
  overLimit,
  sourceDisconnected,
  sourceManual,
  paymentsNotEnabled,

  /// La otra cuenta se lleva a mano: ningún banco puede mandarle plata.
  destinationManual,
  overCardDebt;

  /// Es de la cuenta de origen, no del monto: se arregla con otra cuenta o
  /// con un permiso.
  bool get blocksSource => switch (this) {
    sourceDisconnected || sourceManual || paymentsNotEnabled => true,
    _ => false,
  };

  /// Es de la cuenta a donde va: se arregla con otra.
  bool get blocksDestination => this == destinationManual;
}

/// Revisa una orden de movimiento. Devuelve `null` si se puede intentar.
MoveProblem? validateMove({
  required Account? from,
  required Account? to,
  required int amount,
}) {
  // Lo de las cuentas va primero: sin eso, el monto da igual.
  final source = from == null ? null : _sourceProblem(from);
  if (source != null && source.blocksSource) return source;
  if (to?.isManual ?? false) return MoveProblem.destinationManual;
  if (amount <= 0) return MoveProblem.noAmount;
  if (from == null || to == null) return MoveProblem.missingAccount;
  if (from.id == to.id) return MoveProblem.sameAccount;
  if (source != null) return source;
  if (amount > from.balance) return MoveProblem.insufficientFunds;
  if (amount > moveLimit) return MoveProblem.overLimit;
  if (to.isCard && amount > to.debt) return MoveProblem.overCardDebt;
  return null;
}

MoveProblem? _sourceProblem(Account from) {
  if (from.isCard) return MoveProblem.sourceIsCard;
  if (from.status == ConnectionStatus.needsReconnect) {
    return MoveProblem.sourceDisconnected;
  }
  if (from.isManual) return MoveProblem.sourceManual;
  if (!from.paymentsEnabled) return MoveProblem.paymentsNotEnabled;
  return null;
}

/// Mensaje para la persona: qué pasa y qué puede hacer.
String moveProblemMessage(
  MoveProblem p, {
  Account? from,
  Account? to,
}) => switch (p) {
  MoveProblem.noAmount =>
    to?.isCard ?? false
        ? 'Escribe cuánto vas a pagar.'
        : 'Escribe cuánto vas a mover.',
  MoveProblem.missingAccount => 'Elige las dos cuentas.',
  MoveProblem.sameAccount => 'Elige dos cuentas distintas.',
  MoveProblem.sourceIsCard =>
    'Desde una tarjeta de crédito no se puede mover plata.',
  // Corto: debajo va el botón para reconectarla.
  MoveProblem.sourceDisconnected =>
    'Venció el permiso de ${from?.institution ?? 'esa cuenta'}.',
  MoveProblem.sourceManual =>
    'A ${from?.shortName ?? 'esa cuenta'} la llevas a mano: desde ahí no se '
        'puede mover plata. Elige otra.',
  MoveProblem.paymentsNotEnabled =>
    'Aún no permites mover plata desde ${from?.shortName ?? 'esa cuenta'}.',
  MoveProblem.destinationManual => _toManual(to),
  MoveProblem.insufficientFunds =>
    'En ${from?.shortName ?? 'esa cuenta'} hay '
        '${Cop.inText(from?.balance ?? 0)}. Baja el monto o elige otra cuenta.',
  MoveProblem.overLimit =>
    to?.isCard ?? false
        ? 'Desde Inti puedes pagar hasta ${Cop.format(moveLimit)} de una vez. '
              'Para más, usa la app de tu banco.'
        : 'Desde Inti puedes mover hasta ${Cop.format(moveLimit)} por '
              'traslado. Para más, usa la app de tu banco.',
  MoveProblem.overCardDebt =>
    'Debes ${Cop.format(to?.debt ?? 0)}. No hace falta pagar más.',
};

/// Por qué Inti no manda plata a una cuenta que se lleva a mano, y qué hacer
/// para que las dos queden bien: el movimiento lo trae el banco y ahí se dice
/// que fue un traslado.
String _toManual(Account? to) {
  final name = to?.shortName ?? 'esa cuenta';
  return to?.kind == AccountKind.cash
      ? 'Desde aquí no se manda plata a $name. Saca del cajero: el retiro '
            'llega solo a Movimientos y ahí dices que fue un traslado a $name.'
      : 'Inti no está conectado con $name. Pásala desde la app de tu banco: '
            'el movimiento llega solo y ahí dices que fue un traslado a $name.';
}

/// Una orden lista para mandar.
@immutable
class MoveOrder {
  const MoveOrder({
    required this.from,
    required this.to,
    required this.amount,
    required this.requestId,
  });

  /// Como estaban antes de mover: sirven para decir cómo quedan.
  final Account from;
  final Account to;
  final int amount;

  /// El mismo en cada reintento, para que el banco no la ejecute dos veces.
  final String requestId;

  bool get paysCard => to.isCard;

  /// Lo que queda en la cuenta de donde sale.
  int get fromAfter => from.balance - amount;

  /// Lo que queda en la otra o, si es una tarjeta, lo que se sigue debiendo.
  int get toAfter =>
      paysCard ? math.max(0, to.debt - amount) : to.balance + amount;

  /// Lo que el banco cobraría de 4x1000 si la cuenta no está exenta.
  int get gmf => gmfOf(amount);

  /// Lo que queda no alcanza para el 4x1000: el banco puede rechazarla.
  bool get shortForGmf => fromAfter < gmf;

  bool isSame(Account from, Account to, int amount) =>
      this.from.id == from.id && this.to.id == to.id && this.amount == amount;

  /// Si el saldo de [from], como está ahora, ya bajó lo de esta orden.
  bool wentOut(Account from) => this.from.balance - from.balance >= amount;
}

/// Las órdenes que se mandaron y no se supo cómo quedaron. Van con la orden y
/// no con la pantalla: quien la cierra, no ve bajar su saldo y manda otra igual
/// pide la misma, y el banco no la ejecuta dos veces. Si el saldo ya bajó, esa
/// salió, y la que se pide ahora es otra.
final unansweredOrdersProvider = Provider<List<MoveOrder>>((ref) => []);

enum MoveStatus {
  /// El banco confirmó: la plata ya está en la otra cuenta.
  done,

  /// El banco recibió la orden pero aún no confirma.
  pending,

  /// El banco la rechazó: no salió plata.
  rejected,

  /// No se alcanzó a mandar: no salió plata.
  notSent,

  /// Se mandó y se perdió la respuesta: puede que sí se haya movido.
  unknown;

  /// Se puede volver a intentar sin riesgo de mover la plata dos veces.
  bool get canRetry => this == rejected || this == notSent;
}

/// La orden no salió del teléfono: no se movió plata. Cualquier otra falla al
/// mover significa que no se sabe.
class MoveNotSent implements Exception {
  const MoveNotSent();

  @override
  String toString() => 'MoveNotSent()';
}

/// Resultado de mover plata.
@immutable
class MoveResult {
  const MoveResult({
    required this.status,
    required this.reference,
    required this.when,
    this.reason,
  });

  final MoveStatus status;

  /// Número de comprobante para soporte. Vacío si el banco no dio uno.
  final String reference;
  final DateTime when;

  /// Motivo del rechazo, en palabras de la persona.
  final String? reason;
}
