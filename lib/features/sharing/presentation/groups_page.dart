import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/freshness.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/async/combine.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/sharing/data/sharing_overview.dart';
import 'package:inti/features/sharing/domain/wording.dart';
import 'package:inti/features/sharing/presentation/widgets/net_figure.dart';

/// Los grupos: la casa, un viaje, una salida. Arriba, cómo vas entre todos; en
/// cada uno, cuánto te deben o cuánto debes.
class GroupsPage extends ConsumerWidget {
  const GroupsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accounts = ref.watch(groupAccountsProvider);
    final groups = accounts.value ?? const [];
    void create() => unawaited(context.push(Routes.newGroup));
    void retry() => retryAll(ref, groupSources);

    return AppPage.sky(
      title: 'Grupos',
      header: switch (accounts) {
        AsyncValue(:final value?) when value.isNotEmpty => NetHeader(
          groupTotals(value),
          label: 'En tus grupos',
          where: 'En tus grupos',
        ),
        AsyncValue(hasValue: false, hasError: false) => const SkySkeleton(),
        _ => const SizedBox.shrink(),
      },
      footer: groups.isEmpty
          ? null
          : ActionBar(
              primary: AppButton(label: 'Crear grupo', onPressed: create),
            ),
      slivers: [
        SliverList.separated(
          itemCount: groups.length,
          itemBuilder: (context, i) => _GroupRow(groups[i]),
          separatorBuilder: (_, _) => const RowDivider(),
        ),
      ],
      children: [
        if (groups.isEmpty)
          AsyncView(
            value: accounts,
            what: 'tus grupos',
            onRetry: retry,
            loading: LoadingRows(onRetry: retry),
            builder: (_) => StateView(
              title: 'Comparte gastos con alguien',
              message:
                  'Crea un grupo para la casa, un viaje o una salida. Anota '
                  'quién pagó e Inti te dice quién le debe a quién.',
              actionLabel: 'Crear grupo',
              onAction: create,
            ),
          ),
        FreshnessNotice(groupSources),
        const SizedBox(height: AppSpace.xs),
      ],
    );
  }
}

class _GroupRow extends StatelessWidget {
  const _GroupRow(this.account);

  final GroupAccount account;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final g = account.group;
    final mine = account.mine;
    final people = namesOf(g.members);
    return RowTile(
      leading: LeadingIcon(g.kind.icon),
      title: g.name,
      subtitle: capital(people),
      semanticLabel: Cop.spokenRow([
        g.name,
        people,
        myBalanceLine(mine, pesos: Cop.spoken),
      ]),
      onTap: () => unawaited(context.push(Routes.group(g.id))),
      value: mine == 0
          ? Text(
              'A mano',
              style: AppTypography.label.copyWith(color: c.inkMuted),
            )
          : Column(
              crossAxisAlignment: isLargeText(context)
                  ? CrossAxisAlignment.start
                  : CrossAxisAlignment.end,
              children: [
                // La palabra es lo único que dice para qué lado va la plata:
                // pesa lo mismo que la cifra.
                Text(
                  mine > 0 ? 'Te deben' : 'Debes',
                  style: AppTypography.label.copyWith(color: c.ink),
                ),
                MoneyText(mine.abs(), animate: false),
              ],
            ),
    );
  }
}
