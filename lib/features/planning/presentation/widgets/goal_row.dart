import 'package:flutter/material.dart';

import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/theme/app_colors.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/planning/domain/plans.dart';
import 'package:inti/features/planning/presentation/widgets/plan_row.dart';

/// "abril de 2027".
String monthYear(DateTime d) => '${Dates.month(d)} de ${d.year}';

/// Hacia dónde va una meta, en una frase corta.
String goalNote(
  Goal g,
  DateTime now, {
  String Function(int) money = Cop.format,
}) {
  final o = GoalOutlook.of(g, now);
  final arrives = o.distant
      ? 'a este ritmo tardas más de 10 años'
      : o.arrival == null
      ? 'separa algo y te decimos cuándo llegas'
      : 'a este ritmo llegas en ${monthYear(o.arrival!)}';
  if (o.expired) return 'La fecha ya pasó: $arrives';
  final needed = o.needed == null
      ? null
      : inMonth(g.deadline!, now)
      ? 'separa ${money(o.needed!)} este mes para llegar'
      : 'separa ${money(o.needed!)} al mes para llegar en '
            '${monthYear(g.deadline!)}';
  return switch (o.pace) {
    GoalPace.done => 'La completaste',
    GoalPace.onTime => 'Vas a tiempo: llegas en ${monthYear(o.arrival!)}',
    GoalPace.late => 'Vas tarde: $needed',
    GoalPace.open || GoalPace.stalled => sentence(needed ?? arrives),
  };
}

/// Si una fecha cae en el mes de [now].
bool inMonth(DateTime d, DateTime now) =>
    d.year == now.year && d.month == now.month;

/// Con la primera letra en mayúscula.
String sentence(String text) => text[0].toUpperCase() + text.substring(1);

/// Una meta en la lista: cuánto llevas y si vas a tiempo.
class GoalRow extends StatelessWidget {
  const GoalRow({
    required this.goal,
    required this.now,
    required this.onTap,
    super.key,
    this.showOwnership = false,
  });

  final Goal goal;
  final DateTime now;
  final bool showOwnership;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final g = goal;
    final percent = (g.ratio * 100).floor();
    final late = GoalOutlook.of(g, now).pace == GoalPace.late;
    final business = showOwnership && g.ownership == Ownership.business;
    return PlanRow(
      leading: g.done
          ? LeadingIcon(AppIcons.check, tint: Tint(c.income, c.incomeSoft))
          : LeadingText('$percent %'),
      title: g.name,
      amount: Cop.format(g.saved),
      total: 'de ${Cop.format(g.target)}',
      meter: Meter(
        value: g.ratio,
        tone: g.done ? MeterTone.done : MeterTone.normal,
        semanticLabel: g.name,
      ),
      note: goalNote(g, now),
      noteColor: g.done
          ? c.income
          : late
          ? c.warning
          : null,
      business: business,
      semanticLabel: Cop.spokenRow([
        g.name,
        'Llevas ${Cop.spoken(g.saved)} de ${Cop.spoken(g.target)}',
        '$percent por ciento',
        goalNote(g, now, money: Cop.spoken),
        if (business) 'Negocio',
      ]),
      onTap: onTap,
    );
  }
}
