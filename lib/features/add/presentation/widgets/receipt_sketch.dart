import 'package:flutter/material.dart';

import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/widgets.dart';

/// Una factura de ejemplo dentro del marco de la cámara, con lo que leemos
/// resaltado: dice qué tiene que salir en la foto sin explicarlo.
class ReceiptSketch extends StatelessWidget {
  const ReceiptSketch({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final night = Theme.of(context).brightness == Brightness.dark;
    // Una factura es de papel: blanca también de noche.
    final paper = night ? c.ground : c.page;
    final ink = night ? c.onGround : c.ink;
    final faint = ink.withValues(alpha: 0.14);
    Widget line(double width) => Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.xxs),
      child: SizedBox(
        width: width,
        height: 6,
        child: ColoredBox(color: faint),
      ),
    );
    Widget read(String text, TextStyle style) => ColoredBox(
      color: c.sun.withValues(alpha: 0.38),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.xxs),
        child: Text(text, style: style.copyWith(color: ink)),
      ),
    );
    return ExcludeSemantics(
      // Es un dibujo: su texto no crece, el de la pantalla sí.
      child: MediaQuery.withNoTextScaling(
        child: BleedBox(
          color: c.sky,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpace.lg),
            child: Center(
              child: CustomPaint(
                foregroundPainter: _FramePainter(c.ink),
                child: Padding(
                  padding: const EdgeInsets.all(AppSpace.md),
                  child: ColoredBox(
                    color: paper,
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpace.md),
                      child: SizedBox(
                        width: 176,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            read('Éxito Calle 80', AppTypography.strong),
                            const SizedBox(height: AppSpace.xxs),
                            read('NIT 890.900.608-9', AppTypography.small),
                            const SizedBox(height: AppSpace.sm),
                            line(148),
                            line(112),
                            line(132),
                            const SizedBox(height: AppSpace.sm),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'Total',
                                    style: AppTypography.small.copyWith(
                                      color: ink,
                                    ),
                                  ),
                                ),
                                read(r'$85.400', AppTypography.amount),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Las esquinas del visor.
class _FramePainter extends CustomPainter {
  _FramePainter(this.color);

  final Color color;

  static const double _length = 26;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 3
      ..style = PaintingStyle.stroke;
    final r = Offset.zero & size;
    for (final (corner, dx, dy) in [
      (r.topLeft, 1.0, 1.0),
      (r.topRight, -1.0, 1.0),
      (r.bottomLeft, 1.0, -1.0),
      (r.bottomRight, -1.0, -1.0),
    ]) {
      canvas.drawPath(
        Path()
          ..moveTo(corner.dx + _length * dx, corner.dy)
          ..lineTo(corner.dx, corner.dy)
          ..lineTo(corner.dx, corner.dy + _length * dy),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_FramePainter old) => old.color != color;
}
