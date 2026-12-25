// Recorre todas las pantallas de la app y guarda una captura de cada una.
//
// No es parte de la suite (`flutter test` solo corre `test/`). Se usa así:
//
//   CAPTURAS=build/capturas flutter test tool/capturas_test.dart
//
// Variables opcionales:
//   CAPTURAS_TEMA    light | dark            (light)
//   CAPTURAS_SISTEMA android | ios           (android)
//   CAPTURAS_TAMANO  ancho x alto lógicos    (390x844)
//   CAPTURAS_TEXTO   escala del texto        (1)
//   CAPTURAS_SOLO    expresión para filtrar por nombre
//
// Se puede repartir en procesos con `--total-shards` y `--shard-index`.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../test/helpers/screens.dart';

final Map<String, String> _env = Platform.environment;
final String _out = _env['CAPTURAS'] ?? 'build/capturas';
final ThemeMode _mode = _env['CAPTURAS_TEMA'] == 'dark'
    ? ThemeMode.dark
    : ThemeMode.light;
final TargetPlatform _platform = _env['CAPTURAS_SISTEMA'] == 'ios'
    ? TargetPlatform.iOS
    : TargetPlatform.android;
final double _scale = double.parse(_env['CAPTURAS_TEXTO'] ?? '1');
final Size _size = () {
  final p = (_env['CAPTURAS_TAMANO'] ?? '390x844').split('x');
  return Size(double.parse(p[0]), double.parse(p[1]));
}();
final RegExp _only = RegExp(_env['CAPTURAS_SOLO'] ?? '.');

Future<void> _save(WidgetTester tester, String name) async {
  final view = tester.binding.renderViews.first;
  // La captura necesita la capa ya dibujada de toda la pantalla.
  final layer = view.debugLayer! as OffsetLayer;
  final image = await layer.toImage(view.paintBounds);
  final data = await tester.runAsync(
    () => image.toByteData(format: ui.ImageByteFormat.png),
  );
  image.dispose();
  File('$_out/$name.png')
    ..parent.createSync(recursive: true)
    ..writeAsBytesSync(data!.buffer.asUint8List());
}

void main() {
  for (final screen in screens.where((s) => _only.hasMatch(s.name))) {
    testWidgets(screen.name, (tester) async {
      // Sombras reales (las pruebas las dibujan como bloques negros).
      debugDisableShadows = false;
      try {
        await openScreen(
          tester,
          screen,
          mode: _mode,
          platform: _platform,
          size: _size,
          textScale: _scale,
        );
        await _save(tester, screen.name);
      } finally {
        debugDisableShadows = true;
        resetPlatform();
      }
    });
  }
}
