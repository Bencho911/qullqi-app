import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_colors.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/home/domain/money_summary.dart';

/// Días para que un pago se marque como urgente.
const int urgentDays = 3;

/// Un pago que viene: el día, qué es, cuándo vence y cuánto. Siempre se puede
/// tocar: lleva a donde se resuelve.
class PaymentRow extends StatelessWidget {
  const PaymentRow({
    required this.payment,
    required this.now,
    super.key,
    this.onTap,
  });

  final UpcomingPayment payment;
  final DateTime now;

  /// Por defecto, [openPayment].
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final p = payment;
    final days = daysBetween(now, p.due);
    final overdue = days < 0;
    final urgent = !overdue && days <= urgentDays;
    final due = Dates.dueLabel(p.due, now);
    return RowTile(
      onTap: onTap ?? () => openPayment(context, p),
      semanticLabel: [
        p.title,
        due,
        Cop.spoken(p.amount),
        if (p.minimum != null) 'Pago mínimo ${Cop.spoken(p.minimum!)}',
      ].join('. '),
      // El día del mes: es lo que se busca en una lista de pagos.
      leading: LeadingText(
        '${p.due.day}',
        tint: overdue
            ? Tint(c.dangerInk, c.dangerSoft)
            : urgent
            ? Tint(c.warning, c.warningSoft)
            : null,
      ),
      title: p.title,
      subtitle: due,
      subtitleColor: overdue
          ? c.danger
          : urgent
          ? c.warning
          : null,
      value: Column(
        crossAxisAlignment: isLargeText(context)
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.end,
        children: [
          Text(
            Cop.format(p.amount),
            style: AppTypography.amount.copyWith(color: c.ink),
          ),
          if (p.minimum != null)
            Text(
              'Mínimo ${Cop.format(p.minimum!)}',
              style: AppTypography.small.copyWith(color: c.inkMuted),
            ),
        ],
      ),
    );
  }
}

/// Lleva a donde se resuelve un pago: la tarjeta, los pagos a proveedores, el
/// IVA o, si es un pago fijo, su detalle.
void openPayment(BuildContext context, UpcomingPayment p) {
  final route = switch (p.kind) {
    PaymentKind.card when p.accountId != null => Routes.account(p.accountId!),
    PaymentKind.tax => Routes.iva,
    _ when p.id.startsWith('bill:') => Routes.bills,
    _ => null,
  };
  if (route != null) {
    unawaited(context.push(route));
    return;
  }
  unawaited(
    showAppSheet<void>(
      context,
      title: p.title,
      builder: (context) => FactList(
        children: [
          FactRow('Vence el', Dates.dayMonth(p.due)),
          FactRow.money('Valor', p.amount),
          const SectionNote(
            'Es un pago fijo. Ya lo restamos de tu disponible para gastar.',
          ),
        ],
      ),
    ),
  );
}
