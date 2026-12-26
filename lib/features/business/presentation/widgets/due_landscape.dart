import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';

/// Algo que se debe y vence un día.
typedef DueItem = ({String name, int amount, DateTime due});

/// Alto del dibujo según cuántos bloques hay, sin el aire del sol: uno solo no
/// necesita media pantalla.
double _plotFor(int blocks) => switch (blocks) {
  1 => 56,
  2 => 84,
  _ => 108,
};
const double _sunRadius = 24;

/// Aire a los lados: el bloque más vencido se alcanza a ver y el sol nunca
/// toca el borde.
const double _inset = 32;

/// Días que se ven, como mínimo, a cada lado de hoy; y como máximo.
const int _minDays = 7;
const int _maxDays = 45;

/// Más bloques que estos no se distinguen: se juntan por semana.
const int _maxBlocks = 12;

/// Una lista con su paisaje de vencimientos, mientras carga: las medidas de dos
/// bloques, que es lo usual.
const Widget dueSkeleton = SkySkeleton(
  chart: AppSpace.xs + 84 + _sunRadius,
  ground: AppSpace.xl,
);

/// Lo que se debe, dibujado en el tiempo. Cada bloque es una factura (o un
/// pago): su alto es el valor y llega hasta el día en que vence. El sol marca
/// hoy, así que lo que se quedó antes del sol ya se venció, y va en rojo.
///
/// Es el mismo lenguaje del Inicio. Todo lo que cuenta está escrito en la
/// lista de abajo: para el lector de pantalla no agrega nada.
class DueLandscape extends StatelessWidget {
  const DueLandscape({required this.items, required this.now, super.key});

