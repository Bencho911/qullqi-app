import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderContainer;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/business/data/business_back_office.dart';
import 'package:inti/features/home/presentation/widgets/horizon_chart.dart';
import 'package:inti/features/planning/data/plans_repository.dart';

import '../helpers/actions.dart';
import '../helpers/contrast.dart';
import '../helpers/money_flows.dart';
import '../helpers/pump.dart';
import '../helpers/screens/primeros_dias.dart';

/// Los primeros días de alguien que llega sin nada. Es cuando las cifras son
/// cero, faltan o están solas, y cuando la persona decide si se queda.
void main() {
  const allFine = 'Todo en orden. No tienes nada por resolver.';

  Future<ProviderContainer> arrive(
    WidgetTester tester, {
    ThemeMode mode = ThemeMode.light,
    double textScale = 1,
  }) =>
      pumpApp(tester, mode: mode, textScale: textScale, overrides: [newcomer]);

  Future<void> goTo(
    WidgetTester tester,
    ProviderContainer container,
    String route,
  ) async {
    container.read(routerProvider).go(route);
    await tester.pumpAndSettle();
  }

  /// "Usar efectivo" y el primer gasto, como lo propone la app.
  Future<ProviderContainer> spendCash(
    WidgetTester tester, {
    ThemeMode mode = ThemeMode.light,
    double textScale = 1,
  }) async {
    final container = await arrive(tester, mode: mode, textScale: textScale);
    await push(tester, container, Routes.addExpense);
    await tapText(tester, 'Usar efectivo');
    await typeAmount(tester, '25000');
    await tester.tap(find.widgetWithText(AppButton, 'Registrar gasto').last);
    await tester.pumpAndSettle();
    expect(find.text('Te faltan'), findsOneWidget);
    return container;
  }

  group('Quien usa efectivo y anota su primer gasto', () {
    for (final (name, mode, scale) in [
      ('de día', ThemeMode.light, 1.0),
      ('de noche', ThemeMode.dark, 1.0),
      ('con la letra al 200 %', ThemeMode.light, 2.0),
    ]) {
      testWidgets('ve cuánto le falta y por qué, $name', (tester) async {
        await spendCash(tester, mode: mode, textScale: scale);
        expect(headline('25.000 pesos'), findsOneWidget);
        expect(
          find.text(
            'para salir del rojo. No tienes pagos de aquí al 23 de noviembre.',
          ),
          findsOneWidget,
        );
        // Que esté no basta: la gráfica se pintaba encima.
        ScaffoldMessenger.of(tester.element(find.text('Te faltan')))
            .clearSnackBars();
        await tester.pumpAndSettle();
        await expectTextContrast(tester);
        expect(find.text(allFine), findsNothing);
      });
    }

    testWidgets('y cómo arreglarlo, en un toque', (tester) async {
      final container = await spendCash(tester);
      await tapText(tester, 'Registrar ingreso');
      expect(
        tester
            .widget<PickField>(
              find.byWidgetPredicate(
                (w) => w is PickField && w.label == 'Llegó a',
              ),
            )
            .value,
        'Efectivo',
      );
      await typeAmount(tester, '100000');
      await tester.tap(
        find.widgetWithText(AppButton, 'Registrar ingreso').last,
      );
      await tester.pumpAndSettle();
      expect(accountOf(container, 'manual-0').balance, 75000);
      expect(find.textContaining('está en rojo'), findsNothing);
      expect(find.text(allFine), findsOneWidget);
      Scrollable.of(tester.element(find.text(allFine))).position.jumpTo(0);
      await tester.pumpAndSettle();
      expect(find.text('Disponible para gastar'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(Figure),
          matching: semanticsLabel('75.000 pesos'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('si dice "Ya lo sé" no se le insiste, ni se le miente', (
      tester,
    ) async {
      await spendCash(tester);
      expect(find.text(r'Efectivo está en rojo por $25.000'), findsOneWidget);
      await tapText(tester, 'Ya lo sé');
      expect(find.textContaining('está en rojo'), findsNothing);
      expect(find.text(allFine), findsNothing);
    });

    testWidgets('en Pagos no lee que le falta para pagos que no tiene', (
      tester,
    ) async {
      final container = await spendCash(tester);
      await goTo(tester, container, Routes.payments);
      expect(
        find.text(
          'No tienes pagos pendientes en estos 30 días. Tus cuentas están en '
          r'rojo por $25.000.',
        ),
        findsOneWidget,
      );
    });
  });

  testWidgets('en rojo y con un pago, dice las dos cosas', (tester) async {
    final container = await pumpApp(
      tester,
      overrides: firstDaysScreens
          .firstWhere((s) => s.name == '100d-nueva-inicio-en-rojo-y-debe')
          .overrides,
    );
    expect(headline('640.000 pesos'), findsOneWidget);
    expect(
      find.text(
        'para cubrir lo que vence de aquí al 23 de noviembre y salir del rojo.',
      ),
      findsOneWidget,
    );
    await expectTextContrast(tester);
    // Lo que falta va del cero para abajo, sin salirse de la gráfica.
    final scene = tester
        .widgetList<CustomPaint>(
          find.descendant(
            of: find.byType(HorizonChart),
            matching: find.byType(CustomPaint),
          ),
        )
        .map((p) => p.painter)
        .whereType<LandscapePainter>()
        .single
        .scene;
    expect(scene.zeroLevel, 1);
    for (final t in scene.terraces) {
      expect([t.top, t.bottom], everyElement(inInclusiveRange(0, 1)));
    }
    await goTo(tester, container, Routes.payments);
    expect(
      find.text(r'Te faltan $640.000 para pagarlo todo y salir del rojo.'),
      findsOneWidget,
    );
  });

  testWidgets('lo que le debe a un proveedor sale en Pagos sin tener cuentas', (
    tester,
  ) async {
    final container = await arrive(tester);
    container
        .read(billsRepositoryProvider)
        .create(
          supplier: 'Hilos El Carretel',
          concept: 'Hilo',
          amount: 40000,
          due: DateTime(2026, 11, 5),
          categoryId: 'otros',
        )
        .ignore();
    await tester.pumpAndSettle();
    await goTo(tester, container, Routes.payments);
    expect(find.text('Conecta una cuenta'), findsOneWidget);
    await tapText(tester, 'Hilos El Carretel: Hilo');
    expect(find.text('Debes a proveedores'), findsOneWidget);
  });

  testWidgets('una meta sin cuentas no dice que la plata está en ellas', (
    tester,
  ) async {
    final container = await arrive(tester);
    final plans = container.read(plansRepositoryProvider);
    plans
        .createGoal(
          name: 'Una bicicleta',
          target: 900000,
          ownership: Ownership.personal,
        )
        .then((g) => plans.contribute(g.id, 100000))
        .ignore();
    await tester.pumpAndSettle();
    await goTo(tester, container, Routes.goals);
    expect(headline('100.000 pesos'), findsOneWidget);
    expect(find.textContaining('Sigue en tus cuentas'), findsNothing);
    expect(
      find.text('La plata la guardas tú: Inti solo lleva la cuenta.'),
      findsOneWidget,
    );
  });

  testWidgets('con el negocio oculto, sus cuentas no cuentan como suyas', (
    tester,
  ) async {
    final container = await pumpApp(
      tester,
      overrides: [newcomer],
      prefs: {
        'session_user': jsonEncode(
          testUser.copyWith(hasBusiness: false).toJson(),
        ),
      },
    );
    container
        .read(accountsRepositoryProvider)
        .addManual(
          name: 'Caja',
          kind: AccountKind.cash,
          balance: 500000,
          ownership: Ownership.business,
        )
        .ignore();
    await tester.pumpAndSettle();
    // Antes: "Disponible para gastar $0", sin decir qué hacer.
    expect(find.text('Empieza con una cuenta'), findsOneWidget);
    expect(find.text('Disponible para gastar'), findsNothing);
  });
}
