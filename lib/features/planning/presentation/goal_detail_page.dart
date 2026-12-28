import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/freshness.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/planning/data/plans_repository.dart';
import 'package:inti/features/planning/domain/plans.dart';
import 'package:inti/features/planning/presentation/widgets/goal_landscape.dart';
import 'package:inti/features/planning/presentation/widgets/goal_row.dart';
import 'package:inti/features/planning/presentation/widgets/plan_state_page.dart';

/// Una meta: cuánto llevas, cuánto falta y qué pasa si sigues igual.
class GoalDetailPage extends ConsumerStatefulWidget {
  const GoalDetailPage({required this.id, super.key});

  final String id;

  @override
  ConsumerState<GoalDetailPage> createState() => _GoalDetailPageState();
}

class _GoalDetailPageState extends ConsumerState<GoalDetailPage>
    with BusyAction<GoalDetailPage> {
  /// Lo último que se vio. Al eliminar, la pantalla sale mostrando esto y no
  /// un "ya no existe".
  Goal? _last;
  bool _leaving = false;

  Future<void> _delete(Goal g) async {
    if (busy) return;
    final repo = ref.read(plansRepositoryProvider);
    // El aviso sale aunque la persona ya se haya ido de aquí.
    final root = lastingContext(context);
    final ok = await confirmDestructive(
      context,
      title: '¿Eliminar ${g.name}?',
      message: g.saved == 0
          ? 'Aún no has separado plata para esta meta.'
          : 'Los ${Cop.format(g.saved)} que separaste siguen en tus cuentas. '
                'Se borra la meta y la lista de lo que has separado.',
      confirmLabel: 'Eliminar ${g.name}',
    );
    if (!ok || !mounted) return;
    _leaving = true;
    final done = await runBusy(
      () => repo.deleteGoal(g.id),
      failed: 'No pudimos eliminar ${g.name}. Sigue como estaba.',
    );
    if (done && root.mounted) showToast(root, 'Eliminamos ${g.name}');
    if (!mounted || (done && context.leaveGone())) return;
    setState(() => _leaving = false);
  }

  @override
  Widget build(BuildContext context) {
    final goals = ref.watch(goalsProvider);
    final now = ref.watch(nowProvider);
    final found = goals.value?.where((g) => g.id == widget.id).firstOrNull;
    if (found != null) _last = found;
    final goal = found ?? (_leaving ? _last : null);

    if (goal != null) {
      return _Detail(goal: goal, now: now, onDelete: () => _delete(goal));
    }
    return PlanStatePage(
      title: 'Meta',
      value: goals,
      what: 'esta meta',
      onRetry: () => ref.invalidate(goalsProvider),
      // El paisaje y la tierra de `GoalLandscape`.
      skeleton: const SkySkeleton(caption: false, chart: 164, ground: 98),
      gone: const GoalGone(),
    );
  }
}

class _Detail extends StatelessWidget {
  const _Detail({
    required this.goal,
    required this.now,
    required this.onDelete,
  });

  final Goal goal;
  final DateTime now;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final g = goal;
    final separated = [...g.contributions]
      ..sort((a, b) => b.date.compareTo(a.date));
    return AppPage.sky(
      title: g.name,
      actions: [
        CircleButton(
          icon: AppIcons.delete,
          tooltip: 'Eliminar meta',
          onTap: onDelete,
        ),
      ],
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Figure(
            label:
                '${g.done ? 'Completaste' : 'Llevas para'} ${g.name}'
                '${g.ownership == Ownership.business ? ', del negocio' : ''}',
            value: g.saved,
          ),
          GoalLandscape(goal: g, now: now),
          GoalGround(goal: g, now: now),
        ],
      ),
      footer: ActionBar(
        primary: g.done
            ? AppButton(
                label: 'Crear otra meta',
                onPressed: () => unawaited(context.push(Routes.newGoal)),
              )
            : AppButton(
                label: 'Separar plata',
                onPressed: () =>
                    unawaited(context.push(Routes.contribute(g.id))),
              ),
      ),
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FreshnessNotice([goalsProvider]),
              if (g.done) const _WhenDone() else _Outlook(goal: g, now: now),
              if (separated.isNotEmpty)
                Section(
                  title: 'Lo que has separado',
                  count: separated.length,
                  children: const [],
                ),
            ],
          ),
        ),
        SliverList.separated(
          itemCount: separated.length,
          itemBuilder: (context, i) => FactRow.money(
            Dates.day(separated[i].date, now),
            separated[i].amount,
          ),
          separatorBuilder: (context, i) =>
              const RowDivider(withLeading: false),
        ),
        if (separated.isNotEmpty)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.only(top: AppSpace.md),
              child: TrustNote(
                'Esa plata sigue en tus cuentas y dentro de tu disponible '
                'para gastar. Inti solo lleva la cuenta.',
                icon: AppIcons.wallet,
              ),
            ),
          ),
      ],
    );
  }
}

