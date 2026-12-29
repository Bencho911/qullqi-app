import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Lo que solo puede vivir en `lib/core/theme`: si una pantalla necesita un
/// valor nuevo, se agrega al sistema y todas lo heredan.
final Map<String, RegExp> _loose = {
  'color suelto': RegExp(
    r'\bColor\(0x|\bColor\.from|\bColors\.(?!transparent\b)',
  ),
  'ícono fuera del catálogo': RegExp(r'\bIcons\.|\bLucideIcons'),
  'letra suelta': RegExp(r'\bfontSize:|\bfontFamily:'),
  'radio suelto': RegExp(r'BorderRadius\.circular\(|Radius\.circular\(\d'),
  'curva suelta': RegExp(r'\bCurves\.'),
  'duración suelta': RegExp(r'Duration\(milliseconds:'),
  'escala de texto fijada': RegExp('withClampedTextScaling|textScaleFactor'),
  'lista que se salta filas': RegExp(r'\bSliverMainAxisGroup\('),
};

/// Piezas del sistema que dibujan lo que las demás usan.
const _allowed = {
  'lib/core/theme/',
  'lib/core/widgets/',
  'lib/core/feel/',
  'lib/app/shell/',
  'lib/app/dev/',
};

void main() {
  test('ninguna pantalla tiene estilos sueltos', () {
    final found = <String>[];
    final files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'));
    for (final file in files) {
      final path = file.path.replaceAll(r'\', '/');
      // Las demoras simuladas de los repositorios no son diseño.
      if (_allowed.any(path.startsWith) || path.contains('/data/')) continue;
      for (final (i, line) in file.readAsLinesSync().indexed) {
        if (line.trimLeft().startsWith('//')) continue;
        for (final MapEntry(:key, :value) in _loose.entries) {
          if (value.hasMatch(line)) {
            found.add('$path:${i + 1} $key: ${line.trim()}');
          }
        }
      }
    }
    expect(found, isEmpty, reason: '\n${found.join('\n')}');
  });
}
