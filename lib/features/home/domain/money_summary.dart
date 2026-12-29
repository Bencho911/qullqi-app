import 'package:flutter/foundation.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/commitments/domain/commitment.dart';
import 'package:inti/features/investments/domain/investment.dart';

/// Para qué es la plata que falta, si hay [liquid] y el disponible da menos de
/// cero. Las cuentas pueden estar en rojo sin que venza nada: decir que es para
/// pagar mandaría a buscar una deuda que no existe. [when] es el plazo.
String shortfallReason(
  String when, {
  required int liquid,
  required int available,
}) {
  if (liquid >= 0) return 'para cubrir lo que vence $when.';
  return liquid == available
      ? 'para salir del rojo. No tienes pagos $when.'
      : 'para cubrir lo que vence $when y salir del rojo.';
}

enum PaymentKind { card, bill, tax }

/// Días para que un pago se marque como urgente.
const int urgentDays = 3;

/// Un pago que viene: el pago de una tarjeta o un compromiso.
@immutable
class UpcomingPayment {
  const UpcomingPayment({
    required this.id,
    required this.title,
    required this.amount,
    required this.due,
    required this.ownership,
    required this.kind,
    this.accountId,
    this.minimum,
    this.commitment,
    this.months = 1,
  });

  final String id;
  final String title;
  final int amount;
  final DateTime due;
  final Ownership ownership;
  final PaymentKind kind;

  /// Tarjeta a la que corresponde (solo pagos de tarjeta).
  final String? accountId;

  /// Lo que falta del pago mínimo de la tarjeta, si aplica. Es 0 si ya se
  /// cubrió.
  final int? minimum;

  /// El compromiso del que sale (un pago fijo, el IVA). Con él se anota que ya
  /// se pagó.
  final Commitment? commitment;

  /// Cuántos meses vencidos junta. Si son varios, [amount] es lo que suman, y
  /// [due] y [commitment] son los del más viejo.
  final int months;

  /// Ya no hay prisa: se pagó el mínimo de la tarjeta. Lo que falta evita los
  /// intereses.
  bool get minimumCovered => kind == PaymentKind.card && minimum == 0;

  /// Pasó su fecha sin pagarse. La del IVA es de referencia (depende del NIT):
  /// pasada, no se puede asegurar que esté vencido. Una tarjeta con el mínimo
  /// cubierto tampoco lo está: el resto sigue en la deuda.
  bool overdueOn(DateTime now) =>
      kind != PaymentKind.tax && !minimumCovered && daysBetween(now, due) < 0;

  /// Vence en [urgentDays] días o menos y todavía hay prisa.
  bool urgentOn(DateTime now) =>
      !overdueOn(now) && !minimumCovered && daysBetween(now, due) <= urgentDays;

  /// "Vence en 3 días", "Era hacia el 12 de noviembre", "6 meses vencidos,
  /// desde el 5 de mayo".
  String dueLabel(DateTime now) {
    if (months > 1) {
      return '$months meses vencidos, desde el ${Dates.day(due, now)}';
    }
    if (daysBetween(now, due) >= 0) return Dates.dueLabel(due, now);
    if (kind == PaymentKind.tax) return 'Era hacia el ${Dates.day(due, now)}';
    if (minimumCovered) return 'Era hasta el ${Dates.day(due, now)}';
    return Dates.dueLabel(due, now);
  }

  /// Dónde se resuelve: la tarjeta, los pagos a proveedores o el IVA. `null` si
  /// es un pago fijo: Inti solo lo tiene anotado.
  ///
  /// El Inicio, la campana y los avisos del teléfono llevan al mismo sitio.
  String? get route => switch (kind) {
    PaymentKind.card when accountId != null => Routes.account(accountId!),
    PaymentKind.tax when id.startsWith('iva:') => Routes.ivaOf(id.substring(4)),
    PaymentKind.tax => Routes.iva,
    PaymentKind.bill when id.startsWith('bill:') => Routes.bills,
    _ => null,
  };
}

