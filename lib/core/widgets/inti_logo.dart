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

  /// Silueta con esquinas redondeadas: barra de estado de Android.
  glyph,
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

  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & size;
    final mono = style == MarkStyle.themed || style == MarkStyle.glyph;
    // Android recorta el ícono y lo mueve: fuera del cuadro sigue el paisaje.
    final spill = style == MarkStyle.foreground || style == MarkStyle.themed
        ? size.width / 2
        : 0.0;
    Color tint(Color color, double alpha) =>
        mono ? Palette.white.withValues(alpha: alpha) : color;
    final ground = tint(Palette.laguna26, 0.78);

    canvas.save();
    if (style == MarkStyle.badge || style == MarkStyle.glyph) {
      canvas.clipRSuperellipse(
        RSuperellipse.fromRectAndRadius(
          box,
          Radius.circular(size.width * 0.28),
        ),
      );
    }
    if (style == MarkStyle.badge || style == MarkStyle.full) {
      canvas.drawRect(box, Paint()..color = sky);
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
            color: tint(Palette.laguna58, 0.4),
          ),
          Terrace(
            reach: 0.44,
            top: 0.46,
            bottom: _ground,
            color: tint(Palette.laguna49, 0.58),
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
