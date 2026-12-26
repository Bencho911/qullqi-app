import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/features/sharing/data/sharing_repositories.dart';
import 'package:inti/features/sharing/domain/sharing.dart';
import 'package:inti/features/sharing/presentation/widgets/person_avatar.dart';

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
    // Cada lado con su título: no hay que fijarse en una palabra chiquita.
    expect(find.text('Te deben'), findsOneWidget);
    expect(find.text('Debes'), findsOneWidget);
    expect(find.text('Casa y\u00A0Viaje a Cartagena'), findsOneWidget);
    expect(find.text('2 pendientes'), findsOneWidget);
    expect(
      find.text(r'Llevan $2.100.000 para Viaje a San Andrés'),
      findsOneWidget,
    );
    // Una sola vez: qué no hace Inti.
    expect(find.textContaining('no mueve la plata'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('con muchas cuentas, lo que debes no queda escondido', (
    tester,
  ) async {
    await openRoute(
      tester,
      Routes.sharingHub,
      size: const Size(390, 2400),
      overrides: [
        FixedGroups().asOverride,
        TestDebts(
          initial: [
            for (var i = 0; i < 7; i++)
              PersonDebt(
                id: 'd$i',
                person: 'Persona ${i + 1}',
                amount: 100000 - i,
                direction: DebtDirection.theyOweMe,
                concept: '',
                date: testNow,
              ),
            PersonDebt(
              id: 'mia',
              person: 'Marta',
              amount: 2000,
              direction: DebtDirection.iOwe,
              concept: 'Pasaje',
              date: testNow,
            ),
          ],
        ).asOverride,
      ],
    );
    expect(find.text('Persona 4'), findsOneWidget);
    expect(find.text('Persona 5'), findsNothing);
    expect(find.text('Y 3 más entre tus grupos y tus deudas.'), findsOneWidget);
    // Es la más pequeña de todas, pero es la única que hay que pagar.
    expect(find.text('Debes'), findsOneWidget);
    expect(find.text('Marta'), findsOneWidget);
    expect(find.text(r'$2.000'), findsOneWidget);
  });

  testWidgets('si te deben lo mismo que debes no muestra un cero', (
    tester,
  ) async {
    PersonDebt debt(String person, DebtDirection side) => PersonDebt(
      id: person,
      person: person,
      amount: 40000,
      direction: side,
      concept: '',
      date: testNow,
    );
    await openRoute(
      tester,
      Routes.sharingHub,
      overrides: [
        FixedGroups().asOverride,
        TestDebts(
          initial: [
            debt('Marta', DebtDirection.theyOweMe),
            debt('Beto', DebtDirection.iOwe),
          ],
        ).asOverride,
      ],
    );
    expect(find.text('Quedas en cero'), findsOneWidget);
    expect(find.text(r'Te deben $40.000 y debes lo mismo.'), findsOneWidget);
    expect(find.text('Estás a mano'), findsNothing);
    expect(find.text('Marta'), findsNWidgets(2));
  });

  testWidgets('cada cuenta lleva a donde se resuelve', (tester) async {
    await openRoute(tester, Routes.sharingHub);
    await tapText(tester, 'Viaje a Cartagena');
    expect(find.text('Quién le debe a quién'), findsOneWidget);
    await goBack(tester);
    await tapText(tester, 'Andrés', index: 1);
    expect(find.text('Anotar deuda'), findsOneWidget);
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
    await tapText(tester, 'Crear grupo');
    expect(find.text('Grupo nuevo'), findsWidgets);
  });

  testWidgets('si fallan las metas no dice lo de quien no tiene ninguna', (
    tester,
  ) async {
    final goals = Failing()..fail();
    final container = await openRoute(
      tester,
      Routes.sharingHub,
      overrides: [
        sharedGoalsProvider.overrideWith(
          (_) => goals.watch(FixedGoals(const []).watch()),
        ),
      ],
    );
    expect(find.text('En total debes'), findsOneWidget);
    expect(find.text('Ahorrar entre varias personas'), findsNothing);
    // Tocar la fila las vuelve a pedir.
    goals.repair();
    await tapText(tester, 'No pudimos cargarlas. Toca para reintentar');
    expect(find.text('Ahorren para algo juntos'), findsOneWidget);
    container.read(routerProvider).pop();
    await tester.pumpAndSettle();
    expect(find.text('Ahorrar entre varias personas'), findsOneWidget);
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
    expect(find.text('Te deben'), findsNothing);
    expect(find.text('Debes'), findsNothing);
    expect(find.text('Nada pendiente'), findsOneWidget);
  });

  testWidgets('a mano, cada persona sale una sola vez', (tester) async {
    PersonDebt paid(String person) => PersonDebt(
      id: person,
      person: person,
      amount: 5000,
      direction: DebtDirection.iOwe,
      concept: '',
      date: testNow,
      settledOn: testNow,
    );
    await openRoute(
      tester,
      Routes.sharingHub,
      overrides: [
        FixedGroups().asOverride,
        TestDebts(initial: [paid('Andrés'), paid('andres'), paid('Marta')])
            .asOverride,
      ],
    );
    expect(find.text('Estás a mano'), findsOneWidget);
    expect(find.byType(PersonAvatar), findsNWidgets(2));
    expect(find.text('Andrés'), findsOneWidget);
    expect(find.text('andres'), findsNothing);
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
