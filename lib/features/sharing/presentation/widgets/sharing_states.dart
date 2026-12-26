import 'package:flutter/material.dart';

import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';

/// La cifra del cielo mientras carga: mismas medidas, sin números. [ground]
/// deja también el sitio del terreno.
class SkyFigureSkeleton extends StatelessWidget {
  const SkyFigureSkeleton({super.key, this.ground = false});

  final bool ground;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(
          padding: AppSpace.side,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(height: AppSpace.xxs + 2),
              Skeleton(width: 148, height: 20, onSky: true),
              SizedBox(height: AppSpace.sm),
              Skeleton(width: 232, height: 44, onSky: true),
              SizedBox(height: AppSpace.sm),
              Skeleton(width: 280, onSky: true),
              SizedBox(height: AppSpace.lg),
            ],
          ),
        ),
        if (ground) ...[
          const SizedBox(height: AppSpace.xl),
          BleedBox(
            color: context.colors.skySoft,
            child: const SizedBox(width: double.infinity, height: 84),
          ),
        ],
      ],
    );
  }
}

/// Filas de carga que dicen qué se está cargando.
class LoadingRows extends StatelessWidget {
  const LoadingRows(this.what, {super.key, this.count = 4});

  /// "tus grupos".
  final String what;
  final int count;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: AppSpace.lg),
    child: Semantics(
      label: 'Cargando $what',
      liveRegion: true,
      child: SkeletonRows(count: count),
    ),
  );
}

/// En lugar de la cifra cuando no hay nada pendiente: "Estás a mano" dice más
/// que "$0".
class EvenFigure extends StatelessWidget {
  const EvenFigure({
    required this.label,
    required this.caption,
    super.key,
    this.text = 'Estás a mano',
  });

  final String label;
  final String text;
  final String caption;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: AppSpace.side,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: AppSpace.xxs, bottom: 6),
            child: Text(
              label,
              style: AppTypography.strong.copyWith(color: c.ink),
            ),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              text,
              style: AppTypography.display.copyWith(color: c.ink),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: AppSpace.xxs),
            child: Text(
              caption,
              style: AppTypography.body.copyWith(color: c.onSkyMuted),
            ),
          ),
        ],
      ),
    );
  }
}
