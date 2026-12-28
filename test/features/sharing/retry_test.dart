import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/features/sharing/data/sharing_repositories.dart';
import 'package:inti/features/sharing/domain/sharing.dart';

import '../../helpers/actions.dart';
import '../../helpers/pump.dart';
import 'helpers.dart';

/// Con mala señal, lo que se guarda puede quedar y la respuesta perderse: la
/// app dice que no pudo y la persona vuelve a tocar el botón. Eso no puede
/// anotar dos veces la misma plata.
void main() {
  testWidgets('una deuda no queda dos veces', (tester) async {
    final debts = LostDebts();
    final container = await openRoute(
      tester,
      Routes.newDebt,
      overrides: [debts.asOverride],
    );
    List<PersonDebt> ofMarta() => [
      for (final d in container.read(personDebtsProvider).requireValue)
        if (d.person == 'Marta') d,
    ];
    await typeAmount(tester, 80000);
    await tapText(tester, 'Escribe o elige');
    await writeIn(tester, 'Nombre', 'Marta');
    await tapText(tester, 'Usar este nombre');
    await tapText(tester, 'Anotar deuda');
    expect(
      find.text('No pudimos anotar la deuda. Lo que escribiste sigue aquí.'),
      findsOneWidget,
    );
    await tapText(tester, 'Anotar deuda');
    expect(ofMarta(), hasLength(1));

    // Si corrige algo ya es otra deuda: no le devuelve la de antes.
    await tapText(tester, 'Debes');
    debts.losing = false;
    await tapText(tester, 'Anotar deuda');
    expect(find.text(r'Anotamos que le debes $80.000 a Marta'), findsOneWidget);
    expect(ofMarta().map((d) => d.direction), [
      DebtDirection.iOwe,
      DebtDirection.theyOweMe,
    ]);
  });

  testWidgets('un grupo no queda dos veces', (tester) async {
    final groups = LostGroups();
    final container = await openRoute(
      tester,
      Routes.newGroup,
      overrides: [groups.asOverride],
    );
    int offices() => container
        .read(groupsProvider)
        .requireValue
        .where((g) => g.name == 'Oficina')
        .length;
    await writeIn(tester, '¿Cómo se llama?', 'Oficina');
    await tapText(tester, 'Laura');
    await tapText(tester, 'Crear grupo');
    expect(
      find.text('No pudimos crear el grupo. Lo que escribiste sigue aquí.'),
      findsOneWidget,
    );
    expect(offices(), 1);
    groups.losing = false;
    await tapText(tester, 'Crear grupo');
    expect(find.text('Creamos Oficina'), findsOneWidget);
    expect(offices(), 1);
    // Y lleva al que ya estaba creado.
    expect(find.text('Empieza por un gasto'), findsOneWidget);
  });

  testWidgets('un gasto de un grupo no queda dos veces', (tester) async {
    final groups = LostGroups();
    final container = await openRoute(
      tester,
      Routes.addSharedExpense('g-casa'),
      overrides: [groups.asOverride],
    );
    // El formulario no mira la lista de gastos: aquí sí hace falta.
    container.listen(sharedExpensesProvider, (_, _) {});
    List<int> ofGas() => [
      for (final e in container.read(sharedExpensesProvider).requireValue)
        if (e.title == 'Gas') e.amount,
    ];
    await typeAmount(tester, 60000);
    await tapText(tester, 'Escribe o elige');
    await writeIn(tester, 'Nombre del gasto', 'Gas');
    await tapText(tester, 'Usar este nombre');
    await tapText(tester, 'Agregar gasto', index: 1);
    expect(
      find.text('No pudimos agregar el gasto. Lo que escribiste sigue aquí.'),
      findsOneWidget,
    );
    await tapText(tester, 'Agregar gasto', index: 1);
    expect(ofGas(), [60000]);
    // Con otro valor es otro gasto: guarda el corregido y no el primero. El
    // aviso tapa la última fila del teclado: hay que dejarlo ir.
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    await tapNamed(tester, RegExp('^Borrar'));
    groups.losing = false;
    await tapText(tester, 'Agregar gasto', index: 1);
    expect(find.text('Agregamos Gas a Casa'), findsOneWidget);
    expect(ofGas(), [6000, 60000]);
  });

  testWidgets('un pago entre dos no se anota dos veces', (tester) async {
    final groups = LostGroups();
    final container = await openRoute(
      tester,
      Routes.group('g-casa'),
      overrides: [
        groups.asOverride,
        // Con la señal caída tampoco llega la lista nueva: Laura sigue
        // apareciendo con la deuda.
        settlementsProvider.overrideWith((_) => Stream.value(const [])),
      ],
    );
    for (var i = 0; i < 3; i++) {
      await tapText(tester, r'Laura te debe $30.000');
      await tapText(tester, 'Ya me pagó');
      expect(
        find.text(
          'No pudimos anotar el pago. Las cuentas siguen como estaban.',
        ),
        findsOneWidget,
      );
    }
    List<Settlement>? saved;
    final sub = groups.watchSettlements().listen((all) => saved = all);
    await tester.pumpAndSettle();
    expect(saved, hasLength(1));
    await tester.runAsync(sub.cancel);
    expect(container.read(settlementsProvider).requireValue, isEmpty);
  });

  testWidgets('lo que se divide se anota una sola vez', (tester) async {
    final debts = LostDebts();
    final container = await openRoute(
      tester,
      Routes.splitBill,
      overrides: [debts.asOverride],
    );
    List<String> people() => [
      for (final d in container.read(personDebtsProvider).requireValue)
        if (d.concept == 'Cuenta compartida') d.person,
    ];
    await typeAmount(tester, 90000);
    await tapText(tester, 'Anotar quién me debe');
    await tapText(tester, 'Laura');
    await tapText(tester, 'Andrés');
    await tapText(tester, 'Anotar 2 deudas');
    debts.losing = false;
    await tapText(tester, 'Anotar quién me debe');
    await tapText(tester, 'Anotar 2 deudas');
    expect(find.text(r'Anotamos 2 deudas de $30.000'), findsOneWidget);
    expect(people(), ['Laura', 'Andrés']);
  });

  testWidgets('una meta compartida no queda dos veces', (tester) async {
    final goals = LostGoals();
    final container = await openRoute(
      tester,
      Routes.newSharedGoal,
      overrides: [goals.asOverride],
    );
    int gifts() => container
        .read(sharedGoalsProvider)
        .requireValue
        .where((g) => g.name == 'Regalo')
        .length;
    await writeIn(tester, '¿Para qué ahorran?', 'Regalo');
    await writeIn(tester, '¿Cuánto necesitan?', '300000');
    await tapText(tester, 'Laura');
    await tapText(tester, 'Crear meta');
    expect(
      find.text('No pudimos crear la meta. Lo que escribiste sigue aquí.'),
      findsOneWidget,
    );
    goals.losing = false;
    await tapText(tester, 'Crear meta');
    expect(find.text('Creamos Regalo'), findsOneWidget);
    expect(gifts(), 1);
  });

  testWidgets('lo que se separa para una meta se anota una sola vez', (
    tester,
  ) async {
    final goals = LostGoals();
    await openRoute(
      tester,
      Routes.sharedGoal('sg-sai'),
      overrides: [goals.asOverride],
    );
    await tapText(tester, 'Separar plata');
    await typeAmount(tester, 100000);
    await tapText(tester, r'Separar $100.000');
    expect(
      find.text('No pudimos anotarlo. Lo que escribiste sigue aquí.'),
      findsOneWidget,
    );
    goals.losing = false;
    await tapText(tester, r'Separar $100.000');
    expect(
      find.text(r'Separaste $100.000 para Viaje a San Andrés'),
      findsOneWidget,
    );
    // Iban 2.100.000 y se separaron 100.000, no 200.000.
    expect(headline('2.200.000 pesos'), findsOneWidget);
    // Y deshacerlo quita eso, aunque se haya pedido dos veces.
    await tapText(tester, 'Deshacer');
    expect(headline('2.100.000 pesos'), findsOneWidget);
  });

  testWidgets('la meta que se completó sin respuesta se celebra bien', (
    tester,
  ) async {
    final goals = LostGoals();
    await openRoute(
      tester,
      Routes.sharedGoal('sg-sai'),
      overrides: [goals.asOverride],
    );
    await tapText(tester, 'Separar plata');
    await tapText(tester, 'Todo lo que falta');
    await tapText(tester, r'Separar $3.900.000');
    expect(find.text('Completaron Viaje a San Andrés'), findsNothing);
    // Pudo haber quedado: salir no dice que no se anotó nada.
    await closeTask(tester);
    expect(find.textContaining('No anotamos nada'), findsNothing);
    expect(find.textContaining('Si alcanzó a quedar'), findsOneWidget);
    await tapText(tester, 'Seguir editando');
    goals.losing = false;
    await tapText(tester, r'Separar $3.900.000');
    // La meta ya lo traía: no se suma otra vez.
    expect(find.text('Completaron Viaje a San Andrés'), findsOneWidget);
    expect(find.textContaining(r'separaron $6.000.000'), findsOneWidget);
  });

  testWidgets('agregar a alguien otra vez no lo repite', (tester) async {
    final groups = LostGroups();
    final container = await openRoute(
      tester,
      Routes.group('g-casa'),
      overrides: [groups.asOverride],
    );
    Future<void> addSara() async {
      await tapNamed(tester, 'Opciones de Casa');
      await tapText(tester, 'Personas del grupo');
      await tapText(tester, 'Agregar a alguien');
      await writeIn(tester, 'Nombre', 'Sara');
      await tapText(tester, 'Agregar al grupo');
    }

    await addSara();
    expect(
      find.text('No pudimos agregar a Sara. Intenta de nuevo.'),
      findsOneWidget,
    );
    await addSara();
    final home = container.read(groupsProvider).requireValue.first;
    expect(home.members.map((m) => m.label), ['Tú', 'Laura', 'Sara']);
    expect(find.byType(MaterialApp), findsOneWidget);
  });
}
