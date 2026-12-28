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
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/planning/data/plans_repository.dart';
import 'package:inti/features/planning/domain/plans.dart';
import 'package:inti/features/planning/presentation/budget_editor_page.dart';
import 'package:inti/features/planning/presentation/planning_controller.dart';
import 'package:inti/features/planning/presentation/widgets/budget_row.dart';
import 'package:inti/features/planning/presentation/widgets/plan_header.dart';
import 'package:inti/features/planning/presentation/widgets/plan_state_page.dart';
import 'package:inti/features/transactions/data/known_days_provider.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';
import 'package:inti/features/transactions/domain/transaction.dart';
import 'package:inti/features/transactions/presentation/transaction_tile.dart';

/// Un presupuesto: cuánto queda, cómo va frente a los días del mes y qué lo
/// ha gastado.
class BudgetDetailPage extends ConsumerStatefulWidget {
  const BudgetDetailPage({required this.id, super.key});

  final String id;

  @override
  ConsumerState<BudgetDetailPage> createState() => _BudgetDetailPageState();
}

class _BudgetDetailPageState extends ConsumerState<BudgetDetailPage>
    with BusyAction<BudgetDetailPage> {
  /// Lo último que se vio. Al eliminar, la pantalla sale mostrando esto y no
  /// un "ya no existe".
  Budget? _last;
  bool _leaving = false;

  Future<void> _delete(Budget b) async {
    if (busy) return;
    final repo = ref.read(plansRepositoryProvider);
    final what = 'el presupuesto de ${b.category.name}';
    // El aviso con "Deshacer" sale aunque la persona ya se haya ido de aquí.
    final root = lastingContext(context);
    _leaving = true;
    final ok = await runBusy(
      () => repo.deleteBudget(b.id),
      failed: 'No pudimos eliminar $what. Sigue como estaba.',
    );
    if (ok && root.mounted) {
      showUndo(
        root,
        'Eliminamos $what',
        undo: () => repo.saveBudget(
          id: b.id,
          categoryId: b.categoryId,
          limit: b.limit,
          ownership: b.ownership,
        ),
        undone: 'Devolvimos $what',
        failed: 'No pudimos devolver $what. Créalo de nuevo.',
      );
    }
    if (!mounted || (ok && context.leaveGone())) return;
    setState(() => _leaving = false);
  }

  @override
  Widget build(BuildContext context) {
    final budgets = ref.watch(budgetsProvider);
    final txs = ref.watch(transactionsProvider);
    final now = ref.watch(nowProvider);
    final found = budgets.value?.where((b) => b.id == widget.id).firstOrNull;
    if (found != null) _last = found;
    final budget = found ?? (_leaving ? _last : null);
    // Sin los movimientos diría que no se ha gastado nada.
    final spent = combineAsync([budgets, txs], () => txs.requireValue);
    final list = spent.value;
    if (budget == null || list == null) {
      return PlanStatePage(
        title: 'Presupuesto',
        value: spent,
        what: 'este presupuesto',
        onRetry: () => retryAll(ref, budgetSources),
        // Con el aire de la barra y sus dos letreros.
        skeleton: const SkySkeleton(chart: 88),
        gone: const BudgetGone(),
      );
    }
    return _Detail(
      progress: progressOf(budget, list, now),
      movements: countedIn(budget, list, now),
      habit: SpendingHabit.of(
        budget.categoryId,
        budget.ownership,
        list,
        now,
        known: ref.watch(knownDaysProvider),
      ),
      now: now,
      onDelete: () => _delete(budget),
    );
  }
}

class _Detail extends ConsumerWidget {
  const _Detail({
    required this.progress,
    required this.movements,
    required this.habit,
    required this.now,
    required this.onDelete,
  });

