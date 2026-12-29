import 'package:intl/intl.dart';

/// Monedas en que se puede tener una cuenta.
enum Currency {
  cop('COP', 'Pesos colombianos'),
  usd('USD', 'Dólares'),
  eur('EUR', 'Euros');

  Currency(this.code, this.label);

  final String code;
  final String label;

  /// Los pesos colombianos son la moneda de la app: todo se suma en ellos.
  bool get isHome => this == Currency.cop;
}

/// Una cantidad de plata en otra moneda, con sus centavos.
typedef ForeignAmount = ({Currency currency, double amount});

/// Tasas de cambio de referencia.
///
/// Son valores de demostración fijos: el backend traerá la TRM y las tasas
/// del día. Cada cuenta guarda la tasa con que se convirtió.
abstract final class ExchangeRates {
  static const Map<Currency, double> _pesosPerUnit = {
    Currency.cop: 1,
    Currency.usd: 4100,
    Currency.eur: 4450,
  };

  /// Pesos por una unidad de [c].
  static double of(Currency c) => _pesosPerUnit[c]!;

  /// Cuántos pesos son [amount] unidades de [c].
  static int toCop(num amount, Currency c) => (amount * of(c)).round();
}

final NumberFormat _grouped = NumberFormat('#,##0', 'es_CO');

/// La plata en otra moneda, con centavos si los hay: "USD 1.200", "USD 20,50",
/// "−USD 20". Con [signed], lo que entra lleva su "+".
String foreignText(double amount, Currency c, {bool signed = false}) {
  final cents = (amount.abs() * 100).round();
  final whole = _grouped.format(cents ~/ 100);
  final rest = cents % 100;
  final figure = rest == 0 ? whole : '$whole,${'$rest'.padLeft(2, '0')}';
  final sign = cents == 0
      ? ''
      : amount < 0
      ? '−'
      : signed
      ? '+'
      : '';
  return '$sign${c.code} $figure';
}

/// Lo mismo para el lector de pantalla: "menos 20,50 dólares".
String foreignSpoken(double amount, Currency c) {
  final figure = foreignText(amount.abs(), c).substring(c.code.length + 1);
  return '${amount < 0 ? 'menos ' : ''}$figure ${c.label.toLowerCase()}';
}
