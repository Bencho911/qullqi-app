import 'package:flutter/material.dart';

import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';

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
