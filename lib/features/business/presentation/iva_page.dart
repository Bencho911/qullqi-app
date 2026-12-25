import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/async/combine.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/business/data/invoices_repository.dart';
import 'package:inti/features/business/domain/business.dart';
import 'package:inti/features/business/presentation/widgets/figure_skeleton.dart';
import 'package:inti/features/business/presentation/widgets/lists.dart';
import 'package:inti/features/business/presentation/widgets/term_meter.dart';
import 'package:inti/features/business/presentation/widgets/totals.dart';
import 'package:inti/features/home/domain/money_summary.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';

/// IVA del bimestre: cuánto guardar, para cuándo y de dónde sale.
class IvaPage extends ConsumerWidget {
  const IvaPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final invoices = ref.watch(invoicesProvider);
    final txs = ref.watch(transactionsProvider);
    final now = ref.watch(nowProvider);
    final estimate = combineAsync([
      invoices,
      txs,
    ], () => IvaEstimate.of(invoices.requireValue, txs.requireValue, now));
    final iva = estimate.value;
    void retry() => retryAll(ref, [invoicesProvider, transactionsProvider]);

    return AppPage.sky(
      title: 'IVA estimado',
      header: iva != null
          ? _IvaHeader(iva, now: now)
          : estimate.hasError
          ? const SizedBox.shrink()
          : const FigureSkeleton(),
      slivers: [
        if (iva != null && iva.invoices.isNotEmpty)
          SliverGroup(
            title: 'Facturas de este bimestre',
            count: iva.invoices.length,
            builder: (i) => _IvaRow(iva.invoices[i]),
          ),
      ],
      children: [
        AsyncView(
          value: estimate,
          what: 'tu IVA',
          onRetry: retry,
          builder: (iva) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              StaleNotice(
                sources: [invoices, txs],
                what: 'tu IVA',
                onRetry: retry,
              ),
              _Calculation(iva),
            ],
          ),
        ),
      ],
    );
  }
}

class _IvaHeader extends StatelessWidget {
  const _IvaHeader(this.iva, {required this.now});

  final IvaEstimate iva;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final period = ivaPeriod(now);
    // Sin horas de verano en Colombia: el último día es el anterior al fin.
    final last = period.end.subtract(const Duration(days: 1));
    const horizon = MoneySummary.horizonDaysDefault;
    final day = Dates.dayMonth(iva.due);
    final counted = daysBetween(now, iva.due) <= horizon
        ? 'Ya lo restamos de tu disponible.'
        : 'Lo restamos de tu disponible cuando falten $horizon días.';
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpace.md,
        children: [
          Figure(
            label: 'IVA estimado de ${iva.label}',
            value: iva.toPay,
            caption: iva.inFavor > 0
                ? 'Llevas ${Cop.format(iva.inFavor)} a tu favor: tus gastos '
                      'tienen más IVA que tus facturas.'
                : iva.toPay == 0
                ? 'Aún no registras facturas con IVA en este bimestre.'
                : 'Para pagar hacia el $day. $counted',
          ),
          TermMeter(
            from: period.start,
            to: last,
            now: now,
            semanticLabel: 'Va del bimestre',
          ),
        ],
      ),
    );
  }
}

class _Calculation extends StatelessWidget {
  const _Calculation(this.iva);

  final IvaEstimate iva;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Section(
          title: 'Cómo lo calculamos',
          first: true,
          children: [
            FactList(
              children: [
                FactRow.money('IVA de tus facturas', iva.generated),
                FactRow.money('IVA de tus gastos', -iva.deductible),
              ],
            ),
            const SectionNote(
              'Cuentan las facturas que registraste, aunque no te las hayan '
              'pagado. De los gastos del negocio restamos el IVA del 19 %, '
              'como si todos lo tuvieran.',
            ),
          ],
        ),
        const SizedBox(height: AppSpace.md),
        const InlineNotice(
          icon: AppIcons.calendar,
          title: 'La fecha es de referencia',
          message:
              'La tuya depende de tu NIT. Confirma el día y el valor con tu '
              'contador antes de pagar.',
        ),
      ],
    );
  }
}

class _IvaRow extends StatelessWidget {
  const _IvaRow(this.invoice);

  final Invoice invoice;

  @override
  Widget build(BuildContext context) {
    final i = invoice;
    return RowTile(
      leading: const LeadingIcon(AppIcons.invoice),
      title: i.client,
      subtitle: '${i.number} por ${Cop.format(i.total)}',
      value: RowAmount(i.iva),
      onTap: () => context.push(Routes.invoice(i.id)),
    );
  }
}
