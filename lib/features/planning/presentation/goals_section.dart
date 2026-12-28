import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/freshness.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/async/combine.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/scope/scope_provider.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/ordered_slivers.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/planning/data/plans_repository.dart';
import 'package:inti/features/planning/data/savings.dart';
import 'package:inti/features/planning/presentation/planning_controller.dart';
import 'package:inti/features/planning/presentation/widgets/goal_row.dart';
import 'package:inti/features/planning/presentation/widgets/plan_header.dart';
import 'package:inti/features/sharing/data/sharing_repositories.dart';

/// Lo separado en total, y dónde está esa plata.
class GoalsHeader extends ConsumerWidget {
  const GoalsHeader({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return switch (ref.watch(goalsViewProvider)) {
      AsyncValue(:final value?) when !value.isEmpty => PlanHeader(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Figure(
              key: ValueKey(value.scope),
              label: 'Separado para tus metas',
              value: value.saved,
              caption: _whereItIs(value),
            ),
            if (value.saved > 0 &&
                value.inAccounts != null &&
                !value.overcommitted)
              _InAccounts(value),
          ],
        ),
      ),
      AsyncValue(hasValue: true) || AsyncError() => const SizedBox.shrink(),
      // Con el aire de la barra y su total.
      _ => const SkySkeleton(chart: 100),
    };
  }

  static String _whereItIs(GoalsView v) {
    // Si ya se gastó una parte, decir que sigue ahí sería mentira.
    final where = v.noAccounts
        ? 'La plata la guardas tú: Inti solo lleva la cuenta.'
        : v.overcommitted
        ? 'Está dentro de tu disponible para gastar.'
        : 'Sigue en tus cuentas y dentro de tu disponible para gastar.';
    final Savings(:shared, :sharedFailed) = v.savings;
    return switch (shared) {
      _ when sharedFailed =>
        '$where No cuenta tus metas compartidas: no pudimos cargarlas.',
      0 => where,
      _ => '$where ${Cop.format(shared)} son de metas con otras personas.',
    };
  }
}

/// Lo separado dentro de todo lo que hay en las cuentas: cada bloque es una
/// meta y lo claro no tiene destino. Así se ve que la plata no se movió.
class _InAccounts extends StatelessWidget {
  const _InAccounts(this.view);

  final GoalsView view;

  static const double _height = 14;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final v = view;
    final total = v.inAccounts!;
    // En miles: para repartir el ancho no hace falta más detalle.
    int share(int money) => math.max(1, money ~/ 1000);
    // Las compartidas van juntas, al final: en la lista también son una fila.
    final parts = [
      for (final g in v.goals)
        if (g.saved > 0) g.saved,
      if (v.savings.shared > 0) v.savings.shared,
    ];
    return Padding(
      padding: AppSpace.side.copyWith(top: AppSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ExcludeSemantics(
            child: SizedBox(
              height: _height,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 2,
                children: [
                  for (final (i, saved) in parts.indexed)
                    Expanded(
                      flex: share(saved),
                      child: ColoredBox(
                        color: c.terraces[i % c.terraces.length],
                      ),
                    ),
                  if (total > v.saved)
                    Expanded(
                      flex: share(total - v.saved),
                      child: ColoredBox(color: c.skySoft),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpace.xxs),
          Text(
            'En tus cuentas hay ${Cop.format(total)}',
            semanticsLabel: 'En tus cuentas hay ${Cop.spoken(total)}',
            textAlign: TextAlign.end,
            style: AppTypography.label.copyWith(
              color: c.onSkyMuted,
              fontFeatures: AppTypography.tabular,
            ),
          ),
        ],
      ),
    );
  }
}

class GoalsSliver extends ConsumerWidget {
  const GoalsSliver({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(goalsViewProvider);
    return switch (view) {
      AsyncValue(:final value?) when value.isEmpty => SliverToBoxAdapter(
        child: _Empty(value),
      ),
      AsyncValue(:final value?) => _GoalsList(value),
      AsyncError() => SliverToBoxAdapter(
        child: LoadError(
          what: 'tus metas',
          retrying: view.isLoading,
          onRetry: () => ref.invalidate(goalsProvider),
        ),
      ),
      _ => const SliverToBoxAdapter(
        child: LoadingRows(what: 'tus metas', count: 5),
      ),
    };
  }
}

class _GoalsList extends StatelessWidget {
  const _GoalsList(this.view);

