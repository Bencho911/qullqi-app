import 'package:flutter/material.dart';

import 'package:inti/core/money/money.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/planning/domain/plans.dart';
import 'package:inti/features/planning/presentation/widgets/plan_row.dart';
import 'package:inti/features/transactions/presentation/category_style.dart';

/// Color de la barra: solo cambia cuando de verdad hay que mirarlo. Si se pasó,
/// lo que sobra del tope ya se dibuja en rojo.
MeterTone budgetTone(BudgetProgress p) =>
    p.offTrack && p.status != BudgetStatus.over
    ? MeterTone.warning
    : MeterTone.normal;

/// Qué significa el avance: cuánto queda y por día, o cuánto se pasó.
/// [money] escribe los montos (en pantalla o para el lector).
String budgetNote(BudgetProgress p, {String Function(int) money = Cop.format}) {
  if (p.left < 0) return 'Te pasaste ${money(-p.left)}';
  if (p.left == 0) return 'Llegaste al tope';
  final left = 'Te quedan ${money(p.left)}';
  if (p.daysLeft == 1) return '$left para hoy';
  // Unos pocos pesos por día no ayudan a decidir nada.
  return p.perDay < 500 ? left : '$left, ${money(p.perDay)} por día';
}

/// Un presupuesto en la lista.
class BudgetRow extends StatelessWidget {
  const BudgetRow({
    required this.progress,
    required this.limitAt,
    required this.onTap,
    super.key,
    this.showOwnership = false,
  });

  final BudgetProgress progress;

  /// Dónde cae el tope: igual en toda la lista, para comparar las barras.
  final double limitAt;
  final bool showOwnership;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final p = progress;
    final category = p.budget.category;
    final business = showOwnership && p.budget.ownership == Ownership.business;
    return PlanRow(
      leading: CategoryIcon(category),
      title: category.name,
      amount: Cop.format(p.spent),
      total: 'de ${Cop.format(p.budget.limit)}',
      meter: PaceMeter(
        value: p.ratio,
        today: p.elapsed,
        limitAt: limitAt,
        tone: budgetTone(p),
        semanticLabel: category.name,
      ),
      note: budgetNote(p),
      noteColor: p.status == BudgetStatus.over
          ? c.danger
          : p.offTrack
          ? c.warning
          : null,
      business: business,
      semanticLabel: Cop.spokenRow([
        category.name,
        'Llevas ${Cop.spoken(p.spent)} de ${Cop.spoken(p.budget.limit)}',
        budgetNote(p, money: Cop.spoken),
        if (p.status != BudgetStatus.over && p.offTrack)
          'Vas más rápido que el mes',
        if (business) 'Negocio',
      ]),
      onTap: onTap,
    );
  }
}
