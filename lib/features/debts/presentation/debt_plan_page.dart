import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/freshness.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/app/shell/scope_switcher.dart';
import 'package:inti/core/async/combine.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/format/sentences.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/scope/scope_provider.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/rates.dart';
import 'package:inti/features/debts/domain/card_debts.dart';
import 'package:inti/features/debts/domain/debt_plan.dart';
import 'package:inti/features/debts/presentation/widgets/debt_chart.dart';
import 'package:inti/features/debts/presentation/widgets/debt_plan_parts.dart';

/// Con cuánto de más arranca el plan.
const int _firstExtra = 200000;

/// "marzo de 2027".
String _monthOf(DateTime now, int months) =>
    Dates.monthYear(DateTime(now.year, now.month + months));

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
    // Con el negocio oculto no se ofrece ir a ver sus tarjetas.
    final accounts = ref.watch(visibleAccountsProvider);
    final scope = ref.watch(scopeProvider);
    final all = debtsOf(accounts.value ?? const []);
    final debts = debtsOf(
      (accounts.value ?? const []).where((a) => a.ownership.visibleIn(scope)),
    );
    if (debts.isEmpty) {
      return AppPage.sky(
        title: 'Plan para tus tarjetas',
        actions: const [ScopeAction()],
        header: accounts.hasValue || accounts.failed
            ? const SizedBox.shrink()
            : const SkySkeleton(chart: AppSpace.xxl, ground: 160),
        children: [
          AsyncView(
            value: accounts,
            what: 'tus tarjetas',
            onRetry: () => ref.invalidate(accountsProvider),
            loading: LoadingRows(
              onRetry: () => ref.invalidate(accountsProvider),
            ),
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
        FreshnessNotice([accountsProvider]),
        ExtraPicker(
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
                    StrategyRow(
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
        // Si con el mínimo no se termina, sus intereses no tienen una cifra.
        if (plan.completed && onlyMinimum.completed)
          Section(
            title: 'Lo que pagas en intereses',
            children: [
              RankedBars(
                items: [
                  RankedItem(
                    label: 'Solo el mínimo',
                    value: onlyMinimum.totalInterest,
                    note: Dates.span(onlyMinimum.months),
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
        if (plan.completed)
          Section(
            title: 'En qué orden terminas',
            children: [
              RowGroup(
                children: [
                  for (final (i, p) in plan.payoffs.indexed)
                    PayoffRow(
                      position: i + 1,
                      payoff: p,
                      debt: debts.firstWhere((d) => d.id == p.id),
                      when: _monthOf(now, p.month),
                    ),
                ],
              ),
            ],
          ),
        const SizedBox(height: AppSpace.lg),
        _Assumptions(debts: debts),
      ],
    );
  }
}

/// Con qué se hizo la cuenta y qué se tuvo que suponer.
class _Assumptions extends StatelessWidget {
  const _Assumptions({required this.debts});

  final List<DebtInput> debts;

  @override
  Widget build(BuildContext context) {
    String names(bool Function(DebtInput) which) =>
        debts.where(which).map((d) => d.name).join(' ni de ');
    final noRate = names((d) => d.rateAssumed);
    final noMinimum = names((d) => d.minimumAssumed);
    final share = Cop.percent(assumedMinimum * 100);
    const base =
        'Es un estimado: usa la tasa y el pago mínimo de cada tarjeta, y '
        'supone que no compras nada más con ellas.';
    final minimum =
        'No sabemos el pago mínimo de $noMinimum: suponemos el $share de lo '
        'que debes.';
    final text = sentences([
      base,
      if (noRate.isNotEmpty)
        'No sabemos la tasa de $noRate: usamos ${perYear(assumedCardRate)}.',
      if (noMinimum.isNotEmpty) minimum,
    ]);
    // La nota no convierte "•• 4521" para el lector.
    return Semantics(
      label: Cop.spokenIn(text) ?? text,
      excludeSemantics: true,
      child: TrustNote(text, icon: AppIcons.info),
    );
  }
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
