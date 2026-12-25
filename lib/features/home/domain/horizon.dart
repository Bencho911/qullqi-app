import 'dart:math' as math;

import 'package:flutter/foundation.dart' show immutable;

import 'package:inti/core/clock/clock.dart';
import 'package:inti/features/home/domain/money_summary.dart';

/// Un pago dentro del horizonte y lo que queda después de hacerlo.
@immutable
class HorizonStep {
  const HorizonStep({
    required this.payment,
    required this.day,
    required this.before,
    required this.after,
  });

  final UpcomingPayment payment;

  /// Días desde hoy (0 si ya venció: hay que pagarlo ya).
  final int day;

  /// Lo que hay justo antes y justo después de este pago.
  final int before;
  final int after;

  /// Ya pasó su fecha.
  bool overdue(DateTime now) => daysBetween(now, payment.due) < 0;
}

/// Cómo baja la plata en los próximos días, pago por pago.
///
/// Es la misma regla del disponible, dibujada: se empieza con lo que hay en
/// las cuentas y se termina en lo disponible para gastar. No agrega ningún
/// cálculo nuevo: el último escalón es siempre `MoneySummary.available`.
@immutable
class Horizon {
  const Horizon({
    required this.now,
    required this.days,
    required this.start,
    required this.steps,
  });

  factory Horizon.of(MoneySummary summary, DateTime now) {
    const days = MoneySummary.horizonDaysDefault;
    final steps = <HorizonStep>[];
    var left = summary.liquid;
    // Los pagos ya vienen en orden de vencimiento.
    for (final p in summary.payments) {
      final day = daysBetween(now, p.due);
      if (day > days) continue;
      steps.add(
        HorizonStep(
          payment: p,
          day: math.max(0, day),
          before: left,
          after: left - p.amount,
        ),
      );
      left -= p.amount;
    }
    return Horizon(now: now, days: days, start: summary.liquid, steps: steps);
  }

  final DateTime now;

  /// Cuántos días abarca.
  final int days;

  /// Lo que hay hoy en las cuentas.
  final int start;
  final List<HorizonStep> steps;

  /// Lo que queda al final: el disponible para gastar.
  int get end => steps.isEmpty ? start : steps.last.after;

  /// Lo que quedaría al terminar el [day] (0 es hoy).
  int leftOn(int day) {
    var left = start;
    for (final s in steps) {
      if (s.day <= day) left = s.after;
    }
    return left;
  }

  /// El último pago que ya se habría hecho en [day], si hay.
  HorizonStep? lastOn(int day) => steps.where((s) => s.day <= day).lastOrNull;

  /// La fecha de [day].
  DateTime dateOf(int day) => dateOnly(now).add(Duration(days: day));
}
