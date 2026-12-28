import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/core/widgets/widgets.dart';

import '../../helpers/audit.dart';
import '../../helpers/screens.dart';

/// Las hojas donde se escribe algo y el botón que las termina.
const _sheets = {
  '21c-gasto-comercio': 'Usar estos datos',
  '49b-impuestos-documento': 'Ver mis fechas',
  '56c-inversion-renovar': 'Guardar renovación',
  '64g-grupo-agregar-persona': 'Agregar al grupo',
  '66c-grupo-gasto-que-fue': 'Usar este nombre',
  '66d-grupo-gasto-parte': 'Usar este valor',
  '67c-dividir-quienes': 'Anotar 1 deuda',
  '69b-deuda-quien': 'Usar este nombre',
  '69c-deuda-motivo': 'Usar este motivo',
  '90b-contador-invitar': 'Invitar a ver el negocio',
};

/// Teléfono, medida, letra, teclado y si ahí caben el campo y el botón.
const List<(TargetPlatform, Size, double, double, bool)> _phones = [
  (TargetPlatform.android, Size(390, 844), 1.0, 300.0, true),
  (TargetPlatform.iOS, Size(390, 844), 1.0, 336.0, true),
  (TargetPlatform.android, Size(360, 640), 1.0, 270.0, true),
  (TargetPlatform.android, Size(360, 640), 1.3, 270.0, true),
  (TargetPlatform.iOS, Size(390, 844), 2.0, 336.0, true),
  // Aquí no: manda el campo, y el botón baja con él.
  (TargetPlatform.android, Size(320, 640), 2.0, 270.0, false),
  (TargetPlatform.iOS, Size(844, 390), 1.0, 209.0, false),
];

void main() {
  for (final MapEntry(key: name, value: label) in _sheets.entries) {
    for (final (platform, size, scale, keyboard, fits) in _phones) {
      final on =
          '${platform.name} ${size.width.round()}×${size.height.round()} '
          'con letra al ${(scale * 100).round()} %';
      testWidgets('$name en $on, con el teclado', (tester) async {
        try {
          await openScreen(
            tester,
            screens.firstWhere((s) => s.name == name),
            platform: platform,
            size: size,
            textScale: scale,
          );
          final button = find.widgetWithText(AppButton, label);
          // Sin teclado hay lugar para todo.
          expect(button.hitTestable(), findsOneWidget);
          // El campo donde se escribe se ve entero…
          expect(await auditKeyboard(tester, keyboard: keyboard), isEmpty);
          tester.view.viewInsets = FakeViewPadding(
            bottom: keyboard * tester.view.devicePixelRatio,
          );
          await tester.pumpAndSettle();
          if (fits) {
            // …y el botón también, sin bajar la hoja.
            expect(button.hitTestable(), findsOneWidget);
            expect(
              tester.getRect(button).bottom,
              lessThanOrEqualTo(size.height - keyboard),
            );
          } else {
            await tester.ensureVisible(button);
            await tester.pumpAndSettle();
            expect(button.hitTestable(), findsOneWidget);
          }
        } finally {
          resetPlatform();
        }
      });
    }
  }

  testWidgets('abierta de pie y con el teléfono acostado, manda el campo', (
    tester,
  ) async {
    try {
      await openScreen(
        tester,
        screens.firstWhere((s) => s.name == '69b-deuda-quien'),
        platform: TargetPlatform.iOS,
      );
      final button = find.widgetWithText(AppButton, 'Usar este nombre');
      final name = find.byType(EditableText).last;
      await tester.enterText(name, 'Mariana');
      tester.widget<EditableText>(name).focusNode.requestFocus();
      void keyboard(double height) => tester.view.viewInsets = FakeViewPadding(
        bottom: height * tester.view.devicePixelRatio,
      );
      keyboard(336);
      await tester.pumpAndSettle();
      expect(button.hitTestable(), findsOneWidget);

      // Al girar, el teclado se va y vuelve, y la cámara queda a un lado.
      keyboard(0);
      const sides = FakeViewPadding(left: 118, right: 118, bottom: 42);
      tester.view
        ..physicalSize = const Size(844, 390) * 2
        ..viewPadding = sides
        ..padding = sides;
      await tester.pumpAndSettle();
      keyboard(209);
      await tester.pumpAndSettle();
      final field = tester.getRect(name);
      expect(field.top, greaterThan(0));
      expect(field.bottom, lessThan(390 - 209));
      // Lo escrito sigue ahí, y el botón también, más abajo.
      expect(tester.widget<EditableText>(name).controller.text, 'Mariana');
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      expect(button.hitTestable(), findsOneWidget);
    } finally {
      resetPlatform();
    }
  });
}
