import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/scope/scope_provider.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/planning/data/plans_repository.dart';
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
      AsyncValue(:final value?) when value.goals.isNotEmpty => PlanHeader(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Figure(
              key: ValueKey(value.scope),
              label: 'Separado para tus metas',
              value: value.saved,
              // Si ya se gastó una parte, decir que sigue ahí sería mentira.
              caption: value.overcommitted
                  ? 'Está dentro de tu disponible para gastar.'
                  : 'Sigue en tus cuentas y dentro de tu disponible para '
                        'gastar.',
            ),
            if (value.saved > 0 &&
                value.inAccounts != null &&
                !value.overcommitted)
              _InAccounts(value),
          ],
        ),
      ),
      AsyncValue(hasValue: true) || AsyncError() => const SizedBox.shrink(),
      _ => const SkySkeleton(),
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
    final goals = v.goals.where((g) => g.saved > 0);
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
                  for (final (i, g) in goals.indexed)
                    Expanded(
                      flex: share(g.saved),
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
    // Se piden junto con las metas: si esperaran a que cargaran, tardarían el
    // doble. Mientras no lleguen no se inventa cuántas hay.
    final shared = ref.watch(sharedGoalsProvider).value?.length;
    return switch (ref.watch(goalsViewProvider)) {
      AsyncValue(:final value?) when value.goals.isEmpty => SliverToBoxAdapter(
        child: _Empty(value, shared: shared),
      ),
      AsyncValue(:final value?) => _GoalsList(value, shared: shared),
      AsyncError() => SliverToBoxAdapter(
        child: LoadError(
          what: 'tus metas',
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
  const _GoalsList(this.view, {required this.shared});

  final GoalsView view;
  final int? shared;

  @override
  Widget build(BuildContext context) {
    final v = view;
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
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
                children: const [],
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
        SliverToBoxAdapter(child: _SharedGoals(shared)),
      ],
    );
  }
}

/// Las metas con otras personas viven en su propia lista.
class _SharedGoals extends StatelessWidget {
  const _SharedGoals(this.count);

  /// `null` si aún no se sabe.
  final int? count;

  @override
  Widget build(BuildContext context) => Section(
    title: 'Con otras personas',
    children: [
      RowTile(
        leading: const LeadingIcon(AppIcons.sharedGoal),
        title: 'Metas compartidas',
        subtitle: switch (count) {
          null || 0 => 'Ahorra con tu pareja o tus amigos',
          1 => '1 meta',
          _ => '$count metas',
        },
        onTap: () => unawaited(context.push(Routes.sharedGoals)),
      ),
    ],
  );
}

class _Empty extends ConsumerWidget {
  const _Empty(this.view, {required this.shared});

  final GoalsView view;
  final int? shared;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Hay metas, pero en la otra parte de la plata.
    final elsewhere = (ref.watch(goalsProvider).value ?? const []).isNotEmpty;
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
        _SharedGoals(shared),
      ],
    );
  }
}
