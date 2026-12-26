import 'package:inti/core/money/currency.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/features/accounts/domain/account.dart';

/// La plata de una cuenta que no es en pesos, en su moneda y con centavos si
/// los hay: "USD 20,50", "−USD 20".
String foreignText(double amount, Currency c, {bool signed = false}) {
  final cents = (amount.abs() * 100).round();
  final whole = Cop.format(cents ~/ 100).substring(1);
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

/// Lo que hay en la cuenta (o lo que se debe en la tarjeta), en su moneda.
String holdsText(Account a) => a.isForeign
    ? foreignText(a.balance / a.rate, a.currency)
    : Cop.format(a.balance);

String holdsSpoken(Account a) => a.isForeign
    ? foreignSpoken(a.balance / a.rate, a.currency)
    : Cop.spoken(a.balance);
