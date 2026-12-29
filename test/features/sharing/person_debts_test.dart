import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/sharing/data/sharing_repositories.dart';
import 'package:inti/features/sharing/domain/sharing.dart';

import '../../helpers/actions.dart';
import '../../helpers/pump.dart';
import 'helpers.dart';

void main() {
  group('Deudas entre personas', () {
    testWidgets('separa lo que te deben, lo que debes y lo ya pagado', (
      tester,
    ) async {
      await openRoute(tester, Routes.personDebts);
      expect(find.text('En total te deben'), findsOneWidget);
      expect(semanticsLabel('15.000 pesos'), findsOneWidget);
      expect(find.text(r'Te deben $45.000 y debes $30.000.'), findsOneWidget);
      expect(find.text('Te deben'), findsOneWidget);
      expect(find.text('Debes'), findsOneWidget);
      expect(find.text('Ya pagadas'), findsOneWidget);
      expect(find.text('Almuerzo del viernes\n20 de octubre'), findsOneWidget);
      expect(find.text('Préstamo\nTe pagó el 12 de octubre'), findsOneWidget);
    });

    testWidgets('cada fila se oye completa y dice que tiene opciones', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await openRoute(tester, Routes.personDebts);
      expect(
        tester.getSemantics(
          find.bySemanticsLabel(
            'Andrés. Te debe 45.000 pesos. Almuerzo del viernes. 20 de '
            'octubre',
          ),
        ),
        matchesSemantics(
          isButton: true,
          hasEnabledState: true,
          isEnabled: true,
          isFocusable: true,
          hasTapAction: true,
          hasFocusAction: true,
          hint: 'Abre las opciones',
          label:
              'Andrés. Te debe 45.000 pesos. Almuerzo del viernes. 20 de '
              'octubre',
        ),
      );
      handle.dispose();
    });

    testWidgets('una ya pagada no dice que todavía te deben', (tester) async {
      final handle = tester.ensureSemantics();
      await openRoute(tester, Routes.personDebts);
      expect(
        find.bySemanticsLabel(
          'Juan Pérez. Te debía 150.000 pesos. Préstamo. Te pagó el 12 de '
          'octubre',
        ),
        findsOneWidget,
      );
      await tapText(tester, 'Juan Pérez');
      expect(
        find.text(
          'Préstamo, desde el 14 de septiembre. Te pagó el 12 de octubre.',
        ),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('todo pagado es buena noticia: el sol está arriba', (
      tester,
    ) async {
      await openRoute(tester, Routes.personDebts);
      await tapText(tester, 'Andrés');
      await tapText(tester, 'Ya me pagó');
      expect(find.byType(Landscape), findsNothing);
      await tapText(tester, 'Laura');
      await tapText(tester, 'Ya le pagué');
      expect(find.text('Estás a mano'), findsOneWidget);
      // De las deudas sueltas. En los grupos todavía hay cuentas pendientes, y
      // decir "no le debes a nadie" sería mentira.
      expect(find.text('No queda ninguna deuda pendiente.'), findsOneWidget);
      final art = tester.widget<Landscape>(find.byType(Landscape));
      expect(art.showSun, isTrue);
      expect(art.sunLevel, greaterThan(0.5));
    });

    testWidgets('marcar una deuda como pagada se puede deshacer', (
      tester,
    ) async {
      await openRoute(tester, Routes.personDebts);
      await tapText(tester, 'Andrés');
      await tapText(tester, 'Ya me pagó');
      expect(find.text(r'Andrés te pagó $45.000'), findsOneWidget);
      // En el grupo de la casa Laura sí te debe: aquí no se promete que no.
      expect(find.text('Aquí nadie te debe.'), findsOneWidget);
      await tapText(tester, 'Deshacer');
      expect(find.text('En total te deben'), findsOneWidget);
    });

    testWidgets('eliminar una deuda se puede deshacer', (tester) async {
      await openRoute(tester, Routes.personDebts);
      await tapText(tester, 'Laura');
      expect(find.text('Ya le pagué'), findsOneWidget);
      await tapText(tester, 'Eliminar deuda');
      expect(find.text('Eliminamos la deuda'), findsOneWidget);
      expect(find.text('Laura'), findsNothing);
      await tapText(tester, 'Deshacer');
      expect(find.text('Laura'), findsOneWidget);
      expect(find.text('Entradas al cine\n15 de octubre'), findsOneWidget);
    });

    testWidgets('si no se guarda, lo dice y la deuda sigue pendiente', (
      tester,
    ) async {
      await openRoute(
        tester,
        Routes.personDebts,
        overrides: [TestDebts(failing: true).asOverride],
      );
      await tapText(tester, 'Andrés');
      await tapText(tester, 'Ya me pagó');
      expect(
        find.text('No pudimos anotarlo. La deuda sigue pendiente.'),
        findsOneWidget,
      );
      expect(find.text('En total te deben'), findsOneWidget);
    });

    testWidgets('recordarle comparte un mensaje amable', (tester) async {
      final shared = SharedTexts();
      await openRoute(
        tester,
        Routes.personDebts,
        overrides: [shared.asOverride],
      );
      await tapText(tester, 'Andrés');
      await tapText(tester, 'Recordarle');
      expect(shared.sent.single, contains('cuando te quede fácil'));
    });

    testWidgets('una ya pagada puede volver a quedar pendiente', (
      tester,
    ) async {
      await openRoute(tester, Routes.personDebts);
      await tapText(tester, 'Juan Pérez');
      await tapText(tester, 'Todavía está pendiente');
      expect(find.text('Ya pagadas'), findsNothing);
      // El total de la sección aparece cuando hay más de una.
      expect(find.text(r'$195.000'), findsOneWidget);
      // Fue por error: vuelve con el día en que de verdad se pagó.
      await tapText(tester, 'Deshacer');
      expect(find.text('Ya pagadas'), findsOneWidget);
      expect(find.textContaining('Te pagó el 12 de octubre'), findsOneWidget);
    });

    testWidgets('sin deudas invita a anotar la primera', (tester) async {
      await openRoute(
        tester,
        Routes.personDebts,
        overrides: [TestDebts(initial: const []).asOverride],
      );
      expect(find.text('Que no se te olvide nadie'), findsOneWidget);
      await tapText(tester, 'Anotar deuda');
      expect(find.text('¿Cuánto te deben?'), findsOneWidget);
    });
  });

  group('Anotar una deuda', () {
    testWidgets('dice qué falta y la guarda del lado elegido', (tester) async {
      final container = await openRoute(tester, Routes.newDebt);
      await tapText(tester, 'Anotar deuda');
      expect(find.text('Escribe cuánto es.'), findsOneWidget);
      expect(
        find.text('Escribe un nombre de al menos 2 letras.'),
        findsOneWidget,
      );
      await tapText(tester, 'Debes');
      expect(find.text('¿A quién le debes?'), findsOneWidget);
      await typeAmount(tester, 80000);
      await tapText(tester, 'Escribe o elige');
      await writeIn(tester, 'Nombre', 'Mamá');
      await tapText(tester, 'Usar este nombre');
      await tapText(tester, 'Opcional');
      await tapText(tester, 'Mercado');
      await tapText(tester, 'Hoy');
      // El 3 del calendario, no el del teclado de atrás.
      await tapText(tester, '3', index: 1);
      await tapText(tester, 'Elegir fecha');
      expect(find.text('3 de octubre'), findsOneWidget);
      await tapText(tester, 'Anotar deuda');
      expect(
        find.text(r'Anotamos que le debes $80.000 a Mamá'),
        findsOneWidget,
      );
      final saved = container.read(personDebtsProvider).requireValue.first;
      expect(saved.direction, DebtDirection.iOwe);
      expect(saved.concept, 'Mercado');
      expect(saved.date, DateTime(2026, 10, 3));
    });

    testWidgets('no deja anotar una deuda contigo', (tester) async {
      await openRoute(tester, Routes.newDebt);
      await tapText(tester, 'Escribe o elige');
      await writeIn(tester, 'Nombre', 'yo');
      await tapText(tester, 'Usar este nombre');
      expect(
        find.text('Escribe el nombre de la otra persona.'),
        findsOneWidget,
      );
      // Cerrar la hoja lo conserva, y al anotar vuelve a decirlo.
      await closeSheet(tester);
      await typeAmount(tester, 5000);
      await tapText(tester, 'Anotar deuda');
      expect(
        find.text('Escribe el nombre de la otra persona.'),
        findsOneWidget,
      );
      expect(find.text('Deuda nueva'), findsNothing);
      expect(find.text('¿Quién te debe?'), findsOneWidget);
    });

    testWidgets('sugiere a quienes ya conoces', (tester) async {
      await openRoute(tester, Routes.newDebt);
      await tapText(tester, 'Escribe o elige');
      await tapText(tester, 'Andrés');
      expect(find.text('Andrés'), findsOneWidget);
      expect(find.text('Escribe o elige'), findsNothing);
    });

    testWidgets('lo escrito en una hoja no se pierde al cerrarla', (
      tester,
    ) async {
      await openRoute(tester, Routes.newDebt);
      await tapText(tester, 'Opcional');
      await writeIn(tester, 'Motivo', 'Boletas del concierto');
      await closeSheet(tester);
      expect(find.text('Boletas del concierto'), findsOneWidget);
      // Y con solo eso, salir pregunta antes.
      await closeTask(tester);
      expect(find.text('¿Descartar esta deuda?'), findsOneWidget);
    });
  });

  testWidgets('dos deudas seguidas quedan las dos, aunque tarde', (
    tester,
  ) async {
    final container = await pumpApp(
      tester,
      latency: const Duration(seconds: 6),
      settle: false,
    );
    await tester.pump(const Duration(seconds: 7));
    unawaited(container.read(routerProvider).push<void>(Routes.personDebts));
    await tester.pump();
    await tester.pump(const Duration(seconds: 7));
    Future<void> settle(String who, String how) async {
      for (final text in [who, how]) {
        await tester.tap(find.text(text).last);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await settle('Andrés', 'Ya me pagó');
    await settle('Laura', 'Ya le pagué');
    for (var i = 0; i < 9; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(
      container.read(personDebtsProvider).requireValue.every((d) => d.settled),
      isTrue,
    );
  });
}
