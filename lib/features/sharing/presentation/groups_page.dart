import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/async/combine.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/sharing/data/sharing_overview.dart';
import 'package:inti/features/sharing/domain/wording.dart';

/// Los grupos: la casa, un viaje, una salida. En cada uno, cuánto te deben o
/// cuánto debes.
class GroupsPage extends ConsumerWidget {
  const GroupsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accounts = ref.watch(groupAccountsProvider);
    final groups = accounts.value ?? const [];
    void create() => unawaited(context.push(Routes.newGroup));

    return AppPage(
      title: 'Grupos',
      subtitle: groups.length > 1 ? _allTogether(groups) : null,
      footer: groups.isEmpty
          ? null
          : ActionBar(
              primary: AppButton(label: 'Crear grupo', onPressed: create),
            ),
      slivers: [
        if (groups.isEmpty)
          SliverToBoxAdapter(
            child: AsyncView(
              value: accounts,
              what: 'tus grupos',
              onRetry: () => retryAll(ref, groupSources),
              builder: (_) => StateView(
                title: 'Comparte gastos con alguien',
                message:
                    'Crea un grupo para la casa, un viaje o una salida. Anota '
                    'quién pagó e Inti te dice quién le debe a quién.',
                actionLabel: 'Crear grupo',
                onAction: create,
              ),
            ),
          )
        else
          SliverList.separated(
            itemCount: groups.length,
            itemBuilder: (context, i) => _GroupRow(groups[i]),
            separatorBuilder: (_, _) => const RowDivider(),
          ),
      ],
    );
  }

  static String _allTogether(List<GroupAccount> groups) {
    final net = groups.fold<int>(0, (sum, g) => sum + g.mine);
    if (net != 0) {
      return net > 0
          ? 'Entre todos te deben ${Cop.format(net)}.'
          : 'Entre todos debes ${Cop.format(-net)}.';
    }
    return groups.every((g) => g.mine == 0)
        ? 'Estás a mano en todos.'
        : 'Lo que te deben en unos lo debes en otros.';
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
      semanticLabel:
          '${g.name}. $people. ${myBalanceLine(mine, pesos: Cop.spoken)}',
      onTap: () => unawaited(context.push(Routes.group(g.id))),
      value: mine == 0
          ? Text(
              'A mano',
              style: AppTypography.small.copyWith(color: c.inkMuted),
            )
          : Column(
              crossAxisAlignment: isLargeText(context)
                  ? CrossAxisAlignment.start
                  : CrossAxisAlignment.end,
              children: [
                Text(
                  mine > 0 ? 'Te deben' : 'Debes',
                  style: AppTypography.small.copyWith(color: c.inkMuted),
                ),
                MoneyText(mine.abs(), animate: false),
              ],
            ),
    );
  }
}
