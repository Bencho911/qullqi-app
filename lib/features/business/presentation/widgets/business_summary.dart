import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_colors.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/business/data/business_back_office.dart';
import 'package:inti/features/business/domain/bill.dart';
import 'package:inti/features/business/domain/business.dart';
import 'package:inti/features/business/domain/reconcile.dart';
import 'package:inti/features/business/presentation/widgets/totals.dart';
import 'package:inti/features/sales/data/sales_repositories.dart';
import 'package:inti/features/sales/domain/sales.dart';

/// "1 vencida", "3 vencidas".
String _count(int n, String one, String many) => n == 1 ? '1 $one' : '$n $many';

/// El negocio en el Inicio (vista Negocio): lo que tiene plata o fecha, en
/// filas, y las demás herramientas a un toque.
///
/// Las facturas, los movimientos y los pagos ya los cargó el Inicio: aquí no
/// hay cifras a medias.
class BusinessSummaryCard extends StatelessWidget {
  const BusinessSummaryCard({
    required this.month,
    required this.now,
    super.key,
  });

  final BusinessMonth month;
  final DateTime now;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Section(
        title: 'Tu negocio',
        children: [BusinessFigures(month: month, now: now)],
      ),
      const BusinessTools(),
    ],
  );
}

/// Las filas del negocio: por confirmar, lo que te deben, lo que debes, la
/// ganancia del mes y el IVA.
class BusinessFigures extends ConsumerWidget {
  const BusinessFigures({
    required this.month,
    required this.now,
    super.key,
    this.showReceivable = true,
  });

  final BusinessMonth month;
  final DateTime now;

  /// `false` donde lo que te deben ya es la cifra de la pantalla: la fila
  /// solo lleva a las facturas.
  final bool showReceivable;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final m = month;
    final iva = m.iva;
    final ivaDay = Dates.whole(Dates.day(iva.due, now));
    final loss = m.profit < 0;
    final matches =
        ref.watch(reconcileSuggestionsProvider).value ??
        const <ReconcileSuggestion>[];
    final bills = (ref.watch(billsProvider).value ?? const <Bill>[])
        .where((b) => b.paidOn == null)
        .toList();
    final lateBills = bills
        .where((b) => b.statusAt(now) == BillStatus.overdue)
        .length;
    final unregistered =
        (ref.watch(invoiceTemplatesProvider).value ?? const <InvoiceTemplate>[])
            .where((t) => t.isDueAt(now))
            .toList();
    void open(String route) => unawaited(context.push(route));

