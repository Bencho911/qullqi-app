import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/app/freshness.dart';
import 'package:inti/core/async/combine.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/domain/rates.dart';
import 'package:inti/features/investments/domain/investment.dart';
import 'package:inti/features/investments/presentation/widgets/growth_header.dart';
import 'package:inti/features/planning/data/plans_repository.dart';
import 'package:inti/features/planning/domain/plans.dart';

/// Plazos que se ofrecen, en años.
const List<int> _yearOptions = [1, 3, 5, 10];

/// Lo que puede rendir al año (fracción). La persona elige: no es la tasa de
/// ninguna inversión en particular.
const List<double> _rateOptions = [0.04, 0.08, 0.12];

/// Con cuánto al mes arranca, para que se vea el resultado desde el inicio.
const int _firstMonthly = 100000;

/// Simular una inversión: cuánto podría crecer lo que pones.
///
/// El resultado va arriba y cambia mientras se ajusta. Es un ejercicio con la
/// tasa que elige la persona, nunca una promesa ni un consejo.
class SimulatorPage extends ConsumerStatefulWidget {
  const SimulatorPage({super.key, this.goalId, this.initial, this.rate});

  /// Meta con la que se compara ("¿cuándo llego invirtiendo?").
  final String? goalId;

  /// Con cuánto se empieza (p. ej. lo que vale una inversión).
  final int? initial;

  /// Tasa de partida (p. ej. la de un CDT).
  final double? rate;

  @override
  ConsumerState<SimulatorPage> createState() => _SimulatorPageState();
}

class _SimulatorPageState extends ConsumerState<SimulatorPage> {
  late int _initial = widget.initial ?? 0;
  late int _monthly = widget.initial == null && widget.goalId == null
      ? _firstMonthly
      : 0;
  int _years = 5;
  late double _rate = widget.rate ?? 0.08;

  /// Ya se tomaron los datos de la meta.
  bool _seeded = false;
  final _monthlyFocus = FocusNode();

  static const _name = 'Simular una inversión';

  /// Se bajó a los campos: la cifra de arriba ya no se ve.
  bool _down = false;

  bool _onScroll(ScrollUpdateNotification n) {
    // Los campos y las opciones también se desplazan, pero por dentro.
    if (n.depth != 0 || n.metrics.axis != Axis.vertical) return false;
    final down = n.metrics.pixels > AppSpace.xs;
    if (down != _down) setState(() => _down = down);
    return false;
  }

  @override
  void dispose() {
    _monthlyFocus.dispose();
    super.dispose();
  }

  /// Tasas visibles: las de siempre y, si viene una, la de partida.
  List<double> get _rates {
    final extra = widget.rate;
    return {..._rateOptions, ?extra}.toList()..sort();
  }

  /// Parte de lo que ya tiene la meta y de lo que necesita (una sola vez).
  void _seed(Goal g, DateTime now) {
    _seeded = true;
    _initial = g.saved;
    _monthly = monthlyNeeded(g, now) ?? monthlyPace(g, now);
    final d = g.deadline;
    if (d == null) return;
    final months = (d.year - now.year) * 12 + d.month - now.month;
    _years = _yearOptions.firstWhere(
      (y) => months <= y * 12,
      orElse: () => _yearOptions.last,
    );
  }

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(nowProvider);
    final goals = widget.goalId == null ? null : ref.watch(goalsProvider);
    if (goals != null && !goals.hasValue && !goals.failed) {
      return AppPage.sky(
        title: _name,
        header: const SkySkeleton(chart: AppSpace.xxl, ground: 160),
        children: [
          LoadingRows(
            what: 'tu meta',
            onRetry: () => ref.invalidate(goalsProvider),
          ),
        ],
      );
    }
    final goal = goals?.value?.where((g) => g.id == widget.goalId).firstOrNull;
    if (goal != null && !_seeded) _seed(goal, now);

