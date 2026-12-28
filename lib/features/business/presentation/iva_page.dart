import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/freshness.dart';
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
import 'package:inti/features/business/presentation/widgets/lists.dart';
import 'package:inti/features/business/presentation/widgets/term_meter.dart';
import 'package:inti/features/business/presentation/widgets/totals.dart';
import 'package:inti/features/commitments/data/open_commitments.dart';
import 'package:inti/features/commitments/domain/open_commitments.dart';
import 'package:inti/features/commitments/presentation/settle_payment.dart';
import 'package:inti/features/home/domain/money_summary.dart';
import 'package:inti/features/transactions/data/transactions_repository.dart';

/// IVA del bimestre: cuánto guardar, para cuándo y de dónde sale.
///
/// Mientras uno que se cerró siga por pagar, la pantalla es de ese; los demás y
/// el que va corriendo esperan debajo.
class IvaPage extends ConsumerWidget {
  const IvaPage({super.key, this.period});

  /// El bimestre que se quiere ver ([IvaPeriod.id]). Sin él, o si ya se pagó,
  /// el que toca atender primero.
  final String? period;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final invoices = ref.watch(invoicesProvider);
    final txs = ref.watch(transactionsProvider);
    final now = ref.watch(nowProvider);
    final paid = ref.watch(ivaPaidProvider);
    final open = combineAsync([
      invoices,
      txs,
    ], () => openIva(invoices.requireValue, txs.requireValue, now, paid: paid));
    final all = open.value ?? const <IvaEstimate>[];
    final iva =
        all.where((e) => e.period.id == period).firstOrNull ?? all.firstOrNull;
    final pending = [
      for (final e in all)
        if (e != iva && e.period.closedOn(now)) e,
    ];
    final running = all
        .where((e) => e != iva && !e.period.closedOn(now))
        .firstOrNull;
    // Antes de cerrarse todavía pueden entrar facturas: no se puede pagar.
    final payable = iva != null && iva.period.closedOn(now) && iva.toPay > 0;
    void retry() => retryAll(ref, [invoicesProvider, transactionsProvider]);

    return AppPage.sky(
      title: 'IVA estimado',
      header: iva != null
          ? _IvaHeader(iva, now: now)
          : open.hasError
          ? const SizedBox.shrink()
          : termSkeleton,
      footer: !payable ? null : ActionBar(primary: _PaidButton(iva)),
      slivers: [
        if (iva != null && iva.invoices.isNotEmpty)
          SliverGroup(
            title: payable
                ? 'Facturas de ${iva.label}'
                : 'Facturas de este bimestre',
            count: iva.invoices.length,
            builder: (i) => _IvaRow(iva.invoices[i]),
          ),
      ],
      children: [
        AsyncView(
          value: open,
          what: 'tu IVA',
          onRetry: retry,
          loading: LoadingRows(onRetry: retry),
          builder: (_) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FreshnessNotice([invoicesProvider, transactionsProvider]),
              if (iva != null) _Calculation(iva),
              if (pending.isNotEmpty)
                Section(
                  title: 'También por pagar',
                  children: [
                    RowGroup(
                      children: [
                        for (final e in pending) _PendingRow(e, now: now),
                      ],
                    ),
                  ],
                ),
              if (running != null)
                Section(
                  title: 'El que va corriendo',
                  children: [
                    RowTile(
                      leading: const LeadingIcon(AppIcons.vat),
                      title: 'IVA de ${running.label}',
                      subtitle:
                          'Se cierra el '
                          '${Dates.day(_lastDay(running.period), now)}. Se '
                          'paga hacia el ${Dates.day(running.due, now)}',
                      value: RowAmount(running.toPay),
                      showChevron: false,
                    ),
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// "Ya lo pagué". La hoja se cierra al decir con qué, así que mientras se anota
/// se ve aquí, y no se puede repetir.
class _PaidButton extends ConsumerStatefulWidget {
  const _PaidButton(this.iva);

  final IvaEstimate iva;

  @override
  ConsumerState<_PaidButton> createState() => _PaidButtonState();
}

class _PaidButtonState extends ConsumerState<_PaidButton> {
  /// Ya dijo con qué lo pagó y se está anotando.
  bool _saving = false;

  void _setSaving(bool saving) {
    if (mounted) setState(() => _saving = saving);
  }

  Future<void> _pay() async {
    await settlePayment(
      context,
      ref,
      ivaCommitment(widget.iva),
      onChosen: () => _setSaving(true),
    );
    _setSaving(false);
  }

  @override
  Widget build(BuildContext context) => AppButton(
    label: 'Ya lo pagué',
    loading: _saving,
    loadingLabel: 'Anotando…',
    onPressed: () => unawaited(_pay()),
  );
}

/// Otro bimestre que se cerró y sigue por pagar. Tocarlo lo abre.
class _PendingRow extends StatelessWidget {
  const _PendingRow(this.iva, {required this.now});

  final IvaEstimate iva;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final day = Dates.day(iva.due, now);
    return RowTile(
      leading: const LeadingIcon(AppIcons.vat),
      title: 'IVA de ${iva.label}',
      subtitle: daysBetween(now, iva.due) < 0
          ? 'Era hacia el $day'
          : 'Para pagar hacia el $day',
      value: RowAmount(iva.toPay),
      onTap: () => unawaited(context.push(Routes.ivaOf(iva.period.id))),
    );
  }
}

/// Sin horas de verano en Colombia: el último día es el anterior al fin.
DateTime _lastDay(IvaPeriod p) => p.end.subtract(const Duration(days: 1));

class _IvaHeader extends StatelessWidget {
  const _IvaHeader(this.iva, {required this.now});

  final IvaEstimate iva;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final period = iva.period;
    final closed = period.closedOn(now);
    const horizon = MoneySummary.horizonDaysDefault;
    final day = Dates.day(iva.due, now);
    final left = daysBetween(now, iva.due);
    final when = left < 0
        ? 'La fecha de referencia fue el $day: confirma la tuya. Sigue '
              'restado de tu disponible hasta que lo pagues.'
        : left <= horizon
        ? 'Para pagar hacia el $day. Ya lo restamos de tu disponible.'
        : 'Para pagar hacia el $day. Lo restamos de tu disponible cuando '
              'falten $horizon días.';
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
                : when,
          ),
          // Cerrado, lo que corre es el plazo para pagar.
          TermMeter(
            from: closed ? period.end : period.start,
            to: closed ? period.due : _lastDay(period),
            now: now,
            reference: closed,
            semanticLabel: closed ? 'Plazo para pagar' : 'Bimestre',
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
    return AmountRow(
      leading: const LeadingIcon(AppIcons.invoice),
      title: i.client,
      subtitle: '${i.number} por ${Cop.format(i.total)}',
      // A la vista se sabe que la cifra es el IVA; al oírla, no.
      semanticLabel: Cop.spokenRow([
        i.client,
        'Factura ${i.number} por ${Cop.format(i.total)}',
        'IVA: ${Cop.format(i.iva)}',
      ]),
      amount: RowAmount(i.iva),
      onTap: () => context.push(Routes.invoice(i.id)),
    );
  }
}