/// Qué pasa si se sigue separando igual, primero en una frase.
class _Outlook extends StatelessWidget {
  const _Outlook({required this.goal, required this.now});

  final Goal goal;
  final DateTime now;

  String _phrase(GoalOutlook o) {
    final d = goal.deadline;
    final arrival = o.arrival;
    if (arrival == null) {
      final start = goal.contributions.isEmpty
          ? 'Aún no has separado nada.'
          : 'No has separado nada en los últimos 3 meses.';
      return o.needed == null
          ? '$start Cuando lo hagas, te decimos en qué mes llegas.'
          : inMonth(d!, now)
          ? '$start Si separas ${Cop.format(o.needed!)} este mes, llegas.'
          : '$start Con ${Cop.format(o.needed!)} al mes llegas en '
                '${Dates.monthYear(d)}.';
    }
    if (o.distant) return 'A este ritmo tardas más de 10 años.';
    final when = 'Llegas en ${Dates.monthYear(arrival)}';
    if (d == null) return '$when.';
    final gap = (arrival.year - d.year) * 12 + arrival.month - d.month;
    if (gap == 0) return '$when, justo cuando la querías.';
    final span = Dates.span(gap.abs());
    return gap < 0
        ? '$when, $span antes de lo que querías.'
        : '$when, $span después de lo que querías.';
  }

  @override
  Widget build(BuildContext context) {
    final o = GoalOutlook.of(goal, now);
    final phrase = _phrase(o);
    final moving = o.arrival != null;
    return Section(
      title: moving ? 'Si sigues así' : 'Para llegar',
      first: true,
      children: [
        Padding(
          padding: AppSpace.side.copyWith(bottom: AppSpace.xs),
          child: Text(
            phrase,
            semanticsLabel: Cop.spokenIn(phrase),
            style: AppTypography.body.copyWith(color: context.colors.ink),
          ),
        ),
        FactList(
          children: [
            // Es un promedio, y se dice: quien separa $300.000 desde hace dos
            // meses ve $200.000.
            if (moving)
              FactRow.money('Promedio de los últimos 3 meses', o.monthly),
            if (o.pace == GoalPace.late && o.needed != null)
              FactRow.money(
                inMonth(goal.deadline!, now)
                    ? 'Para llegar este mes'
                    : 'Para llegar a tiempo, al mes',
                o.needed!,
              ),
          ],
        ),
        RowTile(
          leading: const LeadingIcon(AppIcons.simulate),
          title: 'Simular una inversión',
          subtitle: 'Cuánto podría crecer lo que separas cada mes',
          onTap: () =>
              unawaited(context.push(Routes.simulatorForGoal(goal.id))),
        ),
      ],
    );
  }
}

class _WhenDone extends StatelessWidget {
  const _WhenDone();

  @override
  Widget build(BuildContext context) => const Section(
    title: 'Ya puedes usarla',
    first: true,
    children: [
      SectionNote(
        'Cuando gastes esta plata, elimina la meta para que deje de contar '
        'como separada.',
      ),
    ],
  );
}

/// La meta se eliminó (quizá en otro teléfono).
class GoalGone extends StatelessWidget {
  const GoalGone({super.key});

  @override
  Widget build(BuildContext context) => StateView(
    mood: StateMood.nothing,
    title: 'Esta meta ya no existe',
    message: 'Lo que habías separado sigue en tus cuentas.',
    actionLabel: 'Ver tus metas',
    onAction: () => context.go(Routes.goals),
  );
}
