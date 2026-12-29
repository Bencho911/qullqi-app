import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/features/business/presentation/widgets/due_landscape.dart';

import '../../helpers/pump.dart';
import 'support.dart';

/// Lo vencido es lo que hay que resolver: en el paisaje siempre dice de quién
/// es, aunque su bloque sea el más bajo.
void main() {
  DueItem item(String name, int amount, int days) => (
    name: name,
    amount: amount,
    due: DateTime(testNow.year, testNow.month, testNow.day + days),
  );
  final next = item('Estudio Alameda S.A.S.', 1785000, 4);

  Future<void> draw(
    WidgetTester tester,
    List<DueItem> items, {
    double width = 390,
    double textScale = 1,
  }) => pumpScreen(
    tester,
    Material(
      child: Align(
        alignment: Alignment.topCenter,
        child: DueLandscape(items: items, now: testNow),
      ),
    ),
    size: Size(width, 844),
    textScale: textScale,
  );

  Finder named(String name) =>
      find.descendant(of: find.byType(DueLandscape), matching: find.text(name));

  Color colorOf(WidgetTester tester, String name) =>
      tester.widget<Text>(named(name)).style!.color!;

  testWidgets('en Proveedores, el rojo dice quién es', (tester) async {
    await openRoute(tester, Routes.bills, size: phone);
    expect(named('Papelería El Norte'), findsOneWidget);
    expect(named('Diseño Gráfico Andino'), findsOneWidget);
  });

  testWidgets('en Facturas, también en un teléfono angosto', (tester) async {
    await openRoute(tester, Routes.invoices, size: const Size(320, 568));
    expect(named('Café Origen'), findsOneWidget);
  });

  testWidgets('adentro si cabe; si no, encima y en rojo', (tester) async {
    final late = item('Café Origen S.A.S.', 1071000, -4);
    await draw(tester, [late, next]);
    final context = tester.element(find.byType(DueLandscape));
    final danger = context.colors.danger;
    expect(colorOf(tester, 'Café Origen'), isNot(danger));

    // En un bloque bajo no cabe ni de alto.
    await draw(tester, [item('Café Origen S.A.S.', 60000, -4), next]);
    expect(colorOf(tester, 'Café Origen'), danger);
    expect(colorOf(tester, 'Estudio Alameda'), isNot(danger));
  });

  testWidgets('un nombre largo sube por encima del sol y queda entero', (
    tester,
  ) async {
    const long = 'Comercializadora Internacional del Caribe';
    for (final width in [320.0, 390.0]) {
      await draw(tester, [item(long, 20000, -2), next], width: width);
      expect(named(long), findsOneWidget);
      final box = tester.getRect(named(long));
      expect(box.right, lessThanOrEqualTo(width));
      expect(
        box.top,
        greaterThanOrEqualTo(tester.getRect(find.byType(DueLandscape)).top),
      );
    }
  });

  testWidgets('con letra grande también', (tester) async {
    await draw(
      tester,
      [item('Papelería El Norte', 180000, -3), next],
      width: 360,
      textScale: 2,
    );
    expect(named('Papelería El Norte'), findsOneWidget);
    // Si no cabe entero ni así, quedan las palabras que dicen quién es.
    await draw(
      tester,
      [item('Comercializadora Internacional del Caribe', 20000, -2), next],
      width: 360,
      textScale: 2,
    );
    expect(named('Comercializadora'), findsOneWidget);
  });

  testWidgets('si vencen varias el mismo día, dice la mayor y cuántas más', (
    tester,
  ) async {
    await draw(tester, [
      item('Tienda Ruda', 100000, -4),
      item('Café Origen S.A.S.', 300000, -4),
      item('Studio Norte', 90000, -4),
      next,
    ]);
    expect(named('Café Origen y 2 más'), findsOneWidget);
  });

  testWidgets('dos nombres nunca quedan encimados', (tester) async {
    await draw(tester, [
      for (var i = 0; i < 9; i++)
        item('Proveedor número $i', 90000 + i * 7000, i * 4 - 30),
      next,
    ]);
    final boxes = [
      for (final e
          in find
              .descendant(
                of: find.byType(DueLandscape),
                matching: find.textContaining('Proveedor'),
              )
              .evaluate())
        tester.getRect(find.byWidget(e.widget)),
    ];
    expect(boxes, isNotEmpty);
    for (final (i, a) in boxes.indexed) {
      for (final b in boxes.skip(i + 1)) {
        expect(a.overlaps(b), isFalse, reason: '$a con $b');
      }
    }
  });
}
