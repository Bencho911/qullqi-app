import 'package:flutter/foundation.dart' show immutable;

import 'package:inti/core/money/money.dart';
import 'package:inti/features/accounts/domain/account.dart';

/// El monto que se está escribiendo.
///
/// Se escribe en la moneda de la cuenta: 20 en una cuenta en dólares son
/// USD 20. Al cambiar de cuenta, lo que la persona escribió sigue siendo el
/// mismo número; lo que ya se sabía en pesos (el total de una factura) se
/// convierte, porque leer $85.400 como USD 85.400 sería un error de millones.
@immutable
class TypedAmount {
  /// Lo que escribió la persona, como lo guarda el teclado: "20,5".
  const TypedAmount.typed(this._digits) : _pesos = null;

  /// Un valor que ya se sabía, en pesos.
  const TypedAmount.pesos(this._pesos) : _digits = null;

  final String? _digits;
  final int? _pesos;

  bool get isEmpty => _digits?.isEmpty ?? _pesos == null;

  /// Lo que muestra el teclado para esa cuenta.
  String digitsIn(Account? a) {
    final foreign = a?.isForeign ?? false;
    final digits = _digits;
    // Los pesos se escriben sin centavos.
    if (digits != null) return foreign ? digits : digits.split(',').first;
    final pesos = _pesos;
    if (pesos == null) return '';
    if (!foreign) return '$pesos';
    final cents = (pesos / a!.rate * 100).round();
    final rest = cents % 100;
    return rest == 0
        ? '${cents ~/ 100}'
        : '${cents ~/ 100},${'$rest'.padLeft(2, '0')}';
  }

  /// Cuánto es en pesos con la tasa de la cuenta. Es la misma con la que se
  /// dice su saldo: así, gastar 20 dólares resta 20 dólares.
  int inPesos(Account? a) {
    final digits = digitsIn(a);
    if (a == null || !a.isForeign) return AmountInput.value(digits);
    return _pesos ?? (AmountInput.exact(digits) * a.rate).round();
  }
}
