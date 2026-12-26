import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/dev/gallery_page.dart';
import 'package:inti/core/widgets/widgets.dart';

import '../helpers/actions.dart';
import '../helpers/audit.dart';
import '../helpers/pump.dart';

Future<void> pumpGallery(
  WidgetTester tester, {
  ThemeMode mode = ThemeMode.light,
  double textScale = 1,
  double height = 4200,
}) => pumpScreen(
  tester,
  const GalleryPage(),
  mode: mode,
  textScale: textScale,
  size: Size(390, height),
);

void main() {
  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('galería (${mode.name})', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpGallery(tester, mode: mode);
      await expectLater(
        find.byType(GalleryPage),
        matchesGoldenFile('goldens/gallery_${mode.name}.png'),
      );
      final problems = auditScreen(tester, truncation: true);
      expect(problems, isEmpty, reason: problems.join('\n'));
      await expectAccessible(tester);
      handle.dispose();
    });
  }

  testWidgets('con texto al 200 % nada se parte ni se corta', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpGallery(tester, textScale: 2, height: 8000);
    expect(tester.takeException(), isNull);
    final problems = auditScreen(tester, truncation: false);
    expect(problems, isEmpty, reason: problems.join('\n'));
    await expectLater(
      find.byType(GalleryPage),
      matchesGoldenFile('goldens/gallery_text200.png'),
    );
    handle.dispose();
  });

  testWidgets('el teclado escribe, borra y suma billetes', (tester) async {
    await pumpGallery(tester);
    String digits() =>
        tester.widget<AmountDisplay>(find.byType(AmountDisplay)).digits;
    expect(digits(), '85400');
    await tapNamed(tester, RegExp('^Borrar último dígito'));
    expect(digits(), '8540');
    await tapNamed(tester, 'Tres ceros');
    expect(digits(), '8540000');
    await tapNamed(tester, 'Sumar 50.000 pesos');
    expect(digits(), '8590000');
  });

  testWidgets('dos teclas en el mismo cuadro no se pierden', (tester) async {
    await pumpGallery(tester);
    Finder key(String k) =>
        find.descendant(of: find.byType(NumberPad), matching: find.text(k));
    // Sin dibujar entre una y otra, como en un teléfono lento.
    await tester.tap(key('5'));
    await tester.tap(key('3'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<AmountDisplay>(find.byType(AmountDisplay)).digits,
      '8540053',
    );
  });

  testWidgets('el botón muestra el avance y luego el aviso, que se va solo', (
    tester,
  ) async {
    await pumpGallery(tester);
    await tester.tap(find.text('Guardar gasto'));
    await tester.pump();
    expect(find.text('Guardando…'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1100));
    await tester.pump();
    expect(find.text('Gasto guardado'), findsOneWidget);
    // Un aviso con botón no puede quedarse tapando la pantalla.
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 11));
    await tester.pumpAndSettle();
    expect(find.text('Gasto guardado'), findsNothing);
  });
}
