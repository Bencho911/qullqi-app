import 'package:flutter/material.dart';

import 'package:inti/core/theme/app_tokens.dart';

/// Pasa de un paso de una tarea al siguiente con un fundido corto. El anterior
/// se queda debajo, quieto, hasta que el nuevo lo tapa: nada parpadea y se nota
/// que cambió aunque los dos se parezcan.
///
/// La página del paso nuevo dice su título en voz alta (ver [StepScope]): la
/// pantalla cambió entera sin cambiar de ruta y el lector no se entera solo.
class StepSwitcher extends StatefulWidget {
  const StepSwitcher({required this.step, required this.child, super.key});

  /// Distingue un paso de otro.
  final Object step;
  final Widget child;

  @override
  State<StepSwitcher> createState() => _StepSwitcherState();
}

class _StepSwitcherState extends State<StepSwitcher> {
  /// Ya se pasó de un paso a otro.
  bool _moved = false;

  /// Los pasos que se van, cada uno una sola vez. Ir y volver antes de que
  /// termine el fundido deja el mismo paso repetido, y dos iguales no pueden
  /// estar juntos: queda el más reciente.
  static Iterable<Widget> _once(List<Widget> leaving) {
    final seen = <Key?>{};
    return leaving.reversed
        .where((step) => seen.add(step.key))
        .toList()
        .reversed;
  }

  @override
  void didUpdateWidget(StepSwitcher old) {
    super.didUpdateWidget(old);
    if (widget.step != old.step) _moved = true;
  }

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: AppMotion.of(context, AppMotion.standard),
    switchInCurve: AppMotion.enter,
    // Opaco hasta el final.
    switchOutCurve: const Threshold(0),
    layoutBuilder: (current, previous) =>
        Stack(fit: StackFit.expand, children: [..._once(previous), ?current]),
    child: KeyedSubtree(
      key: ValueKey(widget.step),
      child: StepScope(arrived: _moved, child: widget.child),
    ),
  );
}

/// Le dice a la página que es un paso nuevo de la misma tarea.
class StepScope extends InheritedWidget {
  const StepScope({required this.arrived, required super.child, super.key});

  final bool arrived;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<StepScope>()?.arrived ?? false;

  @override
  bool updateShouldNotify(StepScope old) => old.arrived != arrived;
}
