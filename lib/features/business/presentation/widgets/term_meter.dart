import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';

/// La cabecera de algo con su plazo, mientras carga.
const Widget termSkeleton = SkySkeleton(chart: 82);

/// Un plazo dibujado: de cuándo a cuándo va, y el sol donde va hoy. Si ya se
/// pasó, lo que sobra después de la línea va en rojo.
class TermMeter extends StatelessWidget {
  const TermMeter({
    required this.from,
    required this.to,
    required this.now,
    required this.semanticLabel,
    super.key,
  });

  final DateTime from;
  final DateTime to;
  final DateTime now;

  /// Qué plazo es ("Plazo para pagar").
  final String semanticLabel;

  @override
  Widget build(BuildContext context) {
    final style = AppTypography.small.copyWith(
      color: context.colors.onSkyMuted,
    );
    final term = math.max(1, daysBetween(from, to));
    final gone = math.max(0, daysBetween(from, now)) / term;
    final late = daysBetween(to, now) > 0;
    // Con mucho atraso la línea no se corre más allá de la mitad.
    final limit = late ? math.max(0.5, 1 / gone) : 1.0;
    return Padding(
      padding: AppSpace.side,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpace.xxs,
        children: [
          PaceMeter(
            value: gone,
            today: gone,
            limitAt: limit,
            onSky: true,
            semanticLabel: semanticLabel,
          ),
          // Las fechas van bajo los extremos del plazo; con texto grande bajan
          // de línea.
          ExcludeSemantics(
            child: FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: isLargeText(context) ? 1 : limit,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: AppSpace.sm,
                children: [
                  Text(Dates.day(from, now), style: style),
                  Text(Dates.day(to, now), style: style),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
