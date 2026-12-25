import 'package:flutter/material.dart';

import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/presentation/widgets/identity_header.dart';

/// La cabecera de una pantalla con cifra mientras carga: las mismas medidas,
/// sin datos, para que nada salte cuando llegan.
class SkySkeleton extends StatelessWidget {
  const SkySkeleton({
    super.key,
    this.identity = false,
    this.caption = false,
    this.parts = false,
    this.ground = false,
  });

  /// Empieza con el círculo y el nombre de lo que se abrió.
  final bool identity;

  /// Una frase bajo la cifra.
  final bool caption;

  /// Una barra de partes con su leyenda.
  final bool parts;

  /// Una gráfica que llega hasta el borde.
  final bool ground;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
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
                  Skeleton(
                    height: identityBadgeSize,
                    circle: true,
                    onSky: true,
                  ),
                  SizedBox(width: AppSpace.sm),
                  Skeleton(width: 148, height: 20, onSky: true),
                ],
              ),
              SizedBox(height: AppSpace.md),
            ],
            const SizedBox(height: AppSpace.xs),
            const Skeleton(width: 132, onSky: true),
            const SizedBox(height: AppSpace.sm + 2),
            const Skeleton(width: 256, height: 42, onSky: true),
            if (caption) ...const [
              SizedBox(height: AppSpace.sm),
              Skeleton(width: 288, onSky: true),
            ],
            if (parts) ...const [
              SizedBox(height: AppSpace.lg),
              Skeleton(height: 14, onSky: true),
              SizedBox(height: AppSpace.sm),
              Skeleton(width: 220, height: 40, onSky: true),
            ],
            SizedBox(height: ground ? AppSpace.xxl : AppSpace.lg),
          ],
        ),
      ),
      if (ground)
        ColoredBox(
          color: context.colors.skySoft,
          child: const SizedBox(width: double.infinity, height: 160),
        ),
    ],
  );
}

/// Filas de carga bajo la cabecera.
class LoadingRows extends StatelessWidget {
  const LoadingRows({super.key, this.what, this.count = 4});

  /// Qué se está cargando, para el lector de pantalla ("tus cuentas"). Dentro
  /// de un `AsyncView` no hace falta: él ya lo dice.
  final String? what;
  final int count;

  @override
  Widget build(BuildContext context) {
    final rows = Padding(
      padding: const EdgeInsets.only(top: AppSpace.xl),
      child: SkeletonRows(count: count),
    );
    return what == null
        ? rows
        : Semantics(label: 'Cargando $what', liveRegion: true, child: rows);
  }
}
