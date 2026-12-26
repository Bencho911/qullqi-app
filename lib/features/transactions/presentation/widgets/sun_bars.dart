import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';

/// Un paisaje de barras rectas al pie del cielo: cuánto salió cada vez. El sol
/// se asoma en la barra donde estás (hoy, o el movimiento abierto).
///
/// Es un resumen: se mira, no se toca. Para el lector de pantalla es una sola
/// frase, [semanticLabel].
class SunBars extends StatelessWidget {
  const SunBars({
    required this.values,
    required this.sunAt,
    required this.semanticLabel,
    super.key,
    this.height = defaultHeight,
    this.maxBarWidth = 22,
    this.padding = AppSpace.side,
  });

  static const double defaultHeight = 72;

  /// En pesos, de la más antigua a la más reciente. `null` es lo que aún no
  /// pasa: queda vacío.
  final List<int?> values;

  /// Índice de la barra del sol; `null` si no hay una donde estés.
  final int? sunAt;
  final String semanticLabel;
  final double height;
  final double maxBarWidth;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final top = _highest(values);
    final topAt = values.indexOf(top);
    return Semantics(
      container: true,
      image: true,
      label: semanticLabel,
      child: ExcludeSemantics(
        child: Padding(
          padding: padding,
          child: SizedBox(
            height: height,
            width: double.infinity,
            child: LayoutBuilder(
              builder: (context, box) {
                final slot = box.maxWidth / math.max(values.length, 1);
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      child: CustomPaint(
                        painter: _SunBarsPainter(
                          values: values,
                          sunAt: sunAt,
                          bar: c.terraces.first,
                          here: c.ground,
                          rest: c.skySoft,
                          sun: c.sun,
                          headroom: _labelHeight,
                          maxBarWidth: maxBarWidth,
                          pixel: 1 / MediaQuery.devicePixelRatioOf(context),
                        ),
                      ),
                    ),
                    // La barra más alta lleva su valor: da la escala sin
                    // ejes. Con texto grande no cabe.
                    if (top > 0 && !isLargeText(context))
                      _TopLabel(
                        text: Cop.compact(top),
                        center: slot * (topAt + 0.5),
                        width: box.maxWidth,
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  static const double _labelHeight = 20;
}

int _highest(List<int?> values) =>
    values.fold(0, (m, v) => math.max(m, v ?? 0));

/// Valor sobre la barra más alta, sin salirse de los lados.
class _TopLabel extends StatelessWidget {
  const _TopLabel({
    required this.text,
    required this.center,
    required this.width,
  });

  final String text;
  final double center;
  final double width;

  static const double _slot = 72;

  @override
  Widget build(BuildContext context) {
    final left = (center - _slot / 2).clamp(0.0, math.max(0, width - _slot));
    return Positioned(
      top: 0,
      left: left.toDouble(),
      width: math.min(_slot, width),
      child: Align(
        // Pegado al borde cuando la barra está en una punta.
        alignment: Alignment(
          ((center - left - _slot / 2) / (_slot / 2)).clamp(-1.0, 1.0),
          0,
        ),
        child: Text(
          text,
          maxLines: 1,
          softWrap: false,
          style: AppTypography.micro.copyWith(color: context.colors.onSkyMuted),
        ),
      ),
    );
  }
}

class _SunBarsPainter extends CustomPainter {
  _SunBarsPainter({
    required this.values,
    required this.sunAt,
    required this.bar,
    required this.here,
    required this.rest,
    required this.sun,
    required this.headroom,
    required this.maxBarWidth,
    required this.pixel,
  });

  final List<int?> values;
  final int? sunAt;

  /// Una barra cualquiera, la del sol y la marca de una vez sin gasto.
  final Color bar;
  final Color here;
  final Color rest;
  final Color sun;
  final double headroom;
  final double maxBarWidth;

  /// Tamaño de un pixel del teléfono: los bordes caen justo ahí y se ven
  /// nítidos.
  final double pixel;

  final Paint _paint = Paint();

  static const double _sunRadius = 22;

  /// Un gasto pequeño igual se ve.
  static const double _minBar = 4;

  double _snap(double v) => (v / pixel).round() * pixel;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final slot = size.width / values.length;
    final width = math.max(pixel, math.min(slot * 0.74, maxBarWidth));
    final top = _highest(values);
    final plot = size.height - headroom;
    double center(int i) => slot * (i + 0.5);

    if (sunAt != null) {
      final x = center(sunAt!)
          .clamp(_sunRadius, math.max(_sunRadius, size.width - _sunRadius));
      canvas
        ..save()
        ..clipRect(Offset.zero & size)
        ..drawCircle(
          Offset(x.toDouble(), size.height),
          _sunRadius,
          _paint..color = sun,
        )
        ..restore();
    }

    for (final (i, v) in values.indexed) {
      // Aún no pasa, o es la del sol y no tiene nada que tapar.
      if (v == null || (v == 0 && i == sunAt)) continue;
      final h = v == 0 ? 2.0 : math.max(_minBar, plot * v / top);
      final left = _snap(center(i) - width / 2);
      canvas.drawRect(
        Rect.fromLTRB(
          left,
          _snap(size.height - h),
          left + math.max(pixel, _snap(width)),
          size.height,
        ),
        _paint
          ..color = i == sunAt
              ? here
              : v == 0
              ? rest
              : bar,
      );
    }
  }

  @override
  bool shouldRepaint(_SunBarsPainter old) =>
      !listEquals(old.values, values) ||
      old.sunAt != sunAt ||
      old.bar != bar ||
      old.here != here ||
      old.rest != rest ||
      old.sun != sun ||
      old.pixel != pixel;
}
