import 'package:flutter/foundation.dart' show immutable;

import 'package:inti/core/clock/clock.dart';
import 'package:inti/features/home/domain/horizon.dart';
import 'package:inti/features/home/domain/money_summary.dart';

/// Días que abarca "lo próximo" en la lista de pagos.
const int soonDays = 7;

/// Los pagos que vienen, en el orden en que hay que atenderlos.
///
/// Son los mismos escalones del Inicio ([Horizon]) agrupados: cada uno sabe
/// cuánta plata queda después de pagarlo.
@immutable
class PaymentPlan {
  const PaymentPlan({
    required this.horizon,
    required this.overdue,
    required this.soon,
    required this.later,
    required this.beyond,
  });

  factory PaymentPlan.of(MoneySummary summary, DateTime now) {
    final horizon = Horizon.of(summary, now);
    // Se descuenta en el orden en que se ven: el IVA que ya pasó su fecha no
    // está vencido, y va después de lo que sí.
    var left = horizon.start;
    List<HorizonStep> discounted(bool Function(HorizonStep s) test) => [
      for (final s in horizon.steps.where(test))
        HorizonStep(
          payment: s.payment,
          day: s.day,
          before: left,
          after: left -= s.payment.amount,
        ),
    ];
    final overdue = discounted((s) => s.overdue(now));
    final pending = discounted((s) => !s.overdue(now));
    return PaymentPlan(
      horizon: horizon,
      overdue: overdue,
      soon: pending.where((s) => s.day <= soonDays).toList(),
      later: pending.where((s) => s.day > soonDays).toList(),
      beyond: summary.payments
          .where((p) => daysBetween(now, p.due) > horizon.days)
          .toList(),
    );
  }

  final Horizon horizon;
  final List<HorizonStep> overdue;

  /// Los de los próximos [soonDays] días.
  final List<HorizonStep> soon;

  /// El resto de los 30 días.
  final List<HorizonStep> later;

  /// Vencen después de los 30 días: aún no se restan del disponible.
  final List<UpcomingPayment> beyond;

  /// Lo que vence dentro del horizonte.
  int get due => horizon.start - horizon.end;

  /// Lo que queda después de pagarlo todo.
  int get left => horizon.end;
}