  final GoalsView view;

  @override
  Widget build(BuildContext context) {
    final v = view;
    return OrderedSliverGroup(
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Cuánto hay en las cuentas también se dice arriba.
              FreshnessNotice([...goalSources, accountsProvider]),
              if (v.overcommitted)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpace.md),
                  child: InlineNotice(
                    tone: MessageTone.warning,
                    title: 'Parte de lo separado ya no está',
                    message:
                        'En tus cuentas hay ${Cop.format(v.inAccounts!)}, '
                        'menos de lo que separaste. Tenlo en cuenta antes de '
                        'gastar.',
                  ),
                ),
              Section(
                title: 'Tus metas',
                first: true,
                action: 'Crear',
                actionLabel: 'Crear una meta',
                onAction: () => unawaited(context.push(Routes.newGoal)),
                children: [
                  if (v.goals.isEmpty)
                    const SectionNote(
                      'Las que tienes son con otras personas. Crea una tuya y '
                      'te decimos cuánto separar cada mes.',
                    ),
                ],
              ),
            ],
          ),
        ),
        SliverList.separated(
          itemCount: v.goals.length,
          itemBuilder: (context, i) => GoalRow(
            goal: v.goals[i],
            now: v.now,
            showOwnership: v.scope == Scope.all,
            onTap: () => unawaited(context.push(Routes.goal(v.goals[i].id))),
          ),
          separatorBuilder: (context, i) => const RowDivider(),
        ),
        SliverToBoxAdapter(child: _SharedGoals(v.savings)),
      ],
    );
  }
}

/// Las metas con otras personas viven en su propia lista. Aquí, cuántas son y
/// cuánto ha separado la persona: es parte de la cifra de arriba.
class _SharedGoals extends ConsumerWidget {
  const _SharedGoals(this.savings);

  final Savings savings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Widget row(String subtitle) => RowTile(
      leading: const LeadingIcon(AppIcons.sharedGoal),
      title: 'Metas compartidas',
      subtitle: subtitle,
      value: savings.shared == 0 ? null : AmountPer(savings.shared, 'tu parte'),
      showChevron: true,
      onTap: () => unawaited(context.push(Routes.sharedGoals)),
    );
    return Section(
      title: 'Con otras personas',
      children: [
        // No es lo mismo no tener ninguna que no haber podido mirar.
        switch (ref.watch(sharedGoalsProvider).settled) {
          AsyncValue(value: final all?) => row(switch (all.length) {
            0 => 'Ahorra con tu pareja o tus amigos',
            1 => '1 meta',
            final n => '$n metas',
          }),
          AsyncError() => row('No pudimos cargarlas. Toca para ver'),
          _ => WhenSlow(
            builder: (_, {required slow}) => row(
              slow
                  ? 'Está tardando más de lo normal. Toca para ver'
                  : 'Cargando…',
            ),
          ),
        },
      ],
    );
  }
}

class _Empty extends ConsumerWidget {
  const _Empty(this.view);

  final GoalsView view;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Hay metas, pero en la otra parte de la plata. Sin negocio no hay otra: el
    // botón no haría nada.
    final elsewhere =
        ref.watch(currentUserProvider).hasBusiness &&
        (ref.watch(goalsProvider).value ?? const []).isNotEmpty;
    final business = view.scope == Scope.business;
    final other = business ? Scope.personal : Scope.business;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StateView(
          title: business ? 'Ahorra para algo del negocio' : 'Ahorra para algo',
          message:
              'Un fondo de emergencia, un viaje, un computador. Ponle un monto '
              'y te decimos cuánto separar cada mes.',
          actionLabel: 'Crear meta',
          onAction: () => unawaited(context.push(Routes.newGoal)),
          secondaryLabel: elsewhere ? 'Ver las de ${other.label}' : null,
          onSecondary: () =>
              unawaited(ref.read(scopeProvider.notifier).select(other)),
        ),
        _SharedGoals(view.savings),
      ],
    );
  }
}
