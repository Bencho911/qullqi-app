import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/format/sentences.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/transactions/domain/day_range.dart';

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
    this.reference = false,
  });

  final DateTime from;
  final DateTime to;
  final DateTime now;

  /// Qué plazo es ("Plazo para pagar"). El lector dice después de cuándo a
  /// cuándo va y cuánto falta.
  final String semanticLabel;

  /// [to] es una fecha de referencia y la de la persona puede ser otra: pasada,
  /// el sol sigue adelante, pero sin el rojo de un atraso.
  final bool reference;

  /// Lo que muestra el dibujo, en palabras: un plazo no se cuenta en
  /// porcentajes.
  String get _spoken {
    final left = daysBetween(now, to);
    final days = left.abs() == 1 ? '1 día' : '${left.abs()} días';
    final the = daysBetween(from, to) == 0 ? 'el' : 'del';
    return sentences([
      '$semanticLabel: $the ${dayRange(from, to, now)}',
      switch (left) {
        > 1 => 'Faltan $days',
        1 => 'Falta $days',
        0 => 'Termina hoy',
        _ => 'Se pasó hace $days',
      },
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final style = AppTypography.small.copyWith(
      color: context.colors.onSkyMuted,
    );
    final term = math.max(1, daysBetween(from, to));
    final gone = math.max(0, daysBetween(from, now)) / term;
    final late = daysBetween(to, now) > 0;
    // Con mucho atraso la línea no se corre más allá de la mitad. Si es de
    // referencia, solo lo que ocupa el sol: cuánto se pasó no importa tanto.
    final limit = late ? math.max(reference ? 0.7 : 0.5, 1 / gone) : 1.0;
    return Semantics(
      container: true,
      label: _spoken,
      excludeSemantics: true,
      child: Padding(
        padding: AppSpace.side,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpace.xxs,
          children: [
            PaceMeter(
              value: reference ? math.min(gone, 1) : gone,
              today: gone,
              limitAt: limit,
              onSky: true,
              semanticLabel: semanticLabel,
            ),
            // Las fechas van bajo los extremos del plazo; con texto grande
            // bajan de línea.
            FractionallySizedBox(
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
          ],
        ),
      ),
    );
  }
}
