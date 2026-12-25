import 'package:flutter/material.dart';

import 'package:inti/core/theme/app_colors.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/notifications/domain/notice.dart';

/// Un aviso como fila: qué pasa, el detalle y a dónde lleva.
class NoticeRow extends StatelessWidget {
  const NoticeRow(this.notice, {required this.onTap, super.key});

  final Notice notice;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final n = notice;
    return RowTile(
      leading: LeadingIcon(
        n.icon,
        tint: switch (n.tone) {
          NoticeTone.danger => Tint(c.dangerInk, c.dangerSoft),
          NoticeTone.warning => Tint(c.warning, c.warningSoft),
          NoticeTone.info => null,
        },
      ),
      title: n.title,
      titleMaxLines: 3,
      subtitle: n.body,
      onTap: onTap,
    );
  }
}
