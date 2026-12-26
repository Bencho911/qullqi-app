import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/core/net/connection.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/move_money/data/money_mover.dart';
import 'package:inti/features/move_money/domain/move.dart';
import 'package:inti/features/move_money/domain/move_preset.dart';

import '../../helpers/actions.dart';
import '../../helpers/money_flows.dart';
import '../../helpers/pump.dart';

/// Un banco que responde lo que diga la prueba y anota cada orden.
class FakeBank implements MoneyMover {
  FakeBank(this.answer);

  Future<MoveResult> Function() answer;
  final List<String?> requests = [];

  @override
  Future<MoveResult> move({
    required Account from,
    required Account to,
    required int amount,
    String? requestId,
  }) {
    requests.add(requestId);
    return answer();
  }
}

class _Offline implements ConnectionMonitor {
  @override
  Stream<bool> watch() => Stream.value(false);
}

void main() {
  group('Mover plata', () {
    Future<void> review(WidgetTester tester, String amount) async {
      await typeAmount(tester, amount);
      await tapText(tester, 'Revisar');
    }

    Future<void> confirm(WidgetTester tester, String button) async {
      await tapText(tester, button);
      expect(find.text('Confirma que eres tú'), findsOneWidget);
      await tapText(tester, useSensor);
    }

    MoveResult answer(MoveStatus status) =>
        MoveResult(status: status, reference: 'QL1', when: testNow);

    testWidgets('revisar, confirmar y ver el comprobante', (tester) async {
      final handle = tester.ensureSemantics();
      final container = await openAt(tester, Routes.moveMoney);
      await review(tester, '300000');
      expect(find.text('Vas a mover'), findsOneWidget);
      expect(
        find.bySemanticsLabel(
          RegExp('^Sale de Bancolombia.*Quedan 2.900.000 pesos'),
        ),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(RegExp('^Llega a Nequi.*Quedan 1.150.000 pesos')),
        findsOneWidget,
      );
      // Nunca "sin costo": Inti no cobra, el banco puede.
      expect(find.text('Inti no cobra por mover plata'), findsOneWidget);
      expect(find.text('4x1000 de Bancolombia'), findsOneWidget);
      expect(find.text(r'Hasta $1.200'), findsOneWidget);
      expect(find.textContaining('Sin costo'), findsNothing);
      await confirm(tester, r'Mover $300.000');
      // Bancolombia es un banco tradicional: queda en camino.
      expect(find.text('Tu plata va en camino'), findsWidgets);
      expect(find.text('Comprobante'), findsOneWidget);
      expect(find.textContaining('te avisamos'), findsNothing);
      await tapText(tester, 'Listo');
      expect(find.text('Disponible para gastar'), findsOneWidget);
      expect(accountOf(container, 'nequi').balance, 1150000);
      handle.dispose();
    });

    testWidgets('desde una billetera llega al instante', (tester) async {
      await openAt(
        tester,
        Routes.moveMoney,
        extra: const MovePreset(fromId: 'nequi'),
      );
      await review(tester, '100000');
      expect(find.text('Llega al instante.'), findsOneWidget);
      await confirm(tester, r'Mover $100.000');
      expect(find.text('Plata movida'), findsWidgets);
    });

    testWidgets('no deja seguir si no alcanza, y dice cuánto hay', (
      tester,
    ) async {
      await openAt(tester, Routes.moveMoney);
      await review(tester, '90000000');
      expect(find.text('Vas a mover'), findsNothing);
      expect(
        find.text(
          r'En Bancolombia hay $3.200.000. Baja el monto o elige otra cuenta.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('sin monto pide escribirlo al intentar seguir', (tester) async {
      await openAt(tester, Routes.moveMoney);
      expect(find.text('Escribe cuánto vas a mover.'), findsNothing);
      await tapText(tester, 'Revisar');
      expect(find.text('Escribe cuánto vas a mover.'), findsOneWidget);
    });

    testWidgets('una cuenta sin permiso dice cómo arreglarlo', (tester) async {
      await openAt(
        tester,
        Routes.moveMoney,
        extra: const MovePreset(fromId: 'davivienda'),
      );
      expect(
        find.textContaining('Venció el permiso de Davivienda'),
        findsOneWidget,
      );
      expect(find.text('Reconectar Davivienda'), findsOneWidget);
    });

    testWidgets('mover todo pone el saldo, y otra tecla empieza de nuevo', (
      tester,
    ) async {
      await openAt(tester, Routes.moveMoney);
      await tapText(tester, 'Mover todo el saldo');
      expect(find.text(r'$3.200.000'), findsOneWidget);
      await typeAmount(tester, '50000');
      expect(find.text(r'$50.000'), findsOneWidget);
    });

    testWidgets('volver desde la revisión conserva lo elegido', (tester) async {
      await openAt(tester, Routes.moveMoney);
      await review(tester, '300000');
      await goBack(tester);
      expect(find.text('¿Cuánto vas a mover?'), findsOneWidget);
      expect(find.text(r'$300.000'), findsOneWidget);
    });

    testWidgets('al cerrar con un monto escrito pregunta', (tester) async {
      await openAt(tester, Routes.moveMoney);
      await typeAmount(tester, '300000');
      await closeTask(tester);
      expect(find.text('¿Dejar el traslado?'), findsOneWidget);
    });

    testWidgets('un PIN equivocado dice cuántos intentos quedan', (
      tester,
    ) async {
      await openAt(tester, Routes.moveMoney);
      await review(tester, '300000');
      await tapText(tester, r'Mover $300.000');
      await typePin(tester, '111111');
      expect(find.textContaining('Te quedan 2 intentos'), findsOneWidget);
      await typePin(tester, '123456');
      expect(find.text('Tu plata va en camino'), findsWidgets);
    });

    testWidgets('al agotar los intentos no se mueve nada', (tester) async {
      final container = await openAt(tester, Routes.moveMoney);
      await review(tester, '300000');
      await tapText(tester, r'Mover $300.000');
      for (var i = 0; i < 3; i++) {
        await typePin(tester, '000000');
      }
      expect(find.text('Confirma que eres tú'), findsNothing);
      expect(find.textContaining('No hicimos ningún cambio'), findsOneWidget);
      expect(find.text('Vas a mover'), findsOneWidget);
      expect(accountOf(container, 'bancolombia').balance, 3200000);
    });

    testWidgets('montos altos solo aceptan PIN', (tester) async {
      await openAt(tester, Routes.moveMoney);
      await review(tester, '2500000');
      await tapText(tester, r'Mover $2.500.000');
      expect(find.text(useSensor), findsNothing);
      expect(find.textContaining('monto alto, escribe tu PIN'), findsOneWidget);
    });

    testWidgets('si el banco rechaza, no salió plata y se puede reintentar', (
      tester,
    ) async {
      final bank = FakeBank(() async => answer(MoveStatus.rejected));
      await openAt(
        tester,
        Routes.moveMoney,
        overrides: [moneyMoverProvider.overrideWithValue(bank)],
      );
      await review(tester, '300000');
      await confirm(tester, r'Mover $300.000');
      expect(find.text('No se movió la plata'), findsWidgets);
      expect(find.textContaining('No salió plata'), findsOneWidget);
      await tapText(tester, 'Intentar de nuevo');
      bank.answer = () async => answer(MoveStatus.done);
      await confirm(tester, r'Mover $300.000');
      expect(find.text('Plata movida'), findsWidgets);
      // La misma orden: el banco no la puede ejecutar dos veces.
      expect(bank.requests, hasLength(2));
      expect(bank.requests.toSet(), hasLength(1));
      expect(bank.requests.first, isNotNull);
    });

    testWidgets('cambiar el monto es otra orden', (tester) async {
      final bank = FakeBank(() async => answer(MoveStatus.rejected));
      await openAt(
        tester,
        Routes.moveMoney,
        overrides: [moneyMoverProvider.overrideWithValue(bank)],
      );
      await review(tester, '300000');
      await confirm(tester, r'Mover $300.000');
      await tapText(tester, 'Intentar de nuevo');
      await tapText(tester, 'Cambiar algo');
      await typeAmount(tester, '0');
      await tapText(tester, 'Revisar');
      await tapText(tester, r'Mover $3.000.000');
      await typePin(tester, '123456');
      expect(bank.requests.toSet(), hasLength(2));
    });

    testWidgets('si se pierde la respuesta no ofrece repetir', (tester) async {
      final bank = FakeBank(() async => throw TimeoutException('perdida'));
      await openAt(
        tester,
        Routes.moveMoney,
        overrides: [moneyMoverProvider.overrideWithValue(bank)],
      );
      await review(tester, '300000');
      await confirm(tester, r'Mover $300.000');
      expect(find.text('No sabemos si se movió'), findsWidgets);
      expect(find.textContaining(r'había $3.200.000'), findsOneWidget);
      expect(find.text('Intentar de nuevo'), findsNothing);
      expect(find.text('Reintentar'), findsNothing);
      await tapText(tester, 'Ver Bancolombia');
      expect(find.text('No sabemos si se movió'), findsNothing);
      expect(find.text('Bancolombia'), findsWidgets);
    });

    testWidgets('si el banco no contesta, deja de esperar y lo dice', (
      tester,
    ) async {
      final bank = FakeBank(() => Completer<MoveResult>().future);
      await openAt(
        tester,
        Routes.moveMoney,
        overrides: [moneyMoverProvider.overrideWithValue(bank)],
      );
      await review(tester, '300000');
      await tapText(tester, r'Mover $300.000');
      for (final d in '123456'.split('')) {
        await tester.tap(find.bySemanticsLabel(d).last);
        await tester.pump();
      }
      await tester.pump(const Duration(seconds: 1));
      expect(find.text(r'Moviendo $300.000 a Nequi'), findsOneWidget);
      await tester.pump(moveTimeout);
      await tester.pumpAndSettle();
      expect(find.text('No sabemos si se movió'), findsWidgets);
    });

    testWidgets('sin internet no manda la orden', (tester) async {
      final bank = FakeBank(() async => answer(MoveStatus.done));
      await openAt(
        tester,
        Routes.moveMoney,
        overrides: [
          moneyMoverProvider.overrideWithValue(bank),
          connectionMonitorProvider.overrideWithValue(_Offline()),
        ],
      );
      await review(tester, '300000');
      await confirm(tester, r'Mover $300.000');
      expect(find.textContaining('No tienes internet'), findsOneWidget);
      expect(find.text('Intentar de nuevo'), findsOneWidget);
      expect(bank.requests, isEmpty);
    });

    testWidgets('no se puede cerrar ni volver mientras se mueve', (
      tester,
    ) async {
      final done = Completer<MoveResult>();
      final bank = FakeBank(() => done.future);
      await openAt(
        tester,
        Routes.moveMoney,
        overrides: [moneyMoverProvider.overrideWithValue(bank)],
      );
      await review(tester, '300000');
      await tapText(tester, r'Mover $300.000');
      for (final d in '123456'.split('')) {
        await tester.tap(find.bySemanticsLabel(d).last);
        await tester.pump();
      }
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(CloseButton), findsNothing);
      expect(find.byType(BackButton), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text(r'Moviendo $300.000 a Nequi'), findsOneWidget);
      done.complete(answer(MoveStatus.done));
      await tester.pumpAndSettle();
      expect(find.text('Plata movida'), findsWidgets);
      expect(bank.requests, hasLength(1));
    });

    testWidgets('sin cuentas lleva a conectar un banco', (tester) async {
      final accounts = MockAccountsRepository(
        now: () => testNow,
        latency: Duration.zero,
      );
      for (final a
          in await tester.runAsync(() => accounts.watch().first) ??
              const <Account>[]) {
        await tester.runAsync(() => accounts.remove(a.id));
      }
      await openAt(
        tester,
        Routes.moveMoney,
        overrides: [accountsRepositoryProvider.overrideWithValue(accounts)],
      );
      expect(find.text('Conecta un banco para mover plata'), findsOneWidget);
    });
  });

  group('Pagar una tarjeta', () {
    const visa = MovePreset(toId: 'visa');

    testWidgets('dice pagar de principio a fin', (tester) async {
      final container = await openAt(tester, Routes.moveMoney, extra: visa);
      expect(find.text('Pagar tarjeta'), findsOneWidget);
      expect(find.text('¿Cuánto vas a pagar?'), findsOneWidget);
      // Empieza en el pago total: es lo que más se hace.
      expect(find.text(r'$1.320.000'), findsOneWidget);
      expect(find.text('Vence en 3 días.'), findsOneWidget);
      await tapText(tester, 'Revisar');
      expect(find.text('Vas a pagar'), findsOneWidget);
      expect(find.text('Quedas sin deuda'), findsOneWidget);
      await tapText(tester, r'Pagar $1.320.000');
      await tapText(tester, useSensor);
      expect(find.text('Tu pago va en camino'), findsWidgets);
      expect(find.textContaining('mover'), findsNothing);
      expect(accountOf(container, 'visa').debt, 0);
    });

    testWidgets('el mínimo y otro valor, a un toque', (tester) async {
      await openAt(tester, Routes.moveMoney, extra: visa);
      await tapNamed(tester, RegExp('^Pago mínimo'));
      expect(find.text(r'$180.000'), findsOneWidget);
      expect(find.textContaining('sigue cobrando intereses'), findsOneWidget);
      // Escribir empieza de nuevo: no le pega cifras al mínimo.
      await typeAmount(tester, '250000');
      expect(find.text(r'$250.000'), findsOneWidget);
      await tapNamed(tester, RegExp('^Pago total'));
      await tapText(tester, 'Otro valor');
      expect(find.text(r'$0'), findsOneWidget);
    });

    testWidgets('no deja pagar más de lo que se debe', (tester) async {
      await openAt(tester, Routes.moveMoney, extra: visa);
      await typeAmount(tester, '2000000');
      expect(
        find.text(r'Debes $1.320.000. No hace falta pagar más.'),
        findsOneWidget,
      );
    });

    testWidgets('elegir una tarjeta como destino cambia todo a pagar', (
      tester,
    ) async {
      await openAt(tester, Routes.moveMoney);
      await tapText(tester, 'Hacia');
      await tapText(tester, 'Tarjeta Mastercard ••\u00A08812');
      expect(find.text('¿Cuánto vas a pagar?'), findsOneWidget);
      expect(find.text(r'$450.000'), findsOneWidget);
    });
  });

  group('Capturas y accesibilidad', () {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('mover plata (${mode.name})', (tester) async {
        final handle = tester.ensureSemantics();
        await openAt(tester, Routes.moveMoney, mode: mode);
        await typeAmount(tester, '300000');
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/move_form_${mode.name}.png'),
        );
        await expectAccessible(tester);
        await tapText(tester, 'Revisar');
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/move_review_${mode.name}.png'),
        );
        await expectAccessible(tester);
        await tapText(tester, r'Mover $300.000');
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/move_confirm_${mode.name}.png'),
        );
        await expectAccessible(tester);
        await tapText(tester, useSensor);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/move_result_${mode.name}.png'),
        );
        await expectAccessible(tester);
        handle.dispose();
      });
    }

    testWidgets('pagar tarjeta y respuesta perdida', (tester) async {
      final handle = tester.ensureSemantics();
      final bank = FakeBank(() async => throw TimeoutException('perdida'));
      await openAt(
        tester,
        Routes.moveMoney,
        extra: const MovePreset(toId: 'visa'),
        overrides: [moneyMoverProvider.overrideWithValue(bank)],
      );
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/pay_card.png'),
      );
      await expectAccessible(tester);
      await tapText(tester, 'Revisar');
      await tapText(tester, r'Pagar $1.320.000');
      await tapText(tester, useSensor);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/move_unknown.png'),
      );
      await expectAccessible(tester);
      handle.dispose();
    });

    testWidgets('pantalla pequeña (320 × 568) sin desbordes', (tester) async {
      await openAt(tester, Routes.moveMoney, size: const Size(320, 568));
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/move_form_small.png'),
      );
    });
  });
}
