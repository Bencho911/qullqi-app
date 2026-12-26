import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_colors.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/domain/rates.dart';
import 'package:inti/features/debts/domain/debt_plan.dart';

/// Lo que se ofrece pagar de más cada mes, a un toque.
const List<int> _extras = [50000, 100000, 200000, 500000];

/// Cuánto de más, además de los mínimos.
class ExtraPicker extends StatelessWidget {
  const ExtraPicker({
    required this.minimums,
    required this.extra,
    required this.typing,
    required this.onPick,
    required this.onType,
    required this.onTyped,
    super.key,
  });

  final int minimums;
  final int extra;
  final bool typing;
  final ValueChanged<int> onPick;
  final VoidCallback onType;
  final ValueChanged<int> onTyped;

  @override
  Widget build(BuildContext context) => Section(
    title: '¿Cuánto más puedes pagar al mes?',
    first: true,
    children: [
      SectionNote('Además de los mínimos, que suman ${Cop.format(minimums)}.'),
      ChoiceChips<int>(
        label: 'Cuánto más al mes',
        options: [for (final v in _extras) Choice(v, Cop.format(v))],
        selected: typing ? null : extra,
        onSelected: onPick,
        trailing: AppChip(
          label: 'Otro valor',
          icon: AppIcons.edit,
          selected: typing,
          exclusive: true,
          onTap: () {
            if (typing) return;
            Haptics.select();
            onType();
          },
        ),
      ),
      if (typing)
        Padding(
          padding: const EdgeInsets.only(top: AppSpace.md),
          child: MoneyField(
            label: '¿Cuánto más?',
            initial: extra,
            autofocus: true,
            textInputAction: TextInputAction.done,
            onChanged: (v) => onTyped(v ?? 0),
          ),
        ),
    ],
  );
}

/// Una forma de ordenar los pagos, con lo que se consigue con ella.
class StrategyRow extends StatelessWidget {
  const StrategyRow({
    required this.strategy,
    required this.result,
    required this.minimum,
    required this.end,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final DebtStrategy strategy;
  final DebtResult result;
  final DebtResult minimum;
  final String end;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final saved = minimum.totalInterest - result.totalInterest;
    return RowTile(
      leading: selected
          ? LeadingIcon(AppIcons.check, tint: Tint(c.onAction, c.action))
          // Un aro, como una opción sin marcar: el círculo lleno y pálido
          // parecía un ícono que no cargó.
          : ExcludeSemantics(
              child: SizedBox.square(
                dimension: AppSize.leading,
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    shape: CircleBorder(
                      side: BorderSide(color: c.lineStrong, width: 2),
                    ),
                  ),
                ),
              ),
            ),
      title: strategy.label,
      subtitle: !result.completed
          ? 'Con ese pago no terminas.'
          : !minimum.completed
          ? 'Terminas en $end. Con solo el mínimo no terminarías.'
          : saved <= 0
          ? 'Terminas en $end.'
          : 'Terminas en $end y te ahorras ${Cop.format(saved)} en intereses.',
      selected: selected,
      showChevron: false,
      onTap: () {
        if (selected) return;
        Haptics.select();
        onTap();
      },
    );
  }
}

/// Cuándo queda en cero una tarjeta. Lleva a ella, que es donde se paga.
class PayoffRow extends StatelessWidget {
  const PayoffRow({
    required this.position,
    required this.payoff,
    required this.debt,
    required this.when,
    super.key,
  });

  final int position;
  final DebtPayoff payoff;
  final DebtInput debt;
  final String when;

  @override
  Widget build(BuildContext context) {
    final rate = 'Cobra ${perYear(debt.annualRate)}';
    final spokenName = Cop.spokenIn(payoff.name) ?? payoff.name;
    return RowTile(
      leading: LeadingText('$position'),
      title: payoff.name,
      subtitle: rate,
      value: Text(
        when,
        style: AppTypography.label.copyWith(color: context.colors.ink),
      ),
      semanticLabel: '$spokenName. $rate. Terminas en $when.',
      onTap: () => context.push(Routes.account(payoff.id)),
    );
  }
}
