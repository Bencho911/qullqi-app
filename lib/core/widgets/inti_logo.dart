import 'package:flutter/material.dart';

import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/theme/palette.dart';
import 'package:inti/core/widgets/landscape.dart';

/// Cuánto dibujo se ve del símbolo.
enum MarkStyle {
  /// Con esquinas redondeadas: dentro de la app.
  badge,

  /// Cuadro completo: ícono de iOS.
  full,

  /// Sin cielo y con el paisaje extendido más allá del cuadro: primer plano
  /// del ícono adaptable de Android, que cada teléfono recorta a su forma.
  foreground,

  /// Lo mismo en una sola tinta: ícono temático de Android 13.
  themed,

  /// Medio sol sobre el horizonte, en blanco sólido: barra de estado de
  /// Android. A 24 puntos las terrazas son una mancha.
  glyph,

  /// Cuadro completo de noche: ícono oscuro de iOS.
  night,

  /// En grises sobre negro: iOS lo pinta del color que eligió la persona.
  tinted,
}

/// Símbolo de Inti ("sol" en quechua): el sol sale detrás de dos terrazas.
/// Es el mismo paisaje del Inicio, reducido a lo mínimo.
///
/// Los íconos de iOS y Android se generan con este mismo dibujo (ver
/// `tool/iconos_test.dart`), por eso sus colores no cambian con el tema.
class IntiMark extends StatelessWidget {
  const IntiMark({
    super.key,
    this.size = 32,
    this.style = MarkStyle.badge,
    this.onSky = false,
  });

  final double size;
  final MarkStyle style;

  /// Va sobre el cielo de una pantalla: su propio cielo es un tono más
  /// profundo, para que se vea el cuadro completo y no solo la tierra.
  final bool onSky;

  @override
  Widget build(BuildContext context) {
    final day = Theme.of(context).brightness == Brightness.light;
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: IntiMarkPainter(
          style,
          sky: onSky && day ? IntiMarkPainter.deepSky : Palette.cielo90,
        ),
      ),
    );
  }
}

class IntiMarkPainter extends CustomPainter {
  const IntiMarkPainter(this.style, {this.sky = Palette.cielo90});

  final MarkStyle style;
  final Color sky;

  /// Cielo del símbolo cuando va sobre el cielo de día.
  static const Color deepSky = Palette.cielo86;

  static const double _ground = 0.3;

  /// Medidas sobre un cuadro de 24: dibujo de 20 × 15, centrado.
  static void _paintGlyph(Canvas canvas, Size size) {
    final u = size.width / 24;
    final paint = Paint()..color = Palette.white;
    canvas
      ..drawArc(
        Rect.fromCircle(center: Offset(12 * u, 13.5 * u), radius: 8 * u),
        3.14159265,
        3.14159265,
        true,
        paint,
      )
      ..drawRRect(
        RRect.fromLTRBR(2 * u, 15 * u, 22 * u, 17 * u, Radius.circular(u)),
        paint,
      )
      ..drawRRect(
        RRect.fromLTRBR(6 * u, 18.5 * u, 18 * u, 20.5 * u, Radius.circular(u)),
        paint,
      );
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (style == MarkStyle.glyph) {
      _paintGlyph(canvas, size);
      return;
    }
    final box = Offset.zero & size;
    final mono = style == MarkStyle.themed || style == MarkStyle.tinted;
    final night = style == MarkStyle.night;
    // Android recorta el ícono y lo mueve: fuera del cuadro sigue el paisaje.
    final spill = style == MarkStyle.foreground || style == MarkStyle.themed
        ? size.width / 2
        : 0.0;
    Color tint(Color color, double alpha) =>
        mono ? Palette.white.withValues(alpha: alpha) : color;
    // De noche la tierra es clara, como dentro de la app.
    final ground = tint(night ? Palette.cielo90 : Palette.laguna26, 0.78);

    canvas.save();
    if (style == MarkStyle.badge) {
      canvas.clipRSuperellipse(
        RSuperellipse.fromRectAndRadius(
          box,
          Radius.circular(size.width * 0.28),
        ),
      );
    }
    final background = switch (style) {
      MarkStyle.badge || MarkStyle.full => sky,
      MarkStyle.night => Palette.laguna15,
      MarkStyle.tinted => const Color(0xFF000000),
      _ => null,
    };
    if (background != null) {
      canvas.drawRect(box, Paint()..color = background);
    }
    if (spill > 0) {
      canvas.drawRect(
        Rect.fromLTRB(
          -spill,
          size.height,
          size.width + spill,
          size.height + spill,
        ),
        Paint()..color = ground,
      );
    }
    LandscapePainter(
      LandscapeScene(
        bleed: EdgeInsets.symmetric(horizontal: spill),
        sun: tint(Palette.sol70, 1),
        sunX: 0.64,
        sunLevel: 0.36,
        sunRadius: size.width * 0.215,
        // El sol se corta en el horizonte también cuando la tierra es
        // translúcida.
        zeroLevel: _ground,
        ground: ground,
        groundLevel: _ground,
        terraces: [
          Terrace(
            reach: 0.26,
            top: 0.62,
            bottom: 0.46,
            color: tint(night ? Palette.laguna50 : Palette.laguna58, 0.4),
          ),
          Terrace(
            reach: 0.44,
            top: 0.46,
            bottom: _ground,
            color: tint(night ? Palette.laguna66 : Palette.laguna49, 0.58),
          ),
        ],
      ),
    ).paint(canvas, size);
    canvas.restore();
  }

  @override
  bool shouldRepaint(IntiMarkPainter oldDelegate) =>
      oldDelegate.style != style || oldDelegate.sky != sky;
}

/// Marca con nombre, para la bienvenida (va sobre el cielo).
class IntiLockup extends StatelessWidget {
  const IntiLockup({super.key, this.size = 32});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Inti',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IntiMark(size: size, onSky: true),
          SizedBox(width: size * 0.3),
          Text(
            'Inti',
            style: AppTypography.title.copyWith(color: context.colors.ink),
          ),
        ],
      ),
    );
  }
}
