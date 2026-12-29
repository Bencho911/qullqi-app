import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/freshness.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_colors.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/sharing/data/sharing_repositories.dart';
import 'package:inti/features/sharing/domain/sharing.dart';
import 'package:inti/features/sharing/domain/wording.dart';

/// Metas que se ahorran entre varias personas: cuánto llevan en total y cómo va
/// cada una.
class SharedGoalsPage extends ConsumerWidget {
  const SharedGoalsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final goals = ref.watch(sharedGoalsProvider);
    final list = goals.value ?? const <SharedGoal>[];
    void create() => unawaited(context.push(Routes.newSharedGoal));
    void retry() => ref.invalidate(sharedGoalsProvider);

    return AppPage.sky(
      title: 'Metas compartidas',
      header: switch (goals) {
        AsyncValue(:final value?) when value.isNotEmpty => _Saved(value),
        AsyncValue(hasValue: false, hasError: false) => const SkySkeleton(),
        _ => const SizedBox.shrink(),
      },
      footer: list.isEmpty
          ? null
          : ActionBar(
              primary: AppButton(
                label: 'Crear meta compartida',
                onPressed: create,
              ),
            ),
      slivers: [
        SliverList.separated(
          itemCount: list.length,
          itemBuilder: (context, i) =>
              _GoalRow(list[i], alone: list.length == 1),
          separatorBuilder: (_, _) => const RowDivider(),
        ),
      ],
      children: [
        if (list.isEmpty)
          AsyncView(
            value: goals,
            what: 'tus metas compartidas',
            onRetry: retry,
            loading: LoadingRows(onRetry: retry),
            builder: (_) => StateView(
              title: 'Ahorren para algo juntos',
              message:
                  'Un viaje, un regalo, los muebles. Tú anotas lo que pone '
                  'cada persona y ves cuánto falta. Por ahora la meta solo '
                  'se ve en tu Inti.',
              actionLabel: 'Crear meta compartida',
              onAction: create,
            ),
          ),
        FreshnessNotice([sharedGoalsProvider]),
        const SizedBox(height: AppSpace.xs),
      ],
    );
  }
}

/// Lo que llevan entre todas las metas y lo que falta para completarlas.
class _Saved extends StatelessWidget {
  const _Saved(this.goals);

  final List<SharedGoal> goals;

  @override
  Widget build(BuildContext context) {
    final missing = goals.fold<int>(0, (sum, g) => sum + g.missing);
    final one = goals.length == 1;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.lg),
      child: Figure(
        label: one ? 'Llevan entre todos' : 'Llevan en ${goals.length} metas',
        value: goals.fold(0, (sum, g) => sum + g.saved),
        caption: switch ((missing, one)) {
          // La fila ya dice entre quiénes la completaron.
          (0, true) => null,
          (0, false) => 'Ya las completaron todas.',
          (_, true) =>
            'Les faltan ${Cop.format(missing)} para completar la meta.',
          (_, false) => 'Les faltan ${Cop.format(missing)} para completarlas.',
        },
      ),
    );
  }
}

/// Una meta: cuánto llevan, cuánto es y con quién. Si es la única ([alone]), lo
/// que llevan ya está arriba, en grande, y aquí no se repite.
class _GoalRow extends StatelessWidget {
  const _GoalRow(this.goal, {required this.alone});

  final SharedGoal goal;
  final bool alone;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final g = goal;
    final percent = (g.ratio * 100).floor();
    final people = namesOf(g.members);
    final target = Cop.format(g.target);
    return Semantics(
      container: true,
      button: true,
      label: Cop.spokenRow([
        g.name,
        'Con ${namesOf(g.members.where((m) => !m.isMe))}',
        if (alone)
          'La meta es de $target'
        else
          'Llevan ${Cop.format(g.saved)} de $target',
        if (g.done) 'La completaron' else '$percent por ciento',
      ]),
      child: RowInk(
        onTap: () => unawaited(context.push(Routes.sharedGoal(g.id))),
        child: ExcludeSemantics(
          child: Padding(
            padding: AppSpace.side.copyWith(
              top: AppSpace.sm,
              bottom: AppSpace.sm,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (g.done)
                  LeadingIcon(
                    AppIcons.check,
                    tint: Tint(c.income, c.incomeSoft),
                  )
                else
                  LeadingText('$percent %'),
                const SizedBox(width: AppSpace.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        g.name,
                        style: AppTypography.strong.copyWith(color: c.ink),
                      ),
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: AppSpace.xxs,
                        children: [
                          if (!alone)
                            Text(
                              Cop.format(g.saved),
                              style: AppTypography.amount.copyWith(
                                color: c.ink,
                              ),
                            ),
                          Text(
                            alone ? 'La meta es de $target' : 'de $target',
                            style: AppTypography.small.copyWith(
                              color: c.inkMuted,
                              fontFeatures: AppTypography.tabular,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpace.xxs),
                      Meter(
                        value: g.ratio,
                        tone: g.done ? MeterTone.done : MeterTone.normal,
                        semanticLabel: g.name,
                      ),
                      const SizedBox(height: AppSpace.xxs),
                      Text(
                        g.done
                            ? 'La completaron entre $people'
                            : capital(people),
                        style: AppTypography.small.copyWith(
                          color: g.done ? c.income : c.inkMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
