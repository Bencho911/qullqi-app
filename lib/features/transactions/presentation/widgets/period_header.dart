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
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/transactions/domain/period_flow.dart';
import 'package:inti/features/transactions/domain/transaction_filter.dart';
import 'package:inti/features/transactions/presentation/transactions_controller.dart';
import 'package:inti/features/transactions/presentation/widgets/list_states.dart';
import 'package:inti/features/transactions/presentation/widgets/sun_bars.dart';

/// Cuánto se fue en el período y cómo se repartió en los días. Va sobre el
/// cielo; debajo sigue [PeriodGround].
class PeriodHeader extends StatelessWidget {
  const PeriodHeader({
    required this.view,
    required this.onFilter,
    super.key,
    this.account,
  });

  final TransactionsView view;

  /// Recibe el filtro con el mes elegido.
  final ValueChanged<TransactionFilter> onFilter;

  /// Si son los movimientos de una sola cuenta, cuál.
  final Account? account;

  @override
  Widget build(BuildContext context) {
    final flow = view.flow;
    final last = flow.today ?? flow.bars.length;
    final own = account;
    // En una tarjeta no entra plata: solo se gasta.
    final card = own?.isCard ?? false;
    final title = own == null
        ? flow.title
        : 'Gastaste con ${own.shortName} ${flow.when}';
    final large = isLargeText(context);
    final steps = flow.range == DateRange.month
        ? _MonthSteps(view: view, onFilter: onFilter)
        : null;
    // De una categoría o de un solo tipo, la cifra ya lo dice todo.
    final explains =
        !card && flow.filter.kind == null && flow.filter.categoryIds.isEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Figure(
          // Otro mes u otro filtro es otra cifra: aparece, no cuenta desde la
          // anterior.
          key: ValueKey(title),
          label: title,
          value: flow.value,
          caption: card ? flow.cardCaption : flow.caption,
          onInfo: explains ? () => _explain(context, flow) : null,
          trailing: large ? null : steps,
        ),
        // Con letra grande, al lado de las flechas no cabe ni "Bancolombia".
        if (large && steps != null)
          Padding(
            padding: const EdgeInsets.only(left: AppSpace.gutter - AppSpace.sm),
            child: steps,
          ),
        const SizedBox(height: AppSpace.xs),
        SunBars(
          values: [
            for (final (i, b) in flow.bars.indexed)
              if (i > last) null else b.amount,
          ],
          sunAt: flow.today,
          semanticLabel: flow.spoken,
        ),
      ],
    );
  }

  /// La cuenta completa: qué entró, qué salió y qué no se suma. En una cuenta,
  /// los traslados van aparte: no son gasto ni ingreso, pero sí le cambian la
  /// plata.
  void _explain(BuildContext context, PeriodFlow flow) {
    final router = GoRouter.of(context);
    final t = flow.totals;
    final moved = flow.movedIn + flow.movedOut > 0;
    // El resumen es de todas las cuentas.
    final place = account?.shortName ?? flow.place;
    unawaited(
      showAppSheet<void>(
        context,
        title: '${place.isEmpty ? 'Tu plata' : place} ${flow.when}',
        builder: (context) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FactList(
              children: [
                FactRow.money('Entraron', t.income),
                if (flow.movedIn > 0)
                  FactRow.money('Llegaron de otras cuentas', flow.movedIn),
                FactRow.money('Gastaste', -t.expense),
                if (flow.movedOut > 0)
                  FactRow.money('Pasaste a otras cuentas', -flow.movedOut),
                FactRow.money(
                  'Diferencia',
                  flow.change,
                  signed: true,
                  emphasis: true,
                ),
              ],
            ),
            SectionNote(
              moved
                  ? 'Los traslados no son gasto ni ingreso: esa plata sigue '
                        'siendo tuya.'
                  : t.moved == 0
                  ? 'Los traslados entre tus cuentas no cuentan: esa plata '
                        'sigue siendo tuya.'
                  : 'No contamos los ${Cop.format(t.moved)} que pasaste entre '
                        'tus cuentas: esa plata sigue siendo tuya.',
            ),
            if (t.toReviewCount > 0)
              SectionNote(
                'Tampoco sumamos ${Cop.format(t.toReview)} de '
                '${movementsLabel(t.toReviewCount)} por revisar: dinos primero '
                'si son traslados.',
              ),
            Padding(
              padding: AppSpace.side.copyWith(top: AppSpace.sm),
              child: AppButton.secondary(
                label: place.isEmpty
                    ? 'Ver en qué se fue'
                    : 'Ver el resumen de todas tus cuentas',
                icon: AppIcons.summary,
                onPressed: () {
                  Navigator.of(context).pop();
                  // El del mes que se está mirando; de un rango libre, el del
                  // mes en que termina.
                  unawaited(
                    router.push<void>(Routes.summariesOf(flow.bars.last.date)),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// La cabecera mientras carga: las medidas de [PeriodHeader] y su tierra.
class PeriodLoading extends StatelessWidget {
  const PeriodLoading({super.key});

  @override
  Widget build(BuildContext context) => SkySkeleton(
    info: true,
    chart:
        AppSpace.xs +
        SunBars.defaultHeight +
        // Con letra grande las flechas del mes van en su propia línea.
        (isLargeText(context) ? AppSize.touch : 0),
    ground: PeriodGround.heightOf(context),
  );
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

  static const double _air = AppSpace.xxs + 2;

  /// Cuánto mide con la letra que use la persona.
  static double heightOf(BuildContext context) {
    const style = AppTypography.micro;
    final line = MediaQuery.textScalerOf(context).scale(style.fontSize!);
    return line * style.height! + _air * 2;
  }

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
          padding: AppSpace.side.copyWith(top: _air, bottom: _air),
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
