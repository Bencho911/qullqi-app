import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/sharing/data/sharing_repositories.dart';
import 'package:inti/features/sharing/domain/sharing.dart';

import '../../helpers/actions.dart';
import '../../helpers/pump.dart';
import 'helpers.dart';

/// Hasta la hoja que pregunta a quién agregar.
Future<void> _openAddPerson(WidgetTester tester, String group) async {
  await tapNamed(tester, 'Opciones de $group');
  await tapText(tester, 'Personas del grupo');
  await tapText(tester, 'Agregar a alguien');
}

/// Saca a alguien del grupo y deja ir el aviso.
Future<void> _remove(
  WidgetTester tester,
  String name, {
  required String from,
}) async {
  await tapNamed(tester, 'Opciones de $from');
  await tapText(tester, 'Personas del grupo');
  await tapNamed(tester, 'Sacar a $name');
  await tapText(tester, 'Sacar a $name');
  expect(find.text('Sacamos a $name de $from'), findsOneWidget);
}

void main() {
  group('Lista de grupos', () {
    testWidgets('dice cuánto te deben o debes en cada uno', (tester) async {
      final handle = tester.ensureSemantics();
      await openRoute(tester, Routes.groups);
      // Cómo vas entre todos es lo que se vino a ver: va arriba, en grande.
      expect(find.text('En tus grupos debes'), findsOneWidget);
      expect(headline('130.000 pesos'), findsOneWidget);
      expect(find.text(r'Te deben $30.000 y debes $160.000.'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Casa. Laura y\u00A0tú. Te deben 30.000 pesos'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(RegExp('^Viaje a Cartagena.*Debes 160.000')),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('a mano en todos lo dice con el sol arriba, sin un cero', (
      tester,
    ) async {
      await openRoute(
        tester,
        Routes.groups,
        overrides: [
          FixedGroups(
            groups: [
              for (final name in ['Casa', 'Oficina'])
                SharedGroup(
                  id: name,
                  name: name,
                  kind: GroupKind.home,
                  members: const [
                    Person(id: meId, name: 'Tú'),
                    Person(id: 'l', name: 'Laura'),
                  ],
                  createdAt: testNow,
                ),
            ],
          ).asOverride,
        ],
      );
      expect(find.text('Estás a mano'), findsOneWidget);
      // Solo de los grupos: por fuera de ellos sí hay deudas.
      expect(find.text('En ninguno te deben ni debes.'), findsOneWidget);
      expect(find.byType(Landscape), findsOneWidget);
      expect(find.textContaining(r'$0'), findsNothing);
      expect(find.text('A mano'), findsNWidgets(2));
    });

    testWidgets('sin grupos invita a crear el primero', (tester) async {
      await openRoute(
        tester,
        Routes.groups,
        overrides: [FixedGroups().asOverride],
      );
      expect(find.text('Comparte gastos con alguien'), findsOneWidget);
      await tapText(tester, 'Crear grupo');
      expect(find.text('Grupo nuevo'), findsWidgets);
    });

    testWidgets('si falla la carga, se reintenta y aparecen', (tester) async {
      final groups = BrokenGroups(expensesFail: true);
      await openRoute(tester, Routes.groups, overrides: [groups.asOverride]);
      // Sin los gastos no se inventa que están a mano.
      expect(find.text('No pudimos cargar tus grupos'), findsOneWidget);
      expect(find.text('A mano'), findsNothing);
      groups.repair();
      await tapText(tester, 'Reintentar');
      expect(find.text('Casa'), findsOneWidget);
    });
  });

  group('Detalle de un grupo', () {
    testWidgets('dice cómo vas y quién le debe a quién', (tester) async {
      final handle = tester.ensureSemantics();
      await openRoute(tester, Routes.group('g-viaje'));
      expect(find.text('En Viaje a Cartagena debes'), findsOneWidget);
      expect(semanticsLabel('160.000 pesos'), findsOneWidget);
      expect(find.text(r'Andrés le debe $370.000 a Laura'), findsOneWidget);
      expect(find.text(r'Le debes $160.000 a Laura'), findsOneWidget);
      // El dibujo se puede oír: cómo va cada persona.
      expect(
        find.bySemanticsLabel(
          'Cómo va cada persona. Tú: debes 160.000 pesos. Laura: le deben '
          '530.000 pesos. Andrés: debe 370.000 pesos',
        ),
        findsOneWidget,
      );
      expect(find.text('Hotel'), findsOneWidget);
      expect(find.text('Pagó Laura, 18 de octubre'), findsOneWidget);
      expect(find.text('Pagaste tú, 22 de octubre'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('entre dos, el lector no oye lo mismo varias veces', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await openRoute(tester, Routes.group('g-casa'));
      // La cifra y la fila ya dicen cómo va cada quien: el dibujo no lo repite.
      expect(find.bySemanticsLabel(RegExp('Cómo va cada')), findsNothing);
      expect(
        find.bySemanticsLabel('Laura te debe 30.000 pesos'),
        findsOneWidget,
      );
      await tapText(tester, 'Quedar a mano');
      await tapText(tester, 'Ya me pagó');
      // "Casa" se oye como título de la pantalla, no otra vez sobre la frase.
      expect(find.text('Están a mano'), findsOneWidget);
      expect(find.bySemanticsLabel('Casa'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('quedar a mano muestra lo que se anota, y se deshace', (
      tester,
    ) async {
      await openRoute(tester, Routes.group('g-casa'));
      await tapText(tester, 'Quedar a mano');
      // Antes de guardar se ve cómo queda.
      expect(find.text('Laura te pagó'), findsOneWidget);
      await tapText(tester, 'Ya me pagó');
      expect(find.text('Quedaron a mano en Casa'), findsOneWidget);
      expect(find.text('Están a mano'), findsOneWidget);
      expect(find.text('Gastos y pagos'), findsOneWidget);
      expect(find.text(r'Laura te debe $30.000'), findsNothing);
      await tapText(tester, 'Deshacer');
      expect(find.text(r'Laura te debe $30.000'), findsOneWidget);
      expect(find.text('Laura te pagó'), findsNothing);
    });

    testWidgets('eliminar un pago anotado se puede deshacer', (tester) async {
      await openRoute(tester, Routes.group('g-casa'));
      await tapText(tester, 'Quedar a mano');
      await tapText(tester, 'Ya me pagó');
      await tapText(tester, 'Laura te pagó');
      expect(
        find.text(
          'Lo anotaste hoy para quedar a mano. Si lo eliminas, vuelve a '
          'deberse.',
        ),
        findsOneWidget,
      );
      await tapText(tester, 'Eliminar pago');
      expect(find.text(r'Laura te debe $30.000'), findsOneWidget);
      await tapText(tester, 'Deshacer');
      expect(find.text('Laura te pagó'), findsOneWidget);
      expect(find.text('Están a mano'), findsOneWidget);
    });

    testWidgets('con varios pagos se marcan los que ya se hicieron', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await openRoute(tester, Routes.group('g-viaje'));
      await tapText(tester, 'Quedar a mano');
      expect(find.text('Anotar 2 pagos'), findsOneWidget);
      // Se oye entero, con la cifra como se dice y si está marcado.
      expect(
        tester.getSemantics(
          find.bySemanticsLabel('Andrés le pagó 370.000 pesos a Laura'),
        ),
        isSemantics(isChecked: true, hasTapAction: true),
      );
      await tapText(tester, 'Andrés le pagó a Laura');
      expect(
        tester.getSemantics(
          find.bySemanticsLabel('Andrés le pagó 370.000 pesos a Laura'),
        ),
        isSemantics(isChecked: false, hasTapAction: true),
      );
      handle.dispose();
      await tapText(tester, 'Anotar 1 pago');
      expect(find.text(r'Le pagaste $160.000 a Laura'), findsOneWidget);
      expect(find.text('Estás a mano'), findsOneWidget);
      expect(find.text(r'Andrés le debe $370.000 a Laura'), findsOneWidget);
    });

    testWidgets('sin marcar ninguno dice qué falta', (tester) async {
      await openRoute(tester, Routes.group('g-viaje'));
      await tapText(tester, 'Quedar a mano');
      await tapText(tester, 'Andrés le pagó a Laura');
      await tapText(tester, 'Le pagaste a Laura');
      await tapText(tester, 'Anotar pagos');
      expect(find.text('Marca al menos un pago.'), findsOneWidget);
    });

    testWidgets('si el pago no se guarda, lo dice y no cambia nada', (
      tester,
    ) async {
      final groups = TestGroups()..failing = true;
      await openRoute(
        tester,
        Routes.group('g-casa'),
        overrides: [groups.asOverride],
      );
      await tapText(tester, 'Quedar a mano');
      await tapText(tester, 'Ya me pagó');
      expect(
        find.text(
          'No pudimos anotar el pago. Las cuentas siguen como estaban.',
        ),
        findsOneWidget,
      );
      expect(find.text(r'Laura te debe $30.000'), findsOneWidget);
    });

    testWidgets('recordarle comparte un mensaje amable', (tester) async {
      final shared = SharedTexts();
      await openRoute(
        tester,
        Routes.group('g-casa'),
        overrides: [shared.asOverride],
      );
      await tapText(tester, r'Laura te debe $30.000');
      await tapText(tester, 'Recordarle');
      expect(shared.sent.single, startsWith('Hola, Laura. Hice las cuentas'));
      expect(shared.sent.single, contains(r'$30.000'));
    });

    testWidgets('a quien le debes no se le recuerda', (tester) async {
      await openRoute(tester, Routes.group('g-viaje'));
      await tapText(tester, r'Le debes $160.000 a Laura');
      expect(find.text('Ya le pagué'), findsOneWidget);
      expect(find.text('Recordarle'), findsNothing);
    });

    testWidgets('eliminar un gasto se puede deshacer', (tester) async {
      await openRoute(tester, Routes.group('g-viaje'));
      await tapText(tester, 'Hotel');
      expect(find.text('Te toca a ti'), findsOneWidget);
      expect(find.text('Le toca a Andrés'), findsOneWidget);
      await tapText(tester, 'Eliminar gasto');
      expect(find.text('Eliminamos Hotel'), findsOneWidget);
      expect(find.text('En Viaje a Cartagena te deben'), findsOneWidget);
      await tapText(tester, 'Deshacer');
      expect(find.text('Hotel'), findsOneWidget);
      expect(find.text('En Viaje a Cartagena debes'), findsOneWidget);
    });

    testWidgets('sacar a alguien dice qué pasa con lo que debe', (
      tester,
    ) async {
      await openRoute(tester, Routes.group('g-viaje'));
      await tapNamed(tester, 'Opciones de Viaje a Cartagena');
      await tapText(tester, 'Personas del grupo');
      expect(find.text(r'Debe $370.000'), findsOneWidget);
      await tapNamed(tester, 'Sacar a Andrés');
      expect(
        find.textContaining('Eso no se borra: sigue en las cuentas'),
        findsOneWidget,
      );
      await tapText(tester, 'Sacar a Andrés');
      expect(
        find.text('Sacamos a Andrés de Viaje a Cartagena'),
        findsOneWidget,
      );
      // Lo que debe sigue ahí.
      expect(find.text(r'Andrés le debe $370.000 a Laura'), findsOneWidget);
      await tapText(tester, 'Deshacer');
      await tapNamed(tester, 'Opciones de Viaje a Cartagena');
      expect(find.text('Laura, Andrés y\u00A0tú'), findsOneWidget);
    });

    testWidgets('agregar a alguien no deja repetir un nombre', (tester) async {
      await openRoute(tester, Routes.group('g-viaje'));
      await _openAddPerson(tester, 'Viaje a Cartagena');
      for (final (typed, there) in [
        ('laura', 'Ya está Laura.'),
        // Sin tilde es la misma persona.
        ('andres', 'Ya está Andrés.'),
        ('yo', 'Tú ya estás.'),
        ('S', 'Escribe un nombre de al menos 2 letras.'),
      ]) {
        await writeIn(tester, 'Nombre', typed);
        await tapText(tester, 'Agregar al grupo');
        expect(find.textContaining(there), findsOneWidget);
      }
      await writeIn(tester, 'Nombre', 'Sara');
      await tapText(tester, 'Agregar al grupo');
      expect(find.text('Agregamos a Sara a Viaje a Cartagena'), findsOneWidget);
    });

    testWidgets('cerrar con un nombre escrito pregunta antes', (tester) async {
      await openRoute(tester, Routes.group('g-casa'));
      await _openAddPerson(tester, 'Casa');
      await writeIn(tester, 'Nombre', 'Sara');
      await closeSheet(tester);
      expect(find.text('¿Salir sin agregar a nadie?'), findsOneWidget);
      await tapText(tester, 'Seguir editando');
      expect(find.text('Sara'), findsOneWidget);
      await closeSheet(tester);
      await tapText(tester, 'Salir sin agregar');
      expect(find.text('¿A quién agregas a Casa?'), findsNothing);
      expect(find.text(r'Laura te debe $30.000'), findsOneWidget);
    });

    testWidgets('quien vuelve a un grupo vuelve con sus cuentas', (
      tester,
    ) async {
      final container = await openRoute(tester, Routes.group('g-casa'));
      SharedGroup home() => container
          .read(groupsProvider)
          .requireValue
          .firstWhere((g) => g.id == 'g-casa');
      final laura = home().members.last;
      await _remove(tester, 'Laura', from: 'Casa');
      expect(home().members, hasLength(1));

      // La app misma la sugiere, de primera.
      await _openAddPerson(tester, 'Casa');
      expect(tester.widget<AppChip>(find.byType(AppChip).first).label, 'Laura');
      await tester.tap(find.widgetWithText(AppChip, 'Laura'));
      await tester.pumpAndSettle();
      expect(find.text('Laura volvió a Casa, con sus cuentas'), findsOneWidget);
      expect(home().members.last.id, laura.id);
      expect(home().former, isEmpty);

      // El gasto que anota ahora se suma a lo que ya debía: antes quedaban dos
      // Lauras, y una le debía a la otra.
      await goTo(tester, container, Routes.addSharedExpense('g-casa'));
      await typeAmount(tester, 100000);
      await tapText(tester, 'Escribe o elige');
      await writeIn(tester, 'Nombre del gasto', 'Gas');
      await tapText(tester, 'Usar este nombre');
      await tapText(tester, 'Laura');
      await tapText(tester, 'Agregar gasto', index: 1);
      expect(find.text(r'Le debes $20.000 a Laura'), findsOneWidget);
      expect(find.textContaining('a Laura'), findsOneWidget);
    });

    testWidgets('escribir su nombre de otra forma también la devuelve', (
      tester,
    ) async {
      final container = await openRoute(tester, Routes.group('g-viaje'));
      await _remove(tester, 'Andrés', from: 'Viaje a Cartagena');
      await _openAddPerson(tester, 'Viaje a Cartagena');
      await writeIn(tester, 'Nombre', 'ANDRES');
      // Se sabe antes de confirmar, por si es otra persona.
      expect(
        find.text(
          'Andrés ya estuvo en Viaje a Cartagena: vuelve con sus cuentas. Si '
          'es otra persona, agrégale el apellido.',
        ),
        findsOneWidget,
      );
      await tapText(tester, 'Agregar al grupo');
      expect(
        find.text('Andrés volvió a Viaje a Cartagena, con sus cuentas'),
        findsOneWidget,
      );
      final trip = container.read(groupsProvider).requireValue.last;
      expect(trip.members.map((m) => m.label), ['Tú', 'Laura', 'Andrés']);
      expect(trip.former, isEmpty);
      expect(find.text(r'Andrés le debe $370.000 a Laura'), findsOneWidget);
    });

    testWidgets('con apellido es otra persona', (tester) async {
      final container = await openRoute(tester, Routes.group('g-casa'));
      await _remove(tester, 'Laura', from: 'Casa');
      await _openAddPerson(tester, 'Casa');
      await writeIn(tester, 'Nombre', 'Laura Gómez');
      expect(find.textContaining('ya estuvo en Casa'), findsNothing);
      await tapText(tester, 'Agregar al grupo');
      expect(find.text('Agregamos a Laura Gómez a Casa'), findsOneWidget);
      final home = container.read(groupsProvider).requireValue.first;
      expect(home.members.map((m) => m.label), ['Tú', 'Laura Gómez']);
      expect(home.former.map((m) => m.label), ['Laura']);
    });

    testWidgets('eliminar el grupo nombra lo que se pierde', (tester) async {
      await openRoute(tester, Routes.group('g-casa'));
      await tapNamed(tester, 'Opciones de Casa');
      await tapText(tester, 'Eliminar grupo');
      expect(
        find.text(
          r'Laura te debe $30.000. Eso se pierde, junto con sus 2 gastos. No '
          'se puede deshacer.',
        ),
        findsOneWidget,
      );
      await tapText(tester, 'Eliminar Casa');
      expect(find.text('Eliminamos Casa'), findsOneWidget);
      expect(find.text('Este grupo ya no existe'), findsNothing);
    });

    testWidgets('si no se puede eliminar, el grupo sigue ahí', (tester) async {
      final groups = TestGroups()..failing = true;
      await openRoute(
        tester,
        Routes.group('g-casa'),
        overrides: [groups.asOverride],
      );
      await tapNamed(tester, 'Opciones de Casa');
      await tapText(tester, 'Eliminar grupo');
      await tapText(tester, 'Eliminar Casa');
      expect(
        find.text('No pudimos eliminar Casa. Sigue como estaba.'),
        findsOneWidget,
      );
      expect(find.text(r'Laura te debe $30.000'), findsOneWidget);
    });

    testWidgets('un grupo que ya no existe lleva a los demás', (tester) async {
      await openRoute(tester, Routes.group('no-hay'));
      expect(find.text('Este grupo ya no existe'), findsOneWidget);
      await tapText(tester, 'Ver tus grupos');
      expect(find.text('Casa'), findsOneWidget);
    });

    testWidgets('el mismo pago, más adelante, es otro pago', (tester) async {
      final container = await openRoute(tester, Routes.group('g-casa'));
      List<Settlement> paid() =>
          container.read(settlementsProvider).requireValue;
      await tapText(tester, r'Laura te debe $30.000');
      await tapText(tester, 'Ya me pagó');
      expect(paid(), hasLength(1));
      // Otra compra igual deja a Laura debiendo lo mismo.
      unawaited(
        container
            .read(groupsRepositoryProvider)
            .addExpense(
              groupId: 'g-casa',
              title: 'Aseo',
              amount: 60000,
              paidBy: meId,
              participants: const [meId, 'casa-laura'],
            ),
      );
      await tester.pumpAndSettle();
      await tapText(tester, r'Laura te debe $30.000');
      await tapText(tester, 'Ya me pagó');
      expect(paid(), hasLength(2));
      expect(find.text('Están a mano'), findsOneWidget);
      // Y deshacerlo borra solo el último.
      await tapText(tester, 'Deshacer');
      expect(paid(), hasLength(1));
      expect(find.text(r'Laura te debe $30.000'), findsOneWidget);
      await tapText(tester, r'Laura te debe $30.000');
      await tapText(tester, 'Ya me pagó');
      expect(paid(), hasLength(2));
      expect(find.text('Están a mano'), findsOneWidget);
    });

    testWidgets('si falla una fuente, reintentar las pide todas', (
      tester,
    ) async {
      final groups = BrokenGroups(expensesFail: true);
      await openRoute(
        tester,
        Routes.group('g-casa'),
        overrides: [groups.asOverride],
      );
      expect(find.text('No pudimos cargar este grupo'), findsOneWidget);
      groups.repair();
      await tapText(tester, 'Reintentar');
      expect(find.text(r'Laura te debe $30.000'), findsOneWidget);
    });

    testWidgets('con gastos de varios meses, cada mes lleva su título', (
      tester,
    ) async {
      await openRoute(
        tester,
        Routes.group('x'),
        overrides: [
          FixedGroups(
            groups: [
              SharedGroup(
                id: 'x',
                name: 'Apartamento',
                kind: GroupKind.home,
                members: const [
                  Person(id: meId, name: 'Tú'),
                  Person(id: 'i', name: 'Inés'),
                ],
                createdAt: testNow,
              ),
            ],
            expenses: [
              for (var i = 0; i < 400; i++)
                SharedExpense.equal(
                  id: 'e$i',
                  groupId: 'x',
                  title: 'Gasto $i',
                  amount: 50000,
                  paidBy: meId,
                  participants: const [meId, 'i'],
                  date: testNow.subtract(Duration(days: i)),
                ),
            ],
          ).asOverride,
        ],
      );
      expect(find.text('Octubre de 2026'), findsOneWidget);
      // Solo se construye lo que se ve: 400 gastos no pesan.
      expect(find.byType(RowTile).evaluate().length, lessThan(60));
    });
  });

  group('Agregar un gasto', () {
    testWidgets('muestra cuánto le toca a cada quien y lo reparte', (
      tester,
    ) async {
      final container = await openRoute(
        tester,
        Routes.addSharedExpense('g-casa'),
      );
      // La acción se llama igual en el botón que la abre, en el título, en el
      // botón que la termina y en el aviso.
      expect(find.text('Agregar gasto'), findsNWidgets(2));
      expect(find.text('¿Cuánto gastaron en Casa?'), findsOneWidget);
      await tapText(tester, 'Agregar gasto', index: 1);
      expect(find.text('Escribe cuánto fue.'), findsOneWidget);
      expect(find.text('Escribe qué fue el gasto.'), findsOneWidget);
      await typeAmount(tester, 60001);
      expect(find.text(r'$30.001'), findsOneWidget);
      expect(find.text(r'$30.000'), findsOneWidget);
      await tapText(tester, 'Escribe o elige');
      await writeIn(tester, 'Nombre del gasto', 'Gas');
      await tapText(tester, 'Usar este nombre');
      await tapText(tester, 'Agregar gasto', index: 1);
      expect(find.text('Agregamos Gas a Casa'), findsOneWidget);
      await goTo(tester, container, Routes.group('g-casa'));
      // Laura ya debía 30.000 y ahora le tocan otros 30.000.
      expect(find.text(r'Laura te debe $60.000'), findsOneWidget);
    });

    testWidgets('un valor propio ajusta el de los demás', (tester) async {
      await openRoute(tester, Routes.addSharedExpense('g-viaje'));
      await typeAmount(tester, 90000);
      expect(find.text(r'$30.000'), findsNWidgets(3));
      await tapText(tester, r'$30.000', index: 1);
      expect(find.text('¿Cuánto le toca a Laura?'), findsOneWidget);
      await writeIn(tester, 'Le corresponde', '50000');
      await tapText(tester, 'Usar este valor');
      expect(find.text(r'$50.000'), findsOneWidget);
      expect(find.text(r'$20.000'), findsNWidgets(2));
      expect(find.text(r'Cuadra: entre todos suman $90.000.'), findsOneWidget);
    });

    testWidgets('lo que te toca a ti lo pregunta hablándote a ti', (
      tester,
    ) async {
      await openRoute(tester, Routes.addSharedExpense('g-viaje'));
      await typeAmount(tester, 90000);
      await tapText(tester, r'$30.000');
      expect(find.text('¿Cuánto te toca a ti?'), findsOneWidget);
      expect(find.text('Te corresponde'), findsOneWidget);
      expect(find.text('Le corresponde'), findsNothing);
    });

    testWidgets('dice si falta o sobra y no deja guardar así', (tester) async {
      final groups = TestGroups();
      await openRoute(
        tester,
        Routes.addSharedExpense('g-casa'),
        overrides: [groups.asOverride],
      );
      await typeAmount(tester, 60000);
      await tapText(tester, 'Escribe o elige');
      await tapText(tester, 'Mercado');
      // Laura no entra: todo te toca a ti, y le pones menos.
      await tapText(tester, 'Laura', index: 1);
      expect(find.text('No entra'), findsOneWidget);
      await tapText(tester, r'$60.000', index: 1);
      await writeIn(tester, 'Te corresponde', '45000');
      await tapText(tester, 'Usar este valor');
      expect(find.text(r'Faltan $15.000 por repartir.'), findsOneWidget);
      await tapText(tester, 'Agregar gasto', index: 1);
      expect(groups.saved, 0);
      await tapText(tester, r'$45.000');
      await tapText(tester, 'Volver a partes iguales');
      await tapText(tester, 'Agregar gasto', index: 1);
      expect(groups.saved, 1);
    });

    testWidgets('sin nadie marcado pide al menos a una persona', (
      tester,
    ) async {
      await openRoute(tester, Routes.addSharedExpense('g-casa'));
      await tapText(tester, 'Tú', index: 1);
      await tapText(tester, 'Laura', index: 1);
      await tapText(tester, 'Agregar gasto', index: 1);
      expect(find.text('Marca al menos a una persona.'), findsOneWidget);
    });

    testWidgets('un doble toque guarda un solo gasto', (tester) async {
      final groups = TestGroups()..gate = Completer<void>();
      await openRoute(
        tester,
        Routes.addSharedExpense('g-casa'),
        overrides: [groups.asOverride],
      );
      await typeAmount(tester, 60000);
      await tapText(tester, 'Escribe o elige');
      await tapText(tester, 'Mercado');
      await tester.tap(find.text('Agregar gasto').last);
      await tester.pump();
      expect(find.text('Agregando…'), findsOneWidget);
      await tester.tap(find.text('Agregando…'), warnIfMissed: false);
      groups.gate!.complete();
      await tester.pumpAndSettle();
      expect(groups.saved, 1);
    });

    testWidgets('si falla la carga del grupo no gira para siempre', (
      tester,
    ) async {
      final groups = BrokenGroups(groupsFail: true);
      await openRoute(
        tester,
        Routes.addSharedExpense('g-casa'),
        overrides: [groups.asOverride],
      );
      expect(find.text('No pudimos cargar este grupo'), findsOneWidget);
      groups.repair();
      await tapText(tester, 'Reintentar');
      expect(find.text('¿Cuánto gastaron en Casa?'), findsOneWidget);
    });

    testWidgets('salir con algo elegido pregunta antes', (tester) async {
      await openRoute(tester, Routes.addSharedExpense('g-casa'));
      // Ni monto ni nombre: solo cambió quién pagó.
      await tapText(tester, 'Laura');
      await closeTask(tester);
      expect(find.text('¿Descartar este gasto?'), findsOneWidget);
      await tapText(tester, 'Seguir editando');
      expect(find.text('¿Cuánto gastaron en Casa?'), findsOneWidget);
    });

    testWidgets('la hoja del nombre no se da por terminada vacía', (
      tester,
    ) async {
      await openRoute(tester, Routes.addSharedExpense('g-casa'));
      await tapText(tester, 'Escribe o elige');
      await tapText(tester, 'Usar este nombre');
      expect(find.text('Escribe qué fue el gasto.'), findsOneWidget);
      expect(find.text('Nombre del gasto'), findsOneWidget);
    });
  });

  group('Crear un grupo', () {
    testWidgets('pide nombre y al menos una persona', (tester) async {
      await openRoute(tester, Routes.newGroup);
      await tapText(tester, 'Crear grupo');
      expect(
        find.text('Ponle un nombre de al menos 2 letras.'),
        findsOneWidget,
      );
      expect(find.text('Agrega al menos a una persona.'), findsOneWidget);
      await writeIn(tester, '¿Cómo se llama?', 'Oficina');
      // Escrito y sin tocar "Agregar": igual cuenta.
      await writeIn(tester, '¿Con quién?', 'Marta');
      await tapText(tester, 'Crear grupo');
      expect(find.text('Creamos Oficina'), findsOneWidget);
      expect(find.text('Empieza por un gasto'), findsOneWidget);
      expect(find.text('Marta'), findsOneWidget);
    });

    testWidgets('"siguiente" pasa a las personas sin cerrar el teclado', (
      tester,
    ) async {
      await openRoute(tester, Routes.newGroup);
      await writeIn(tester, '¿Cómo se llama?', 'Oficina');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isTrue);
      tester.testTextInput.enterText('Marta');
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      // Marta quedó agregada y el teclado sigue listo para otra persona.
      expect(find.widgetWithText(AppChip, 'Marta'), findsOneWidget);
      expect(tester.testTextInput.isVisible, isTrue);
      tester.testTextInput.enterText('Beto');
      await tester.pump();
      expect(find.text('Beto'), findsOneWidget);
    });

    testWidgets('sugiere a quienes ya conoces y no deja repetir', (
      tester,
    ) async {
      final container = await openRoute(tester, Routes.newGroup);
      await tapText(tester, 'Laura');
      await writeIn(tester, '¿Con quién?', 'laura');
      // Mientras se escribe no se corrige: puede ir camino a otro nombre.
      expect(find.textContaining('Ya está'), findsNothing);
      await tapNamed(tester, 'Agregar a laura');
      expect(find.textContaining('Ya está Laura.'), findsOneWidget);
      await writeIn(tester, '¿Con quién?', 'yo');
      await tapNamed(tester, 'Agregar a yo');
      expect(find.textContaining('Tú ya estás.'), findsOneWidget);
      await writeIn(tester, '¿Con quién?', '');
      await writeIn(tester, '¿Cómo se llama?', 'Cine');
      await tapText(tester, 'Crear grupo');
      final groups = container.read(groupsProvider).requireValue;
      expect(groups.first.members.map((m) => m.label), ['Tú', 'Laura']);
    });

    testWidgets('salir pregunta aunque solo haya personas', (tester) async {
      await openRoute(tester, Routes.newGroup);
      await tapText(tester, 'Andrés');
      await closeTask(tester);
      expect(find.text('¿Descartar este grupo?'), findsOneWidget);
      await tapText(tester, 'Descartar grupo');
      expect(find.text('Grupo nuevo'), findsNothing);
    });
  });
}
