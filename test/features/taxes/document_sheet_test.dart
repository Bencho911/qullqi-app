import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/widgets/widgets.dart';

import '../../helpers/actions.dart';
import '../../helpers/screens.dart';

/// Las hojas donde se escribe algo dejan su botón encima del teclado, aunque
/// salga un aviso.
void main() {
  /// Abre [route], toca lo que dice [open] y sube el teclado.
  Future<void> openSheet(
    WidgetTester tester,
    String route,
    String open, {
    required Size size,
    required double keyboard,
    TargetPlatform platform = TargetPlatform.android,
    double textScale = 1,
  }) async {
    await openScreen(
      tester,
      AppScreen('hoja', route),
      size: size,
      platform: platform,
      textScale: textScale,
    );
    await scrollTo(tester, find.text(open));
    await tapText(tester, open);
    tester.view.viewInsets = FakeViewPadding(
      bottom: keyboard * tester.view.devicePixelRatio,
    );
    await tester.pumpAndSettle();
  }

  /// Se puede tocar y termina antes del teclado.
  void expectReachable(WidgetTester tester, String button, double above) {
    final f = find.widgetWithText(AppButton, button);
    expect(f.hitTestable(), findsOneWidget, reason: '«$button» está tapado');
    expect(tester.getRect(f).bottom, lessThanOrEqualTo(above));
  }

  for (final (phone, size, keyboard, platform, textScale) in [
    ('390 × 844', const Size(390, 844), 336.0, TargetPlatform.iOS, 1.0),
    ('360 × 640', const Size(360, 640), 270.0, TargetPlatform.android, 1.0),
    ('320 × 568', const Size(320, 568), 260.0, TargetPlatform.android, 1.0),
    (
      '390 × 844 al 200 %',
      const Size(390, 844),
      336.0,
      TargetPlatform.iOS,
      2.0,
    ),
  ]) {
    testWidgets('Tu documento en $phone: el aviso no esconde el botón', (
      tester,
    ) async {
      try {
        await openSheet(
          tester,
          Routes.taxes,
          'Agrega tu cédula o NIT',
          size: size,
          keyboard: keyboard,
          platform: platform,
          textScale: textScale,
        );
        expectReachable(tester, 'Ver mis fechas', size.height - keyboard);

        await tapText(tester, 'NIT');
        await writeIn(tester, 'Número de NIT', '8001972684');
        expect(
          find.text('El 4 parece el dígito de verificación'),
          findsOneWidget,
        );
        expectReachable(tester, 'Ver mis fechas', size.height - keyboard);
        expect(find.byType(EditableText).hitTestable(), findsOneWidget);
      } finally {
        resetPlatform();
      }
    });

    testWidgets('Invitar al contador en $phone: el botón está a la vista', (
      tester,
    ) async {
      try {
        await openSheet(
          tester,
          Routes.accountant,
          'Invitar a tu contador',
          size: size,
          keyboard: keyboard,
          platform: platform,
          textScale: textScale,
        );
        expectReachable(
          tester,
          'Invitar a ver el negocio',
          size.height - keyboard,
        );
      } finally {
        resetPlatform();
      }
    });
  }

  testWidgets('el aviso también se ve entero, con su salida', (tester) async {
    try {
      await openSheet(
        tester,
        Routes.taxes,
        'Agrega tu cédula o NIT',
        size: const Size(390, 844),
        keyboard: 336,
        platform: TargetPlatform.iOS,
      );
      await tapText(tester, 'NIT');
      await writeIn(tester, 'Número de NIT', '8001972684');
      final fix = find.widgetWithText(AppButton, 'Quitar el 4');
      expect(fix.hitTestable(), findsOneWidget);
      await tester.tap(fix);
      await tester.pumpAndSettle();
      expect(find.text('800197268'), findsOneWidget);
    } finally {
      resetPlatform();
    }
  });

  testWidgets('acostado y con el teclado, el alto es del campo', (
    tester,
  ) async {
    try {
      await openSheet(
        tester,
        Routes.taxes,
        'Agrega tu cédula o NIT',
        size: const Size(844, 390),
        keyboard: 200,
      );
      expect(find.byType(EditableText).hitTestable(), findsOneWidget);
      // El botón va al final de lo que se escribe, una sola vez.
      final button = find.widgetWithText(AppButton, 'Ver mis fechas');
      expect(button, findsOneWidget);
      expect(
        find.ancestor(of: button, matching: find.byType(SingleChildScrollView)),
        findsOneWidget,
      );
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      expect(button.hitTestable(), findsOneWidget);
    } finally {
      resetPlatform();
    }
  });
}

/// Baja por la página hasta [f], si todavía no se ha armado.
Future<void> scrollTo(WidgetTester tester, Finder f) async {
  if (f.evaluate().isNotEmpty) return;
  await tester.scrollUntilVisible(
    f,
    200,
    scrollable: find.byType(Scrollable).last,
  );
}
