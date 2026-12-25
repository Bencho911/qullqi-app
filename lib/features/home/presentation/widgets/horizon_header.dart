import 'package:flutter/material.dart';

import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/home/domain/horizon.dart';
import 'package:inti/features/home/presentation/widgets/horizon_chart.dart';

/// La respuesta de Inti: cuánto puedes gastar y por qué.
///
/// La cifra y el paisaje son lo mismo dicho de dos formas. Al arrastrar el
/// sol, la cifra dice cuánto tendrías ese día y después de qué pago.
class HorizonHeader extends StatefulWidget {
  const HorizonHeader({
    required this.horizon,
    required this.onExplain,
    super.key,
  });

  final Horizon horizon;

  /// Abre el cálculo paso a paso.
  final VoidCallback onExplain;

  @override
  State<HorizonHeader> createState() => _HorizonHeaderState();
}

class _HorizonHeaderState extends State<HorizonHeader> {
  /// Día bajo el sol mientras se arrastra; `null` en reposo.
  int? _day;

  (String, int, String) _reading(Horizon h) {
    final day = _day;
    if (day != null && day < h.days) {
      final left = h.leftOn(day);
      final paid = h.lastOn(day);
      final when = day == 0 ? 'hoy' : 'el ${Dates.dayMonth(h.dateOf(day))}';
      return (
        left < 0 ? 'Te faltarían $when' : 'Tendrías $when',
        left.abs(),
        paid == null
            ? 'Hasta ese día no vence ningún pago.'
            : 'Después de pagar ${paid.payment.title}: '
                  '${Cop.format(paid.payment.amount)}.',
      );
    }
    final until = Dates.dayMonth(h.dateOf(h.days));
    final due = h.start - h.end;
    if (h.end < 0) {
      return (
        'Te faltan',
        -h.end,
        'para cubrir lo que vence de aquí al $until.',
      );
    }
    return (
      'Disponible para gastar',
      h.end,
      due == 0
          ? 'No tienes pagos de aquí al $until.'
          : 'Después de pagar ${Cop.format(due)} de aquí al $until.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final h = widget.horizon;
    final (label, value, caption) = _reading(h);
    const style = AppTypography.body;
    final twoLines =
        MediaQuery.textScalerOf(context).scale(style.fontSize!) *
        style.height! *
        2;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Figure(
          label: label,
          value: value,
          // Al arrastrar, la cifra sigue al dedo sin contar.
          animate: _day == null,
          onInfo: widget.onExplain,
        ),
        // Alto fijo: el paisaje no se mueve bajo el dedo cuando la frase pasa
        // de una línea a dos.
        Padding(
          padding: AppSpace.side.copyWith(top: AppSpace.xxs),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: twoLines),
            child: Text(
              caption,
              style: style.copyWith(color: context.colors.onSkyMuted),
            ),
          ),
        ),
        HorizonChart(
          horizon: h,
          day: _day ?? h.days,
          height: h.steps.isEmpty ? 84 : 152,
          onDay: (d) => setState(() => _day = d == h.days ? null : d),
        ),
      ],
    );
  }
}
