import 'package:flutter/material.dart';

import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/home/domain/forecast.dart';
import 'package:inti/features/home/domain/money_summary.dart';

/// Cómo va el mes. Es un estimado y solo cuenta lo que vence antes de que
/// termine: por eso cada cifra lleva su plazo y, si después viene más, se
/// dice.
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
    // Lo que vence dentro de los 30 días pero después de fin de mes: el
    // cálculo diario no lo descuenta.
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
                'Te faltarían ${Cop.format(-f.projectedEnd)} antes de que '
                'termine $month.',
          ),
        FactList(
          children: [
            FactRow.money('Gastas en un día típico', f.typicalDaily),
            // Sin disponible no hay un "por día" que recomendar.
            if (summary.available > 0)
              FactRow.money('Por día hasta el $last de $month', f.perDay),
            FactRow.money(
              'Quedaría en tus cuentas el $last',
              f.projectedEnd,
              emphasis: true,
            ),
          ],
        ),
        SectionNote(
          later > 0
              ? 'Solo descuenta lo que vence en $month. Después vienen '
                    '${Cop.format(later)} más.'
              : 'Es un estimado con tus últimos $forecastWindowDays días.',
        ),
      ],
    );
  }
}
