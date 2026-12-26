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

  /// Si junta varias, la más grande: "Café Origen y 2 más".
  final String name;

  /// Días que faltan; negativo si ya venció.
  final int day;
  final double top;
  final double bottom;

  bool get overdue => day < 0;
}

/// Cómo se llama un bloque que junta [items].
String _nameOf(List<DueItem> items) {
  final biggest = items.reduce((a, b) => b.amount > a.amount ? b : a);
  final name = _shortName(biggest.name);
  return items.length == 1 ? name : '$name y ${items.length - 1} más';
}

/// "Café Origen S.A.S." es, para quien lo conoce, "Café Origen".
String _shortName(String name) => name.replaceFirst(
  RegExp(r'[\s,]+(S\.?A\.?S\.?|S\.?A\.?|Ltda\.?)$', caseSensitive: false),
  '',
);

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
        _nameOf(byDay[d]!),
        d,
        top,
        i == days.length - 1 ? 0 : top -= heights[i] / all,
      ),
  ];
}

/// Un nombre ya ubicado y el bloque en que va; sin bloque, está sobre el cielo.
/// Se mide desde donde empiezan los bloques: encima de ellos es negativo.
typedef _Label = ({String text, Rect box, int? block});

/// Dónde va el nombre de cada bloque.
///
/// Adentro, si cabe entero. Lo vencido, además, busca sitio sobre el cielo,
/// porque es lo que hay que resolver y suele ser el bloque más bajo: el más
/// vencido, encima; los demás, a la derecha. Sin tocar el sol.
class _Labels {
  _Labels({
    required this.blocks,
    required this.plot,
    required this.width,
    required this.x,
    required this.horizon,
    required this.measure,
  });

  final List<_Block> blocks;

  /// Alto de los bloques, sin el aire del sol.
  final double plot;
  final double width;
  final double Function(int day) x;

  /// Dónde se apoya el sol, de 0 a 1.
  final double horizon;
  final Size Function(String text) measure;

  static const double _gap = AppSpace.xs - 2;

  /// Con menos letras, las primeras palabras de un nombre no dicen quién es.
  static const int _tellsWho = 8;

  /// El sol, con aire a los lados.
  late final Rect _sun = Rect.fromLTRB(
    x(0) - _sunRadius - _gap,
    plot * (1 - horizon) - _sunRadius,
    x(0) + _sunRadius + _gap,
    plot * (1 - horizon),
  );

  Rect _rectOf(_Block b) => Rect.fromLTRB(
    AppSpace.gutter,
    plot * (1 - b.top),
    math.max(AppSpace.gutter, x(b.day) - AppSpace.xs),
    plot * (1 - b.bottom),
  );

  /// Cuánto cielo libre hay a la derecha de [at] para algo de ese alto.
  double _room(Offset at, double height) {
    final row = Rect.fromLTRB(at.dx, at.dy, width, at.dy + height);
    final end = row.overlaps(_sun) && at.dx < _sun.right
        ? _sun.left
        : width - AppSpace.gutter;
    return end - at.dx;
  }

  /// Las primeras palabras de [name] que caben en [room], sin dejar un "de" o
  /// un "El" colgando. `null` si lo que cabe no dice quién es.
  String? _shortened(String name, double room) {
    if (measure(name).width <= room) return name;
    final words = name.split(' ');
    while (words.length > 1) {
      words.removeLast();
      if (words.last.length <= 3) continue;
      final text = words.join(' ');
      if (text.length < _tellsWho) return null;
      if (measure(text).width <= room) return text;
    }
    return null;
  }

  _Label? _onSky(int i, List<_Label> placed) {
    final b = blocks[i];
    final rect = _rectOf(b);
    final height = measure(b.name).height;
    final above = rect.top - height - 2;
    final beside = rect.bottom - height;
    final spots = i == 0
        ? [
            Offset(AppSpace.gutter, above),
            // Por encima del sol cabe en todo el ancho.
            Offset(AppSpace.gutter, math.min(above, _sun.top - height - 1)),
          ]
        : [Offset(x(b.day) + _gap, beside), Offset(_sun.right, beside)];
    _Label? best;
    for (final at in spots) {
      final text = _shortened(b.name, _room(at, height));
      if (text == null) continue;
      final box = at & measure(text);
      if (placed.any((l) => l.box.overlaps(box))) continue;
      if (text == b.name) return (text: text, box: box, block: null);
      if (text.length > (best?.text.length ?? 0)) {
        best = (text: text, box: box, block: null);
      }
    }
    return best;
  }

  List<_Label> place() {
    final labels = <_Label>[];
    final outside = <int>[];
    for (final (i, b) in blocks.indexed) {
      final rect = _rectOf(b);
      final size = measure(b.name);
      if (size.width <= rect.width && size.height <= rect.height) {
        labels.add((text: b.name, box: rect, block: i));
      } else if (b.overdue) {
        outside.add(i);
      }
    }
    // Si no hay cielo para todos, primero lo que más pesa.
    outside.sort((a, b) {
      double weight(int i) => blocks[i].top - blocks[i].bottom;
      return weight(b).compareTo(weight(a));
    });
    for (final i in outside) {
      if (_onSky(i, labels) case final label?) labels.add(label);
    }
    return labels;
  }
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
    final labels = _Labels(
      blocks: blocks,
      plot: plot,
      width: width,
      x: x,
      horizon: horizon,
      measure: (text) => _measure(context, text),
    ).place();
    // Con letra grande, un nombre encima pide más aire que el sol.
    final air = labels.fold(_sunRadius, (a, l) => math.max(a, -l.box.top));
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: AppMotion.of(context, AppMotion.reveal),
      curve: AppMotion.enter,
      builder: (context, t, names) => CustomPaint(
        size: Size(width, plot + air),
        painter: LandscapePainter(
          LandscapeScene(
            sun: c.sun,
            sunX: x(0) / width,
            sunLevel: horizon,
            sunRadius: _sunRadius,
            headroom: air,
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
        height: plot + air,
        child: Stack(
          children: [
            for (final l in labels)
              Positioned.fromRect(
                rect: l.box.translate(0, air),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    l.text,
                    maxLines: 1,
                    softWrap: false,
                    style: AppTypography.micro.copyWith(
                      // Sobre el cielo, el rojo dice de qué bloque es.
                      color: l.block == null
                          ? c.danger
                          : _readableOn(context, colorOf(l.block!)),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Cuánto mide un nombre del paisaje, o una fecha del eje.
Size _measure(BuildContext context, String text) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: AppTypography.micro),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  )..layout();
  final size = Size(painter.width.ceilToDouble(), painter.height);
  painter.dispose();
  return size;
}

/// Blanco o tinta, el que mejor se lea sobre un bloque.
Color _readableOn(BuildContext context, Color block) {
  final c = context.colors;
  final light = c.page.computeLuminance() > c.ink.computeLuminance()
      ? c.page
      : c.ink;
  final dark = light == c.page ? c.ink : c.page;
  final l = block.computeLuminance();
  final useLight =
      (light.computeLuminance() + 0.05) / (l + 0.05) >=
      (l + 0.05) / (dark.computeLuminance() + 0.05);
  return useLight ? light : dark;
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
    double measure(String text) => _measure(context, text).width;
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
