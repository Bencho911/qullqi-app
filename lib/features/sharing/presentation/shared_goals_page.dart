import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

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

/// Metas que se ahorran entre varias personas, y cómo va cada una.
class SharedGoalsPage extends ConsumerWidget {
  const SharedGoalsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final goals = ref.watch(sharedGoalsProvider);
    final list = goals.value ?? const [];
    final saved = list.fold<int>(0, (sum, g) => sum + g.saved);
    void create() => unawaited(context.push(Routes.newSharedGoal));

    return AppPage(
      title: 'Metas compartidas',
      subtitle: list.length > 1
          ? 'Entre todas llevan ${Cop.format(saved)}.'
          : null,
      footer: list.isEmpty
          ? null
          : ActionBar(
              primary: AppButton(
                label: 'Crear meta compartida',
                onPressed: create,
              ),
            ),
      slivers: [
        if (list.isEmpty)
          SliverToBoxAdapter(
            child: AsyncView(
              value: goals,
              what: 'tus metas compartidas',
              onRetry: () => ref.invalidate(sharedGoalsProvider),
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
          )
        else
          SliverList.separated(
            itemCount: list.length,
            itemBuilder: (context, i) => _GoalRow(list[i]),
            separatorBuilder: (_, _) => const RowDivider(),
          ),
      ],
    );
  }
}

/// Una meta: cuánto llevan, cuánto es y con quién.
class _GoalRow extends StatelessWidget {
  const _GoalRow(this.goal);

  final SharedGoal goal;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final g = goal;
    final percent = (g.ratio * 100).floor();
    final people = namesOf(g.members);
    return Semantics(
      container: true,
      button: true,
      label: Cop.spokenRow([
        g.name,
        'Con ${namesOf(g.members.where((m) => !m.isMe))}',
        'Llevan ${Cop.spoken(g.saved)} de ${Cop.spoken(g.target)}',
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
                          Text(
                            Cop.format(g.saved),
                            style: AppTypography.amount.copyWith(color: c.ink),
                          ),
                          Text(
                            'de ${Cop.format(g.target)}',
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
