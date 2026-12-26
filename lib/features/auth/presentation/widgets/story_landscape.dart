import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:inti/core/theme/app_colors.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';

/// El paisaje de la bienvenida, que se recorre deslizando.
///
/// Empieza por lo que solo hace Inti: lo que ya tiene destino (tarjeta,
/// arriendo, internet) son bloques, y lo que queda es la tierra, que es tuya.
/// Después se sube por lo que tienes (efectivo, billetera, banco) y al final
/// la tierra se parte en dos: tu casa y tu negocio.
///
/// [at] dice por dónde va la persona, en pantallas: de 0 a 2. El sol no se va
/// con el paisaje: sube mientras se avanza.
class StoryLandscape extends StatelessWidget {
  const StoryLandscape({
    required this.at,
    required this.reveal,
    required this.margin,
    required this.signs,
    super.key,
  });

  final Animation<double> at;

  /// La entrada, de 0 a 1.
  final Animation<double> reveal;

  /// Margen de los textos de la pantalla: "Es tuyo" se alinea con el titular.
  final double margin;

  /// Nombres sobre el paisaje. Con texto grande no caben y se quitan: la frase
  /// de cada idea dice lo mismo.
  final bool signs;

  /// Franja de tierra donde se escribe "Es tuyo".
  static const double _soil = 44;

  /// Dónde queda el sol, como fracción del ancho.
  static const double _sunX = 0.82;

  /// Altura del sol en cada idea: sale sobre lo tuyo, sube y brilla arriba.
  static const List<double> _sunLevels = [0.4, 0.62, 1];

  /// Las tres capas de cada cerro: dónde empieza y termina cada una (en
  /// pantallas) y entre qué alturas va. Primero lo que ya tiene destino, que
  /// viene bajando desde antes; después lo que tienes, que va subiendo.
  static const List<(double, double, double, double)> _due = [
    (-1, 0.72, 0, 0.2),
    (-1, 0.5, 0.2, 0.4),
    (-1, 0.28, 0.4, 0.62),
  ];
  static const List<(double, double, double, double)> _have = [
    (1.06, 2, 0, 0.2),
    (1.28, 2, 0.2, 0.4),
    (1.5, 2, 0.4, 0.62),
  ];

  static double _sunLevel(double at) {
    final x = at.clamp(0.0, _sunLevels.length - 1.0);
    final i = math.min(x.floor(), _sunLevels.length - 2);
    return _sunLevels[i] + (_sunLevels[i + 1] - _sunLevels[i]) * (x - i);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ExcludeSemantics(
      child: LayoutBuilder(
        builder: (context, box) {
          final size = box.biggest;
          final soil = math.min(_soil, size.height * 0.3);
          return RepaintBoundary(
            child: AnimatedBuilder(
              animation: Listenable.merge([at, reveal]),
              builder: (context, signs) => CustomPaint(
                size: size,
                painter: LandscapePainter(
                  _scene(c, size, soil / size.height, at.value),
                ),
                child: signs == null
                    ? null
                    : Opacity(
                        opacity: reveal.value,
                        child: Transform.translate(
                          offset: Offset(-at.value * size.width, 0),
                          child: signs,
                        ),
                      ),
              ),
              child: signs
                  ? _Signs(size: size, soil: soil, margin: margin)
                  : null,
            ),
          );
        },
      ),
    );
  }

  LandscapeScene _scene(AppColors c, Size size, double soil, double x) {
    double level(double u) => soil + u * (1 - soil);
    Terrace block(
      double from,
      double to,
      double bottom,
      double top,
      Color color,
    ) => Terrace(
      from: from - x,
      reach: to - x,
      bottom: level(bottom),
      top: level(top),
      color: color,
    );
    final radius = math.min(size.height * 0.16, size.width * 0.11);
    return LandscapeScene(
      sun: c.sun,
      sunX: _sunX,
      // Arriba del todo, pero entero.
      sunLevel: math.min(level(_sunLevel(x)), 1 - radius / size.height),
      sunRadius: radius,
      ground: c.ground,
      groundLevel: soil,
      reveal: AppMotion.enter.transform(reveal.value),
      terraces: [
        for (final hill in const [_due, _have])
          for (final (i, (from, to, bottom, top)) in hill.indexed)
            block(from, to, bottom, top, c.terraces[i]),
        // Tu casa y tu negocio: cada lote con sus propias terrazas.
        block(2.06, 2.46, 0, 0.28, c.ground),
        block(2.06, 2.28, 0.28, 0.4, c.terraces[1]),
        block(2.54, 3.6, 0, 0.42, c.ground),
        block(2.72, 3.6, 0.42, 0.54, c.terraces[0]),
      ],
    );
  }
}

/// Los nombres, en su sitio del paisaje. Se mueven con él.
class _Signs extends StatelessWidget {
  const _Signs({required this.size, required this.soil, required this.margin});

  final Size size;
  final double soil;
  final double margin;

  static const double _gap = AppSpace.xs;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final w = size.width;
    final h = size.height - soil;
    double up(double u) => soil + u * h;
    final name = AppTypography.label.copyWith(color: c.onSkyMuted);
    final claim = AppTypography.heading.copyWith(color: c.ink);
    // En una pantalla baja los bloques son más delgados que las letras: sin
    // nombres se entiende mejor que con ellos encimados.
    final named = 0.2 * h >= 18;
    final titled = 0.28 * h >= 26;

    /// Encima de un escalón.
    Widget over(String text, double x, double level, TextStyle style) =>
        Positioned(
          left: x * w + _gap,
          bottom: up(level) + AppSpace.xxs,
          child: Text(text, style: style),
        );

    /// A la derecha de un bloque, a su altura.
    Widget beside(String text, double x, double from, double to) => Positioned(
      left: x * w + _gap,
      bottom: up(from),
      height: (to - from) * h,
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(text, style: name),
      ),
    );

    /// Dentro de la tierra.
    Widget inside(String text, double left, double from, double to) =>
        Positioned(
          left: left,
          bottom: from,
          height: to - from,
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(text, style: claim.copyWith(color: c.onGround)),
          ),
        );

    return OverflowBox(
      alignment: Alignment.topLeft,
      minWidth: w * 3,
      maxWidth: w * 3,
      child: Stack(
        children: [
          Positioned(
            left: margin,
            bottom: up(0.62) + AppSpace.xxs,
            child: Text('Ya tiene destino', style: claim),
          ),
          if (named) ...[
            beside('Tarjeta', 0.28, 0.4, 0.62),
            beside('Arriendo', 0.5, 0.2, 0.4),
            beside('Internet', 0.72, 0, 0.2),
          ],
          inside('Es tuyo', margin, 0, soil),
          over('Efectivo', 1.06, 0.2, name),
          over('Billetera', 1.28, 0.4, name),
          over('Banco', 1.5, 0.62, name),
          if (titled) ...[
            inside('Personal', 2.06 * w + AppSpace.sm, up(0), up(0.28)),
            inside('Negocio', 2.54 * w + AppSpace.sm, up(0), up(0.42)),
          ],
        ],
      ),
    );
  }
}