    return RowGroup(
      children: [
        if (matches.isNotEmpty)
          RowTile(
            leading: LeadingIcon(
              AppIcons.reconcile,
              tint: Tint(c.warning, c.warningSoft),
            ),
            title: _count(
              matches.length,
              'pago por confirmar',
              'pagos por confirmar',
            ),
            subtitle: matches.length == 1
                ? 'Parece que ${matches.single.invoice.client} ya te pagó'
                : 'Depósitos que parecen pagar tus facturas',
            onTap: () => open(Routes.reconcile),
          ),
        if (unregistered.isNotEmpty)
          RowTile(
            leading: LeadingIcon(
              AppIcons.invoiceTemplate,
              tint: Tint(c.warning, c.warningSoft),
            ),
            title: _count(
              unregistered.length,
              'factura mensual por registrar',
              'facturas mensuales por registrar',
            ),
            subtitle: unregistered.length == 1
                ? 'La de ${monthsToRegister(unregistered, now)} de '
                      '${unregistered.single.client}'
                : 'Las de ${monthsToRegister(unregistered, now)}',
            onTap: () => open(Routes.invoiceTemplates),
          ),
        OwedRow(m, showAmount: showReceivable),
        AmountRow(
          leading: const LeadingIcon(AppIcons.bill),
          title: 'Debes a proveedores',
          subtitle: bills.isEmpty
              ? 'No tienes pagos pendientes'
              : [
                  _count(bills.length, 'pago pendiente', 'pagos pendientes'),
                  if (lateBills > 0) _count(lateBills, 'vencido', 'vencidos'),
                ].join(', '),
          subtitleColor: lateBills > 0 ? c.danger : null,
          amount: RowAmount(bills.fold(0, (s, b) => s + b.amount)),
          onTap: () => open(Routes.bills),
        ),
        AmountRow(
          leading: LeadingIcon(
            AppIcons.report,
            tint: loss ? Tint(c.dangerInk, c.dangerSoft) : null,
          ),
          title: '${loss ? 'Pérdida' : 'Ganancia'} de ${Dates.month(now)}',
          subtitle:
              'Entraron ${Cop.format(m.income)} y salieron '
              '${Cop.format(m.expense)}',
          amount: RowAmount(m.profit.abs(), lost: loss),
        ),
        AmountRow(
          leading: const LeadingIcon(AppIcons.vat),
          title: 'IVA de ${iva.label}',
          subtitle: iva.toPay == 0
              ? 'Por ahora no tienes que pagar'
              : daysBetween(now, iva.due) < 0
              ? 'Era hacia el $ivaDay'
              : 'Estimado, para el $ivaDay',
          amount: RowAmount(iva.toPay),
          onTap: () => open(Routes.iva),
        ),
      ],
    );
  }
}

/// Lo que te deben tus clientes. Lleva a las facturas.
class OwedRow extends StatelessWidget {
  const OwedRow(this.month, {super.key, this.showAmount = true});

  final BusinessMonth month;

  /// `false` donde la cifra ya está arriba.
  final bool showAmount;

  @override
  Widget build(BuildContext context) {
    final m = month;
    const icon = LeadingIcon(AppIcons.invoice);
    final detail = m.openCount == 0
        ? 'No tienes facturas sin pagar'
        : [
            if (showAmount)
              _count(m.openCount, 'factura', 'facturas')
            else
              '${m.openCount} sin pagar',
            if (m.overdueCount > 0)
              _count(m.overdueCount, 'vencida', 'vencidas'),
          ].join(', ');
    final color = m.overdueCount > 0 ? context.colors.danger : null;
    void open() => unawaited(context.push(Routes.invoices));
    return showAmount
        ? AmountRow(
            leading: icon,
            title: 'Te deben',
            subtitle: detail,
            subtitleColor: color,
            amount: RowAmount(m.receivable),
            onTap: open,
          )
        : RowTile(
            leading: icon,
            title: 'Facturas',
            subtitle: detail,
            subtitleColor: color,
            onTap: open,
          );
  }
}

/// Las herramientas que no tienen una cifra que mirar cada día.
class BusinessTools extends StatelessWidget {
  const BusinessTools({super.key});

  static const List<(IconData, String, String)> _tools = [
    (AppIcons.quote, 'Cotizaciones', Routes.quotes),
    (AppIcons.invoiceTemplate, 'Facturas mensuales', Routes.invoiceTemplates),
    (AppIcons.paymentLink, 'Enlaces de pago', Routes.paymentLinks),
    (AppIcons.accountant, 'Contador', Routes.accountant),
    (AppIcons.taxes, 'Impuestos', Routes.taxes),
  ];

  @override
  Widget build(BuildContext context) => Section(
    title: 'Herramientas',
    children: [
      Padding(
        padding: AppSpace.side,
        child: Wrap(
          spacing: AppSpace.xs,
          // Con texto grande el chip llena su área táctil: las filas quedarían
          // pegadas.
          runSpacing: isLargeText(context) ? AppSpace.xs : 0,
          children: [
            for (final (icon, label, route) in _tools)
              AppChip(
                icon: icon,
                label: label,
                onTap: () => unawaited(context.push(route)),
              ),
          ],
        ),
      ),
    ],
  );
}
