import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/shell/bottom_bar.dart';

/// Contraste WCAG 2.x entre dos colores opacos.
double contrast(Color a, Color b) {
  double lum(Color c) {
    double ch(double v) => v <= 0.03928
        ? v / 12.92
        : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
    return 0.2126 * ch(c.r) + 0.7152 * ch(c.g) + 0.0722 * ch(c.b);
  }

  final x = lum(a);
  final y = lum(b);
  return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
}

/// ¿Hay un ancestro que atenúa (deshabilitado o en transición)?
bool _dimmed(Element element) {
  var dimmed = false;
  element.visitAncestorElements((a) {
    final w = a.widget;
    if (w is Opacity && w.opacity < 1) dimmed = true;
    if (w is FadeTransition && w.opacity.value < 1) dimmed = true;
    return !dimmed;
  });
  return dimmed;
}

/// ¿Está el elemento en una ruta tapada por otra (también en navegadores
/// anidados, como las pestañas bajo una hoja del navegador raíz)?
bool isCovered(BuildContext context) {
  BuildContext? c = context;
  while (c != null) {
    final route = ModalRoute.of(c);
    if (route == null) return false;
    if (!route.isCurrent) return true;
    c = route.navigator?.context;
  }
  return false;
}

/// Dónde está la barra de pestañas: en iPhone flota y tapa lo que pasa por
/// debajo.
Rect? _floatingBar() {
  final bar = find.byType(AppBottomBar).evaluate().firstOrNull?.renderObject;
  return bar is RenderBox && bar.hasSize
      ? MatrixUtils.transformRect(
          bar.getTransformTo(null),
          Offset.zero & bar.size,
        )
      : null;
}

/// Los íconos son glifos de uso privado de una fuente, no texto.
bool isIconText(String s) =>
    s.runes.every((r) => r >= 0xE000 && r <= 0xF8FF || r >= 0xF0000);

void _spans(InlineSpan span, TextStyle? inherited, void Function(TextStyle) f) {
  if (span is! TextSpan) return;
  final style = inherited?.merge(span.style) ?? span.style;
  final text = span.text?.trim() ?? '';
  if (text.isNotEmpty && !isIconText(text) && style != null) f(style);
  for (final child in span.children ?? const <InlineSpan>[]) {
    _spans(child, style, f);
  }
}

/// Revisa el contraste de cada texto visible contra el fondo que realmente
/// tiene detrás.
///
/// - Color del texto: el que declara su estilo (no el borde suavizado).
/// - Fondo: el color más frecuente en los píxeles del rectángulo del texto,
///   medido sobre la pantalla dibujada (sirve con cualquier widget). El de la
///   propia letra no cuenta: sobre un vidrio borroso cada píxel del fondo es
///   distinto y ganaría ella.
///
/// Texto grande (≥ 24 px, o ≥ 18,66 px en negrita) exige 3:1; el resto 4,5:1.
/// Se omiten textos atenuados o transparentes (WCAG exime los deshabilitados).
///
/// Un texto que está en la pantalla y no se ve, porque algo se pinta encima,
/// también es una falla: su rectángulo es de un solo color.
Future<void> expectTextContrast(WidgetTester tester) async {
  final view = tester.binding.renderViews.first;
  final layer = view.debugLayer! as OffsetLayer;
  final image = await layer.toImage(view.paintBounds);
  final bytes = (await tester.runAsync(image.toByteData))!;
  final w = image.width;
  final h = image.height;
  // La imagen puede venir en píxeles físicos: se escala cada rectángulo.
  final scale = w / view.size.width;

  /// El fondo de un texto, y si la letra se ve sobre él.
  ({Color color, bool plain})? background(Rect logical, Color text) {
    final r = Rect.fromLTRB(
      logical.left * scale,
      logical.top * scale,
      logical.right * scale,
      logical.bottom * scale,
    );
    final counts = <int, int>{};
    final left = r.left.floor().clamp(0, w - 1);
    final right = r.right.ceil().clamp(0, w);
    final top = r.top.floor().clamp(0, h - 1);
    final bottom = r.bottom.ceil().clamp(0, h);
    for (var y = top; y < bottom; y++) {
      for (var x = left; x < right; x++) {
        final v = bytes.getUint32((y * w + x) * 4);
        counts[v] = (counts[v] ?? 0) + 1;
      }
    }
    if (counts.isEmpty) return null;
    final plain = counts.length == 1;
    // La letra no llena la mitad de su rectángulo: si lo hace, es que tiene el
    // color del fondo y no se ve.
    final letter = text.toARGB32() << 8 & 0xffffffff | 0xff;
    final all = counts.values.fold(0, (sum, n) => sum + n);
    if ((counts[letter] ?? 0) * 2 < all) counts.remove(letter);
    final top1 = counts.entries.reduce((a, b) => a.value >= b.value ? a : b);
    final v = top1.key;
    return (
      color: Color.fromARGB(255, v >> 24 & 0xff, v >> 16 & 0xff, v >> 8 & 0xff),
      plain: plain,
    );
  }

  final failures = <String>[];
  final bar = _floatingBar();
  for (final e in find.byType(RichText).evaluate()) {
    final rich = e.widget as RichText;
    final box = e.renderObject;
    if (box is! RenderBox || !box.hasSize || box.size.isEmpty) continue;
    if (_dimmed(e)) continue;
    // Lo que queda detrás de una hoja o diálogo está tapado e inactivo.
    if (isCovered(e)) continue;
    final rect = MatrixUtils.transformRect(
      box.getTransformTo(null),
      Offset.zero & box.size,
    );
    if (!(Offset.zero & view.size).overlaps(rect)) continue;
    if (bar != null &&
        bar.overlaps(rect) &&
        e.findAncestorWidgetOfExactType<AppBottomBar>() == null) {
      continue;
    }
    _spans(rich.text, null, (style) {
      final color = style.color;
      if (color == null || color.a < 1) return;
      final behind = background(rect, color);
      if (behind == null) return;
      final bg = behind.color;
      // Uno que se asoma por el borde sí puede mostrar solo su aire.
      final whole = rect.top >= 0 && rect.bottom <= view.size.height;
      if (behind.plain && whole) {
        failures.add('"${rich.text.toPlainText()}" no se ve: tapado con $bg');
        return;
      }
      final size = style.fontSize ?? 14;
      final bold = (style.fontWeight?.value ?? 400) >= 700;
      final large = size >= 24 || (bold && size >= 18.66);
      final min = large ? 3.0 : 4.5;
      final r = contrast(color, bg);
      if (r < min) {
        failures.add(
          '"${rich.text.toPlainText()}" ${r.toStringAsFixed(2)}:1 '
          '(mínimo $min) color $color sobre $bg',
        );
      }
    });
  }
  image.dispose();
  expect(failures, isEmpty, reason: failures.join('\n'));
}
