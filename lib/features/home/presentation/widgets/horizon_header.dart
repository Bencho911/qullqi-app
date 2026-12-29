import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/home/data/horizon_hint.dart';
import 'package:inti/features/home/domain/horizon.dart';
import 'package:inti/features/home/domain/money_summary.dart';
import 'package:inti/features/home/presentation/widgets/horizon_chart.dart';

/// La respuesta de Inti: cuánto puedes gastar y por qué.
///
/// La cifra y el paisaje son lo mismo dicho de dos formas. Al mover el sol, la
/// cifra dice cuánto tendrías ese día y después de qué pago.
class HorizonHeader extends ConsumerStatefulWidget {
  const HorizonHeader({
    required this.horizon,
    required this.onExplain,
    super.key,
  });

  final Horizon horizon;

  /// Abre el cálculo paso a paso.
  final VoidCallback onExplain;

  @override
  ConsumerState<HorizonHeader> createState() => _HorizonHeaderState();
}

/// Lo que dice el encabezado: qué es la cifra, cuánto, si es plata que falta y
/// qué significa.
typedef _Reading = ({String label, int value, bool short, String caption});

class _HorizonHeaderState extends ConsumerState<HorizonHeader> {
  /// Día bajo el sol mientras se mueve; `null` en reposo.
  int? _day;

  final FigureStore _silence = _Silence();

  void _look(int day) {
    final rest = day == widget.horizon.days;
    if (!rest) unawaited(ref.read(horizonHintProvider.notifier).learned());
    setState(() => _day = rest ? null : day);
  }

  _Reading _read(Horizon h) {
    final day = _day;
    if (day != null && day < h.days) {
      final left = h.leftOn(day);
      final paid = h.lastOn(day);
      final when = day == 0 ? 'hoy' : 'el ${Dates.dayMonth(h.dateOf(day))}';
      return (
        label: left < 0 ? 'Te faltarían $when' : 'Tendrías $when',
        value: left.abs(),
        short: left < 0,
        caption: paid == null
            ? 'Hasta ese día no vence ningún pago.'
            : 'Después de pagar ${paid.payment.title}: '
                  '${Cop.format(paid.payment.amount)}.',
      );
    }
    final until = Dates.dayMonth(h.dateOf(h.days));
    final due = h.start - h.end;
    if (h.end < 0) {
      return (
        label: 'Te faltan',
        value: -h.end,
        short: true,
        caption: shortfallReason(
          'de aquí al $until',
          liquid: h.start,
          available: h.end,
        ),
      );
    }
    return (
      label: 'Disponible para gastar',
      value: h.end,
      short: false,
      caption: due == 0
          ? 'No tienes pagos de aquí al $until.'
          : 'Después de pagar ${Cop.format(due)} de aquí al $until.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final h = widget.horizon;
    final r = _read(h);
    final moved = _day != null;
    const style = AppTypography.body;
    final twoLines =
        MediaQuery.textScalerOf(context).scale(style.fontSize!) *
        style.height! *
        2;
    final figure = Figure(
      label: r.label,
      value: r.value,
      short: r.short,
      // Al mover el sol, la cifra lo sigue sin contar.
      animate: !moved,
      onInfo: widget.onExplain,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // El lector ya oye cada día en el deslizador: si el encabezado también
        // lo anunciara, se oiría dos veces.
        if (moved && MediaQuery.accessibleNavigationOf(context))
          FigureMemory(store: _silence, child: figure)
        else
          figure,
        // Alto fijo: el paisaje no se mueve bajo el dedo cuando la frase pasa
        // de una línea a dos.
        Padding(
          padding: AppSpace.side.copyWith(top: AppSpace.xxs),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: twoLines),
            child: Text(
              r.caption,
              semanticsLabel: Cop.spokenIn(r.caption),
              style: style.copyWith(color: context.colors.onSkyMuted),
            ),
          ),
        ),
        HorizonChart(
          horizon: h,
          day: _day ?? h.days,
          height: h.steps.isEmpty ? 84 : 152,
          onDay: _look,
        ),
      ],
    );
  }
}

/// Una memoria que no anuncia nada.
class _Silence extends FigureStore {
  @override
  bool changes(String spoken) => false;
}
