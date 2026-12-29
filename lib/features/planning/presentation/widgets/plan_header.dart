import 'package:flutter/material.dart';

import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';

/// La cifra de una sección, con el aire que la separa del contenido.
class PlanHeader extends StatelessWidget {
  const PlanHeader({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpace.lg),
    child: child,
  );
}

/// Qué significa lo que se está por hacer, encima del botón. Los montos se oyen
/// en pesos.
class PlanNote extends StatelessWidget {
  const PlanNote(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    semanticsLabel: Cop.spokenIn(text),
    style: AppTypography.small.copyWith(color: context.colors.inkMuted),
  );
}

/// Un monto con su plazo debajo: "$55.800" y "al mes".
class AmountPer extends StatelessWidget {
  const AmountPer(this.amount, this.per, {super.key});

  final int amount;
  final String per;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: isLargeText(context)
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.end,
      children: [
        Text(
          Cop.format(amount),
          semanticsLabel: Cop.spoken(amount),
          style: AppTypography.amount.copyWith(color: c.ink),
        ),
        Text(per, style: AppTypography.small.copyWith(color: c.inkMuted)),
      ],
    );
  }
}
