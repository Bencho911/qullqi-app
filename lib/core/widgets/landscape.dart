import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/widgets/page_bleed.dart';

/// Un bloque del paisaje: va desde la izquierda (o desde [from]) hasta [reach]
/// y ocupa la franja entre [top] y [bottom].
///
/// Medidas en fracciones: [from] y [reach] de 0 a 1 del ancho; [top] y
/// [bottom] de 0 (abajo) a 1 (arriba) del alto útil.
@immutable
class Terrace {
  const Terrace({
    required this.reach,
    required this.top,
    required this.bottom,
    required this.color,
    this.from,
  });

  /// Dónde empieza. `null`: en el borde de la pantalla.
  final double? from;
  final double reach;
  final double top;
  final double bottom;
  final Color color;

  @override
  bool operator ==(Object other) =>
      other is Terrace &&
      other.from == from &&
      other.reach == reach &&
      other.top == top &&
      other.bottom == bottom &&
      other.color == color;

  @override
  int get hashCode => Object.hash(from, reach, top, bottom, color);
}

/// Lo que el pintor necesita, ya resuelto (sin `BuildContext`).
@immutable
class LandscapeScene {
  const LandscapeScene({
    required this.terraces,
    required this.sun,
    this.sunX = 0.8,
    this.sunLevel = 0.3,
    this.sunRadius = 30,
    this.ground,
    this.groundLevel = 0,
    this.zeroLevel = 0,
    this.below,
    this.headroom = 0,
    this.reveal = 1,
    this.bleed = EdgeInsets.zero,
  });

  final List<Terrace> terraces;

  /// Color del sol.
  final Color sun;

  /// Centro del sol: fracción del ancho y del alto útil.
  final double sunX;
  final double sunLevel;
  final double sunRadius;

  /// La tierra: de borde a borde, hasta [groundLevel]. `null` si no hay.
  final Color? ground;
  final double groundLevel;

  /// Dónde está el cero. Por debajo no hay sol y se pinta [below].
  final double zeroLevel;
  final Color? below;

  /// Aire sobre el punto más alto, para que quepa el sol.
  final double headroom;

  /// Avance de la entrada: 0 sin dibujar, 1 completo.
  final double reveal;

  /// Cuánto se pinta por fuera de los lados (ver [PageBleed]).
  final EdgeInsets bleed;

  @override
  bool operator ==(Object other) =>
      other is LandscapeScene &&
      listEquals(other.terraces, terraces) &&
      other.sun == sun &&
      other.sunX == sunX &&
      other.sunLevel == sunLevel &&
      other.sunRadius == sunRadius &&
      other.ground == ground &&
      other.groundLevel == groundLevel &&
      other.zeroLevel == zeroLevel &&
      other.below == below &&
      other.headroom == headroom &&
      other.reveal == reveal &&
      other.bleed == bleed;

  @override
  int get hashCode => Object.hash(
    Object.hashAll(terraces),
    sun,
    sunX,
    sunLevel,
    sunRadius,
    ground,
    groundLevel,
    zeroLevel,
    below,
    headroom,
    reveal,
    bleed,
  );
}

/// Dibuja terrazas, tierra y sol con esquinas rectas.
class LandscapePainter extends CustomPainter {
  LandscapePainter(this.scene);

  final LandscapeScene scene;
  final Paint _paint = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    final s = scene;
    final h = size.height - s.headroom;
    double y(double level) => s.headroom + h * (1 - level);
    final zero = y(s.zeroLevel);
    final left = -s.bleed.left;
    final right = size.width + s.bleed.right;
    // Un píxel de más abajo: si la pantalla parte un píxel por la mitad, no se
    // asoma el cielo entre esta tierra y lo que sigue.
    final floor = size.height + 1;

    if (s.below != null && s.zeroLevel > 0) {
      canvas.drawRect(
        Rect.fromLTRB(left, zero, right, floor),
        _paint..color = s.below!,
      );
    }

    // El sol sale desde detrás de la tierra y nunca se ve bajo el cero.
    final rise = lerpDouble(s.sunRadius * 1.4, 0, s.reveal)!;
    canvas
      ..save()
      ..clipRect(Rect.fromLTRB(left, 0, right, zero))
      ..drawCircle(
        Offset(size.width * s.sunX, y(s.sunLevel) + rise),
        s.sunRadius,
        _paint..color = s.sun,
      )
      ..restore();

    for (final t in s.terraces) {
      final from = t.from ?? 0;
      final end = size.width * (from + (t.reach - from) * s.reveal);
      // Medio píxel de más: sin rendijas entre bloques vecinos.
      canvas.drawRect(
        Rect.fromLTRB(
          t.from == null ? left : size.width * from,
          y(t.top),
          end,
          y(t.bottom) + 0.5,
        ),
        _paint..color = t.color,
      );
    }

    if (s.ground != null && s.groundLevel > 0) {
      canvas.drawRect(
        Rect.fromLTRB(left, y(s.groundLevel), right, floor),
        _paint..color = s.ground!,
      );
    }
  }

  @override
  bool shouldRepaint(LandscapePainter old) => old.scene != scene;
}

/// Una franja de color que llega hasta los bordes de la pantalla.
class BleedBox extends StatelessWidget {
  const BleedBox({
    required this.color,
    required this.child,
    super.key,
    this.overlap = 0,
  });

  final Color color;

  /// Cuánto se mete bajo lo de arriba, para que no quede una rendija entre dos
  /// franjas del mismo color.
  final double overlap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final bleed = PageBleed.of(context);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: -bleed.left,
          right: -bleed.right,
          top: -overlap,
          bottom: 0,
          child: ColoredBox(color: color),
        ),
        child,
      ],
    );
  }
}

/// Paisaje fijo para la bienvenida y los estados de una pantalla. El sol
/// cambia de altura según lo que se cuenta: alto cuando todo está en orden,
/// a medias cuando falta algo y oculto cuando algo falló.
class Landscape extends StatelessWidget {
  const Landscape({
    super.key,
    this.sunLevel = 0.34,
    this.sunX = 0.72,
    this.height = 132,
    this.width,
    this.showSun = true,
  });

  final double sunLevel;
  final double sunX;
  final double height;
  final double? width;
  final bool showSun;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ExcludeSemantics(
      child: BleedBox(
        color: c.sky,
        child: SizedBox(
          width: width ?? double.infinity,
          height: height,
          child: CustomPaint(
            painter: LandscapePainter(
              LandscapeScene(
                sun: showSun ? c.sun : c.skySoft,
                sunX: sunX,
                sunLevel: sunLevel,
                sunRadius: height * 0.19,
                ground: c.ground,
                groundLevel: 0.2,
                bleed: width == null ? PageBleed.of(context) : EdgeInsets.zero,
                terraces: [
                  Terrace(
                    reach: 0.14,
                    top: 0.62,
                    bottom: 0.48,
                    color: c.terraces[0],
                  ),
                  Terrace(
                    reach: 0.3,
                    top: 0.48,
                    bottom: 0.38,
                    color: c.terraces[1],
                  ),
                  Terrace(
                    reach: 0.46,
                    top: 0.38,
                    bottom: 0.3,
                    color: c.terraces[2],
                  ),
                  Terrace(
                    reach: 0.6,
                    top: 0.3,
                    bottom: 0.2,
                    color: c.terraces[0],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
