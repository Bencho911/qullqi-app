import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/business/presentation/widgets/totals.dart';

import '../../helpers/audit.dart';
import '../../helpers/screens.dart';

/// Con el teclado abierto manda el campo donde se escribe: el total y el botón
/// no lo pueden tapar.
void main() {
  const forms = {
    'Registrar factura': Routes.newInvoice,
    'Crear cotización': Routes.newQuote,
    'Crear factura mensual': Routes.newInvoiceTemplate,
    'Crear y compartir enlace': Routes.newPaymentLink,
    'Registrar pago pendiente': Routes.newBill,
  };
  const withTotal = [
    'Registrar factura',
    'Crear cotización',
    'Crear factura mensual',
  ];

  const tall = Size(390, 844);

  /// Abre [route] en un teléfono de [size] y corre [body]. La plataforma vuelve
  /// a su sitio aunque algo falle.
  Future<void> onPhone(
    WidgetTester tester,
    String route,
    Size size,
    Future<void> Function() body,
  ) async {
    try {
      await openScreen(tester, AppScreen('forma', route), size: size);
      await body();
    } finally {
      resetPlatform();
    }
  }

  void openKeyboard(WidgetTester tester, double height) =>
      tester.view.viewInsets = FakeViewPadding(
        bottom: height * tester.view.devicePixelRatio,
      );

  for (final (phone, size, keyboard) in [
    ('320 × 568', const Size(320, 568), 260.0),
    ('360 × 640', const Size(360, 640), 280.0),
    ('390 × 844', tall, 336.0),
  ]) {
    for (final MapEntry(key: button, value: route) in forms.entries) {
      testWidgets('$button en $phone: se ve cada campo y su error', (
        tester,
      ) async {
        await onPhone(tester, route, size, () async {
          expect(await auditKeyboard(tester, keyboard: keyboard), isEmpty);

          // Faltan datos: se ve cuál es y qué le pasa, no solo el campo.
          await tester.tap(find.widgetWithText(AppButton, button).last);
          await tester.pumpAndSettle();
          openKeyboard(tester, keyboard);
          await tester.pumpAndSettle();
          await tester.pump(const Duration(milliseconds: 400));
          await tester.pumpAndSettle();
          final error = tester.getRect(
            find
                .byWidgetPredicate((w) => w is FieldMessage && w.error != null)
                .first,
          );
          final bar = find.byType(ActionBar).evaluate().isEmpty
              ? size.height - keyboard
              : tester.getRect(find.byType(ActionBar).last).top;
          final title = tester.getRect(find.byType(AppBar)).top;
          expect(error.top, greaterThan(title));
          expect(error.bottom, lessThanOrEqualTo(bar));
        });
      });
    }
  }

  group('El total', () {
    for (final button in withTotal) {
      testWidgets('$button: en un teléfono bajo le deja el alto al campo', (
        tester,
      ) async {
        const size = Size(360, 640);
        await onPhone(tester, forms[button]!, size, () async {
          double total() => tester.getSize(find.byType(TotalNote)).height;
          expect(total(), greaterThan(30));
          openKeyboard(tester, 270);
          await tester.pumpAndSettle();
          expect(total(), 0);
          // Y el botón sigue a la mano, encima del teclado.
          final primary = tester.getRect(
            find.widgetWithText(AppButton, button),
          );
          expect(primary.bottom, lessThanOrEqualTo(640 - 270));
        });
      });
    }

    testWidgets('en uno alto sigue a la vista con el teclado abierto', (
      tester,
    ) async {
      await onPhone(tester, Routes.newInvoice, tall, () async {
        openKeyboard(tester, 336);
        await tester.pumpAndSettle();
        final total = tester.getRect(find.byType(TotalNote));
        expect(total.height, greaterThan(30));
        expect(total.bottom, lessThan(844 - 336));
      });
    });

    testWidgets('no repite la línea que ya trae el pie', (tester) async {
      await onPhone(tester, Routes.newInvoice, tall, () async {
        expect(
          find.descendant(
            of: find.byType(ActionBar),
            matching: find.byType(Divider),
          ),
          findsNothing,
        );
      });
    });
  });
}
