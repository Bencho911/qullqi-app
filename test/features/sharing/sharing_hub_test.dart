import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/routes.dart';

import '../../helpers/actions.dart';
import '../../helpers/pump.dart';
import 'helpers.dart';

void main() {
  testWidgets('dice cuánto debes en total y con quién', (tester) async {
    final handle = tester.ensureSemantics();
    await openRoute(tester, Routes.sharingHub);
    expect(find.text('En total debes'), findsOneWidget);
    expect(semanticsLabel('115.000 pesos'), findsOneWidget);
    expect(find.text(r'Te deben $75.000 y debes $190.000.'), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        'Viaje a Cartagena. Debes 160.000 pesos. Con Laura',
      ),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(
        'Andrés. Te debe 45.000 pesos. Almuerzo del viernes',
      ),
      findsOneWidget,
    );
    expect(find.text('2 grupos'), findsOneWidget);
    expect(find.text('2 pendientes'), findsOneWidget);
    expect(
      find.text(r'Llevan $2.100.000 para Viaje a San Andrés'),
      findsOneWidget,
    );
    // Una sola vez: qué no hace Inti.
    expect(find.textContaining('no mueve la plata'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('cada cuenta lleva a donde se resuelve', (tester) async {
    await openRoute(tester, Routes.sharingHub);
    await tapText(tester, 'Viaje a Cartagena');
    expect(find.text('Quién le debe a quién'), findsOneWidget);
    await goBack(tester);
    await tapText(tester, 'Andrés', index: 1);
    expect(find.text('Anotar una deuda'), findsOneWidget);
    await goBack(tester);
    await tapText(tester, 'Dividir una cuenta');
    expect(find.text('Cada persona pone'), findsOneWidget);
    // Se abrió como tarea: se cierra con X.
    await closeTask(tester);
    await tapText(tester, 'Metas compartidas');
    expect(find.text('Crear meta compartida'), findsOneWidget);
  });

  testWidgets('si falla una fuente no muestra una cifra a medias', (
    tester,
  ) async {
    final groups = BrokenGroups(expensesFail: true);
    await openRoute(tester, Routes.sharingHub, overrides: [groups.asOverride]);
    expect(find.text('No pudimos cargar lo que compartes'), findsOneWidget);
    expect(find.textContaining(r'$'), findsNothing);
    groups.repair();
    await tapText(tester, 'Reintentar');
    expect(find.text('En total debes'), findsOneWidget);
  });

  testWidgets('sin nada anotado explica para qué sirve', (tester) async {
    await openRoute(
      tester,
      Routes.sharingHub,
      overrides: [
        FixedGroups().asOverride,
        TestDebts(initial: const []).asOverride,
        FixedGoals(const []).asOverride,
      ],
    );
    expect(find.text('Cuentas claras con tu gente'), findsOneWidget);
    expect(find.text('Dividir una cuenta'), findsOneWidget);
    await tapText(tester, 'Crear un grupo');
    expect(find.text('Grupo nuevo'), findsWidgets);
  });

  testWidgets('a mano con todos lo dice, sin un cero gigante', (tester) async {
    final container = await openRoute(tester, Routes.group('g-casa'));
    await tapText(tester, 'Quedar a mano');
    await tapText(tester, 'Ya me pagó');
    await goTo(tester, container, Routes.group('g-viaje'));
    await tapText(tester, 'Quedar a mano');
    await tapText(tester, 'Anotar 2 pagos');
    await goTo(tester, container, Routes.personDebts);
    await tapText(tester, 'Andrés');
    await tapText(tester, 'Ya me pagó');
    await tapText(tester, 'Laura');
    await tapText(tester, 'Ya le pagué');
    await goTo(tester, container, Routes.sharingHub);
    expect(find.text('Estás a mano'), findsOneWidget);
    expect(find.text('Para quedar a mano'), findsNothing);
    expect(find.text('Nada pendiente'), findsOneWidget);
  });

  testWidgets('desde el botón "+" se divide una cuenta y se vuelve', (
    tester,
  ) async {
    await pumpApp(tester);
    await tapNamed(tester, 'Registrar o mover plata');
    await tapText(tester, 'Dividir una cuenta');
    expect(find.text('Cada persona pone'), findsOneWidget);
    await closeTask(tester);
    expect(find.text('Cada persona pone'), findsNothing);
  });

  testWidgets('desde las metas de Planes se llega a las compartidas', (
    tester,
  ) async {
    await openRoute(tester, Routes.goals);
    await tapText(tester, 'Metas compartidas');
    expect(find.text('Crear meta compartida'), findsOneWidget);
  });
}