    final growth = Growth(
      initial: _initial,
      monthly: _monthly,
      years: _years,
      annualRate: _rate,
    );
    final result = growth.at(growth.steps.length - 1).finalValue;
    final when = 'En ${Dates.span(_years * 12)}';
    // Con el teclado abierto, la cifra de arriba queda fuera de la vista.
    final typing =
        MediaQuery.viewInsetsOf(context).bottom > 0 && !growth.isEmpty;
    final page = AppPage.sky(
      // Al bajar a los campos, la barra sigue diciendo el resultado. Antes no:
      // con este título el lector dice cómo se llama la pantalla.
      title: _down && !growth.isEmpty ? '$when, ${Cop.format(result)}' : _name,
      header: GrowthHeader(growth: growth, live: !typing),
      footer: typing ? _LiveResult(when: when, value: result) : null,
      children: [
        if (goals != null) FreshnessNotice([goalsProvider]),
        const SizedBox(height: AppSpace.lg),
        MoneyField(
          // Los datos de la meta llegan después de abrir.
          key: ValueKey(('initial', _seeded)),
          label: '¿Con cuánto empiezas?',
          initial: _initial,
          textInputAction: TextInputAction.next,
          onChanged: (v) => setState(() => _initial = v ?? 0),
          onSubmitted: (_) => _monthlyFocus.requestFocus(),
        ),
        const SizedBox(height: AppSpace.lg),
        MoneyField(
          key: ValueKey(('monthly', _seeded)),
          label: '¿Cuánto pones cada mes?',
          initial: _monthly,
          focusNode: _monthlyFocus,
          textInputAction: TextInputAction.done,
          onChanged: (v) => setState(() => _monthly = v ?? 0),
        ),
        const SizedBox(height: AppSpace.lg),
        const FieldLabel('¿Por cuánto tiempo?'),
        ChoiceChips<int>(
          label: '¿Por cuánto tiempo?',
          options: [
            for (final y in _yearOptions) Choice(y, Dates.span(y * 12)),
          ],
          selected: _years,
          onSelected: (y) => setState(() => _years = y),
        ),
        const SizedBox(height: AppSpace.md),
        const FieldLabel('¿Cuánto crees que rinda?'),
        ChoiceChips<double>(
          label: '¿Cuánto crees que rinda?',
          options: [for (final r in _rates) Choice(r, perYear(r))],
          selected: _rate,
          onSelected: (r) => setState(() => _rate = r),
        ),
        if (goals != null && goal == null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpace.lg),
            child: goals.failed
                ? InlineNotice(
                    icon: AppIcons.offline,
                    title: 'No pudimos cargar tu meta',
                    message: 'Puedes simular sin compararla.',
                    actionLabel: 'Reintentar',
                    busyLabel: goals.isLoading ? 'Cargando…' : null,
                    onAction: () => ref.invalidate(goalsProvider),
                  )
                : const InlineNotice(
                    icon: AppIcons.goal,
                    title: 'Esa meta ya no está',
                    message: 'Puedes simular sin compararla.',
                  ),
          ),
        if (goal != null)
          _GoalCompare(
            goal: goal,
            now: now,
            initial: _initial,
            monthly: _monthly,
            rate: _rate,
          ),
        if (!growth.isEmpty && _years > 1)
          Section(
            title: 'Año por año',
            children: [
              FactList(
                children: [
                  for (final (i, v) in yearlyValues(
                    initial: _initial,
                    monthly: _monthly,
                    years: _years,
                    annualRate: _rate,
                  ).indexed)
                    FactRow.money('En ${Dates.span((i + 1) * 12)}', v),
                ],
              ),
            ],
          ),
        const _Assumptions(),
      ],
    );
    return NotificationListener<ScrollUpdateNotification>(
      onNotification: _onScroll,
      child: page,
    );
  }
}

/// El resultado sobre el teclado: cambia con cada cifra que se escribe.
class _LiveResult extends StatelessWidget {
  const _LiveResult({required this.when, required this.value});

  /// "En 5 años".
  final String when;
  final int value;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      container: true,
      liveRegion: true,
      label: '$when tendrías ${Cop.spoken(value)}',
      excludeSemantics: true,
      child: ColoredBox(
        color: c.sky,
        child: SafeArea(
          top: false,
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.gutter,
              vertical: AppSpace.sm,
            ),
            child: SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppSpace.md,
                children: [
                  Text(
                    '$when tendrías',
                    style: AppTypography.strong.copyWith(color: c.ink),
                  ),
                  Text(
                    Cop.format(value),
                    style: AppTypography.amount.copyWith(color: c.ink),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Con qué se hizo la cuenta y qué no se cuenta.
class _Assumptions extends StatelessWidget {
  const _Assumptions();

  @override
  Widget build(BuildContext context) => const Section(
    title: 'Con qué hacemos la cuenta',
    children: [
      SectionNote(
        'Suponemos que rinde lo mismo todos los años, que pones la plata al '
        'final de cada mes y que lo que ganas se vuelve a invertir. No '
        'descontamos impuestos, comisiones ni lo que suben los precios.',
      ),
      SizedBox(height: AppSpace.xs),
      InlineNotice(
        title: 'Es un ejercicio, no una promesa',
        message:
            'Lo real puede ser menos. Al invertir puedes perder parte de lo '
            'que pones.',
      ),
    ],
  );
}

/// Cuándo llegas a la meta guardando o invirtiendo, y cuánto poner para
/// llegar a tiempo.
class _GoalCompare extends StatelessWidget {
  const _GoalCompare({
    required this.goal,
    required this.now,
    required this.initial,
    required this.monthly,
    required this.rate,
  });

  final Goal goal;
  final DateTime now;
  final int initial;
  final int monthly;
  final double rate;

  @override
  Widget build(BuildContext context) {
    String reach(double rate) {
      final months = monthsToReach(
        target: goal.target,
        initial: initial,
        monthly: monthly,
        annualRate: rate,
      );
      if (months == 0) return 'Ya llegaste';
      return months == null ? 'No llegas así' : 'En ${Dates.span(months)}';
    }

    final d = goal.deadline;
    final left = d == null ? 0 : (d.year - now.year) * 12 + d.month - now.month;
    final perMonth = left <= 0
        ? null
        : monthlyForTarget(
            target: goal.target,
            initial: initial,
            months: left,
            annualRate: rate,
          );
    return Section(
      title: 'Tu meta: ${goal.name}',
      children: [
        FactList(
          children: [
            FactRow.money('Quieres llegar a', goal.target),
            FactRow('Guardando, sin invertir', reach(0)),
            FactRow('Si rinde ${perYear(rate)}', reach(rate)),
            if (perMonth != null)
              FactRow.money(
                'Al mes, para llegar en ${Dates.month(d!)} de ${d.year}',
                perMonth,
              ),
          ],
        ),
      ],
    );
  }
}
