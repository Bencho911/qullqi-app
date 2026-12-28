import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/freshness.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/async/combine.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/scope/scope_provider.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/planning/data/plans_repository.dart';
import 'package:inti/features/planning/domain/plans.dart';
import 'package:inti/features/planning/presentation/budget_editor_page.dart';
import 'package:inti/features/planning/presentation/planning_controller.dart';
import 'package:inti/features/planning/presentation/widgets/budget_row.dart';
import 'package:inti/features/planning/presentation/widgets/plan_header.dart';
import 'package:inti/features/transactions/presentation/category_style.dart';

/// Cuánto queda en total y cómo va frente a los días del mes.
class BudgetsHeader extends ConsumerWidget {
  const BudgetsHeader({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return switch (ref.watch(budgetsViewProvider)) {
      AsyncValue(:final value?) when value.items.isNotEmpty => _Left(value),
      AsyncValue(hasValue: true) || AsyncError() => const SizedBox.shrink(),
      // Con el aire de la barra.
      _ => const SkySkeleton(chart: 62),
    };
  }
}

class _Left extends StatelessWidget {
  const _Left(this.view);

  final BudgetsView view;

  @override
  Widget build(BuildContext context) {
    final v = view;
    final month = Dates.month(v.now);
    final last = v.now.day + v.items.first.daysLeft - 1;
    final over = v.left < 0;
    return PlanHeader(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Figure(
            key: ValueKey(v.scope),
            label: over
                ? 'Te pasaste en $month'
                : 'Te queda hasta el $last de $month',
            value: v.left.abs(),
            short: over,
            caption: v.items.length == 1
                ? 'De ${Cop.format(v.limit)} en tu presupuesto.'
                : 'De ${Cop.format(v.limit)} entre tus ${v.items.length} '
                      'presupuestos.',
          ),
          const SizedBox(height: AppSpace.md),
          Padding(
            padding: AppSpace.side,
            child: PaceMeter(
              value: v.ratio,
              today: v.items.first.elapsed,
              limitAt: PaceMeter.limitFor([v.ratio]),
              height: 14,
              onSky: true,
              semanticLabel: 'Lo gastado de todos tus presupuestos',
            ),
          ),
        ],
      ),
    );
  }
}

class BudgetsSliver extends ConsumerWidget {
  const BudgetsSliver({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(budgetsViewProvider);
    return SliverToBoxAdapter(
      child: switch (view) {
        AsyncValue(:final value?) when value.items.isEmpty => _Empty(value),
        AsyncValue(:final value?) => _BudgetsList(value),
        AsyncError() => LoadError(
          what: 'tus presupuestos',
          retrying: view.isLoading,
          onRetry: () => retryAll(ref, budgetSources),
        ),
        _ => const LoadingRows(what: 'tus presupuestos', count: 5),
      },
    );
  }
}

class _BudgetsList extends StatelessWidget {
  const _BudgetsList(this.view);

  final BudgetsView view;

  static const int _ideasShown = 2;

  @override
  Widget build(BuildContext context) {
    final v = view;
    final all = v.scope == Scope.all;
    final limitAt = PaceMeter.limitFor(v.items.map((b) => b.ratio));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FreshnessNotice(budgetSources),
        const BehindNotice(),
        const SizedBox(height: AppSpace.md),
        // Cada fila lleva dos rayas: la del tope es la larga.
        TodayLegend(
          'La raya corta es hoy: va el '
          '${Cop.percent(v.items.first.elapsed * 100)} de '
          '${Dates.month(v.now)}. Si la barra la pasa, vas más rápido que el '
          'mes.',
        ),
        Section(
          title: 'Por categoría',
          first: true,
          action: 'Crear',
          actionLabel: 'Crear un presupuesto',
          onAction: () => unawaited(context.push(Routes.budgetEditor)),
          children: [
            RowGroup(
              children: [
                for (final p in v.items)
                  BudgetRow(
                    progress: p,
                    limitAt: limitAt,
                    showOwnership: all,
                    onTap: () =>
                        unawaited(context.push(Routes.budget(p.budget.id))),
                  ),
              ],
            ),
          ],
        ),
        if (v.ideas.isNotEmpty)
          Section(
            title: 'Sin tope todavía',
            children: [
              BudgetIdeas(
                ideas: v.ideas.take(_ideasShown).toList(),
                now: v.now,
                showOwnership: all,
              ),
            ],
          ),
        const _MonthLink(),
      ],
    );
  }
}

/// Categorías sin presupuesto en las que se va plata. Tocar una abre el editor
/// con ella puesta y un tope sugerido.
class BudgetIdeas extends StatelessWidget {
  const BudgetIdeas({
    required this.ideas,
    required this.now,
    super.key,
    this.showOwnership = false,
  });

  final List<BudgetIdea> ideas;
  final DateTime now;
  final bool showOwnership;

  @override
  Widget build(BuildContext context) => RowGroup(
    children: [
      for (final i in ideas)
        RowTile(
          leading: CategoryIcon(i.category),
          title: i.category.name,
          subtitle: habitNote(i.habit, now),
          tags: [
            if (showOwnership && i.ownership == Ownership.business)
              const Tag('Negocio', tone: TagTone.business),
          ],
          onTap: () =>
              unawaited(context.push(newBudgetFor(i.category.id, i.ownership))),
        ),
    ],
  );
}

/// Acceso al resumen del mes: los topes dicen cuánto queda; el resumen, en
/// qué se fue.
class _MonthLink extends ConsumerWidget {
  const _MonthLink();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final month = Dates.month(ref.watch(nowProvider));
    return Section(
      title: 'En qué se te va',
      children: [
        RowTile(
          leading: const LeadingIcon(AppIcons.report),
          title: 'Resumen de $month',
          subtitle: 'Qué entró, qué salió y qué cambió',
          onTap: () => unawaited(context.push(Routes.summaries)),
        ),
      ],
    );
  }
}

class _Empty extends ConsumerWidget {
  const _Empty(this.view);

  final BudgetsView view;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final v = view;
    final business = v.scope == Scope.business;
    // Hay presupuestos, pero en la otra parte de la plata. Sin negocio no hay
    // otra: el botón no haría nada.
    final elsewhere =
        ref.watch(currentUserProvider).hasBusiness &&
        (ref.watch(budgetsProvider).value ?? const []).isNotEmpty;
    final other = business ? Scope.personal : Scope.business;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StateView(
          title: business
              ? 'Ponle un tope a los gastos del negocio'
              : 'Ponle un tope a lo que más gastas',
          message: elsewhere
              ? 'Aún no tienes presupuestos aquí. Elige una categoría y cuánto '
                    'quieres gastar al mes, máximo.'
              : 'Elige una categoría y cuánto quieres gastar al mes, máximo. '
                    'Aquí ves cuánto te queda por día.',
          actionLabel: 'Crear presupuesto',
          onAction: () => unawaited(context.push(Routes.budgetEditor)),
          secondaryLabel: elsewhere ? 'Ver los de ${other.label}' : null,
          onSecondary: () =>
              unawaited(ref.read(scopeProvider.notifier).select(other)),
        ),
        if (v.ideas.isNotEmpty)
          Section(
            title: 'Puedes empezar por aquí',
            children: [
              BudgetIdeas(
                ideas: v.ideas.take(3).toList(),
                now: v.now,
                showOwnership: v.scope == Scope.all,
              ),
            ],
          ),
        const _MonthLink(),
      ],
    );
  }
}
