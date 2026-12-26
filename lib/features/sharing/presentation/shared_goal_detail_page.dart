import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/feel/motion_scope.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/sharing/data/sharing_repositories.dart';
import 'package:inti/features/sharing/domain/sharing.dart';
import 'package:inti/features/sharing/domain/wording.dart';
import 'package:inti/features/sharing/presentation/put_aside_page.dart';
import 'package:inti/features/sharing/presentation/widgets/person_avatar.dart';
import 'package:inti/features/sharing/presentation/widgets/sharing_states.dart';

/// Una meta entre varias personas: cuánto llevan, cuánto ha puesto cada quien
/// y cuánto le falta a cada quien.
class SharedGoalDetailPage extends ConsumerStatefulWidget {
  const SharedGoalDetailPage({required this.id, super.key});

  final String id;

  @override
  ConsumerState<SharedGoalDetailPage> createState() =>
      _SharedGoalDetailPageState();
}

class _SharedGoalDetailPageState extends ConsumerState<SharedGoalDetailPage>
    with BusyAction<SharedGoalDetailPage> {
  /// Lo último que se vio: al eliminar, la pantalla sale mostrando esto y no
  /// un "ya no existe".
  SharedGoal? _last;
  bool _leaving = false;

  Future<void> _delete(SharedGoal g) async {
    final ok = await confirmDestructive(
      context,
      title: '¿Eliminar ${g.name}?',
      message: g.saved == 0
          ? 'Aún no han separado nada para esta meta.'
          : 'Los ${Cop.format(g.saved)} siguen donde cada persona los tenga. '
                'Se borra la meta y la lista de lo que ha puesto cada quien.',
      confirmLabel: 'Eliminar ${g.name}',
    );
    if (!ok || !mounted) return;
    setState(() => _leaving = true);
    final done = await runBusy(
      () => ref.read(sharedGoalsRepositoryProvider).delete(g.id),
      failed: 'No pudimos eliminar ${g.name}. Sigue como estaba.',
    );
    if (!mounted) return;
    if (!done) return setState(() => _leaving = false);
    showToast(context, 'Eliminamos ${g.name}');
    context.leave();
  }

  void _putAside(SharedGoal g) => Navigator.of(context).push<void>(
    TaskPage(child: PutAsidePage(goalId: g.id)).createRoute(context),
  );

  @override
  Widget build(BuildContext context) {
    final goals = ref.watch(sharedGoalsProvider);
    final found = goals.value?.where((g) => g.id == widget.id).firstOrNull;
    if (found != null) _last = found;
    final goal = found ?? (_leaving ? _last : null);
    if (goal != null) return _page(context, goal);
    return switch (goals) {
      AsyncValue(hasValue: true) => AppPage(
        title: 'Meta compartida',
        showTitle: false,
        children: [
          StateView(
            mood: StateMood.nothing,
            title: 'Esta meta ya no existe',
            message:
                'Lo que habían separado sigue donde cada persona lo tenga.',
            actionLabel: 'Ver metas compartidas',
            onAction: () => context.pushReplacement(Routes.sharedGoals),
          ),
        ],
      ),
      AsyncError() => AppPage(
        title: 'Meta compartida',
        showTitle: false,
        children: [
          LoadError(
            what: 'esta meta',
            onRetry: () => ref.invalidate(sharedGoalsProvider),
          ),
        ],
      ),
      _ => const AppPage.sky(
        title: 'Meta compartida',
        header: SkyFigureSkeleton(),
        children: [LoadingRows('esta meta', count: 3)],
      ),
    };
  }

  Widget _page(BuildContext context, SharedGoal g) {
    final now = ref.watch(nowProvider);
    final log = [...g.contributions]..sort((a, b) => b.date.compareTo(a.date));
    return AppPage.sky(
      title: g.name,
      actions: [
        CircleButton(
          icon: AppIcons.delete,
          tooltip: 'Eliminar meta',
          onTap: () => unawaited(_delete(g)),
        ),
      ],
      header: _Header(g),
      footer: ActionBar(
        primary: g.done
            ? AppButton(
                label: 'Crear otra meta',
                onPressed: () => unawaited(context.push(Routes.newSharedGoal)),
              )
            : AppButton(label: 'Separar plata', onPressed: () => _putAside(g)),
      ),
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!g.done) _FairShare(g),
              Section(
                title: 'Lo que han puesto',
                first: g.done,
                children: [
                  if (log.isEmpty)
                    const SectionNote('Todavía nadie ha separado plata.'),
                ],
              ),
            ],
          ),
        ),
        SliverList.separated(
          itemCount: log.length,
          itemBuilder: (context, i) => FactRow.money(
            '${g.member(log[i].personId)?.label ?? 'Alguien'}, '
            '${dayOf(log[i].date, now)}',
            log[i].amount,
          ),
          separatorBuilder: (_, _) => const RowDivider(withLeading: false),
        ),
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.only(top: AppSpace.lg),
            child: TrustNote(
              'La plata sigue donde cada persona la tenga. Aquí llevas la '
              'cuenta tú: nadie más ve esta meta.',
              icon: AppIcons.wallet,
            ),
          ),
        ),
      ],
    );
  }
}

/// Cuánto llevan y cuánto ha puesto cada persona, en una sola barra.
class _Header extends StatelessWidget {
  const _Header(this.goal);

  final SharedGoal goal;

  @override
  Widget build(BuildContext context) {
    final g = goal;
    final by = g.byMember;
    final d = g.deadline;
    final when = d == null
        ? ''
        : ' y la quieren para ${Dates.month(d)} de ${d.year}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Figure(
          label: g.done ? 'Completaron ${g.name}' : 'Llevan para ${g.name}',
          value: g.saved,
          caption: g.saved > g.target
              ? 'La meta era de ${Cop.format(g.target)}.'
              : g.done
              ? 'Lo juntaron entre ${namesOf(g.members)}.'
              : 'La meta es de ${Cop.format(g.target)}$when.',
        ),
        Padding(
          padding: AppSpace.side.copyWith(
            top: AppSpace.lg,
            bottom: AppSpace.lg,
          ),
          child: PartsBar(
            height: 28,
            parts: [
              for (final m in g.members)
                Part(m.label, by[m.id] ?? 0, personColor(context, m)),
              if (!g.done) Part('Falta', g.missing, context.colors.skySoft),
            ],
          ),
        ),
      ],
    );
  }
}

/// Si ponen por partes iguales, cuánto le falta a cada quien.
class _FairShare extends StatelessWidget {
  const _FairShare(this.goal);

  final SharedGoal goal;

  static String _line(
    Person p,
    int put,
    int share, {
    Pesos pesos = Cop.format,
  }) {
    final left = share - put;
    if (left <= 0) return p.isMe ? 'Ya pusiste tu parte' : 'Ya puso su parte';
    return p.isMe ? 'Te faltan ${pesos(left)}' : 'Le faltan ${pesos(left)}';
  }

  @override
  Widget build(BuildContext context) {
    final g = goal;
    final by = g.byMember;
    return Section(
      title: 'Por partes iguales',
      first: true,
      children: [
        SectionNote('A cada persona le tocan ${Cop.format(g.fairShare)}.'),
        RowGroup(
          children: [
            for (final m in g.members)
              RowTile(
                leading: PersonAvatar.of(m),
                title: m.label,
                subtitle: _line(m, by[m.id] ?? 0, g.fairShare),
                semanticLabel: Cop.spokenRow([
                  m.label,
                  _line(m, by[m.id] ?? 0, g.fairShare, pesos: Cop.spoken),
                ]),
              ),
          ],
        ),
      ],
    );
  }
}
