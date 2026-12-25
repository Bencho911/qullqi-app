import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/debts/domain/debt_plan.dart';

/// Tasa que se supone cuando la tarjeta no trae la suya. La pantalla tiene
/// que decir cuándo la usa ([DebtInput.rateAssumed]).
const double assumedCardRate = 0.26;

/// Parte de la deuda que se supone como mínimo si la tarjeta no lo trae.
const double _assumedMinimum = 0.05;

DebtInput _debtOf(Account a) => DebtInput(
  id: a.id,
  name: a.listName,
  balance: a.debt,
  annualRate: a.interestRate ?? assumedCardRate,
  rateAssumed: a.interestRate == null,
  minimum: a.minimumPayment ?? (a.debt * _assumedMinimum).round(),
);

/// Las tarjetas con saldo, como deudas para planear.
List<DebtInput> debtsOf(Iterable<Account> accounts) => [
  for (final a in accounts)
    if (a.isCard && a.debt > 0) _debtOf(a),
];

/// Qué pasa si a esta tarjeta solo se le paga el mínimo. `null` si no se debe
/// nada o si no se sabe su tasa o su mínimo: no se inventa un costo.
DebtResult? minimumOnly(Account a) {
  if (a.debt <= 0 || a.interestRate == null || a.minimumPayment == null) {
    return null;
  }
  return simulateDebtPlan(
    debts: [_debtOf(a)],
    monthlyPayment: a.minimumPayment!,
    strategy: DebtStrategy.avalanche,
    redirectFreed: false,
  );
}
