import 'dart:math' as math;

import 'package:flutter/foundation.dart' show immutable;

import 'package:inti/core/clock/clock.dart';
import 'package:inti/features/business/domain/bill.dart' show isBillPayment;
import 'package:inti/features/commitments/domain/open_commitments.dart'
    show isCommitmentPayment;
import 'package:inti/features/home/domain/money_summary.dart';
import 'package:inti/features/planning/domain/plans.dart' show daysLeftInMonth;
import 'package:inti/features/recurring/domain/recurring.dart';
import 'package:inti/features/transactions/domain/transaction.dart';

/// Días hacia atrás con que se calcula el gasto típico.
const int forecastWindowDays = 30;

/// Con menos días de movimientos todavía no hay un día típico: con uno solo, el
/// mercado de hoy parecería el gasto de siempre.
const int forecastMinDays = 7;

/// Cómo va el mes: cuánto puedes gastar por día y cuánto tendrías al final.
///
/// Es una estimación con tus últimos 30 días. Lo que ya se restó como pago
/// pendiente (un proveedor, un pago fijo, el IVA) y los cobros que se repiten
/// van aparte, para no contarlos dos veces.
@immutable
class MonthForecast {
  const MonthForecast({
    required this.daysLeft,
    required this.dueThisMonth,
    required this.free,
    required this.perDay,
    required this.typicalDaily,
    required this.projectedEnd,
  });

  /// [transactions] son los de la vista, y [since], desde cuándo hay
  /// movimientos en Inti, de cualquier parte: un negocio que apenas se mueve no
  /// es alguien que apenas empieza.
  factory MonthForecast.compute({
    required MoneySummary summary,
    required List<Transaction> transactions,
    required Set<String> fixedKeys,
    required DateTime since,
    required DateTime now,
  }) {
    final daysLeft = daysLeftInMonth(now);
    final endOfMonth = DateTime(now.year, now.month + 1, 0);
    final due = summary.payments
        .where((p) => !dateOnly(p.due).isAfter(endOfMonth))
        .fold<int>(0, (s, p) => s + p.amount);
    final free = summary.liquid - due;

    bool isApart(Transaction t) {
      if (isBillPayment(t.id) || isCommitmentPayment(t.id)) return true;
      final k = recurringKey(t.title);
      if (k.isEmpty) return false;
      return fixedKeys.any(
        (f) => f.isNotEmpty && (k.contains(f) || f.contains(k)),
      );
    }

    final first = dayAfter(now, 1 - forecastWindowDays);
    final tomorrow = dayAfter(now);
    final spent = transactions
        .where(
          (t) =>
              t.isExpense &&
              !t.date.isBefore(first) &&
              t.date.isBefore(tomorrow) &&
              !isApart(t),
        )
        .fold<int>(0, (s, t) => s + t.amount);
    // Quien apenas empieza no tiene 30 días: repartir entre todos diría que
    // casi no gasta.
    final days = math.min(daysBetween(since, now) + 1, forecastWindowDays);
    final typical = days < forecastMinDays ? null : spent ~/ days;
    return MonthForecast(
      daysLeft: daysLeft,
      dueThisMonth: due,
      free: free,
      perDay: summary.available > 0 ? summary.available ~/ daysLeft : 0,
      typicalDaily: typical,
      projectedEnd: typical == null ? null : free - typical * (daysLeft - 1),
    );
  }

  /// Días que quedan del mes, contando hoy.
  final int daysLeft;

  /// Pagos que vencen antes de fin de mes.
  final int dueThisMonth;

  /// Lo que tienes menos esos pagos.
  final int free;

  /// Lo disponible, repartido entre los días que quedan del mes. Gastando eso
  /// cada día alcanza para todo lo que vence en 30 días, no solo lo del mes.
  final int perDay;

  /// Lo que sueles gastar por día, sin lo que va aparte. `null` si todavía no
  /// hay una semana de movimientos.
  final int? typicalDaily;

  /// Lo que tendrías al terminar el mes si sigues así. `null` sin
  /// [typicalDaily].
  final int? projectedEnd;

  /// Al ritmo que llevas no alcanza para terminar el mes.
  bool get runsShort => shortBy > 0;

  /// Cuánto faltaría.
  int get shortBy => math.max(0, -(projectedEnd ?? 0));

  /// Si tiene sentido decir cuánto por día: queda algo que repartir y más de un
  /// día en el que repartirlo.
  bool get hasPerDay => perDay > 0 && daysLeft > 1;
}
