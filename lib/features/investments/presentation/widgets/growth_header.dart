import 'package:flutter/material.dart';

import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/investments/domain/investment.dart';
import 'package:inti/features/networth/presentation/widgets/step_chart.dart';

/// Lo que se está simulando, partido en los escalones que se dibujan.
@immutable
class Growth {
  const Growth({
    required this.initial,
    required this.monthly,
    required this.years,
    required this.annualRate,
  });

  final int initial;
  final int monthly;
  final int years;
  final double annualRate;

  /// No hay plata que hacer crecer.
  bool get isEmpty => initial <= 0 && monthly <= 0;

  /// Meses de cada escalón, desde hoy: por trimestre en un año, por semestre
  /// en tres y por año de ahí en adelante.
  List<int> get steps {
    final every = years <= 1
        ? 3
        : years <= 3
        ? 6
        : 12;
    return [for (var m = 0; m <= years * 12; m += every) m];
  }

  Projection at(int step) => projectGrowth(
    initial: initial,
    monthly: monthly,
    months: steps[step],
    annualRate: annualRate,
  );
}

/// El resultado de la simulación y cómo se llega a él: abajo lo que pones,
/// encima lo que rinde.
class GrowthHeader extends StatefulWidget {
  const GrowthHeader({required this.growth, super.key, this.live = true});

  final Growth growth;

  /// El lector de pantalla dice el resultado cada vez que cambia.
  final bool live;

  @override
  State<GrowthHeader> createState() => _GrowthHeaderState();
}

class _GrowthHeaderState extends State<GrowthHeader> {
  /// Escalón que se está leyendo; `null` en reposo (el final del plazo).
  int? _at;

  @override
  void didUpdateWidget(GrowthHeader old) {
    super.didUpdateWidget(old);
    if (old.growth.years != widget.growth.years) _at = null;
  }

  static String _when(int months) =>
      months == 0 ? 'Hoy' : 'En ${Dates.span(months)}';

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final g = widget.growth;
    final steps = g.steps;
    final last = steps.length - 1;
    final at = _at ?? last;
    final all = [for (var i = 0; i <= last; i++) g.at(i)];
    final p = all[at];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // El resultado cambia lejos de donde se escribe: el lector lo dice.
        Semantics(
          container: true,
          liveRegion: widget.live,
          child: Figure(
            label: steps[at] == 0
                ? 'Hoy tienes'
                : '${_when(steps[at])} tendrías',
            value: p.finalValue,
            // Mientras se ajusta, contar sería mostrar cifras que no son.
            animate: false,
          ),
        ),
        Padding(
          padding: AppSpace.side.copyWith(top: AppSpace.sm),
          child: Wrap(
            spacing: AppSpace.lg,
            runSpacing: AppSpace.xs,
            children: [
              ChartKey(
                color: c.ground,
                label: 'Lo que pones',
                value: Cop.format(p.contributed),
                spoken: Cop.spoken(p.contributed),
              ),
              ChartKey(
                color: c.terraces.first,
                label: 'Lo que rendiría',
                value: Cop.format(p.earned),
                spoken: Cop.spoken(p.earned),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpace.sm),
        StepChart(
          steps: [for (final p in all) p.finalValue],
          lower: [for (final p in all) p.contributed],
          index: at,
          onIndex: (i) => setState(() => _at = i == last ? null : i),
          label: 'Cómo crecería tu plata',
          describe: (i) =>
              '${_when(steps[i])}: ${Cop.spoken(all[i].finalValue)}. De tu '
              'bolsillo, ${Cop.spoken(all[i].contributed)}',
        ),
        StepChartGround(start: 'Hoy', end: _when(steps[last])),
      ],
    );
  }
}
