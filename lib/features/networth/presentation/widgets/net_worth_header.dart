import 'package:flutter/material.dart';

import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/presentation/data_age.dart';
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

  @override
  void didUpdateWidget(NetWorthHeader old) {
    super.didUpdateWidget(old);
    // Con otro período, el escalón elegido ya no es el mismo día.
    if (old.range != widget.range) _at = null;
  }

  (String, int, String) _reading() {
    final points = widget.points;
    final today = points.last.value;
    final at = _at;
    if (at != null && at < points.length - 1) {
      final p = points[at];
      final gap = p.value - today;
      return (
        'El ${dayWithYear(p.date, points.last.date)}',
        p.value,
        '${widget.estimated ? 'Estimado: ' : ''}'
            '${gap == 0 ? 'igual que hoy' : '${Cop.format(gap.abs())} '
                      '${gap > 0 ? 'más' : 'menos'} que hoy'}.',
      );
    }
    final change = changeOf(points);
    final since = 'hace ${widget.range.label}';
    return (
      'Patrimonio',
      today,
      change == 0
          ? 'Igual que $since.'
          : '${widget.estimated ? 'Unos ' : ''}${Cop.format(change.abs())} '
                '${change > 0 ? 'más' : 'menos'} que $since.',
    );
  }

  String _describe(int i) {
    final points = widget.points;
    final p = points[i];
    final day = i == points.length - 1
        ? 'Hoy'
        : dayWithYear(p.date, points.last.date);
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
        Figure(
          label: label,
          value: value,
          // Al recorrer la gráfica, la cifra sigue al dedo sin contar.
          animate: _at == null,
        ),
        // Alto fijo: el terreno no se mueve bajo el dedo cuando la frase pasa
        // de una línea a dos.
        Padding(
          padding: AppSpace.side.copyWith(top: AppSpace.xxs),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: twoLines),
            child: Text(
              caption,
              semanticsLabel: Cop.spokenIn(caption),
              style: style.copyWith(color: context.colors.onSkyMuted),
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
              '${dayWithYear(first.date, points.last.date)}: '
              '${Cop.format(first.value)}',
          end: 'Hoy',
        ),
      ],
    );
  }
}
