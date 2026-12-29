import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/features/sharing/domain/sharing.dart';
import 'package:inti/features/sharing/presentation/widgets/shared_goal_celebration.dart';

import '../../helpers/actions.dart';
import '../../helpers/fonts.dart';
import '../../helpers/pump.dart';
import 'helpers.dart';

final _before = SharedGoal(
  id: 'g',
  name: 'Viaje a San Andrés',
  target: 6000000,
  members: const [
    Person(id: meId, name: 'Tú'),
    Person(id: 'l', name: 'Laura'),
  ],
  contributions: [
    SharedContribution(
      personId: 'l',
      amount: 2500000,
      date: DateTime(2026, 8, 20),
    ),
    SharedContribution(
      personId: meId,
      amount: 1500000,
      date: DateTime(2026, 6, 20),
    ),
  ],
);

final SharedGoal _after = _before.withContribution(
  SharedContribution(personId: meId, amount: 2000000, date: testNow),
);

/// La celebración sola, con el movimiento encendido o reducido.
Future<void> _celebrate(WidgetTester tester, {required bool reduced}) async {
  await loadAppFonts();
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = phone;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [clockProvider.overrideWithValue(() => testNow)],
      child: MediaQuery(
        data: MediaQueryData.fromView(tester.view)
            .copyWith(disableAnimations: reduced),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          home: RepaintBoundary(
            child: SharedGoalCelebration(before: _before, after: _after),
          ),
        ),
      ),
    ),
  );
}

Future<ui.Image> _picture(WidgetTester tester) => tester
    .runAsync(
      () => captureImage(tester.element(find.byType(SharedGoalCelebration))),
    )
    .then((image) => image!);

