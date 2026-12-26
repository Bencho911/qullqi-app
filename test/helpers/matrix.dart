import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'audit.dart';
import 'contrast.dart';
import 'screens.dart';

final RegExp _only = RegExp(Platform.environment['PANTALLAS'] ?? '.');

/// Revisa todas las pantallas en un mismo teléfono: sin desbordes, controles
/// que se pueden activar y medir, textos enteros y contraste. Con [keyboard]
/// (su alto), además, que el teclado no tape ningún campo.
///
/// Cada teléfono va en su propio archivo de `test/pantallas/` para que corran
/// en paralelo. Para revisar solo algunas pantallas, la variable `PANTALLAS`
/// filtra por nombre: `PANTALLAS='^4' flutter test test/pantallas`.
void auditAllScreens({
  required String on,
  Size size = const Size(390, 844),
  double textScale = 1,
  ThemeMode mode = ThemeMode.light,
  TargetPlatform platform = TargetPlatform.android,
  bool contrast = false,
  bool boldText = false,
  double? keyboard,
}) {
  for (final screen in screens.where((s) => _only.hasMatch(s.name))) {
    testWidgets('${screen.name} en $on', (tester) async {
      final handle = tester.ensureSemantics();
      try {
        await openScreen(
          tester,
          screen,
          mode: mode,
          platform: platform,
          size: size,
          textScale: textScale,
          boldText: boldText,
        );
        final problems = keyboard == null
            ? await auditScreen(tester)
            : await auditKeyboard(tester, keyboard: keyboard);
        expect(problems, isEmpty, reason: problems.join('\n'));
        if (contrast) await expectTextContrast(tester);
        // Deja correr lo que quedó pendiente en una pantalla de carga.
        if (!screen.settle) {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(seconds: 1));
        }
      } finally {
        resetPlatform();
        handle.dispose();
      }
    });
  }
}
