import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/planning/domain/plans.dart';
import 'package:inti/features/planning/presentation/widgets/goal_landscape.dart';

/// Se completó una meta: su último escalón llega a la línea y el sol sube.
class GoalCelebration extends ConsumerWidget {
  const GoalCelebration({
    required this.before,
    required this.after,
    super.key,
    this.onLeave,
  });

  /// La meta justo antes y justo después de lo último que se separó.
  final Goal before;
  final Goal after;

  /// Al volver a la meta: ahí se confirma lo separado y se puede deshacer. Aquí
  /// el aviso taparía los botones.
  final VoidCallback? onLeave;

  /// "en 6 meses": cuánto tomó, como lo diría la persona.
  static String? _took(Goal g, DateTime now) {
    final first = g.contributions
        .map((c) => c.date)
        .reduce((a, b) => a.isBefore(b) ? a : b);
    final days = daysBetween(first, now);
    if (days < 1) return null;
    if (days < 30) return days == 1 ? 'en 1 día' : 'en $days días';
    return 'en ${Dates.span((days / 30.4).round())}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(nowProvider);
    final saved = 'Separaste ${Cop.format(after.saved)}';
    final took = _took(after, now);
    // Reemplaza a "Separar plata" sin cambiar de ruta: la pantalla dice cómo se
    // llama ahora.
    final page = Semantics(
      container: true,
      explicitChildNodes: true,
      namesRoute: true,
      label: 'Meta completa',
      child: Celebration(
        from: before.ratio,
        scene: (f) => GoalScene(
          goal: after,
          now: now,
          height: f.height,
          headroom: f.headroom,
          level: f.level,
          sunLevel: f.sunLevel,
          sunX: f.sunX,
          sunRadius: f.sunRadius,
        ),
        title: 'Completaste ${after.name}',
        message: '${[saved, ?took].join(' ')}. Te lo ganaste.',
        actions: ActionBar(
          primary: AppButton(
            label: 'Ver mi meta',
            // Se separa desde el detalle de la meta: cerrar vuelve a él. Desde
            // un enlace no hay nada debajo.
            onPressed: () {
              if (Navigator.of(context).canPop()) return context.finish();
              onLeave?.call();
              context.finishTo(Routes.goal(after.id));
            },
          ),
          secondary: AppButton.text(
            label: 'Crear otra meta',
            expand: true,
            onPressed: () => context.finishTo(Routes.newGoal),
          ),
        ),
      ),
    );
    return PopScope<Object?>(
      onPopInvokedWithResult: (left, _) {
        if (left) onLeave?.call();
      },
      child: page,
    );
  }
}