/// Los compromisos, cada uno solo; los meses vencidos de un mismo pago fijo van
/// juntos, del más viejo al más nuevo.
Iterable<List<Commitment>> _together(List<Commitment> all, DateTime now) {
  final overdue = <String, List<Commitment>>{};
  final groups = <List<Commitment>>[];
  for (final c in [...all]..sort((a, b) => a.due.compareTo(b.due))) {
    if (daysBetween(now, c.due) >= 0) {
      groups.add([c]);
    } else if (overdue[c.id] case final months?) {
      months.add(c);
    } else {
      groups.add(overdue[c.id] = [c]);
    }
  }
  return groups;
}

/// Lo que hay que pagar pronto, en orden de vencimiento.
///
/// Los meses vencidos de un mismo pago salen en uno solo, con lo que suman:
/// seis renglones iguales esconden todo lo demás.
List<UpcomingPayment> upcomingPayments({
  required List<Account> accounts,
  required List<Commitment> commitments,
  required Scope scope,
  required DateTime now,
}) {
  final visible = [
    for (final c in commitments)
      if (c.ownership.visibleIn(scope) && c.amount > 0) c,
  ];
  final list = <UpcomingPayment>[
    for (final a in accounts)
      if (a.isCard &&
          a.ownership.visibleIn(scope) &&
          a.paymentDue != null &&
          (a.statementBalance ?? 0) > 0)
        UpcomingPayment(
          id: 'card-${a.id}',
          title: a.shortName,
          amount: a.statementBalance!,
          due: a.paymentDue!,
          ownership: a.ownership,
          kind: PaymentKind.card,
          accountId: a.id,
          minimum: a.minimumPayment,
        ),
    for (final months in _together(visible, now))
      if (months.first case final c)
        UpcomingPayment(
          id: c.id,
          title: c.title,
          amount: months.fold(0, (sum, m) => sum + m.amount),
          due: c.due,
          ownership: c.ownership,
          kind: c.kind == CommitmentKind.tax
              ? PaymentKind.tax
              : PaymentKind.bill,
          commitment: c,
          months: months.length,
        ),
  ]..sort((a, b) => a.due.compareTo(b.due));
  return list;
}

/// Resumen del dinero para una vista.
///
/// Regla central de Inti: **disponible para gastar** = dinero en cuentas
/// líquidas − pagos que vencen en los próximos `horizonDays` días (tarjetas
/// por el valor del corte, pagos fijos e impuestos estimados).
@immutable
class MoneySummary {
  const MoneySummary({
    required this.liquid,
    required this.committed,
    required this.netWorth,
    required this.payments,
    this.invested = 0,
  });

  factory MoneySummary.compute({
    required List<Account> accounts,
    required List<Commitment> commitments,
    required Scope scope,
    required DateTime now,
    List<Investment> investments = const [],
    int horizonDays = horizonDaysDefault,
  }) {
    final visible = accounts.where((a) => a.ownership.visibleIn(scope));
    final liquid = visible
        .where((a) => a.kind.isLiquid)
        .fold<int>(0, (s, a) => s + a.balance);
    // Lo invertido suma al patrimonio, pero no es plata para gastar hoy.
    final invested = investments
        .where((i) => i.ownership.visibleIn(scope))
        .fold<int>(0, (s, i) => s + i.value);
    final netWorth = visible.fold<int>(0, (s, a) => s + a.netValue) + invested;
    final payments = upcomingPayments(
      accounts: accounts,
      commitments: commitments,
      scope: scope,
      now: now,
    );
    final committed = payments
        .where((p) => daysBetween(now, p.due) <= horizonDays)
        .fold<int>(0, (s, p) => s + p.amount);
    return MoneySummary(
      liquid: liquid,
      committed: committed,
      netWorth: netWorth,
      payments: payments,
      invested: invested,
    );
  }

  static const int horizonDaysDefault = 30;

  final int liquid;
  final int committed;

  /// Cuentas + inversiones − deudas de tarjetas.
  final int netWorth;

  /// Lo que valen las inversiones de la vista.
  final int invested;
  final List<UpcomingPayment> payments;

  int get available => liquid - committed;
}
