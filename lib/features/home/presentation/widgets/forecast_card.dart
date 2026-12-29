import 'package:flutter/material.dart';

import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/home/domain/forecast.dart';
import 'package:inti/features/home/domain/money_summary.dart';

/// Cómo va el mes. Es un estimado: cada cifra lleva su plazo y, si lo que
/// quedaría al terminar no cuenta algo que vence después, se dice.
class MonthSection extends StatelessWidget {
  const MonthSection({
    required this.forecast,
    required this.summary,
    required this.now,
    required this.onSeeBudgets,
    super.key,
  });

  final MonthForecast forecast;
  final MoneySummary summary;
  final DateTime now;
  final VoidCallback onSeeBudgets;

  @override
  Widget build(BuildContext context) {
    final f = forecast;
    final month = Dates.month(now);
    final last = DateTime(now.year, now.month + 1, 0).day;
    // Lo que vence dentro de los 30 días pero después de fin de mes: "por día"
    // ya lo descuenta; lo que quedaría al terminar el mes, no.
    final later = summary.committed - f.dueThisMonth;
    return Section(
      title: 'Cómo va $month',
      action: 'Presupuestos',
      actionLabel: 'Ver tus presupuestos',
      onAction: onSeeBudgets,
      children: [
        if (f.runsShort)
          InlineNotice(
            tone: MessageTone.warning,
            title: 'A este ritmo te quedas corto',
            message:
                'Te faltarían ${Cop.format(f.shortBy)} antes de que termine '
                '$month.',
          ),
        FactList(
          children: [
            if (f.typicalDaily case final typical?)
              FactRow.money('Gastas en un día típico', typical),
            if (f.hasPerDay)
              FactRow.money('Por día hasta el $last de $month', f.perDay),
            if (f.projectedEnd case final left?)
              FactRow.money(
                'Quedaría en tus cuentas el $last',
                left,
                emphasis: true,
              ),
          ],
        ),
        SectionNote(
          f.typicalDaily == null
              // Sin decir cuál: el 28, en una semana ya es otro.
              ? 'Con una semana de movimientos recientes te decimos cuánto '
                    'gastas en un día típico y con cuánto terminarías el mes.'
              : later > 0
              ? 'Lo que quedaría el $last no descuenta ${Cop.format(later)} '
                    'que vencen después.'
              : 'Es un estimado con tus últimos $forecastWindowDays días.',
        ),
      ],
    );
  }
}