void main() {
  group('Metas compartidas', () {
    testWidgets('la lista dice cuánto llevan y con quién', (tester) async {
      final handle = tester.ensureSemantics();
      await openRoute(tester, Routes.sharedGoals);
      // Lo que llevan va arriba, en grande, y con una sola meta no se repite.
      expect(headline('2.100.000 pesos'), findsOneWidget);
      expect(find.text(r'$2.100.000'), findsOneWidget);
      expect(
        find.text(r'Les faltan $3.900.000 para completar la meta.'),
        findsOneWidget,
      );
      expect(find.text(r'La meta es de $6.000.000'), findsOneWidget);
      expect(
        find.bySemanticsLabel(
          'Viaje a San Andrés. Con Laura. La meta es de 6.000.000 pesos. 35 '
          'por ciento',
        ),
        findsOneWidget,
      );
      await tapText(tester, 'Viaje a San Andrés');
      expect(find.text('Llevan para Viaje a San Andrés'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('el detalle muestra cuánto ha puesto cada persona', (
      tester,
    ) async {
      await openRoute(tester, Routes.sharedGoal('sg-sai'));
      // La barra lleva el nombre de cada parte, no solo el color.
      expect(semanticsLabel('Tú: 1.200.000 pesos'), findsOneWidget);
      expect(semanticsLabel('Laura: 900.000 pesos'), findsOneWidget);
      expect(semanticsLabel('Falta: 3.900.000 pesos'), findsOneWidget);
      expect(find.text(r'A cada persona le tocan $3.000.000.'), findsOneWidget);
      expect(find.text(r'Te faltan $1.800.000'), findsOneWidget);
      expect(find.text(r'Le faltan $2.100.000'), findsOneWidget);
      expect(find.text('Laura, 18 de octubre'), findsOneWidget);
    });

    testWidgets('con varias, arriba va la suma y cada una dice la suya', (
      tester,
    ) async {
      await openRoute(
        tester,
        Routes.sharedGoals,
        overrides: [
          FixedGoals([
            _before,
            const SharedGoal(
              id: 'regalo',
              name: 'Regalo',
              target: 500000,
              members: [
                Person(id: meId, name: 'Tú'),
                Person(id: 'a', name: 'Andrés'),
              ],
              contributions: [],
            ),
          ]).asOverride,
        ],
      );
      expect(find.text('Llevan en 2 metas'), findsOneWidget);
      expect(headline('4.000.000 pesos'), findsOneWidget);
      expect(
        find.text(r'Les faltan $2.500.000 para completarlas.'),
        findsOneWidget,
      );
      expect(find.text(r'de $6.000.000'), findsOneWidget);
      expect(find.text(r'de $500.000'), findsOneWidget);
    });

    testWidgets('si ya las completaron no inventa que falta algo', (
      tester,
    ) async {
      await openRoute(
        tester,
        Routes.sharedGoals,
        overrides: [
          FixedGoals([_after]).asOverride,
        ],
      );
      expect(headline('6.000.000 pesos'), findsOneWidget);
      expect(find.textContaining('faltan'), findsNothing);
      // Se dice una sola vez, y con quién.
      expect(find.textContaining('completaron'), findsOneWidget);
      expect(find.text('La completaron entre Laura y\u00A0tú'), findsOneWidget);
    });

    testWidgets('no promete que los demás la ven', (tester) async {
      await openRoute(
        tester,
        Routes.sharedGoals,
        overrides: [FixedGoals(const []).asOverride],
      );
      expect(
        find.textContaining('Por ahora la meta solo se ve en tu Inti'),
        findsOneWidget,
      );
      expect(
        find.textContaining(RegExp('aport', caseSensitive: false)),
        findsNothing,
      );
    });

    testWidgets('separar suma a quien la separó', (tester) async {
      await openRoute(tester, Routes.sharedGoal('sg-sai'));
      await tapText(tester, 'Separar plata');
      await tapText(tester, 'Separar plata', index: 1);
      expect(find.text('Escribe cuánto fue.'), findsOneWidget);
      await tapText(
        tester,
        'Laura',
        index: find.text('Laura').evaluate().length - 1,
      );
      expect(
        find.text('¿Cuánto puso Laura para Viaje a San Andrés?'),
        findsOneWidget,
      );
      await typeAmount(tester, 500000);
      await tapText(tester, r'Anotar $500.000');
      expect(
        find.text(r'Anotamos $500.000 de Laura para Viaje a San Andrés'),
        findsOneWidget,
      );
      expect(semanticsLabel('Laura: 1.400.000 pesos'), findsOneWidget);
    });

    testWidgets('lo que se separó por error se deshace', (tester) async {
      await openRoute(tester, Routes.sharedGoal('sg-sai'));
      expect(headline('2.100.000 pesos'), findsOneWidget);
      await tapText(tester, 'Separar plata');
      // Un cero de más.
      await typeAmount(tester, 1000000);
      await tapText(tester, r'Separar $1.000.000');
      expect(
        find.text(r'Separaste $1.000.000 para Viaje a San Andrés'),
        findsOneWidget,
      );
      expect(headline('3.100.000 pesos'), findsOneWidget);
      await tapText(tester, 'Deshacer');
      expect(find.text('Viaje a San Andrés quedó como estaba'), findsOneWidget);
      expect(headline('2.100.000 pesos'), findsOneWidget);
      // Se va eso y nada más: lo que ya había sigue.
      expect(semanticsLabel('Tú: 1.200.000 pesos'), findsOneWidget);
      expect(find.text(r'$1.000.000'), findsNothing);
    });

    testWidgets('si no se pudo deshacer, dice en qué quedó', (tester) async {
      final goals = LostGoals()..losing = false;
      await openRoute(
        tester,
        Routes.sharedGoal('sg-sai'),
        overrides: [goals.asOverride],
      );
      await tapText(tester, 'Separar plata');
      await typeAmount(tester, 100000);
      await tapText(tester, r'Separar $100.000');
      goals.losing = true;
      await tapText(tester, 'Deshacer');
      expect(
        find.text(
          r'No pudimos deshacerlo. Siguen separados $100.000 para Viaje a San '
          'Andrés.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('si con eso se completó, también se puede deshacer', (
      tester,
    ) async {
      // Con el botón y con el atrás del teléfono.
      for (final byButton in [true, false]) {
        await openRoute(tester, Routes.sharedGoal('sg-sai'));
        await tapText(tester, 'Separar plata');
        await typeAmount(tester, 5000000);
        await tapText(tester, r'Separar $5.000.000');
        expect(find.text('Completaron Viaje a San Andrés'), findsOneWidget);
        // Sobre la celebración no hay avisos que la tapen.
        expect(find.text('Deshacer'), findsNothing);
        if (byButton) {
          await tapText(tester, 'Ver la meta');
        } else {
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
        }
        expect(headline('7.100.000 pesos'), findsOneWidget);
        expect(
          find.text(r'Separaste $5.000.000 para Viaje a San Andrés'),
          findsOneWidget,
        );
        await tapText(tester, 'Deshacer');
        // Vuelve a faltar lo que faltaba, y se puede seguir separando.
        expect(headline('2.100.000 pesos'), findsOneWidget);
        expect(semanticsLabel('Falta: 3.900.000 pesos'), findsOneWidget);
        expect(find.text('Separar plata'), findsOneWidget);
        expect(find.text('Crear otra meta'), findsNothing);
      }
    });

    testWidgets('salir con un monto escrito pregunta antes', (tester) async {
      await openRoute(tester, Routes.sharedGoal('sg-sai'));
      await tapText(tester, 'Separar plata');
      await typeAmount(tester, 5000);
      await closeTask(tester);
      expect(find.text('¿Salir sin separar?'), findsOneWidget);
    });

    testWidgets('completarla se celebra una vez y luego se ve completa', (
      tester,
    ) async {
      final shared = SharedTexts();
      await openRoute(
        tester,
        Routes.sharedGoal('sg-sai'),
        overrides: [shared.asOverride],
      );
      await tapText(tester, 'Separar plata');
      await tapText(tester, 'Todo lo que falta');
      expect(find.text('Con esto completan la meta.'), findsOneWidget);
      await tapText(tester, r'Separar $3.900.000');
      expect(find.text('Completaron Viaje a San Andrés'), findsOneWidget);
      expect(
        find.text('Entre Laura y\u00A0tú separaron \$6.000.000 en 10 días.'),
        findsOneWidget,
      );
      // Los demás no la ven: la noticia se comparte.
      await tapText(tester, 'Contarle a Laura');
      expect(shared.sent.single, startsWith('¡Completamos Viaje a San'));
      await tapText(tester, 'Ver la meta');
      expect(find.text('Lo juntaron entre Laura y\u00A0tú.'), findsOneWidget);
      expect(find.text('Separar plata'), findsNothing);
      expect(find.text('Crear otra meta'), findsOneWidget);
    });

    testWidgets('eliminarla dice dónde queda la plata', (tester) async {
      await openRoute(tester, Routes.sharedGoal('sg-sai'));
      await tapNamed(tester, 'Eliminar meta');
      expect(
        find.textContaining(
          r'Los $2.100.000 siguen donde cada persona los tenga.',
        ),
        findsOneWidget,
      );
      await tapText(tester, 'Eliminar Viaje a San Andrés');
      expect(find.text('Eliminamos Viaje a San Andrés'), findsOneWidget);
      expect(find.text('Esta meta ya no existe'), findsNothing);
    });

    testWidgets('crear una pide para qué, cuánto y con quién', (tester) async {
      await openRoute(tester, Routes.newSharedGoal);
      await tapText(tester, 'Crear meta');
      expect(
        find.text('Ponle un nombre de al menos 2 letras.'),
        findsOneWidget,
      );
      expect(find.text('Escribe cuánto necesitan.'), findsOneWidget);
      expect(find.text('Agrega al menos a una persona.'), findsOneWidget);
      await writeIn(tester, '¿Para qué ahorran?', 'Regalo de bodas');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pump();
      // "Siguiente" pasa al monto sin cerrar el teclado.
      expect(tester.testTextInput.isVisible, isTrue);
      await writeIn(tester, '¿Cuánto necesitan?', '900000');
      expect(find.text('900.000'), findsOneWidget);
      await writeIn(tester, '¿Con quién?', 'Ana');
      expect(
        find.text(r'Por partes iguales, cada persona separa $450.000.'),
        findsOneWidget,
      );
      await tapText(tester, 'Crear meta');
      expect(find.text('Creamos Regalo de bodas'), findsOneWidget);
      expect(find.text('Todavía nadie ha separado plata.'), findsOneWidget);
    });
  });

  group('La celebración', () {
    testWidgets('sube una sola vez y para', (tester) async {
      await _celebrate(tester, reduced: false);
      await tester.pump(const Duration(milliseconds: 60));
      expect(tester.hasRunningAnimations, isTrue);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('tocar el dibujo la termina de una', (tester) async {
      await _celebrate(tester, reduced: false);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tapAt(const Offset(200, 200));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('con movimiento reducido aparece ya completa', (tester) async {
      await _celebrate(tester, reduced: false);
      await tester.pumpAndSettle();
      final settled = await _picture(tester);
      await _celebrate(tester, reduced: true);
      expect(tester.hasRunningAnimations, isFalse);
      await expectLater(
        find.byType(SharedGoalCelebration),
        matchesReferenceImage(settled),
      );
      settled.dispose();
    });
  });
}
