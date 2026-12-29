import 'package:flutter/foundation.dart' show immutable;

import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

/// Tarifa general de IVA en Colombia.
const double ivaRate = 0.19;

/// IVA de un valor antes de impuestos.
int ivaOf(int base) => (base * ivaRate).round();

/// Día del mes siguiente al bimestre que usamos como referencia para el IVA.
/// La fecha de cada quien depende de su NIT: por eso siempre se muestra como
/// estimada.
const int ivaDueDay = 12;

enum InvoiceStatus { pending, overdue, paid }

/// Factura: lo que un cliente le debe al negocio. Inti la registra; no la
/// emite ante la DIAN ni la envía.
@immutable
class Invoice {
  const Invoice({
    required this.id,
    required this.client,
    required this.number,
    required this.base,
    required this.chargesIva,
    required this.issued,
    required this.due,
    this.ownNumber = false,
    this.concept,
    this.paidOn,
    this.registeredOn,
  });

  final String id;
  final String client;

  /// El de la factura real, si se anotó ("FE-1284"); si no, el que le pone
  /// Inti ("F-0042").
  final String number;

  /// [number] es el de la factura real: el cliente lo reconoce. El de Inti solo
  /// sirve aquí adentro.
  final bool ownNumber;

  /// Qué se le cobra ("Diseño de marca"), si se anotó.
  final String? concept;

  /// Valor antes de IVA.
  final int base;
  final bool chargesIva;

  /// Cuándo se hizo, que puede ser antes de registrarla. De aquí sale su
  /// bimestre de IVA.
  final DateTime issued;
  final DateTime due;
  final DateTime? paidOn;

  /// Cuándo se anotó en Inti; `null` si no se sabe.
  final DateTime? registeredOn;

  int get iva => chargesIva ? ivaOf(base) : 0;
  int get total => base + iva;

  /// Cómo se le nombra al cliente: "factura FE-1284 de Diseño de marca". Sin
  /// el número de Inti, que en su factura no aparece.
  String get forClient => [
    'factura',
    if (ownNumber) number,
    if (concept != null) 'de $concept',
  ].join(' ');

  InvoiceStatus statusAt(DateTime now) => paidOn != null
      ? InvoiceStatus.paid
      : daysBetween(now, due) < 0
      ? InvoiceStatus.overdue
      : InvoiceStatus.pending;

  Invoice paid(DateTime when) => _with(paidOn: when);

  /// La misma, otra vez sin pagar.
  Invoice reopened() => _with();

  Invoice _with({DateTime? paidOn}) => Invoice(
    id: id,
    client: client,
    number: number,
    ownNumber: ownNumber,
    concept: concept,
    base: base,
    chargesIva: chargesIva,
    issued: issued,
    due: due,
    paidOn: paidOn,
    registeredOn: registeredOn,
  );
}

/// Un número de factura sin lo que cambia de una mano a otra: "FE-1284" y
/// "fe 1284" son el mismo.
String _bareNumber(String number) =>
    number.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');

/// La factura que ya tiene ese número, si hay una.
Invoice? invoiceNumbered(String number, Iterable<Invoice> invoices) {
  final bare = _bareNumber(number);
  if (bare.isEmpty) return null;
  return invoices.where((i) => _bareNumber(i.number) == bare).firstOrNull;
}

/// Un bimestre de IVA (enero-febrero, marzo-abril…). Se paga en el mes que
/// sigue, cuando ya se cerró.
@immutable
class IvaPeriod {
  /// El que contiene [day].
  factory IvaPeriod.of(DateTime day) => IvaPeriod._(
    DateTime(day.year, day.month.isOdd ? day.month : day.month - 1),
  );

  const IvaPeriod._(this.start);

  final DateTime start;

  /// El primer día que ya no es del bimestre.
  DateTime get end => DateTime(start.year, start.month + 2);

  /// Fecha de referencia, igual para todos (ver [ivaDueDay]).
  DateTime get due => DateTime(end.year, end.month, ivaDueDay);

  /// Cuando termina el mes en que se paga.
  DateTime get paidBy => DateTime(end.year, end.month + 1);

  IvaPeriod get previous => IvaPeriod._(DateTime(start.year, start.month - 2));

  /// "septiembre y octubre".
  String get label =>
      '${Dates.month(start)} y '
      '${Dates.month(DateTime(start.year, start.month + 1))}';

  /// "2026-9": el mismo bimestre siempre da el mismo.
  String get id => '${start.year}-${start.month}';

  bool contains(DateTime day) => !day.isBefore(start) && day.isBefore(end);

  /// Ya terminó: no entran más facturas y se puede pagar.
  bool closedOn(DateTime now) => !now.isBefore(end);
}

/// El bimestre en que cae [now].
IvaPeriod ivaPeriod(DateTime now) => IvaPeriod.of(now);

/// Los bimestres de los que hay que hablar en [now], el que se paga primero
/// adelante.
///
/// El que se acaba de cerrar sigue abierto todo el mes en que se paga: justo
/// ahí es cuando la plata de la DIAN no se puede gastar. La fecha exacta
/// depende de cada NIT, así que no se da por pagado al pasar la de referencia.
List<IvaPeriod> openIvaPeriods(DateTime now) {
  final current = ivaPeriod(now);
  final last = current.previous;
  final paying = last.due.year == now.year && last.due.month == now.month;
  return [if (paying) last, current];
}

