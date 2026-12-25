import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/app/shell/scope_switcher.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/scope/scope_provider.dart';
import 'package:inti/core/theme/app_colors.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/rates.dart';
import 'package:inti/features/debts/domain/card_debts.dart';
import 'package:inti/features/debts/domain/debt_plan.dart';
import 'package:inti/features/debts/presentation/widgets/debt_chart.dart';

/// Lo que se ofrece pagar de más cada mes, a un toque.
const List<int> _extras = [50000, 100000, 200000, 500000];

/// Con cuánto de más arranca el plan.
const int _firstExtra = 200000;

/// "marzo de 2027".
String _monthOf(DateTime now, int months) {
  final d = DateTime(now.year, now.month + months);
  return '${Dates.month(d)} de ${d.year}';
}

/// Plan para tus tarjetas: cuándo terminas y cuánto te ahorras si cada mes
/// pagas algo más que los mínimos.
class DebtPlanPage extends ConsumerStatefulWidget {
  const DebtPlanPage({super.key});

  @override
  ConsumerState<DebtPlanPage> createState() => _DebtPlanPageState();
}

class _DebtPlanPageState extends ConsumerState<DebtPlanPage> {
  int _extra = _firstExtra;

  /// Está escribiendo un valor que no es de los botones.
  bool _typing = false;
  DebtStrategy _strategy = DebtStrategy.avalanche;

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(accountsProvider);
    final scope = ref.watch(scopeProvider);
    final all = debtsOf(accounts.value ?? const []);
    final debts = debtsOf(
      (accounts.value ?? const []).where((a) => a.ownership.visibleIn(scope)),
    );
    if (debts.isEmpty) {
      return AppPage.sky(
        title: 'Plan para tus tarjetas',
        actions: const [ScopeAction()],
        header: const SizedBox.shrink(),
        children: [
          AsyncView(
            value: accounts,
            what: 'tus tarjetas',
            onRetry: () => ref.invalidate(accountsProvider),
            builder: (_) => _NoDebt(scope: scope, elsewhere: all.isNotEmpty),
          ),
        ],
      );
    }
    return _plan(debts, ref.watch(nowProvider));
  }

  Widget _plan(List<DebtInput> debts, DateTime now) {
    final minimums = totalMinimums(debts);
    final monthly = minimums + _extra;
    final plans = {
      for (final s in DebtStrategy.values)
        s: simulateDebtPlan(debts: debts, monthlyPayment: monthly, strategy: s),
    };
    final plan = plans[_strategy]!;
    // Sin hacer nada más: a cada tarjeta, solo su mínimo.
    final onlyMinimum = simulateDebtPlan(
      debts: debts,
      monthlyPayment: minimums,
      strategy: _strategy,
      redirectFreed: false,
    );
    final total = debts.fold<int>(0, (s, d) => s + d.balance);
    return AppPage.sky(
      title: 'Plan para tus tarjetas',
      actions: const [ScopeAction()],
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Figure(
            label: 'Debes en tarjetas',
            value: total,
            caption: plan.completed
                ? 'Pagando ${Cop.format(monthly)} al mes terminas en '
                      '${Dates.span(plan.months)}.'
                : 'Pagando ${Cop.format(monthly)} al mes no terminas: los '
                      'intereses crecen más rápido.',
          ),
          if (plan.completed)
            DebtChart(
              plan: plan,
              minimum: onlyMinimum,
              planEnd: _monthOf(now, plan.months),
              minimumEnd: onlyMinimum.completed
                  ? _monthOf(now, onlyMinimum.months)
                  : 'no terminas',
            )
          else
            const SizedBox(height: AppSpace.lg),
        ],
      ),
      children: [
        _ExtraPicker(
          minimums: minimums,
          extra: _extra,
          typing: _typing,
          onPick: (v) => setState(() {
            _extra = v;
            _typing = false;
          }),
          onType: () => setState(() => _typing = true),
          onTyped: (v) => setState(() => _extra = v),
        ),
        // Con una sola tarjeta no hay orden que elegir.
        if (debts.length > 1)
          Section(
            title: '¿Por cuál empiezas?',
            children: [
              RowGroup(
                children: [
                  for (final s in DebtStrategy.values)
                    _StrategyRow(
                      strategy: s,
                      result: plans[s]!,
                      minimum: onlyMinimum,
                      end: _monthOf(now, plans[s]!.months),
                      selected: s == _strategy,
                      onTap: () => setState(() => _strategy = s),
                    ),
                ],
              ),
            ],
          ),
        if (plan.completed) ...[
          Section(
            title: 'Lo que pagas en intereses',
            children: [
              RankedBars(
                items: [
                  RankedItem(
                    label: 'Solo el mínimo',
                    value: onlyMinimum.totalInterest,
                    note: onlyMinimum.completed
                        ? Dates.span(onlyMinimum.months)
                        : 'sin terminar',
                  ),
                  RankedItem(
                    label: 'Con tu plan',
                    value: plan.totalInterest,
                    note: Dates.span(plan.months),
                  ),
                ],
              ),
            ],
          ),
          Section(
            title: 'En qué orden terminas',
            children: [
              RowGroup(
                children: [
                  for (final (i, p) in plan.payoffs.indexed)
                    _PayoffRow(
                      position: i + 1,
                      payoff: p,
                      debt: debts.firstWhere((d) => d.id == p.id),
                      when: _monthOf(now, p.month),
                    ),
                ],
              ),
            ],
          ),
        ],
        const SizedBox(height: AppSpace.lg),
        TrustNote(_assumptions(debts), icon: AppIcons.info),
      ],
    );
  }

  static String _assumptions(List<DebtInput> debts) {
    const base =
        'Es un estimado: usa la tasa y el pago mínimo de cada tarjeta, y '
        'supone que no compras nada más con ellas.';
    final guessed = debts.where((d) => d.rateAssumed).map((d) => d.name);
    if (guessed.isEmpty) return base;
    return '$base No sabemos la tasa de ${guessed.join(' ni de ')}: usamos '
        '${perYear(assumedCardRate)}.';
  }
}

