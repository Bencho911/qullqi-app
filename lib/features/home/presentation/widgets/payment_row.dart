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
  unawaited(
    showAppSheet<void>(
      context,
      title: p.title,
      builder: (_) => _FixedPayment(p),
      footer: p.commitment == null ? null : (_) => _SettleActions(p),
    ),
  );
}

/// Los meses de un pago fijo que siguen por pagar, y cuáles ya se vencieron.
({List<Commitment> open, List<Commitment> overdue}) _monthsOf(
  WidgetRef ref,
  UpcomingPayment p,
) {
  final now = ref.watch(nowProvider);
  final all = ref.watch(openCommitmentsProvider).value ?? const <Commitment>[];
  final open = [...all.where((c) => c.id == p.commitment?.id)];
  return (
    open: open,
    overdue: [...open.where((c) => daysBetween(now, c.due) < 0)],
  );
}

/// Un pago fijo: cuándo vence y cuánto es. De varios meses vencidos, cuántos
/// son y cuánto suman.
class _FixedPayment extends ConsumerWidget {
  const _FixedPayment(this.payment);

  final UpcomingPayment payment;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = payment;
    final now = ref.watch(nowProvider);
    final (:open, :overdue) = _monthsOf(ref, p);
    if (overdue.length > 1 && p.overdueOn(now)) {
      final total = overdue.fold(0, (sum, c) => sum + c.amount);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FactList(
            children: [
              FactRow('Meses vencidos', '${overdue.length}'),
              FactRow('Desde el', Dates.day(overdue.first.due, now)),
              FactRow.money('Cada mes', overdue.first.amount),
              FactRow.money('En total', total, emphasis: true),
            ],
          ),
          const SectionNote('Ya los restamos de tu disponible para gastar.'),
        ],
      );
    }
    final next = open.any((c) => c.due.isAfter(p.due))
        ? null
        : p.commitment?.inMonths(1).due;
    const horizon = MoneySummary.horizonDaysDefault;
    final counted = daysBetween(now, p.due) <= horizon
        ? 'Ya lo restamos de tu disponible para gastar.'
        : 'Lo restamos de tu disponible cuando falten $horizon días.';
    final then = next == null
        ? ''
        : ' Cuando lo pagues, pasa al ${Dates.day(next, now)}.';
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
  const _SettleActions(this.payment);

  final UpcomingPayment payment;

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

  Future<void> _payOne(List<Commitment> months) async {
    final now = ref.read(nowProvider);
    final paid = await pickFromSheet<Commitment>(
      context,
      title: '¿Cuál pagaste?',
      options: [
        for (final c in months)
          PickOption(value: c, title: 'El de ${Dates.monthOf(c.due, now)}'),
      ],
    );
    if (paid != null && mounted) await _pay(paid);
  }

  /// Ya los pagó y no lo había dicho: se cierran de una vez, sin gastos.
  Future<void> _closeAll(List<Commitment> months) async {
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
    final p = widget.payment;
    final (open: _, :overdue) = _monthsOf(ref, p);
    final several = overdue.length > 1 && p.overdueOn(ref.watch(nowProvider));
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpace.xs,
      children: [
        if (several) ...[
          AppButton(
            label: 'Ya pagué los ${overdue.length} vencidos',
            onPressed: _saving ? null : () => unawaited(_closeAll(overdue)),
          ),
          AppButton.secondary(
            label: 'Ya pagué uno',
            loading: _saving,
            loadingLabel: 'Anotando…',
            onPressed: () => unawaited(_payOne(overdue)),
          ),
        ] else
          AppButton(
            label: 'Ya lo pagué',
            loading: _saving,
            loadingLabel: 'Anotando…',
            onPressed: () => unawaited(_pay(p.commitment!)),
          ),
      ],
    );
  }
}
