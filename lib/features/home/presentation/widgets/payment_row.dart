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
import 'package:inti/features/commitments/data/open_commitments.dart';
import 'package:inti/features/commitments/domain/commitment.dart';
import 'package:inti/features/commitments/presentation/settle_payment.dart';
import 'package:inti/features/home/domain/money_summary.dart';

export 'package:inti/features/home/domain/money_summary.dart' show urgentDays;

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
    final urgent = p.urgentOn(now);
    final due = p.dueLabel(now);
    return RowTile(
      onTap: onTap ?? () => openPayment(context, p),
      semanticLabel: Cop.spokenRow([
        p.title,
        due,
        Cop.spoken(p.amount),
        ?minimumLine(p, Cop.spoken),
      ]),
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
      // A quién y qué se le paga se lee completo: "Diseño Gráfico Andino:
      // Diseño de empaques" no cabe en dos líneas en un teléfono angosto.
      titleMaxLines: 4,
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
  // Como están al abrir la hoja: al pagar un mes, no cambian mientras se va.
  final container = ProviderScope.containerOf(context, listen: false);
  final now = container.read(nowProvider);
  final open = [
    for (final c
        in container.read(openCommitmentsProvider).value ??
            const <Commitment>[])
      if (c.id == p.commitment?.id) c,
  ];
  final months = p.months < 2
      ? [?p.commitment]
      : [
          for (final c in open)
            if (daysBetween(now, c.due) < 0) c,
        ];
  unawaited(
    showAppSheet<void>(
      context,
      title: p.title,
      builder: (_) => _FixedPayment(
        payment: p,
        months: months,
        now: now,
        // El mes que sigue ya puede tener su propia fila.
        next: open.any((c) => c.due.isAfter(p.due))
            ? null
            : p.commitment?.inMonths(1).due,
      ),
      footer: months.isEmpty ? null : (_) => _SettleActions(months),
    ),
  );
}

/// Un pago fijo: cuándo vence y cuánto es. De varios meses vencidos, cuántos
/// son y cuánto suman.
class _FixedPayment extends StatelessWidget {
  const _FixedPayment({
    required this.payment,
    required this.months,
    required this.now,
    required this.next,
  });

  final UpcomingPayment payment;

  /// Lo que se paga aquí: un mes, o todos los vencidos.
  final List<Commitment> months;
  final DateTime now;

  /// A qué fecha pasa al pagarlo, si no se ve ya en otra fila.
  final DateTime? next;

  @override
  Widget build(BuildContext context) {
    final p = payment;
    if (months.length > 1) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FactList(
            children: [
              FactRow('Meses vencidos', '${months.length}'),
              FactRow('Desde el', Dates.day(p.due, now)),
              FactRow.money('Cada mes', months.first.amount),
              FactRow.money('En total', p.amount, emphasis: true),
            ],
          ),
          const SectionNote('Ya los restamos de tu disponible para gastar.'),
        ],
      );
    }
    const horizon = MoneySummary.horizonDaysDefault;
    final counted = daysBetween(now, p.due) <= horizon
        ? 'Ya lo restamos de tu disponible para gastar.'
        : 'Lo restamos de tu disponible cuando falten $horizon días.';
    final then = next == null
        ? ''
        : ' Cuando lo pagues, pasa al ${Dates.day(next!, now)}.';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FactList(
          children: [
            FactRow(
              p.overdueOn(now) ? 'Venció el' : 'Vence el',
              Dates.day(p.due, now),
            ),
            FactRow.money('Valor', p.amount),
          ],
        ),
        SectionNote('$counted$then'),
      ],
    );
  }
}

/// "Ya lo pagué". Con varios meses vencidos, todos o uno.
class _SettleActions extends ConsumerStatefulWidget {
  const _SettleActions(this.months);

  final List<Commitment> months;

  @override
  ConsumerState<_SettleActions> createState() => _SettleActionsState();
}

class _SettleActionsState extends ConsumerState<_SettleActions> {
  /// Ya dijo con qué lo pagó y se está anotando.
  bool _saving = false;

  void _setSaving(bool saving) {
    if (mounted) setState(() => _saving = saving);
  }

  Future<void> _pay(Commitment c) async {
    final paid = await settlePayment(
      context,
      ref,
      c,
      onChosen: () => _setSaving(true),
    );
    _setSaving(false);
    if (paid && mounted) context.finish();
  }

  Future<void> _payOne() async {
    final now = ref.read(nowProvider);
    final paid = await pickFromSheet<Commitment>(
      context,
      title: '¿Cuál pagaste?',
      options: [
        for (final c in widget.months)
          PickOption(value: c, title: 'El de ${Dates.monthOf(c.due, now)}'),
      ],
    );
    if (paid != null && mounted) await _pay(paid);
  }

  /// Ya los pagó y no lo había dicho: se cierran de una vez, sin gastos.
  Future<void> _closeAll() async {
    final months = widget.months;
    final payments = ref.read(commitmentPaymentsProvider);
    final title = months.first.title;
    final root = lastingContext(context);
    context.finish();
    await changeAndTell(
      root,
      () => payments.close(months),
      done: '$title: ${months.length} pagos al día. No anotamos gastos.',
      undo: () => payments.reopen(months),
      undone: '$title sigue por pagar',
      failed: 'No pudimos guardarlo. $title sigue por pagar.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final months = widget.months;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpace.xs,
      children: [
        if (months.length > 1) ...[
          AppButton(
            label: 'Ya pagué los ${months.length} vencidos',
            onPressed: _saving ? null : () => unawaited(_closeAll()),
          ),
          AppButton.secondary(
            label: 'Ya pagué uno',
            loading: _saving,
            loadingLabel: 'Anotando…',
            onPressed: () => unawaited(_payOne()),
          ),
        ] else
          AppButton(
            label: 'Ya lo pagué',
            loading: _saving,
            loadingLabel: 'Anotando…',
            onPressed: () => unawaited(_pay(months.single)),
          ),
      ],
    );
  }
}