  final BudgetProgress progress;
  final List<Transaction> movements;
  final SpendingHabit habit;
  final DateTime now;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = progress;
    final name = p.budget.category.name;
    final month = Dates.month(now);
    final accounts = ref.watch(accountsProvider).value ?? const [];
    return AppPage.sky(
      title: name,
      actions: [
        CircleButton(
          icon: AppIcons.delete,
          tooltip: 'Eliminar presupuesto',
          onTap: onDelete,
        ),
      ],
      header: _Header(progress: p, now: now),
      footer: ActionBar(
        note: habit.typical == null
            ? null
            : PlanNote('${habitNote(habit, now)}.'),
        primary: AppButton(
          label: 'Cambiar el tope',
          onPressed: () =>
              unawaited(context.push(Routes.editBudget(p.budget.id))),
        ),
      ),
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FreshnessNotice(budgetSources),
              BehindNotice(
                scope: p.budget.ownership == Ownership.business
                    ? Scope.business
                    : Scope.personal,
              ),
              const SizedBox(height: AppSpace.xs),
              SectionNote(_pace(p, month)),
              Section(
                title: 'Lo que cuenta en $month',
                count: movements.isEmpty ? null : movements.length,
                first: true,
                children: [
                  if (movements.isEmpty)
                    SectionNote('Aún no gastas en $name este mes.'),
                ],
              ),
            ],
          ),
        ),
        SliverList.separated(
          itemCount: movements.length,
          itemBuilder: (context, i) => TransactionTile(
            transaction: movements[i],
            accounts: accounts,
            now: now,
            onTap: () =>
                unawaited(context.push(Routes.transaction(movements[i].id))),
          ),
          separatorBuilder: (context, i) => const RowDivider(),
        ),
      ],
    );
  }

  /// Qué dice el sol de la barra. Aquí hoy no es una raya: la única que hay es
  /// la del tope.
  static String _pace(BudgetProgress p, String month) {
    final today =
        'El sol marca hoy: va el ${Cop.percent(p.elapsed * 100)} de $month.';
    if (p.ratio > 1) return today;
    final mine = 'Tú vas en el ${Cop.percent(p.ratio * 100)} del tope';
    return p.ratio > p.elapsed
        ? '$today $mine, más rápido que el mes.'
        : '$today $mine: vas bien.';
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.progress, required this.now});

  final BudgetProgress progress;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final p = progress;
    // La misma categoría puede tener un tope personal y otro del negocio.
    final name =
        '${p.budget.category.name}'
        '${p.budget.ownership == Ownership.business ? ', del negocio' : ''}';
    final month = Dates.month(now);
    final last = now.day + p.daysLeft - 1;
    final days = p.daysLeft == 1 ? 'Queda 1 día' : 'Quedan ${p.daysLeft} días';
    final limitAt = PaceMeter.limitFor([p.ratio]);
    final axis = AppTypography.label.copyWith(
      color: c.onSkyMuted,
      fontFeatures: AppTypography.tabular,
    );
    final limit = Text(
      'Tope ${Cop.format(p.budget.limit)}',
      semanticsLabel: 'Tope ${Cop.spoken(p.budget.limit)}',
      style: axis,
    );
    return PlanHeader(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Figure(
            label: p.left < 0 ? 'Te pasaste en $name' : 'Te queda en $name',
            value: p.left.abs(),
            short: p.left < 0,
            caption: p.left <= 0
                ? '$days de $month.'
                : p.daysLeft == 1
                ? 'Para hoy, el último día de $month.'
                : 'Son ${Cop.format(p.perDay)} por día hasta el $last de '
                      '$month.',
          ),
          const SizedBox(height: AppSpace.md),
          Padding(
            padding: AppSpace.side,
            child: PaceMeter(
              value: p.ratio,
              today: p.elapsed,
              limitAt: limitAt,
              tone: budgetTone(p),
              height: 14,
              onSky: true,
              semanticLabel: 'Lo gastado del tope',
            ),
          ),
          const SizedBox(height: AppSpace.xxs),
          Padding(
            padding: AppSpace.side,
            // Si se pasó, el tope se nombra bajo su línea y no en la punta.
            child: p.left < 0
                ? FractionallySizedBox(
                    alignment: AlignmentDirectional.centerStart,
                    widthFactor: limitAt,
                    child: Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: limit,
                    ),
                  )
                : Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: AppSpace.md,
                    children: [
                      Text(
                        'Llevas ${Cop.format(p.spent)}',
                        semanticsLabel: 'Llevas ${Cop.spoken(p.spent)}',
                        style: axis,
                      ),
                      limit,
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