/// Cuánto de más, además de los mínimos.
class _ExtraPicker extends StatelessWidget {
  const _ExtraPicker({
    required this.minimums,
    required this.extra,
    required this.typing,
    required this.onPick,
    required this.onType,
    required this.onTyped,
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
class _StrategyRow extends StatelessWidget {
  const _StrategyRow({
    required this.strategy,
    required this.result,
    required this.minimum,
    required this.end,
    required this.selected,
    required this.onTap,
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
          : const LeadingText(''),
      title: strategy.label,
      subtitle: !result.completed
          ? 'Con ese pago no terminas.'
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
class _PayoffRow extends StatelessWidget {
  const _PayoffRow({
    required this.position,
    required this.payoff,
    required this.debt,
    required this.when,
  });

  final int position;
  final DebtPayoff payoff;
  final DebtInput debt;
  final String when;

  @override
  Widget build(BuildContext context) => RowTile(
    leading: LeadingText('$position'),
    title: payoff.name,
    subtitle: 'Cobra ${perYear(debt.annualRate)}',
    value: Text(
      when,
      style: AppTypography.label.copyWith(color: context.colors.ink),
    ),
    onTap: () => context.push(Routes.account(payoff.id)),
  );
}

/// No hay nada que planear: ni aquí ni en ninguna parte, o solo aquí.
class _NoDebt extends ConsumerWidget {
  const _NoDebt({required this.scope, required this.elsewhere});

  final Scope scope;
  final bool elsewhere;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (elsewhere) {
      final other = scope == Scope.business ? Scope.personal : Scope.business;
      return StateView(
        mood: StateMood.nothing,
        title: 'No debes en tarjetas en ${scope.label}',
        message: 'Las tarjetas con saldo están en ${other.label}.',
        actionLabel: 'Ver ${other.label}',
        onAction: () =>
            unawaited(ref.read(scopeProvider.notifier).select(other)),
      );
    }
    return StateView(
      mood: StateMood.success,
      title: 'No debes nada en tarjetas',
      message:
          'Si algún día queda saldo en una, aquí verás cómo pagarla antes y '
          'con menos intereses.',
      actionLabel: 'Ver tus cuentas',
      onAction: () => context.go(Routes.accounts),
    );
  }
}
