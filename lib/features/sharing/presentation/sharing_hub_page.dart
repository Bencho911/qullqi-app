import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/async/combine.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/sharing/data/sharing_overview.dart';
import 'package:inti/features/sharing/data/sharing_repositories.dart';
import 'package:inti/features/sharing/domain/sharing.dart';
import 'package:inti/features/sharing/domain/wording.dart';
import 'package:inti/features/sharing/presentation/widgets/net_figure.dart';
import 'package:inti/features/sharing/presentation/widgets/people_terrain.dart';
import 'package:inti/features/sharing/presentation/widgets/person_avatar.dart';
import 'package:inti/features/sharing/presentation/widgets/sharing_states.dart';

/// Con otras personas: cuánto te deben, cuánto debes y con quién falta quedar
/// a mano.
class SharingHubPage extends ConsumerWidget {
  const SharingHubPage({super.key});

  static const _title = 'Con otras personas';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return switch (ref.watch(sharingOverviewProvider)) {
      AsyncValue(:final value?) when value.empty => AppPage(
        title: _title,
        children: [
          StateView(
            title: 'Cuentas claras con tu gente',
            message:
                'Reparte los gastos de la casa o de un viaje y anota lo que te '
                'deben. Inti saca las cuentas.',
            actionLabel: 'Crear un grupo',
            onAction: () => unawaited(context.push(Routes.newGroup)),
          ),
          _Places(value),
        ],
      ),
      AsyncValue(:final value?) => AppPage.sky(
        title: _title,
        header: _Header(value),
        children: [
          if (value.open.isNotEmpty) _OpenAccounts(value.open),
          _Places(value, first: value.open.isEmpty),
        ],
      ),
      AsyncError() => AppPage(
        title: _title,
        children: [
          LoadError(
            what: 'lo que compartes',
            onRetry: () => retryAll(ref, sharingSources),
          ),
        ],
      ),
      _ => const AppPage.sky(
        title: _title,
        header: SkyFigureSkeleton(ground: true),
        children: [LoadingRows('lo que compartes')],
      ),
    };
  }
}

/// La cifra neta y con quién se compone: a quien le debes queda más arriba que
/// tú; quien te debe, más abajo.
class _Header extends StatelessWidget {
  const _Header(this.overview);

  final SharingOverview overview;

  /// Más columnas ya no se leen; la lista de abajo las tiene todas.
  static const int _shown = 4;

  /// Con quién estás a mano: todos a tu misma altura.
  List<Standing> get _even {
    final names = {
      for (final g in overview.groups)
        for (final m in g.group.members)
          if (!m.isMe) m.name,
      for (final d in overview.debts) d.person,
    };
    return [
      for (final name in names.take(_shown))
        Standing(id: name, name: firstName(name), avatar: PersonAvatar(name)),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final open = overview.open.take(_shown);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NetFigure(overview.totals, label: 'Con otras personas'),
        PeopleTerrain(
          showAmounts: false,
          people: [
            Standing(id: meId, name: 'Tú', level: overview.totals.net),
            if (open.isEmpty)
              ..._even
            else
              for (final a in open)
                Standing(
                  id: a.group?.group.id ?? a.name,
                  name: firstName(a.name),
                  level: -a.net,
                  avatar: _avatarOf(a),
                ),
          ],
        ),
      ],
    );
  }
}

Widget _avatarOf(OpenAccount a) => switch (a.group) {
  final g? => LeadingIcon(g.group.kind.icon),
  null => PersonAvatar(a.name),
};

/// Con quién falta quedar a mano, de lo más grande a lo más pequeño.
class _OpenAccounts extends StatelessWidget {
  const _OpenAccounts(this.open);

  final List<OpenAccount> open;

  static const int _shown = 6;

  @override
  Widget build(BuildContext context) {
    final more = open.length - _shown;
    return Section(
      title: 'Para quedar a mano',
      count: open.length,
      first: true,
      children: [
        RowGroup(children: [for (final a in open.take(_shown)) _OpenRow(a)]),
        if (more > 0)
          SectionNote(
            more == 1
                ? 'Y 1 más entre tus grupos y tus deudas.'
                : 'Y $more más entre tus grupos y tus deudas.',
          ),
      ],
    );
  }
}

class _OpenRow extends StatelessWidget {
  const _OpenRow(this.account);

