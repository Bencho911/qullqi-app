import 'package:flutter/material.dart';

import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_colors.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/notifications/domain/notice.dart';

/// Un aviso como fila: qué pasa, el detalle y qué se hace al tocarla
/// ("Reconectar", "Pagar"). Si solo informa, lleva una flecha.
class NoticeRow extends StatelessWidget {
  const NoticeRow(this.notice, {required this.onTap, super.key});

  final Notice notice;
  final VoidCallback onTap;

  /// Si a la derecha cabe una palabra sin apretar el texto. En pantallas
  /// angostas o con texto grande, baja.
  static bool fitsBeside(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= 360 && !isLargeText(context);

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final n = notice;
    final action = n.actionLabel == null
        ? null
        : Text(
            n.actionLabel!,
            style: AppTypography.label.copyWith(color: c.action),
          );
    final beside = fitsBeside(context);
    return RowTile(
      leading: LeadingIcon(n.icon, tint: noticeTint(context, n)),
      title: n.title,
      titleMaxLines: 5,
      subtitle: n.body,
      value: beside ? action : null,
      tags: [if (!beside && action != null) action],
      showChevron: action == null,
      semanticLabel: noticeSpoken(n),
      onTap: onTap,
    );
  }
}

/// El color del ícono según la urgencia. Nunca va solo: el texto la dice.
Tint? noticeTint(BuildContext context, Notice n) {
  final c = context.colors;
  return switch (n.tone) {
    NoticeTone.danger => Tint(c.dangerInk, c.dangerSoft),
    NoticeTone.warning => Tint(c.warning, c.warningSoft),
    NoticeTone.info => null,
  };
}

final RegExp _amount = RegExp(r'([−-]?)\$([\d.]*\d)');

/// El aviso completo, dicho: los montos como "1.320.000 pesos", la tarjeta como
/// "Visa terminada en 4521" y al final qué se hace.
String noticeSpoken(Notice n, {String? before}) {
  String said(String text) {
    final s = text
        .replaceAllMapped(_amount, (m) {
          final value = int.parse(m[2]!.replaceAll('.', ''));
          return Cop.spoken(m[1]!.isEmpty ? value : -value);
        })
        .replaceAll('••', 'terminada en');
    return s.endsWith('.') ? s : '$s.';
  }

  return [?before, said(n.title), said(n.body), ?n.actionLabel].join(' ');
}
