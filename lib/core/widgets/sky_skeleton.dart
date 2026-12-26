import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/landscape.dart';
import 'package:inti/core/widgets/states.dart';

/// La cabecera de una pantalla con cifra mientras carga: las medidas de
/// `Figure`, sin datos y con la letra que use la persona, para que nada salte
/// cuando llegan.
class SkySkeleton extends StatelessWidget {
  const SkySkeleton({
    super.key,
    this.identity = false,
    this.info = false,
    this.caption = true,
    this.parts = false,
    this.chart = 0,
    this.ground = 0,
  });

  /// Empieza con el círculo y el nombre de lo que se abrió.
  final bool identity;

  /// La cifra trae su botón de explicación o de cambiar de mes.
  final bool info;

  /// Una frase bajo la cifra.
  final bool caption;

  /// Una barra de partes con su leyenda.
  final bool parts;

  /// Alto de la gráfica, todavía sobre el cielo.
  final double chart;

  /// Alto de la franja de tierra.
  final double ground;

  Widget _line(
    BuildContext context,
    TextStyle style,
    double width, {
    double min = 0,
  }) {
    final size = MediaQuery.textScalerOf(context).scale(style.fontSize!);
    return SizedBox(
      height: math.max(min, size * style.height!),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Skeleton(width: width, height: size * 0.8, onSky: true),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: AppSpace.side,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (identity) ...const [
              SizedBox(height: AppSpace.xxs),
              Row(
                children: [
                  Skeleton(height: AppSize.touch, circle: true, onSky: true),
                  SizedBox(width: AppSpace.sm),
                  Skeleton(width: 148, height: 20, onSky: true),
                ],
              ),
              SizedBox(height: AppSpace.md),
            ],
            _line(
              context,
              AppTypography.strong,
              148,
              min: info ? AppSize.touch : AppSpace.xl,
            ),
            _line(context, AppTypography.display, 248),
            if (caption) ...[
              const SizedBox(height: AppSpace.xxs),
              _line(context, AppTypography.body, 280),
            ],
            if (parts) ...const [
              SizedBox(height: AppSpace.lg),
              Skeleton(height: 14, onSky: true),
              SizedBox(height: AppSpace.sm),
              Skeleton(width: 220, height: 40, onSky: true),
            ],
            SizedBox(height: chart > 0 ? chart : AppSpace.lg),
          ],
        ),
      ),
      if (ground > 0)
        BleedBox(
          color: context.colors.skySoft,
          child: SizedBox(height: ground),
        ),
    ],
  );
}
