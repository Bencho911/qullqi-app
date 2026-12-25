import 'package:flutter/material.dart';

import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';

// Lo que comparten las hojas del área.

/// Cierra una hoja con un resultado, una sola vez: el segundo toque de un doble
/// toque no puede cerrar también la pantalla de atrás.
void closeWith<T>(BuildContext context, [T? result]) {
  if (ModalRoute.of(context)?.isCurrent ?? false) {
    Navigator.of(context).pop(result);
  }
}

/// Explicación dentro de una hoja.
class SheetText extends StatelessWidget {
  const SheetText(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: AppSpace.side.copyWith(bottom: AppSpace.md),
    child: Text(
      text,
      semanticsLabel: Cop.spokenIn(text),
      style: AppTypography.body.copyWith(color: context.colors.inkMuted),
    ),
  );
}

/// Los botones de una hoja, uno debajo de otro.
class SheetButtons extends StatelessWidget {
  const SheetButtons({required this.children, super.key});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: AppSpace.side.copyWith(top: AppSpace.xs),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpace.xs,
      children: children,
    ),
  );
}
