import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_colors.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/commitments/presentation/settle_payment.dart';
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
    final overdue = p.overdueOn(now);
    final urgent = !overdue && daysBetween(now, p.due) <= urgentDays;
    final due = p.dueLabel(now);
    return RowTile(
      onTap: onTap ?? () => openPayment(context, p),
      semanticLabel: [
        p.title,
        due,
        Cop.spoken(p.amount),
        ?minimumLine(p, Cop.spoken),
      ].map((s) => Cop.spokenIn(s) ?? s).join('. '),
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
          if (minimumLine(p, Cop.format) case final line?)
            Text(line, style: AppTypography.small.copyWith(color: c.inkMuted)),
        ],
      ),
    );
  }
}

/// El mínimo de una tarjeta: cuánto es o que ya se cubrió. `null` si no aplica.
String? minimumLine(UpcomingPayment p, String Function(int) money) =>
    switch (p.minimum) {
      null => null,
      0 => 'Mínimo cubierto',
      final m => 'Mínimo ${money(m)}',
    };

/// Lleva a donde se resuelve un pago o, si es un pago fijo, muestra su detalle
/// y deja decir que ya se pagó.
void openPayment(BuildContext context, UpcomingPayment p) {
  if (p.route case final route?) {
    unawaited(context.push(route));
    return;
  }
  unawaited(
    showAppSheet<void>(
      context,
      title: p.title,
      builder: (_) => _FixedPayment(p),
    ),
  );
}

/// Un pago fijo: cuándo vence, cuánto es y "Ya lo pagué".
class _FixedPayment extends ConsumerWidget {
  const _FixedPayment(this.payment);

  final UpcomingPayment payment;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = payment;
    final now = ref.watch(nowProvider);
    final next = p.commitment?.inMonths(1).due;
    const horizon = MoneySummary.horizonDaysDefault;
    final counted = daysBetween(now, p.due) <= horizon
        ? 'Ya lo restamos de tu disponible para gastar.'
        : 'Lo restamos de tu disponible cuando falten $horizon días.';
    final then = next == null
        ? ''
        : ' Cuando lo pagues, pasa al ${Dates.dayMonth(next)}.';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FactList(
          children: [
            FactRow(
              p.overdueOn(now) ? 'Venció el' : 'Vence el',
              Dates.dayMonth(p.due),
            ),
            FactRow.money('Valor', p.amount),
          ],
        ),
        SectionNote('$counted$then'),
        if (p.commitment case final c?)
          Padding(
            padding: AppSpace.side.copyWith(top: AppSpace.md),
            child: AppButton(
              label: 'Ya lo pagué',
              onPressed: () async {
                final paid = await settlePayment(context, ref, c);
                if (paid && context.mounted) Navigator.of(context).pop();
              },
            ),
          ),
      ],
    );
  }
}
