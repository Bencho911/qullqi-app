import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/freshness.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/async/combine.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/notifications/data/notices.dart';
import 'package:inti/features/notifications/domain/notice.dart';
import 'package:inti/features/notifications/presentation/notice_row.dart';
import 'package:inti/features/reminders/data/local_notifier.dart';

/// Avisos: primero lo que hay que resolver, con lo que se hace en cada caso, y
/// después las novedades. Un aviso se va cuando se resuelve su causa, o cuando
/// la persona dice que ya la atendió; nunca por haberlo mirado.
class NotificationsPage extends ConsumerStatefulWidget {
  const NotificationsPage({super.key});

  @override
  ConsumerState<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends ConsumerState<NotificationsPage> {
  static const String _title = 'Avisos';

  /// Lo que ya se había visto antes de esta visita: el resto es nuevo.
  late final Set<String> _seenBefore;

  @override
  void initState() {
    super.initState();
    // Aquí y no al dibujar la primera novedad: si hay que bajar para verla, ya
    // estaría marcada como vista.
    _seenBefore = ref.read(seenNoticesProvider);
  }

  void _markSeen(List<Notice> notices) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        ref
            .read(seenNoticesProvider.notifier)
            .markSeen(notices.map((n) => n.id)),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final notices = ref.watch(noticesProvider);
    final actions = [
      CircleButton(
        icon: AppIcons.settings,
        tooltip: 'Elegir qué avisos recibir',
        onTap: () => unawaited(context.push(Routes.notificationSettings)),
      ),
    ];
    final list = notices.value;
    if (list == null) {
      return notices.hasError
          ? AppPage.sky(
              title: _title,
              actions: actions,
              header: const SizedBox.shrink(),
              children: [
                LoadError(
                  what: 'tus avisos',
                  retrying: notices.isLoading,
                  onRetry: () => retryAll(ref, noticeSources),
                ),
              ],
            )
          : AppPage(
              title: _title,
              actions: actions,
              children: const [
                NoticesSkeleton(what: 'tus avisos', count: 6, live: true),
              ],
            );
    }
    _markSeen(list);
    final pending = [...list.where((n) => n.actionable)];
    final news = [...list.where((n) => !n.actionable)];
    final newsSlivers = [
      if (news.isNotEmpty) ...[
        const SliverToBoxAdapter(
          child: Section(title: 'Novedades', children: []),
        ),
        SliverList.separated(
          itemCount: news.length,
          separatorBuilder: (_, _) => const RowDivider(),
          itemBuilder: (context, i) =>
              NewsRow(news[i], isNew: !_seenBefore.contains(news[i].id)),
        ),
      ],
      const SliverToBoxAdapter(child: _Foot()),
    ];

    // Nada por resolver: el cielo despejado y el sol arriba.
    if (pending.isEmpty) {
      return AppPage.sky(
        title: _title,
        actions: actions,
        header: const _AllClear(),
        slivers: [
          SliverToBoxAdapter(child: FreshnessNotice(noticeSources)),
          ...newsSlivers,
        ],
      );
    }
    return AppPage(
      title: _title,
      actions: actions,
      slivers: [
        SliverToBoxAdapter(child: FreshnessNotice(noticeSources)),
        SliverToBoxAdapter(
          child: Section(
            title: 'Por resolver',
            count: pending.length,
            first: true,
            children: const [],
          ),
        ),
        SliverList.separated(
          itemCount: pending.length,
          separatorBuilder: (_, _) => const RowDivider(),
          itemBuilder: (context, i) => PendingNotice(pending[i]),
        ),
        ...newsSlivers,
      ],
    );
  }
}

/// Cuando no queda nada por resolver. El sol sube al llegar y se queda arriba.
class _AllClear extends StatelessWidget {
  const _AllClear();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: AppSpace.side,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Avisos',
                style: AppTypography.strong.copyWith(color: c.ink),
              ),
              Semantics(
                header: true,
                // Al cerrar el último aviso la pantalla cambia sola.
                liveRegion: true,
                child: Text(
                  'Todo en orden',
                  style: AppTypography.figure.copyWith(color: c.ink),
                ),
              ),
              const SizedBox(height: AppSpace.xxs),
              Text(
                'No tienes nada por resolver.',
                style: AppTypography.body.copyWith(color: c.onSkyMuted),
              ),
            ],
          ),
        ),
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0.2, end: 0.72),
          duration: AppMotion.of(context, AppMotion.reveal),
          curve: AppMotion.enter,
          builder: (context, level, _) =>
              Landscape(sunLevel: level, height: 160),
        ),
      ],
    );
  }
}

/// Al final, cómo recibirlos en el teléfono (mientras no lleguen) y cuál no se
/// puede apagar.
class _Foot extends ConsumerWidget {
  const _Foot();

  @override
  Widget build(BuildContext context, WidgetRef ref) => Padding(
    padding: const EdgeInsets.only(top: AppSpace.lg),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!ref.watch(noticesReachPhoneProvider))
          RowTile(
            leading: const LeadingIcon(AppIcons.phone),
            title: 'Recibirlos en el teléfono',
            subtitle: ref.watch(noticesBlockedProvider)
                ? 'Tu teléfono no deja que Inti te avise'
                : 'Aunque Inti esté cerrada',
            onTap: () => unawaited(context.push(Routes.notificationSettings)),
          ),
        const SizedBox(height: AppSpace.xs),
        const TrustNote(
          'Cuando vence el permiso de un banco te lo decimos siempre aquí, '
          'aunque apagues los demás avisos.',
          icon: AppIcons.bell,
        ),
      ],
    ),
  );
}