  final OpenAccount account;

  @override
  Widget build(BuildContext context) {
    final a = account;
    final group = a.group;
    final owed = a.net > 0;
    final side = switch ((group == null, owed)) {
      (true, true) => 'Te debe',
      (true, false) => 'Le debes',
      (false, true) => 'Te deben',
      (false, false) => 'Debes',
    };
    final detail = group == null ? _reason(a.debts) : _with(group);
    return RowTile(
      leading: _avatarOf(a),
      title: a.name,
      subtitle: detail,
      semanticLabel: Cop.spokenRow([
        a.name,
        '$side ${Cop.spoken(a.net.abs())}',
        ?detail,
      ]),
      onTap: () => unawaited(
        context.push(
          group == null ? Routes.personDebts : Routes.group(group.group.id),
        ),
      ),
      value: Column(
        crossAxisAlignment: isLargeText(context)
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.end,
        children: [
          Text(
            side,
            style: AppTypography.small.copyWith(color: context.colors.inkMuted),
          ),
          MoneyText(a.net.abs(), animate: false),
        ],
      ),
    );
  }

  static String? _reason(List<PersonDebt> debts) {
    if (debts.length > 1) return '${debts.length} deudas';
    return debts.single.concept.isEmpty ? null : debts.single.concept;
  }

  /// Con quién es la cuenta dentro del grupo.
  static String _with(GroupAccount g) {
    final others = {
      for (final t in g.transfers)
        if (t.from == meId) t.to else if (t.to == meId) t.from,
    };
    return others.length > 2
        ? 'Con ${others.length} personas'
        : 'Con ${joinNames([for (final id in others) g.person(id).name])}';
  }
}

/// A dónde ir, con lo que hay en cada sitio.
class _Places extends ConsumerWidget {
  const _Places(this.overview, {this.first = false});

  final SharingOverview overview;
  final bool first;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void go(String route) => unawaited(context.push(route));
    final groups = overview.groups.length;
    final debts = overview.debts.where((d) => !d.settled).length;
    // Las metas no cambian la cifra: si aún no llegan, la fila lleva a verlas
    // sin inventar cuántas hay.
    final goals = _goals(ref.watch(sharedGoalsProvider).value);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Section(
          title: 'Lo que compartes',
          first: first,
          children: [
            RowGroup(
              children: [
                RowTile(
                  leading: const LeadingIcon(AppIcons.people),
                  title: 'Grupos',
                  subtitle: switch (groups) {
                    0 => 'La casa, un viaje, una salida',
                    1 => '1 grupo',
                    _ => '$groups grupos',
                  },
                  onTap: () => go(Routes.groups),
                ),
                RowTile(
                  leading: const LeadingIcon(AppIcons.debt),
                  title: 'Deudas entre personas',
                  subtitle: overview.debts.isEmpty
                      ? 'Lo que prestas y lo que te prestan'
                      : switch (debts) {
                          0 => 'Nada pendiente',
                          1 => '1 pendiente',
                          _ => '$debts pendientes',
                        },
                  onTap: () => go(Routes.personDebts),
                ),
                RowTile(
                  leading: const LeadingIcon(AppIcons.sharedGoal),
                  title: 'Metas compartidas',
                  subtitle: goals,
                  semanticLabel:
                      'Metas compartidas. ${Cop.spokenIn(goals) ?? goals}',
                  onTap: () => go(Routes.sharedGoals),
                ),
                RowTile(
                  leading: const LeadingIcon(AppIcons.split),
                  title: 'Dividir una cuenta',
                  subtitle: 'Cuánto pone cada persona',
                  onTap: () => go(Routes.splitBill),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: AppSpace.lg),
        const TrustNote(
          'Inti lleva la cuenta solo para ti: no mueve la plata y nadie más ve '
          'lo que anotas.',
          icon: AppIcons.hide,
        ),
      ],
    );
  }

  static String _goals(List<SharedGoal>? goals) {
    if (goals == null || goals.isEmpty) return 'Ahorrar entre varias personas';
    final saved = Cop.format(goals.fold<int>(0, (sum, g) => sum + g.saved));
    return goals.length == 1
        ? 'Llevan $saved para ${goals.single.name}'
        : 'Llevan $saved en ${goals.length} metas';
  }
}
