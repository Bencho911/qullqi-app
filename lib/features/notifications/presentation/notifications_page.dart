import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/async/combine.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/home/presentation/widgets/pending_section.dart';
import 'package:inti/features/notifications/data/notices.dart';
import 'package:inti/features/notifications/domain/notice.dart';
import 'package:inti/features/notifications/presentation/notice_row.dart';

/// Avisos: primero lo que hay que resolver, con lo que se hace en cada caso, y
/// después las novedades. Un aviso se va cuando se resuelve su causa, no por
/// haberlo mirado.
class NotificationsPage extends ConsumerStatefulWidget {
  const NotificationsPage({super.key});

  @override
  ConsumerState<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends ConsumerState<NotificationsPage> {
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
    final list = notices.value;
    if (list != null) _markSeen(list);
    final pending = [...?list?.where((n) => n.actionable)];
    final news = [...?list?.where((n) => !n.actionable)];
    final actions = [
      CircleButton(
        icon: AppIcons.settings,
        tooltip: 'Elegir qué avisos recibir',
        onTap: () => unawaited(context.push(Routes.notificationSettings)),
      ),
    ];
    final newsSlivers = [
      if (news.isNotEmpty) ...[
        const SliverToBoxAdapter(
          child: Section(title: 'Novedades', children: []),
        ),
        SliverList.separated(
          itemCount: news.length,
          separatorBuilder: (_, _) => const RowDivider(),
          itemBuilder: (context, i) =>
              _NewsRow(news[i], isNew: !_seenBefore.contains(news[i].id)),
        ),
      ],
      const SliverToBoxAdapter(child: _Foot()),
    ];

    // Nada por resolver: el cielo despejado y el sol arriba.
    if (list != null && pending.isEmpty) {
      return AppPage.sky(
        title: 'Avisos',
        actions: actions,
        header: const _AllClear(),
        slivers: newsSlivers,
      );
    }
    return AppPage(
      title: 'Avisos',
      actions: actions,
      slivers: [
        if (list == null)
          SliverToBoxAdapter(
            child: AsyncView(
              value: notices,
              what: 'tus avisos',
              onRetry: () => retryAll(ref, noticeSources),
              loading: const SkeletonRows(count: 6),
              builder: (_) => const SizedBox.shrink(),
            ),
          )
        else ...[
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
            itemBuilder: (context, i) => NoticeRow(
              pending[i],
              onTap: () => openNotice(context, pending[i]),
            ),
          ),
          ...newsSlivers,
        ],
      ],
    );
  }
}

/// Una novedad: informa y lleva al detalle. Lo que no se había visto lleva la
/// etiqueta "Nuevo".
class _NewsRow extends StatelessWidget {
  const _NewsRow(this.notice, {required this.isNew});

  final Notice notice;
  final bool isNew;

  @override
  Widget build(BuildContext context) {
    const tag = Tag('Nuevo', tone: TagTone.info);
    final beside = NoticeRow.fitsBeside(context);
    return RowTile(
      leading: LeadingIcon(notice.icon, tint: noticeTint(context, notice)),
      title: notice.title,
      titleMaxLines: 5,
      subtitle: notice.body,
      tags: [if (isNew && !beside) tag],
      trailing: isNew && beside ? tag : null,
      semanticLabel: noticeSpoken(notice, before: isNew ? 'Nuevo.' : null),
      onTap: () => openNotice(context, notice),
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

class _Foot extends StatelessWidget {
  const _Foot();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.only(top: AppSpace.xl),
    child: TrustNote(
      'Cuando vence el permiso de un banco te lo decimos siempre aquí, aunque '
      'apagues los demás avisos.',
      icon: AppIcons.bell,
    ),
  );
}
