import 'package:flutter/material.dart';

import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';

/// Pregunta antes de guardar algo que parece un error, pero puede estar bien.
///
/// [fix] es lo que casi siempre toca hacer y va primero; [keep] es seguir como
/// está. Devuelve `true` si se queda así, `false` si lo corrige y `null` si
/// cerró la hoja: ahí no se hace nada.
Future<bool?> checkFirst(
  BuildContext context, {
  required String title,
  required String message,
  required String fix,
  required String keep,
}) => showAppSheet<bool>(
  context,
  title: title,
  builder: (context) => Padding(
    padding: AppSpace.side,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          message,
          semanticsLabel: Cop.spokenIn(message),
          style: AppTypography.body.copyWith(color: context.colors.inkMuted),
        ),
        const SizedBox(height: AppSpace.lg),
        AppButton(
          label: fix,
          onPressed: () => Navigator.of(context).pop(false),
        ),
        const SizedBox(height: AppSpace.xs),
        AppButton.secondary(
          label: keep,
          onPressed: () => Navigator.of(context).pop(true),
        ),
      ],
    ),
  ),
);
