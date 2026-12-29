import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/freshness.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/async/combine.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_tokens.dart';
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
    void retry() => retryAll(ref, sharingSources);
    final stale = FreshnessNotice([...sharingSources, sharedGoalsProvider]);
    // Las metas no cambian la cifra, así que no la detienen; pero se piden al
    // tiempo: si esperaran su turno, tardarían el doble.
    final goals = ref.watch(sharedGoalsProvider);
    return switch (ref.watch(sharingOverviewProvider).settled) {
      AsyncValue(:final value?) when value.empty => AppPage.sky(
        title: _title,
        header: const SizedBox.shrink(),
        children: [
          StateView(
            title: 'Cuentas claras con tu gente',
            message:
                'Reparte los gastos de la casa o de un viaje y anota lo que te '
                'deben. Inti saca las cuentas.',
            actionLabel: 'Crear grupo',
            onAction: () => unawaited(context.push(Routes.newGroup)),
          ),
          stale,
          _Places(value, goals: goals),
        ],
      ),
      AsyncValue(:final value?) => AppPage.sky(
        title: _title,
        header: _Header(value),
        children: [
          stale,
          if (value.open.isNotEmpty) _OpenAccounts(value.open),
          _Places(value, goals: goals, first: value.open.isEmpty),
        ],
      ),
      AsyncError(:final isLoading) => AppPage.sky(
        title: _title,
        header: const SizedBox.shrink(),
        children: [
          LoadError(
            what: 'lo que compartes',
            retrying: isLoading,
            onRetry: retry,
          ),
        ],
      ),
      _ => AppPage.sky(
        title: _title,
        header: const SkySkeleton(chart: AppSpace.section, ground: 84),
        children: [LoadingRows(what: 'lo que compartes', onRetry: retry)],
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

  /// Con quién estás a mano: todos a tu misma altura, y cada quien una vez.
  List<Standing> get _even {
    final seen = <String>{};
    final names = [
      for (final g in overview.groups)
        for (final m in g.group.members)
          if (!m.isMe) m.name,
      for (final d in overview.debts) d.person,
    ].where((name) => seen.add(nameKey(name)));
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
        NetFigure(overview.totals),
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
                  name: a.group == null
                      ? firstName(a.name)
                      : shortGroupName(a.name),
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

/// Con quién falta quedar a mano: quiénes te deben y a quiénes les debes, cada
/// lado con su título para que no se confundan. De mayor a menor.
class _OpenAccounts extends StatelessWidget {
  const _OpenAccounts(this.open);

  final List<OpenAccount> open;

  /// Cuántas caben de cada lado. Se cuentan aparte: lo poco que debes no se
  /// puede perder detrás de lo mucho que te deben.
  static const int _shown = 4;

  @override
  Widget build(BuildContext context) {
    final sides = [
      (DebtDirection.theyOweMe.label, open.where((a) => a.net > 0).toList()),
      (DebtDirection.iOwe.label, open.where((a) => a.net < 0).toList()),
    ].where((side) => side.$2.isNotEmpty);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, (title, accounts)) in sides.indexed)
          Section(
            title: title,
            first: i == 0,
            children: [
              RowGroup(
                children: [for (final a in accounts.take(_shown)) _OpenRow(a)],
              ),
              if (accounts.length > _shown)
                SectionNote(
                  'Y ${accounts.length - _shown} más entre tus grupos y tus '
                  'deudas.',
                ),
            ],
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
    // Al oírla suelta, la fila dice de qué lado va: el título de arriba ya
    // pasó.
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
      value: MoneyText(a.net.abs(), animate: false),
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
  const _Places(this.overview, {required this.goals, this.first = false});

  final SharingOverview overview;
  final AsyncValue<List<SharedGoal>> goals;
  final bool first;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void go(String route) => unawaited(context.push(route));
    final groups = [for (final g in overview.groups) g.group.name];
    final debts = overview.debts.where((d) => !d.settled).length;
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
                  subtitle: groups.isEmpty
                      ? 'La casa, un viaje, una salida'
                      : someOf(groups),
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
                SlowRow(
                  loading: !goals.hasValue && !goals.failed,
                  builder: ({required slow}) => RowTile(
                    leading: const LeadingIcon(AppIcons.sharedGoal),
                    title: 'Metas compartidas',
                    subtitle: slow ? SlowRow.message : _savedTogether(goals),
                    onTap: () {
                      if (goals.failed || slow) {
                        ref.invalidate(sharedGoalsProvider);
                      }
                      go(Routes.sharedGoals);
                    },
                  ),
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

  /// No saber cuántas metas hay no es lo mismo que no tener ninguna.
  static String _savedTogether(AsyncValue<List<SharedGoal>> goals) =>
      switch (goals.settled) {
        AsyncValue(value: []) => 'Ahorrar entre varias personas',
        AsyncValue(:final value?) when value.length == 1 =>
          'Llevan ${_saved(value)} para ${value.single.name}',
        AsyncValue(:final value?) =>
          'Llevan ${_saved(value)} en ${value.length} metas',
        AsyncError() => 'No pudimos cargarlas. Toca para reintentar',
        _ => 'Cargando…',
      };

  static String _saved(List<SharedGoal> goals) =>
      Cop.format(goals.fold<int>(0, (sum, g) => sum + g.saved));
}