  final List<DueItem> items;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final blocks = _blocksOf(items, now);
    if (blocks.isEmpty) return const SizedBox.shrink();
    final past = math.max(_minDays, -blocks.first.day);
    final ahead = math.max(_minDays, blocks.last.day);
    return ExcludeSemantics(
      child: LayoutBuilder(
        builder: (context, box) {
          final width = box.maxWidth;
          double x(int day) =>
              _inset + (day + past) / (past + ahead) * (width - _inset * 2);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: AppSpace.xs),
              _Scene(blocks: blocks, width: width, x: x),
              _Axis(
                dates: [for (final i in items) i.due]..sort(),
                now: now,
                width: width,
                today: x(0),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Un bloque ya medido: [top] y [bottom] van de 0 (abajo) a 1 (arriba).
@immutable
class _Block {
  const _Block(this.name, this.day, this.top, this.bottom);

  /// `null` si junta varias.
  final String? name;

  /// Días que faltan; negativo si ya venció.
  final int day;
  final double top;
  final double bottom;

  bool get overdue => day < 0;
}

/// Del más vencido (arriba, el más corto) al que vence de último.
List<_Block> _blocksOf(List<DueItem> items, DateTime now) {
  final byDay = <int, List<DueItem>>{};
  void group(int step) {
    byDay.clear();
    for (final i in items) {
      final day = daysBetween(now, i.due).clamp(-_maxDays, _maxDays);
      // Se redondea alejándose de hoy: lo vencido sigue del lado vencido.
      final steps = (day.abs() + step - 1) ~/ step;
      byDay.putIfAbsent(day.sign * steps * step, () => []).add(i);
    }
  }

  group(1);
  if (byDay.length > _maxBlocks) group(7);

  final days = byDay.keys.toList()..sort();
  int sum(int day) => byDay[day]!.fold(0, (s, i) => s + i.amount);
  final total = days.fold(0, (s, d) => s + sum(d));
  if (total <= 0) return const [];
  // Una cantidad pequeña igual se ve.
  final heights = [for (final d in days) math.max(sum(d) / total, 0.05)];
  final all = heights.fold<double>(0, (s, h) => s + h);
  var top = 1.0;
  return [
    for (final (i, d) in days.indexed)
      _Block(
        byDay[d]!.length == 1 ? byDay[d]!.single.name : null,
        d,
        top,
        i == days.length - 1 ? 0 : top -= heights[i] / all,
      ),
  ];
}

class _Scene extends StatelessWidget {
  const _Scene({required this.blocks, required this.width, required this.x});

  final List<_Block> blocks;
  final double width;
  final double Function(int day) x;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final plot = _plotFor(blocks.length);
    // Los dos tonos de los extremos: sobre el de la mitad el nombre no se lee.
    Color colorOf(int i) => blocks[i].overdue
        ? c.danger
        : i.isEven
        ? c.terraces.first
        : c.terraces.last;
    // El sol se apoya en lo que aún no vence.
    final horizon = blocks
        .where((b) => !b.overdue)
        .fold<double>(0, (level, b) => math.max(level, b.top));
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: AppMotion.of(context, AppMotion.reveal),
      curve: AppMotion.enter,
      builder: (context, t, names) => CustomPaint(
        size: Size(width, plot + _sunRadius),
        painter: LandscapePainter(
          LandscapeScene(
            sun: c.sun,
            sunX: x(0) / width,
            sunLevel: horizon,
            sunRadius: _sunRadius,
            headroom: _sunRadius,
            reveal: t,
            bleed: PageBleed.of(context),
            terraces: [
              for (final (i, b) in blocks.indexed)
                Terrace(
                  reach: x(b.day) / width,
                  top: b.top,
                  bottom: b.bottom,
                  color: colorOf(i),
                ),
            ],
          ),
        ),
        child: Opacity(opacity: t, child: names),
      ),
      child: SizedBox(
        width: width,
        height: plot + _sunRadius,
        child: Stack(
          children: [
            for (final (i, b) in blocks.indexed)
              if (b.name case final name?)
                Positioned(
                  left: AppSpace.gutter,
                  top: _sunRadius + plot * (1 - b.top),
                  width: math.max(0, x(b.day) - AppSpace.gutter - AppSpace.xs),
                  height: plot * (b.top - b.bottom),
                  child: _Name(_shortName(name), on: colorOf(i)),
                ),
          ],
        ),
      ),
    );
  }
}

/// "Café Origen S.A.S." es, para quien lo conoce, "Café Origen".
String _shortName(String name) => name.replaceFirst(
  RegExp(r'[\s,]+(S\.?A\.?S\.?|S\.?A\.?|Ltda\.?)$', caseSensitive: false),
  '',
);

/// El nombre dentro de su bloque, solo si cabe entero: dice qué es el dibujo
/// sin una leyenda.
class _Name extends StatelessWidget {
  const _Name(this.text, {required this.on});

  final String text;
  final Color on;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // Blanco o tinta, el que mejor se lea sobre el bloque.
    final light = c.page.computeLuminance() > c.ink.computeLuminance()
        ? c.page
        : c.ink;
    final dark = light == c.page ? c.ink : c.page;
    final l = on.computeLuminance();
    final useLight =
        (light.computeLuminance() + 0.05) / (l + 0.05) >=
        (l + 0.05) / (dark.computeLuminance() + 0.05);
    final style = AppTypography.micro.copyWith(color: useLight ? light : dark);
    return LayoutBuilder(
      builder: (context, box) {
        final painter = TextPainter(
          text: TextSpan(text: text, style: style),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 1,
        )..layout();
        final fits =
            painter.width <= box.maxWidth && painter.height <= box.maxHeight;
        painter.dispose();
        return fits
            ? Align(
                alignment: Alignment.centerLeft,
                child: Text(text, maxLines: 1, style: style),
              )
            : const SizedBox.shrink();
      },
    );
  }
}

/// La franja de tierra con las fechas: hoy, bajo el sol, y los extremos si
/// caben.
class _Axis extends StatelessWidget {
  const _Axis({
    required this.dates,
    required this.now,
    required this.width,
    required this.today,
  });

  /// Vencimientos, del primero al último.
  final List<DateTime> dates;
  final DateTime now;
  final double width;

  /// Dónde está el sol.
  final double today;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final style = AppTypography.micro.copyWith(color: c.onGround);
    double measure(String text) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      final w = painter.width;
      painter.dispose();
      return w;
    }

    final half = measure('Hoy') / 2 + AppSpace.sm;
    final first = daysBetween(now, dates.first) < 0
        ? Dates.day(dates.first, now)
        : null;
    final last = daysBetween(now, dates.last) > 0
        ? Dates.day(dates.last, now)
        : null;
    return BleedBox(
      color: c.ground,
      overlap: 1,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
        child: Stack(
          children: [
            // Da el tamaño de la franja, también con texto grande.
            SizedBox(
              width: width,
              child: Text('', style: style),
            ),
            if (first != null &&
                AppSpace.gutter + measure(first) < today - half)
              Positioned(
                left: AppSpace.gutter,
                child: Text(first, style: style),
              ),
            Positioned(
              left: today - measure('Hoy') / 2,
              child: Text('Hoy', style: style),
            ),
            if (last != null &&
                width - AppSpace.gutter - measure(last) > today + half)
              Positioned(
                right: AppSpace.gutter,
                child: Text(last, style: style),
              ),
          ],
        ),
      ),
    );
  }
}
