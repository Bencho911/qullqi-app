import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/transactions/domain/period_flow.dart';
import 'package:inti/features/transactions/domain/transaction_filter.dart';
import 'package:inti/features/transactions/presentation/transactions_controller.dart';
import 'package:inti/features/transactions/presentation/widgets/sun_bars.dart';

/// Cuánto se fue en el período y cómo se repartió en los días. Va sobre el
/// cielo; debajo sigue [PeriodGround].
class PeriodHeader extends StatelessWidget {
  const PeriodHeader({
    required this.view,
    required this.onFilter,
    super.key,
    this.title,
    this.card = false,
  });

  final TransactionsView view;

  /// Recibe el filtro con el mes elegido.
  final ValueChanged<TransactionFilter> onFilter;

  /// De qué es la cifra, si no basta con el período (una sola cuenta).
  final String? title;

  /// Son los movimientos de una tarjeta: ahí no entra plata.
  final bool card;

  @override
  Widget build(BuildContext context) {
    final flow = view.flow;
    final last = flow.today ?? flow.bars.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Figure(
          // Otro mes es otra cifra: aparece, no cuenta desde la anterior.
          key: ValueKey(flow.name),
          label: title ?? flow.title,
          value: flow.totals.expense,
          caption: card ? flow.cardCaption : flow.caption,
          onInfo: card ? null : () => _explain(context, flow),
          trailing: flow.range == DateRange.month
              ? _MonthSteps(view: view, onFilter: onFilter)
              : null,
        ),
        const SizedBox(height: AppSpace.xs),
        SunBars(
          values: [
            for (final (i, b) in flow.bars.indexed)
              if (i > last) null else b.spent,
          ],
          sunAt: flow.today,
          semanticLabel: flow.spoken,
        ),
      ],
    );
  }

  /// La cuenta completa: qué entró, qué salió y qué no se suma.
  void _explain(BuildContext context, PeriodFlow flow) {
    final router = GoRouter.of(context);
    final t = flow.totals;
    unawaited(
      showAppSheet<void>(
        context,
        title: 'Tu plata en ${flow.name}',
        builder: (context) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FactList(
              children: [
                FactRow.money('Entraron', t.income),
                FactRow.money('Gastaste', -t.expense),
                FactRow.money(
                  'Diferencia',
                  t.net,
                  signed: true,
                  emphasis: true,
                ),
              ],
            ),
            SectionNote(
              t.moved == 0
                  ? 'Los traslados entre tus cuentas no cuentan: esa plata '
                        'sigue siendo tuya.'
                  : 'No contamos los ${Cop.format(t.moved)} que pasaste entre '
                        'tus cuentas: esa plata sigue siendo tuya.',
            ),
            Padding(
              padding: AppSpace.side.copyWith(top: AppSpace.sm),
              child: AppButton.secondary(
                label: 'Ver en qué se fue',
                icon: AppIcons.summary,
                onPressed: () {
                  Navigator.of(context).pop();
                  unawaited(router.push<void>(Routes.summaries));
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Mes anterior y siguiente. Saltan los meses sin movimientos.
class _MonthSteps extends StatelessWidget {
  const _MonthSteps({required this.view, required this.onFilter});

  final TransactionsView view;
  final ValueChanged<TransactionFilter> onFilter;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      _step(AppIcons.previous, view.earlier),
      _step(AppIcons.next, view.later),
    ],
  );

  Widget _step(IconData icon, DateTime? month) {
    final button = CircleButton(
      icon: icon,
      tooltip: month == null ? '' : 'Ver ${Dates.monthOf(month, view.now)}',
      onTap: month == null
          ? null
          : () {
              Haptics.select();
              onFilter(view.filter.toMonth(month, view.now));
            },
    );
    // En la punta queda a la vista, apagado, para que el otro no se corra; al
    // lector de pantalla no le dice nada.
    return month == null ? ExcludeSemantics(child: button) : button;
  }
}

/// La tierra donde se apoyan las barras, con su eje: dónde empieza el período,
/// hoy y dónde termina.
class PeriodGround extends StatelessWidget {
  const PeriodGround({required this.flow, super.key});

  final PeriodFlow flow;

  String _label(FlowBar bar) => switch (flow.range) {
    DateRange.month => '${bar.date.day}',
    DateRange.last30 => Dates.dayMonth(bar.date),
    DateRange.all => Dates.monthOf(bar.date, flow.now),
  };

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final style = AppTypography.micro.copyWith(color: c.onGround);
    final scale = MediaQuery.textScalerOf(context).scale(10) / 10;
    final bars = flow.bars;
    final today = flow.today;
    final here = flow.range == DateRange.all ? 'Ahora' : 'Hoy';
    return ExcludeSemantics(
      child: BleedBox(
        color: c.ground,
        child: Padding(
          padding: AppSpace.side.copyWith(
            top: AppSpace.xxs + 2,
            bottom: AppSpace.xxs + 2,
          ),
          child: LayoutBuilder(
            builder: (context, box) {
              final width = box.maxWidth;
              final x = today == null
                  ? null
                  : width * (today + 0.5) / bars.length;
              // Hoy manda: si queda encima de una punta, la punta se quita.
              final near = 60 * scale;
              return SizedBox(
                width: width,
                child: Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.centerLeft,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          x != null && x < near ? '' : _label(bars.first),
                          style: style,
                        ),
                        Text(
                          x != null && width - x < near
                              ? ''
                              : _label(bars.last),
                          style: style,
                        ),
                      ],
                    ),
                    if (x != null)
                      Positioned(
                        left: x - near / 2,
                        width: near,
                        child: Text(
                          here,
                          textAlign: TextAlign.center,
                          style: style,
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// La cabecera mientras carga: mismas medidas, sin cifras.
class PeriodHeaderSkeleton extends StatelessWidget {
  const PeriodHeaderSkeleton({super.key});

  @override
  Widget build(BuildContext context) => const Padding(
    padding: AppSpace.side,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(height: 14),
        Skeleton(width: 168, height: 20, onSky: true),
        SizedBox(height: AppSpace.md),
        Skeleton(width: 232, height: 44, onSky: true),
        SizedBox(height: AppSpace.sm),
        Skeleton(width: 212, onSky: true),
        SizedBox(height: 92),
      ],
    ),
  );
}
