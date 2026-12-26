import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/business/domain/bill.dart';
import 'package:inti/features/business/domain/business.dart';
import 'package:inti/features/commitments/domain/commitment.dart';
import 'package:inti/features/recurring/domain/recurring.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

/// Un gasto puede ser el pago de un compromiso si cae entre estos días antes y
/// después de su vencimiento.
const int _paidDaysBefore = 15;
const int _paidDaysAfter = 10;

/// Cuánto puede cambiar el valor de un mes a otro y seguir siendo el mismo
/// pago (el recibo de internet nunca llega igual).
const double _sameValue = 0.1;

/// Cuántos meses adelante se busca el que sigue por pagar.
const int _cyclesAhead = 12;

/// Id del gasto que se anota al decir "ya lo pagué". Sale del pago: anotarlo
/// dos veces no lo duplica.
String paymentMovementId(Commitment c) =>
    '${c.kind == CommitmentKind.tax ? ivaPaymentPrefix : 'pago-fijo-'}'
    '${paymentCycle(c.id, c.due)}';

/// Si ese pago de ese mes ya se hizo: la persona lo dijo, o hay un gasto con
/// el mismo nombre y casi el mismo valor cerca de la fecha.
bool _isPaid(
  Commitment c, {
  required List<Transaction> transactions,
  required Set<String> settled,
}) {
  if (settled.contains(paymentCycle(c.id, c.due))) return true;
  final movement = paymentMovementId(c);
  final name = recurringKey(c.title);
  return transactions.any((t) {
    if (t.id == movement) return true;
    // Lo barato primero: el nombre solo se compara si todo lo demás calza.
    if (!t.isExpense || t.ownership != c.ownership) return false;
    final before = daysBetween(t.date, c.due);
    if (before > _paidDaysBefore || before < -_paidDaysAfter) return false;
    if ((t.amount - c.amount).abs() > c.amount * _sameValue) return false;
    return samePayee(recurringKey(t.title), name);
  });
}

/// El mes de un pago fijo que sigue por pagar. Pagar uno deja listo el
/// siguiente: si no, el disponible restaría otra vez lo que ya salió.
Commitment currentCycle(
  Commitment c, {
  required List<Transaction> transactions,
  required Set<String> settled,
}) {
  var cycle = c;
  for (var n = 1; n <= _cyclesAhead; n++) {
    if (!_isPaid(cycle, transactions: transactions, settled: settled)) break;
    cycle = c.inMonths(n);
  }
  return cycle;
}

/// El pago del IVA de un bimestre.
Commitment ivaCommitment(IvaEstimate iva) => Commitment(
  id: 'iva:${iva.period.id}',
  title: 'IVA de ${iva.label}',
  amount: iva.toPay,
  due: iva.due,
  ownership: Ownership.business,
  kind: CommitmentKind.tax,
);

/// Si el IVA de [period] ya se pagó, según lo que dijo la persona.
bool ivaPaid(
  IvaPeriod period, {
  required List<Transaction> transactions,
  required Set<String> settled,
}) {
  final id = 'iva:${period.id}';
  final cycle = paymentCycle(id, period.due);
  return settled.contains(cycle) ||
      transactions.any((t) => t.id == '$ivaPaymentPrefix$cycle');
}

/// Lo que hay por pagar y no es una tarjeta: los pagos fijos, el IVA de cada
/// bimestre abierto y lo que el negocio debe a proveedores.
///
/// Es la misma lista en el Inicio, los pagos, los avisos y los recordatorios
/// del teléfono.
List<Commitment> openCommitments({
  required List<Commitment> fixed,
  required List<Transaction> transactions,
  required List<Invoice> invoices,
  required List<Bill> bills,
  required Set<String> settled,
  required DateTime now,
}) => withBillCommitments([
  for (final c in fixed)
    currentCycle(c, transactions: transactions, settled: settled),
  for (final iva in openIva(
    invoices,
    transactions,
    now,
    paid: (p) => ivaPaid(p, transactions: transactions, settled: settled),
  ))
    if (iva.toPay > 0) ivaCommitment(iva),
], bills);
