import 'package:flutter/material.dart';

import 'package:inti/core/format/dates.dart';
import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/networth/domain/net_worth_history.dart';
import 'package:inti/features/networth/presentation/widgets/step_chart.dart';

/// El patrimonio y cómo ha cambiado.
///
/// La cifra y el terreno son lo mismo dicho de dos formas: al recorrer la
/// gráfica, la cifra dice cuánto había ese día.
class NetWorthHeader extends StatefulWidget {
  const NetWorthHeader({
    required this.points,
    required this.range,
    required this.estimated,
    super.key,
  });

  /// Un punto por escalón; el último es hoy.
  final List<NetWorthPoint> points;
  final HistoryRange range;

  /// Los días anteriores son un cálculo, no una historia guardada.
  final bool estimated;

  @override
  State<NetWorthHeader> createState() => _NetWorthHeaderState();
}

class _NetWorthHeaderState extends State<NetWorthHeader> {
  /// Escalón que se está leyendo; `null` en reposo (hoy).
  int? _at;

  /// Ya se eligió otro período: la cifra es la misma y lo que cambia es la
  /// frase, así que el lector tiene que decirla.
  bool _ranged = false;

  @override
  void didUpdateWidget(NetWorthHeader old) {
    super.didUpdateWidget(old);
    if (old.range == widget.range) return;
    _ranged = true;
    // Con otro período, el escalón elegido ya no es el mismo día.
    _at = null;
  }

  (String, int, String) _reading() {
    final points = widget.points;
    final today = points.last.value;
    final at = _at;
    if (at != null && at < points.length - 1) {
      final p = points[at];
      final gap = p.value - today;
      return (
        'El ${Dates.day(p.date, points.last.date)}',
        p.value,
        '${widget.estimated ? 'Estimado: ' : ''}'
            '${gap == 0 ? 'igual que hoy' : '${Cop.format(gap.abs())} '
                      '${gap > 0 ? 'más' : 'menos'} que hoy'}.',
      );
    }
    final change = changeOf(points);
    final since = 'hace ${widget.range.label}';
    if (change == 0) return ('Patrimonio', today, 'Igual que $since.');
    final amount = Cop.format(change.abs());
    final way = change > 0 ? 'más' : 'menos';
    final ratio = changeRatio(points).abs() * 100;
    // Con una historia estimada, un decimal diría que se sabe con exactitud.
    final estimated = widget.estimated;
    // El número y su signo van en el mismo renglón.
    final share = Cop.percent(
      ratio,
      decimals: estimated ? 0 : 1,
    ).replaceAll(' ', '\u00A0');
    final changed = '${estimated ? 'Unos ' : ''}$amount $way que $since';
    // "Cerca del 0 %" no dice nada.
    if (ratio < (estimated ? 0.5 : 0.05)) {
      return ('Patrimonio', today, '$changed.');
    }
    return (
      'Patrimonio',
      today,
      '$changed, ${estimated ? 'cerca del' : 'el'} $share.',
    );
  }

  String _describe(int i) {
    final points = widget.points;
    final p = points[i];
    final day = i == points.length - 1
        ? 'Hoy'
        : Dates.day(p.date, points.last.date);
    return '$day: ${Cop.spoken(p.value)}';
  }

  @override
  Widget build(BuildContext context) {
    final points = widget.points;
    final (label, value, caption) = _reading();
    const style = AppTypography.body;
    final twoLines =
        MediaQuery.textScalerOf(context).scale(style.fontSize!) *
        style.height! *
        2;
    final first = points.first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ScrubFigure(
          quiet: _at != null,
          figure: Figure(
            label: label,
            value: value,
            // Al recorrer la gráfica, la cifra sigue al dedo sin contar.
            animate: _at == null,
          ),
        ),
        // Alto fijo: el terreno no se mueve bajo el dedo cuando la frase pasa
        // de una línea a dos.
        Padding(
          padding: AppSpace.side.copyWith(top: AppSpace.xxs),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: twoLines),
            child: Semantics(
              // Al recorrer la gráfica ya habla el deslizador.
              liveRegion: _ranged && _at == null ? true : null,
              child: Text(
                caption,
                semanticsLabel: Cop.spokenIn(caption),
                style: style.copyWith(color: context.colors.onSkyMuted),
              ),
            ),
          ),
        ),
        StepChart(
          steps: [for (final p in points) p.value],
          index: _at ?? points.length - 1,
          onIndex: (i) =>
              setState(() => _at = i == points.length - 1 ? null : i),
          label: 'Cómo ha cambiado tu patrimonio',
          describe: _describe,
        ),
        StepChartGround(
          start:
              '${Dates.whole(Dates.day(first.date, points.last.date))}: '
              '${Cop.inText(first.value)}',
          end: 'Hoy',
        ),
      ],
    );
  }
}
