import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/business/domain/bill.dart';
import 'package:inti/features/business/domain/business.dart';
import 'package:inti/features/commitments/domain/commitment.dart';
import 'package:inti/features/home/domain/money_summary.dart' show MoneySummary;
import 'package:inti/features/recurring/domain/recurring.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

/// Un gasto puede ser el pago de un compromiso si cae entre estos días antes y
/// después de su vencimiento. Entre los dos cubren todo el mes: uno que llegara
/// tarde y no calzara con ningún mes se restaría dos veces.
const int _paidDaysBefore = 15;
const int _paidDaysAfter = 15;

/// Cuánto puede cambiar el valor de un mes a otro y seguir siendo el mismo
/// pago (el recibo de internet nunca llega igual).
const double _sameValue = 0.1;

/// Cuántos meses adelante se busca el que sigue por pagar.
const int _cyclesAhead = 12;

/// Así empieza el id del gasto con que se paga un pago fijo.
const String _fixedPayment = 'pago-fijo-';

/// Id del gasto que se anota al decir "ya lo pagué". Sale del pago: anotarlo
/// dos veces no lo duplica.
String paymentMovementId(Commitment c) =>
    '${c.kind == CommitmentKind.tax ? ivaPaymentPrefix : _fixedPayment}'
    '${paymentCycle(c.id, c.due)}';

/// El gasto con que se pagó [c]: el que se anotó con "ya lo pagué" o, si no, el
/// más cercano a la fecha con el mismo nombre y casi el mismo valor.
///
/// [used] son los que ya pagaron algo: cada gasto cierra un solo pago. [names],
/// los nombres de los pagos fijos: "Celular Claro" no paga el de "Celular Claro
/// de mamá". [daysAfter], hasta cuándo pudo llegar.
Transaction? _paidWith(
  Commitment c, {
  required List<Transaction> transactions,
  required Set<String> used,
  required Set<String> names,
  required int daysAfter,
}) {
  final movement = paymentMovementId(c);
  final name = recurringKey(c.title);
  Transaction? best;
  for (final t in transactions) {
    if (t.id == movement) return t;
    // Lo barato primero: el nombre solo se compara si todo lo demás calza.
    if (!t.isExpense || t.ownership != c.ownership) continue;
    // El que se anotó con "ya lo pagué" es de otro mes o de otro pago.
    if (t.id.startsWith(_fixedPayment) || used.contains(t.id)) continue;
    final before = daysBetween(t.date, c.due);
    if (before > _paidDaysBefore || before < -daysAfter) continue;
    if ((t.amount - c.amount).abs() > c.amount * _sameValue) continue;
    final key = recurringKey(t.title);
    if (!samePayee(key, name) || key != name && names.contains(key)) continue;
    if (best == null || before.abs() < daysBetween(best.date, c.due).abs()) {
      best = t;
    }
  }
  return best;
}

/// Los meses de un pago fijo que faltan por pagar: el más viejo y los que
/// vencen en los próximos 30 días. Sin estos, el disponible saldría inflado
/// justo mientras el primero está vencido.
///
/// De los vencidos solo está el más viejo: a quien nunca marca sus pagos se le
/// restaría uno más cada mes. [used] y [names], como en [_paidWith].
List<Commitment> openCycles(
  Commitment c, {
  required List<Transaction> transactions,
  required Set<String> settled,
  required DateTime now,
  Set<String>? used,
  Set<String> names = const {},
}) {
  final taken = used ?? <String>{};
  final open = <Commitment>[];
  for (var n = 0; n <= _cyclesAhead; n++) {
    final cycle = c.inMonths(n);
    final days = daysBetween(now, cycle.due);
    if (open.isNotEmpty && days > MoneySummary.horizonDaysDefault) break;
    final said = settled.contains(paymentCycle(cycle.id, cycle.due));
    final paid = _paidWith(
      cycle,
      transactions: transactions,
      used: taken,
      names: names,
      // Si dijo que ya está en sus movimientos, pudo llegar más tarde. Ese no
      // paga también el del mes que sigue.
      daysAfter: said
          ? daysBetween(cycle.due, c.inMonths(n + 1).due) - 1
          : _paidDaysAfter,
    );
    if (paid != null) taken.add(paid.id);
    if (paid != null || said) continue;
    if (open.isEmpty || days >= 0) open.add(cycle);
  }
  return open;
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
}) {
  // Un gasto cierra un solo pago, también entre pagos distintos.
  final used = <String>{};
  final names = {for (final c in fixed) recurringKey(c.title)};
  return withBillCommitments([
    for (final c in fixed)
      ...openCycles(
        c,
        transactions: transactions,
        settled: settled,
        now: now,
        used: used,
        names: names,
      ),
    for (final iva in openIva(
      invoices,
      transactions,
      now,
      paid: (p) => ivaPaid(p, transactions: transactions, settled: settled),
    ))
      if (iva.toPay > 0) ivaCommitment(iva),
  ], bills);
}
