import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/sharing/data/sharing_repositories.dart';
import 'package:inti/features/sharing/presentation/split_bill_page.dart';

import '../../helpers/actions.dart';
import '../../helpers/pump.dart';
import 'helpers.dart';

/// Una cuenta de 300.000 con propina del 10 % entre cuatro.
Future<void> _dinner(WidgetTester tester) async {
  await typeAmount(tester, 300000);
  await tapText(tester, '10 %');
  await tapNamed(tester, 'Una persona más');
  await tapNamed(tester, 'Una persona más');
}

void main() {
  group('Dividir una cuenta', () {
    testWidgets('muestra al instante cuánto pone cada persona', (tester) async {
      await openRoute(tester, Routes.splitBill);
      await _dinner(tester);
      expect(semanticsLabel('82.500 pesos'), findsOneWidget);
      expect(find.text(r'Con $30.000 de propina, entre 4.'), findsOneWidget);
      // Menos de dos personas no es dividir.
      for (var i = 0; i < 2; i++) {
        await tapNamed(tester, 'Una persona menos');
      }
      final less = tester.widget<CircleButton>(
        find.ancestor(
          of: find.byTooltip('Una persona menos'),
          matching: find.byType(CircleButton),
        ),
      );
      expect(less.onTap, isNull);
    });

    testWidgets('el lector oye la cuenta y el resultado una sola vez', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await openRoute(tester, Routes.splitBill);
      await typeAmount(tester, 185300);
      const said = 'La cuenta: 185.300 pesos. Cada persona pone 92.650 pesos';
      expect(
        tester.getSemantics(find.bySemanticsLabel(said)),
        isSemantics(isLiveRegion: true),
      );
      // Antes seguían "Cada persona pone", "92.650 pesos" y "Entre 2 personas".
      final spoken = <String>[];
      void walk(SemanticsNode node) {
        spoken.add(node.label);
        node.visitChildren((child) {
          walk(child);
          return true;
        });
      }

      walk(tester.semantics.find(find.byType(SplitBillPage)));
      expect(
        spoken.where((s) => s.contains('92.650') || s.contains('Entre 2 ')),
        [said],
      );
      handle.dispose();
    });

    testWidgets('comparte el resultado y ya no pregunta al salir', (
      tester,
    ) async {
      final shared = SharedTexts();
      await openRoute(tester, Routes.splitBill, overrides: [shared.asOverride]);
      await _dinner(tester);
      await tapText(tester, 'Compartir');
      expect(
        shared.sent.single,
        r'La cuenta fue de $300.000 y con propina del 10 % queda en $330.000. '
        r'Entre 4, cada persona pone $82.500.',
      );
      await closeTask(tester);
      expect(find.text('Dividir una cuenta'), findsNothing);
    });

    testWidgets('salir sin compartir ni anotar pregunta antes', (tester) async {
      await openRoute(tester, Routes.splitBill);
      await typeAmount(tester, 5000);
      await closeTask(tester);
      expect(find.text('¿Salir sin anotar nada?'), findsOneWidget);
    });

    testWidgets('sin valor no se puede anotar', (tester) async {
      await openRoute(tester, Routes.splitBill);
      await tapText(tester, 'Anotar quién me debe');
      expect(find.text('Escribe cuánto fue la cuenta.'), findsOneWidget);
      expect(find.text('¿Quiénes te deben?'), findsNothing);
    });

    testWidgets('anota lo que te debe cada quien', (tester) async {
      await openRoute(tester, Routes.splitBill);
      await _dinner(tester);
      await tapText(tester, 'Anotar quién me debe');
      await tapText(tester, 'Anotar deudas');
      expect(find.text('Agrega al menos a una persona.'), findsOneWidget);
      await writeIn(tester, 'Personas', 'Sara');
      await writeIn(tester, '¿De qué fue la cuenta? (opcional)', 'Cena');
      await tapText(tester, 'Anotar 1 deuda');
      expect(find.text(r'Anotamos que Sara te debe $82.500'), findsOneWidget);
      expect(find.text('Sara'), findsOneWidget);
      expect(find.text('Cena\nHoy'), findsOneWidget);
    });

    testWidgets('más nombres que personas agrega personas', (tester) async {
      await openRoute(tester, Routes.splitBill);
      await typeAmount(tester, 90000);
      expect(semanticsLabel('45.000 pesos'), findsOneWidget);
      await tapText(tester, 'Anotar quién me debe');
      await tapText(tester, 'Laura');
      await tapText(tester, 'Andrés');
      expect(
        find.text(r'Si pagaste tú, cada persona te debe $30.000.'),
        findsOneWidget,
      );
      // Cerrar la hoja no borra los nombres.
      await closeSheet(tester);
      expect(semanticsLabel('30.000 pesos'), findsOneWidget);
      await tapText(tester, 'Anotar quién me debe');
      expect(find.text('Anotar 2 deudas'), findsOneWidget);
    });

    testWidgets('si falla no queda ninguna, y reintentar no las repite', (
      tester,
    ) async {
      final debts = TestDebts(failing: true);
      final container = await openRoute(
        tester,
        Routes.splitBill,
        overrides: [debts.asOverride],
      );
      await typeAmount(tester, 400000);
      await tapText(tester, 'Anotar quién me debe');
      for (final name in ['Ana', 'Beto', 'Caro']) {
        await writeIn(tester, 'Personas', name);
        await tapNamed(tester, 'Agregar a $name');
      }
      await tapText(tester, 'Anotar 3 deudas');
      expect(
        find.text(
          'No pudimos anotar las deudas. Lo que escribiste sigue aquí.',
        ),
        findsOneWidget,
      );
      List<String> people() => [
        for (final d in container.read(personDebtsProvider).requireValue)
          if (d.concept == 'Cuenta compartida') d.person,
      ];
      // Antes se guardaban de a una: quedaba Ana, y al reintentar "Ana, Ana,
      // Beto".
      expect(people(), isEmpty);
      expect(debts.addedOneByOne, 0);

      debts.failing = false;
      await tapText(tester, 'Anotar quién me debe');
      // Los nombres siguen ahí.
      await tapText(tester, 'Anotar 3 deudas');
      expect(find.text(r'Anotamos 3 deudas de $100.000'), findsOneWidget);
      expect(people(), ['Ana', 'Beto', 'Caro']);
    });
  });
}