/// Los bimestres que ya se cerraron y pasaron el mes en que se pagan, del más
/// viejo al más nuevo. Siguen por pagar hasta que la persona diga que los pagó:
/// si desaparecieran solos, la plata de la DIAN volvería a verse disponible.
Iterable<IvaPeriod> _behind(List<Invoice> invoices, DateTime now) sync* {
  final oldest = invoices.fold<DateTime?>(
    null,
    (d, i) => d == null || i.issued.isBefore(d) ? i.issued : d,
  );
  if (oldest == null) return;
  var p = IvaPeriod.of(oldest);
  while (!now.isBefore(p.paidBy)) {
    yield p;
    p = IvaPeriod.of(p.end);
  }
}

/// Así empieza el id del gasto con que se paga el IVA. No trae IVA para
/// descontar: contarlo bajaría el del bimestre siguiente.
const String ivaPaymentPrefix = 'pago-iva-';

/// IVA estimado del bimestre: el de las facturas registradas menos el que ya
/// se pagó en los gastos del negocio (descontable).
@immutable
class IvaEstimate {
  const IvaEstimate({
    required this.period,
    required this.generated,
    required this.deductible,
    required this.invoices,
  });

  /// El del bimestre en que cae [now].
  factory IvaEstimate.of(
    List<Invoice> invoices,
    List<Transaction> txs,
    DateTime now,
  ) => IvaEstimate.forPeriod(invoices, txs, ivaPeriod(now));

  factory IvaEstimate.forPeriod(
    List<Invoice> invoices,
    List<Transaction> txs,
    IvaPeriod period,
  ) {
    final billed = invoices.where((i) => period.contains(i.issued)).toList();
    final generated = billed.fold<int>(0, (s, i) => s + i.iva);
    // El IVA incluido en un gasto con IVA es total × 19 / 119.
    final deductible = txs
        .where(
          (t) =>
              t.ownership == Ownership.business &&
              t.isExpense &&
              !t.id.startsWith(ivaPaymentPrefix) &&
              period.contains(t.date),
        )
        .fold<int>(
          0,
          (s, t) => s + (t.amount * ivaRate / (1 + ivaRate)).round(),
        );
    return IvaEstimate(
      period: period,
      generated: generated,
      deductible: deductible,
      invoices: billed,
    );
  }

  final IvaPeriod period;
  final int generated;
  final int deductible;

  /// Las facturas del bimestre.
  final List<Invoice> invoices;

  /// Fecha de referencia, igual para todos (ver [ivaDueDay]).
  DateTime get due => period.due;

  /// "septiembre y octubre".
  String get label => period.label;

  /// A pagar (nunca negativo: un saldo a favor no se paga).
  int get toPay => (generated - deductible).clamp(0, generated);

  /// Lo que se pagó de más, si los gastos superan a las facturas.
  int get inFavor => (deductible - generated).clamp(0, deductible);
}

/// El IVA de cada bimestre abierto, el que se paga primero adelante. El que ya
/// se cerró solo está si queda algo por pagar; el que va corriendo, siempre.
List<IvaEstimate> openIva(
  List<Invoice> invoices,
  List<Transaction> txs,
  DateTime now, {
  bool Function(IvaPeriod period)? paid,
}) => [
  // Una factura vieja que se anota después no trae una deuda: su IVA ya se
  // declaró por fuera de Inti.
  for (final p in _behind(invoices, now))
    if (IvaEstimate.forPeriod(
          [
            for (final i in invoices)
              if (i.registeredOn?.isBefore(p.paidBy) ?? true) i,
          ],
          txs,
          p,
        )
        case final e when e.toPay > 0 && !(paid?.call(p) ?? false))
      e,
  for (final p in openIvaPeriods(now))
    if (IvaEstimate.forPeriod(invoices, txs, p) case final e
        when !p.closedOn(now) || (e.toPay > 0 && !(paid?.call(p) ?? false)))
      e,
];

/// Resumen del negocio en el mes.
@immutable
class BusinessMonth {
  const BusinessMonth({
    required this.income,
    required this.expense,
    required this.receivable,
    required this.overdueCount,
    required this.iva,
    this.openCount = 0,
  });

  /// [paid] dice si el IVA de un bimestre ya se pagó.
  factory BusinessMonth.of(
    List<Invoice> invoices,
    List<Transaction> txs,
    DateTime now, {
    bool Function(IvaPeriod period)? paid,
  }) {
    final month = txs.where(
      (t) =>
          t.ownership == Ownership.business &&
          t.date.year == now.year &&
          t.date.month == now.month,
    );
    int sum(bool Function(Transaction t) counts) =>
        month.where(counts).fold(0, (s, t) => s + t.amount);
    final open = invoices.where((i) => i.paidOn == null);
    return BusinessMonth(
      income: sum((t) => t.isIncome),
      expense: sum((t) => t.isExpense),
      receivable: open.fold(0, (s, i) => s + i.total),
      openCount: open.length,
      overdueCount: open
          .where((i) => i.statusAt(now) == InvoiceStatus.overdue)
          .length,
      iva: openIva(invoices, txs, now, paid: paid).first,
    );
  }

  final int income;
  final int expense;

  /// Lo que te deben (facturas sin pagar).
  final int receivable;

  /// Cuántas facturas están sin pagar, y cuántas de esas ya se vencieron.
  final int openCount;
  final int overdueCount;

  /// El que toca atender primero: el del bimestre que se cerró mientras siga
  /// por pagar; si no, el que va corriendo.
  final IvaEstimate iva;

  int get profit => income - expense;
}
