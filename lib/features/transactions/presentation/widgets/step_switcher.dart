import 'package:flutter/material.dart';

import 'package:inti/core/theme/app_tokens.dart';

/// Pasa de un paso de una tarea al siguiente con un fundido corto. El anterior
/// se queda debajo, quieto, hasta que el nuevo lo tapa: nada parpadea y se nota
/// que cambió aunque los dos se parezcan.
class StepSwitcher extends StatelessWidget {
  const StepSwitcher({required this.step, required this.child, super.key});

  /// Distingue un paso de otro.
  final Object step;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: AppMotion.of(context, AppMotion.standard),
    switchInCurve: AppMotion.enter,
    // Opaco hasta el final.
    switchOutCurve: const Threshold(0),
    layoutBuilder: (current, previous) =>
        Stack(fit: StackFit.expand, children: [...previous, ?current]),
    child: KeyedSubtree(key: ValueKey(step), child: child),
  );
}
