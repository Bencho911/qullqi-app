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

/// Lo que puede tardar un banco en registrar un pago.
const int _postingDays = 3;

/// Cuánto puede cambiar el valor de un mes a otro y seguir siendo el mismo
/// pago (el recibo de internet nunca llega igual).
const double _sameValue = 0.1;

/// Cuántos meses se miran como mucho.
const int _maxCycles = 60;

/// Así empieza el id del gasto con que se paga un pago fijo.
const String _fixedPayment = 'pago-fijo-';

/// Id del gasto que se anota al decir "ya lo pagué". Sale del pago: anotarlo
/// dos veces no lo duplica.
String paymentMovementId(Commitment c) =>
    '${c.kind == CommitmentKind.tax ? ivaPaymentPrefix : _fixedPayment}'
    '${paymentCycle(c.id, c.due)}';

/// Si ese movimiento se anotó con "ya lo pagué": borrarlo deja el pago otra vez
/// pendiente.
bool isCommitmentPayment(String id) =>
    id.startsWith(_fixedPayment) || id.startsWith(ivaPaymentPrefix);

/// Lo que se recuerda al decir que [c] ya está en los movimientos: cuál es y
/// cuándo se dijo ("arriendo@2026-11-1|2026-11-10T09:30:00.000"). Con la hora:
/// el gasto que se anota un minuto después es del mes que sigue.
String settledKey(Commitment c, DateTime at) =>
    '${paymentCycle(c.id, c.due)}|${at.toIso8601String()}';

/// Si [key] habla del pago [c].
bool settles(String key, Commitment c) {
  final cycle = paymentCycle(c.id, c.due);
  return key == cycle || key.startsWith('$cycle|');
}

/// Hasta cuándo pudo llegar el pago de [c], si no se ha dicho otra cosa.
DateTime _lastDay(Commitment c) =>
    dayAfter(c.due, _paidDaysAfter + 1).subtract(const Duration(seconds: 1));

/// Cuándo se dijo que [c] ya se pagó; `null` si no se ha dicho. Las respuestas
/// viejas no traen la fecha.
DateTime? _saidAt(Commitment c, Set<String> settled) {
  final key = settled.where((k) => settles(k, c)).firstOrNull;
  if (key == null) return null;
  return DateTime.tryParse(key.split('|').last) ?? _lastDay(c);
}

/// Los gastos con que se pagó [c]: el que se anotó con "ya lo pagué" o, si no,
/// el más cercano a la fecha con el mismo nombre y casi el mismo valor, que
/// haya llegado hasta [until] y antes del vencimiento que sigue, [next].
///
/// [used] son los que ya pagaron algo: cada gasto cierra un solo pago. [others]
/// son los demás pagos fijos: el que se llama igual que otro, y vale lo que
/// vale ese otro, es de ese.
List<Transaction> _paidWith(
  Commitment c, {
  required List<Transaction> transactions,
  required Set<String> used,
  required List<Commitment> others,
  required DateTime until,
  required DateTime next,
}) {
  final movement = paymentMovementId(c);
  final name = recurringKey(c.title);
  bool worth(Transaction t, Commitment c) =>
      (t.amount - c.amount).abs() <= c.amount * _sameValue;
  bool similar(Transaction t) {
    // Lo barato primero: el nombre solo se compara si todo lo demás calza.
    if (!t.isExpense || t.ownership != c.ownership || !worth(t, c)) {
      return false;
    }
    // El que se anotó con "ya lo pagué" es de otro mes o de otro pago.
    if (t.id.startsWith(_fixedPayment) || used.contains(t.id)) return false;
    final key = recurringKey(t.title);
    return samePayee(key, name) &&
        (key == name ||
            !others.any((o) => recurringKey(o.title) == key && worth(t, o)));
  }

  // Las puntas se arman una sola vez: contar los días de cada movimiento, con
  // miles de ellos, congelaba la pantalla al anotar un gasto.
  bool between(Transaction t, DateTime first, DateTime end) =>
      !t.date.isBefore(first) && t.date.isBefore(end);

  final own = transactions.where((t) => t.id == movement).firstOrNull;
  if (own != null) {
    // El banco trae el mismo pago unos días después: tampoco es de otro mes.
    final first = dayAfter(own.date, -_postingDays);
    final end = dayAfter(own.date, _postingDays + 1);
    final copy = transactions
        .where(
          (t) =>
              t.source != TransactionSource.manual &&
              between(t, first, end) &&
              similar(t),
        )
        .firstOrNull;
    return [own, ?copy];
  }
  final first = dayAfter(c.due, -_paidDaysBefore);
  // El banco puede tardar en registrarlo; lo que anota la persona, no.
  final posted = dayAfter(until, _postingDays + 1);
  Transaction? best;
  for (final t in transactions) {
    if (!between(t, first, next)) continue;
    final late = t.source == TransactionSource.manual
        ? t.date.isAfter(until)
        : !t.date.isBefore(posted);
    if (late || !similar(t)) continue;
    if (best == null ||
        daysBetween(t.date, c.due).abs() <
            daysBetween(best.date, c.due).abs()) {
      best = t;
    }
  }
  return [?best];
}

/// Los meses de un pago fijo que faltan por pagar: los que se vencieron y los
/// que vencen en los próximos 30 días. Si todos están pagos, el que sigue.
///
/// Uno vencido no desaparece hasta que la persona dice que lo pagó: si no, el
/// disponible subiría solo. [used] y [others], como en [_paidWith].
List<Commitment> openCycles(
  Commitment c, {
  required List<Transaction> transactions,
  required Set<String> settled,
  required DateTime now,
  Set<String>? used,
  List<Commitment> others = const [],
}) {
  final taken = used ?? <String>{};
  final open = <Commitment>[];
  for (var n = 0; n < _maxCycles; n++) {
    final cycle = c.inMonths(n);
    if (open.isNotEmpty &&
        daysBetween(now, cycle.due) > MoneySummary.horizonDaysDefault) {
      break;
    }
    final said = _saidAt(cycle, settled);
    final paid = _paidWith(
      cycle,
      transactions: transactions,
      used: taken,
      others: others,
      // Si dijo que ya está en sus movimientos, pudo llegar tarde, pero no
      // después de decirlo: ese es del mes que sigue.
      until: said ?? _lastDay(cycle),
      next: c.inMonths(n + 1).due,
    );
    taken.addAll(paid.map((t) => t.id));
    if (paid.isEmpty && said == null) open.add(cycle);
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
  final cycle = paymentCycle('iva:${period.id}', period.due);
  return settled.any((k) => k == cycle || k.startsWith('$cycle|')) ||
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
  return withBillCommitments([
    for (final c in fixed)
      ...openCycles(
        c,
        transactions: transactions,
        settled: settled,
        now: now,
        used: used,
        others: [
          for (final o in fixed)
            if (o.id != c.id && o.ownership == c.ownership) o,
        ],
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
