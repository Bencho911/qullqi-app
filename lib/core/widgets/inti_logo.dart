import 'package:flutter/material.dart';

import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/theme/palette.dart';
import 'package:inti/core/widgets/landscape.dart';

/// Cuánto dibujo se ve del símbolo.
enum MarkStyle {
  /// Con esquinas redondeadas: dentro de la app.
  badge,

  /// Cuadro completo: ícono de iOS y fondo de la pantalla de arranque.
  full,

  /// Solo sol y terrazas, sin cielo: primer plano del ícono de Android.
  foreground,

  /// Una sola tinta: ícono temático de Android y versión teñida de iOS.
  mono,
}

/// Símbolo de Inti ("sol" en quechua): el sol sale detrás de dos terrazas.
/// Es el mismo paisaje del Inicio, reducido a lo mínimo.
///
/// Los íconos de iOS y Android se generan con este mismo dibujo (ver
/// `tool/iconos_test.dart`), por eso sus colores no cambian con el tema.
class IntiMark extends StatelessWidget {
  const IntiMark({super.key, this.size = 32, this.style = MarkStyle.badge});

  final double size;
  final MarkStyle style;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: IntiMarkPainter(style)),
    );
  }
}

class IntiMarkPainter extends CustomPainter {
  const IntiMarkPainter(this.style);

  final MarkStyle style;

  static const Color sky = Palette.cielo90;

  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & size;
    canvas.save();
    if (style == MarkStyle.badge) {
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
    final mono = style == MarkStyle.mono;
    LandscapePainter(
      LandscapeScene(
        sun: mono ? Palette.white : Palette.sol70,
        sunX: 0.64,
        sunLevel: 0.36,
        sunRadius: size.width * 0.215,
        ground: mono ? Palette.white : Palette.laguna26,
        groundLevel: 0.3,
        terraces: [
          Terrace(
            reach: 0.26,
            top: 0.62,
            bottom: 0.46,
            color: mono ? Palette.white : Palette.laguna58,
          ),
          Terrace(
            reach: 0.44,
            top: 0.46,
            bottom: 0.3,
            color: mono ? Palette.white : Palette.laguna49,
          ),
        ],
      ),
    ).paint(canvas, size);
    canvas.restore();
  }

  @override
  bool shouldRepaint(IntiMarkPainter oldDelegate) => oldDelegate.style != style;
}

/// Marca con nombre, para la bienvenida.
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
          IntiMark(size: size),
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
