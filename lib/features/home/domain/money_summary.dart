import 'package:flutter/foundation.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/commitments/domain/commitment.dart';
import 'package:inti/features/investments/domain/investment.dart';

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

  /// "Vence en 3 días", "Era hacia el 12 de noviembre".
  String dueLabel(DateTime now) {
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

/// Lo que hay que pagar pronto, en orden de vencimiento.
List<UpcomingPayment> upcomingPayments({
  required List<Account> accounts,
  required List<Commitment> commitments,
  required Scope scope,
}) {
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
    for (final c in commitments)
      if (c.ownership.visibleIn(scope) && c.amount > 0)
        UpcomingPayment(
          id: c.id,
          title: c.title,
          amount: c.amount,
          due: c.due,
          ownership: c.ownership,
          kind: c.kind == CommitmentKind.tax
              ? PaymentKind.tax
              : PaymentKind.bill,
          commitment: c,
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
