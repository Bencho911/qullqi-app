import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_colors.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/notifications/domain/notice.dart';
import 'package:inti/features/notifications/presentation/dismiss_notice.dart';

/// Algo por resolver: qué pasa y, al final, el verbo con que se resuelve
/// ("Reconectar", "Pagar").
class PendingRow extends StatelessWidget {
  const PendingRow({
    required this.icon,
    required this.tone,
    required this.title,
    required this.action,
    required this.spoken,
    required this.onTap,
    super.key,
    this.detail,
  });

  final IconData icon;
  final NoticeTone tone;
  final String title;
  final String? detail;
  final String action;

  /// La fila completa, como la dice el lector de pantalla.
  final String spoken;
  final VoidCallback onTap;

  /// Si a la derecha cabe una palabra sin apretar el texto. En pantallas
  /// angostas o con texto grande, baja.
  static bool fitsBeside(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= 360 && !isLargeText(context);

  @override
  Widget build(BuildContext context) {
    final verb = Text(
      action,
      style: AppTypography.label.copyWith(color: context.colors.action),
    );
    final beside = fitsBeside(context);
    return RowTile(
      leading: LeadingIcon(icon, tint: noticeTint(context, tone)),
      title: title,
      titleMaxLines: 5,
      subtitle: detail,
      value: beside ? verb : null,
      tags: [if (!beside) verb],
      showChevron: false,
      semanticLabel: spoken,
      onTap: onTap,
    );
  }
}

/// Un aviso por resolver. Si no se va solo al atenderlo, debajo dice cómo
/// darlo por visto.
class PendingNotice extends ConsumerWidget {
  const PendingNotice(this.notice, {super.key});

  final Notice notice;

  /// Donde empieza el texto de la fila, menos el aire que trae el botón.
  static const double _indent = AppSpace.gutter + AppSize.leading;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = notice;
    final row = PendingRow(
      icon: n.icon,
      tone: n.tone,
      title: n.title,
      detail: n.body,
      action: n.actionLabel ?? 'Ver',
      spoken: noticeSpoken(n),
      onTap: () => openNotice(context, n),
    );
    final dismissal = n.dismissal;
    if (dismissal == null) return row;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        row,
        Padding(
          padding: const EdgeInsetsDirectional.only(
            start: _indent,
            end: AppSpace.xs,
          ),
          // El botón trae su aire: sube para quedar junto a su aviso y no al
          // siguiente.
          child: Transform.translate(
            offset: const Offset(0, -AppSpace.xs),
            // El lector dice de qué aviso es: puede haber dos "Ya lo sé".
            child: MergeSemantics(
              child: Semantics(
                hint: Cop.spokenIn(n.title) ?? n.title,
                child: AppButton.text(
                  label: dismissal.label,
                  onPressed: () => unawaited(
                    dismissNotice(context, ref, id: n.id, how: dismissal),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Una novedad: informa y lleva al detalle. Lo que no se había visto lleva la
/// etiqueta "Nuevo".
class NewsRow extends StatelessWidget {
  const NewsRow(this.notice, {required this.isNew, super.key});

  final Notice notice;
  final bool isNew;

  @override
  Widget build(BuildContext context) {
    const tag = Tag('Nuevo', tone: TagTone.info);
    final beside = PendingRow.fitsBeside(context);
    return RowTile(
      leading: LeadingIcon(notice.icon, tint: noticeTint(context, notice.tone)),
      title: notice.title,
      titleMaxLines: 5,
      subtitle: notice.body,
      tags: [if (isNew && !beside) tag],
      trailing: isNew && beside ? tag : null,
      semanticLabel: noticeSpoken(notice, before: isNew ? 'Nuevo' : null),
      onTap: () => openNotice(context, notice),
    );
  }
}

/// Los avisos mientras cargan, con la forma de la sección que llega: su título
/// y sus filas.
class NoticesSkeleton extends StatelessWidget {
  const NoticesSkeleton({
    required this.what,
    super.key,
    this.count = 4,
    this.live = false,
  });

  /// "tus avisos".
  final String what;
  final int count;

  /// El lector dice que está cargando sin que nadie toque.
  final bool live;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Cargando $what',
    liveRegion: live ? true : null,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: AppSpace.sm),
        const Padding(
          padding: AppSpace.side,
          child: SizedBox(
            height: AppSize.touch,
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Skeleton(width: 132, height: 18),
            ),
          ),
        ),
        SkeletonRows(count: count),
      ],
    ),
  );
}

/// El color del ícono según la urgencia. Nunca va solo: el texto la dice.
Tint? noticeTint(BuildContext context, NoticeTone tone) {
  final c = context.colors;
  return switch (tone) {
    NoticeTone.danger => Tint(c.dangerInk, c.dangerSoft),
    NoticeTone.warning => Tint(c.warning, c.warningSoft),
    NoticeTone.info => null,
  };
}

/// El aviso completo, dicho: los montos como "1.320.000 pesos", la tarjeta como
/// "Visa terminada en 4521" y al final qué se hace.
String noticeSpoken(Notice n, {String? before}) =>
    Cop.spokenRow([?before, n.title, n.body, ?n.actionLabel]);

/// Abre lo que resuelve un aviso.
void openNotice(BuildContext context, Notice n) {
  if (Routes.isTab(n.route)) {
    context.go(n.route);
  } else {
    unawaited(context.push(n.route));
  }
}
