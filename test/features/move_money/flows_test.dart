import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderContainer;
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/app/router.dart';
import 'package:inti/app/routes.dart';
import 'package:inti/app/shortcuts.dart';
import 'package:inti/core/net/connection.dart';
import 'package:inti/core/scope/scope.dart';
import 'package:inti/core/session/session.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/accounts/data/accounts_repository.dart';
import 'package:inti/features/accounts/domain/account.dart';
import 'package:inti/features/move_money/data/money_mover.dart';
import 'package:inti/features/move_money/domain/move.dart';
import 'package:inti/features/move_money/domain/move_preset.dart';
import 'package:inti/features/transactions/data/ledger.dart';

import '../../helpers/actions.dart';
import '../../helpers/money_flows.dart';
import '../../helpers/pump.dart';
import '../../helpers/screens/app_screen.dart' show accountsAre;

/// Las pantallas abiertas, de abajo hacia arriba.
List<String> _openRoutes(ProviderContainer c) => [
  for (final m
      in c.read(routerProvider).routerDelegate.currentConfiguration.matches)
    m.matchedLocation,
];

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

/// La red del teléfono, que se va y vuelve cuando diga la prueba.
class _Network implements ConnectionMonitor {
  _Network({required this.online});

  bool online;
  final _changes = StreamController<bool>.broadcast();

  void change({required bool online}) {
    this.online = online;
    _changes.add(online);
  }

  @override
  Stream<bool> watch() async* {
    yield online;
    yield* _changes.stream;
  }
}

/// Con la huella encendida en el perfil: quien no la tiene confirma con su PIN.
const Map<String, Object> _withSensor = {'biometrics_enabled': true};

const String _pin = '123456';

/// Las cuentas de prueba, ya leídas.
Future<List<Account>> _seeded(WidgetTester tester) async =>
    (await tester.runAsync(
      () => MockAccountsRepository(
        now: () => testNow,
        latency: Duration.zero,
      ).watch().first,
    ))!;

/// Las cuentas de prueba más el efectivo (`manual-0`), que se lleva a mano.
MockAccountsRepository _withCash() {
  final repo = MockAccountsRepository(
    now: () => testNow,
    latency: Duration.zero,
  );
  unawaited(
    repo.addManual(
      name: 'Efectivo',
      kind: AccountKind.cash,
      balance: 20000,
      ownership: Ownership.personal,
    ),
  );
  return repo;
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
      await typePin(tester, _pin);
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

    testWidgets('con la huella encendida, basta con ella', (tester) async {
      await openAt(tester, Routes.moveMoney, prefs: _withSensor);
      await review(tester, '300000');
      await tapText(tester, r'Mover $300.000');
      await tapText(tester, useSensor);
      expect(find.text('Tu plata va en camino'), findsWidgets);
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

    testWidgets('elegir una tarjeta no borra lo que ya se escribió', (
      tester,
    ) async {
      const visa = 'Tarjeta Visa ••\u00A04521';
      await openAt(tester, Routes.moveMoney);
      await typeAmount(tester, '85400');
      await tapText(tester, 'Hacia');
      await tapText(tester, visa);
      expect(find.text('¿Cuánto vas a pagar?'), findsOneWidget);
      expect(find.text(r'$85.400'), findsOneWidget);
      // Y se sigue escribiendo donde iba.
      await typeAmount(tester, '0');
      expect(find.text(r'$854.000'), findsOneWidget);
    });

    testWidgets('sin nada escrito, cada tarjeta propone su pago total', (
      tester,
    ) async {
      Finder figure(String amount) => find.descendant(
        of: find.byType(AmountDisplay),
        matching: find.text(amount),
      );
      await openAt(tester, Routes.moveMoney);
      await tapText(tester, 'Hacia');
      await tapText(tester, 'Tarjeta Visa ••\u00A04521');
      expect(figure(r'$1.320.000'), findsOneWidget);
      // El mínimo lo puso una opción: tampoco es algo escrito.
      await tapText(tester, r'Mínimo $180.000');
      await tapText(tester, 'Pagas');
      await tapText(tester, 'Tarjeta Mastercard ••\u00A08812');
      expect(figure(r'$450.000'), findsOneWidget);
      // Lo que se escribe para una sigue al elegir otra.
      await typeAmount(tester, '50000');
      await tapText(tester, 'Pagas');
      await tapText(tester, 'Tarjeta Visa ••\u00A04521');
      expect(figure(r'$50.000'), findsOneWidget);
    });

    testWidgets('el lector dice cómo quedó antes de explicarlo', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await openAt(tester, Routes.moveMoney);
      await review(tester, '300000');
      await confirm(tester, r'Mover $300.000');
      final said = [
        for (final n in tester.semantics.simulatedAccessibilityTraversal())
          n.getSemanticsData().label,
      ];
      expect(
        said.indexWhere((s) => s.startsWith('Bancolombia recibió la orden')),
        greaterThan(said.lastIndexOf('Tu plata va en camino')),
      );
      handle.dispose();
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

    testWidgets(
      'mover todo deja lo del 4x1000, y otra tecla empieza de nuevo',
      (tester) async {
        await openAt(tester, Routes.moveMoney);
        expect(find.text('Moverlo completo'), findsNothing);
        await tapText(tester, 'Mover todo el saldo');
        expect(find.text(r'$3.187.251'), findsOneWidget);
        expect(find.text(r'Dejamos $12.749 para el 4x1000.'), findsOneWidget);
        // La cuenta puede estar exenta: también se puede mover hasta el último
        // peso.
        await tapText(tester, 'Moverlo completo');
        expect(find.text(r'$3.200.000'), findsOneWidget);
        expect(find.textContaining('no quedaría con qué pagarlo'), findsOne);
        await typeAmount(tester, '50000');
        expect(find.text(r'$50.000'), findsOneWidget);
        expect(find.text('Moverlo completo'), findsNothing);
      },
    );

    testWidgets(
      'si no queda para el 4x1000, la revisión lo dice y lo arregla',
      (tester) async {
        await openAt(tester, Routes.moveMoney);
        await review(tester, '3195000');
        expect(
          find.text('Puede que no alcance para el 4x1000'),
          findsOneWidget,
        );
        await tapText(tester, r'Mover $3.187.251');
        expect(find.text('Puede que no alcance para el 4x1000'), findsNothing);
        expect(find.text(r'Quedan $12.749'), findsOneWidget);
        // Lo mismo se ve al volver a cambiar algo.
        await tapText(tester, 'Cambiar algo');
        expect(find.text(r'$3.187.251'), findsOneWidget);
      },
    );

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
      await typePin(tester, _pin);
      expect(find.text('Tu plata va en camino'), findsWidgets);
    });

    testWidgets('al agotar los intentos no se mueve nada', (tester) async {
      final container = await openAt(tester, Routes.moveMoney);
      await review(tester, '300000');
      await tapText(tester, r'Mover $300.000');
      for (var i = 0; i < 3; i++) {
        await typePin(tester, '000000');
      }
      // Se bloquea toda la app, y dice que la plata sigue donde estaba.
      expect(container.read(sessionProvider).status, SessionStatus.locked);
      expect(find.text('Confirma que eres tú'), findsNothing);
      expect(find.textContaining('No se movió plata'), findsOneWidget);
      expect(find.text('Tu plata va en camino'), findsNothing);
      expect(accountOf(container, 'bancolombia').balance, 3200000);
    });

    testWidgets('montos altos solo aceptan PIN', (tester) async {
      await openAt(tester, Routes.moveMoney, prefs: _withSensor);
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
      await tapText(tester, 'Reintentar');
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
      await tapText(tester, 'Reintentar');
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

    testWidgets('repetir una orden sin respuesta no mueve la plata dos veces', (
      tester,
    ) async {
      // El banco la recibió, pero contesta tarde.
      var late = Completer<MoveResult>();
      final bank = FakeBank(() => late.future);
      final container = await openAt(
        tester,
        Routes.moveMoney,
        overrides: [moneyMoverProvider.overrideWithValue(bank)],
      );
      Future<void> send() async {
        await review(tester, '300000');
        await tapText(tester, r'Mover $300.000');
        for (final d in _pin.split('')) {
          await tester.tap(find.bySemanticsLabel(d).last);
          await tester.pump();
        }
        await tester.pump(moveTimeout + const Duration(seconds: 1));
        await tester.pumpAndSettle();
      }

      await send();
      expect(find.text('No sabemos si se movió'), findsWidgets);
      await tapText(tester, 'Cerrar');
      // Su saldo no ha bajado: es la misma.
      await push(tester, container, Routes.moveMoney);
      await send();
      await tapText(tester, 'Cerrar');
      expect(bank.requests, hasLength(2));
      expect(bank.requests.toSet(), hasLength(1));
      // Ya bajó: esa salió, y la que pide ahora es otra.
      unawaited(
        container
            .read(localLedgerProvider)
            .accounts
            .applyDelta('bancolombia', -300000),
      );
      await tester.pumpAndSettle();
      late = Completer<MoveResult>()..complete(answer(MoveStatus.done));
      await push(tester, container, Routes.moveMoney);
      await send();
      expect(bank.requests.toSet(), hasLength(2));
    });

    testWidgets('sin internet lo dice desde el comienzo y no pide el PIN', (
      tester,
    ) async {
      final bank = FakeBank(() async => answer(MoveStatus.done));
      final network = _Network(online: false);
      await openAt(
        tester,
        Routes.moveMoney,
        overrides: [
          moneyMoverProvider.overrideWithValue(bank),
          connectionMonitorProvider.overrideWithValue(network),
        ],
      );
      expect(find.textContaining('Sin internet.'), findsOneWidget);
      // Lo que se escribe no se pierde.
      await review(tester, '300000');
      expect(find.textContaining('Sin internet no se puede mover'), findsOne);
      await tapText(tester, r'Mover $300.000');
      expect(find.text('Confirma que eres tú'), findsNothing);
      expect(
        find.text('Sigues sin internet. No se ha movido plata.'),
        findsOneWidget,
      );
      expect(bank.requests, isEmpty);
      // Vuelve la red: sigue desde donde iba.
      network.change(online: true);
      await tester.pumpAndSettle();
      expect(find.textContaining('Sin internet no se puede'), findsNothing);
      await confirm(tester, r'Mover $300.000');
      expect(find.text('Plata movida'), findsWidgets);
      expect(bank.requests, hasLength(1));
    });

    testWidgets('si la red se va después del PIN, tampoco manda la orden', (
      tester,
    ) async {
      final bank = FakeBank(() async => answer(MoveStatus.done));
      final network = _Network(online: true);
      await openAt(
        tester,
        Routes.moveMoney,
        overrides: [
          moneyMoverProvider.overrideWithValue(bank),
          connectionMonitorProvider.overrideWithValue(network),
        ],
      );
      await review(tester, '300000');
      await tapText(tester, r'Mover $300.000');
      network.change(online: false);
      await tester.pumpAndSettle();
      await typePin(tester, _pin);
      expect(find.textContaining('No tienes internet'), findsOneWidget);
      expect(find.text('Reintentar'), findsOneWidget);
      expect(bank.requests, isEmpty);
    });

    testWidgets('mientras cargan las cuentas ya se puede escribir', (
      tester,
    ) async {
      final accounts = StreamController<List<Account>>();
      addTearDown(accounts.close);
      final container = await pumpApp(
        tester,
        overrides: [accountsAre(() => accounts.stream)],
      );
      await push(tester, container, Routes.moveMoney);
      // La forma de la pantalla, no la de una lista.
      expect(find.byType(AmountKeypad), findsOneWidget);
      expect(find.byType(SkeletonRows), findsOneWidget);
      final figure = tester.getTopLeft(find.text(r'$0'));
      await typeAmount(tester, '300000');
      await tapText(tester, 'Revisar');
      expect(find.textContaining('aún no cargan'), findsOneWidget);
      accounts.add(await _seeded(tester));
      await tester.pumpAndSettle();
      expect(find.text(r'$300.000'), findsOneWidget);
      expect(tester.getTopLeft(find.text(r'$300.000')), figure);
      expect(find.text('Desde'), findsOneWidget);
      await tapText(tester, 'Revisar');
      expect(find.text('Vas a mover'), findsOneWidget);
    });

    testWidgets('si las cuentas no cargan, lo dice y deja reintentar', (
      tester,
    ) async {
      await openAt(
        tester,
        Routes.moveMoney,
        overrides: [
          accountsAre(() => Stream.error(Exception('sin respuesta'))),
        ],
      );
      expect(find.text('No pudimos cargar tus cuentas'), findsWidgets);
      expect(find.text('Reintentar'), findsOneWidget);
    });

    testWidgets('no se puede cerrar ni volver mientras se mueve', (
      tester,
    ) async {
      final done = Completer<MoveResult>();
      final bank = FakeBank(() => done.future);
      final container = await openAt(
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
      // Tampoco la quita un widget o un aviso del teléfono: hay que saber cómo
      // quedó.
      unawaited(openFromOutside(container.read(routerProvider), Routes.home));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text(r'Moviendo $300.000 a Nequi'), findsOneWidget);
      done.complete(answer(MoveStatus.done));
      await tester.pumpAndSettle();
      expect(find.text('Plata movida'), findsWidgets);
      expect(bank.requests, hasLength(1));
    });

    // Mientras el paso anterior se desvanece, su "atrás" sigue vivo: volvía al
    // formulario con la orden ya mandada, y otro decía que nada se movió.
    for (final ms in [160, 240, 320, 400]) {
      testWidgets('"atrás" a los $ms ms del PIN no la deja sin saber', (
        tester,
      ) async {
        final done = Completer<MoveResult>();
        final container = await pumpApp(
          tester,
          animations: true,
          sheetArrival: Duration.zero,
          overrides: [
            moneyMoverProvider.overrideWithValue(FakeBank(() => done.future)),
          ],
        );
        await push(tester, container, Routes.moveMoney);
        await review(tester, '300000');
        await tapText(tester, r'Mover $300.000');
        for (final d in '123456'.split('')) {
          await tester.tap(find.bySemanticsLabel(d).last);
          await tester.pump(const Duration(milliseconds: 20));
        }
        Future<void> wait(int ms) async {
          for (var t = 0; t < ms; t += 10) {
            await tester.pump(const Duration(milliseconds: 10));
          }
        }

        await wait(ms - 20);
        for (var i = 0; i < 2; i++) {
          await tester.binding.handlePopRoute();
          await wait(300);
        }
        expect(find.text('No se ha movido plata.'), findsNothing);
        expect(find.text(r'Moviendo $300.000 a Nequi'), findsOneWidget);
        done.complete(answer(MoveStatus.done));
        await tester.pumpAndSettle();
        expect(find.text('Plata movida'), findsWidgets);
      });
    }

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

  group('Entre qué cuentas', () {
    testWidgets('el efectivo no se ofrece como destino, y se dice por qué', (
      tester,
    ) async {
      await openAt(
        tester,
        Routes.moveMoney,
        overrides: [
          accountsRepositoryProvider.overrideWith((_) => _withCash()),
        ],
      );
      for (final field in ['Hacia', 'Desde']) {
        await tapText(tester, field);
        expect(find.widgetWithText(RowTile, 'Efectivo'), findsNothing);
        expect(
          find.textContaining('Efectivo no sale aquí porque se lleva a mano'),
          findsOneWidget,
        );
        await closeSheet(tester);
      }
    });

    testWidgets('con un solo banco y efectivo, no propone el efectivo', (
      tester,
    ) async {
      final repo = _withCash();
      for (final id in ['nequi', 'davivienda', 'daviplata', 'visa', 'nu']) {
        unawaited(repo.remove(id));
      }
      await openAt(
        tester,
        Routes.moveMoney,
        overrides: [accountsRepositoryProvider.overrideWith((_) => repo)],
      );
      expect(find.text('Bancolombia'), findsOneWidget);
      expect(find.text('Efectivo'), findsNothing);
      expect(find.text('Elige una cuenta'), findsOneWidget);
    });

    testWidgets('quien llega con el efectivo elegido entiende qué hacer', (
      tester,
    ) async {
      final container = await openAt(
        tester,
        Routes.moveMoney,
        extra: const MovePreset(toId: 'manual-0'),
        overrides: [
          accountsRepositoryProvider.overrideWith((_) => _withCash()),
        ],
      );
      expect(
        find.textContaining('Desde aquí no se manda plata a Efectivo.'),
        findsOneWidget,
      );
      await typeAmount(tester, '100000');
      await tapText(tester, 'Revisar');
      expect(find.text('Vas a mover'), findsNothing);
      expect(accountOf(container, 'manual-0').balance, 20000);
      expect(accountOf(container, 'bancolombia').balance, 3200000);
    });

    testWidgets('solo con efectivo no hay nada que mover', (tester) async {
      final repo = _withCash();
      for (final id in [
        'bancolombia',
        'nequi',
        'davivienda',
        'daviplata',
        'visa',
        'nu',
      ]) {
        unawaited(repo.remove(id));
      }
      await openAt(
        tester,
        Routes.moveMoney,
        overrides: [accountsRepositoryProvider.overrideWith((_) => repo)],
      );
      expect(find.text('Conecta un banco para mover plata'), findsOneWidget);
    });

    testWidgets('las del negocio llevan su etiqueta', (tester) async {
      final handle = tester.ensureSemantics();
      await openAt(tester, Routes.moveMoney);
      await tapText(tester, 'Hacia');
      // Davivienda y Daviplata.
      expect(find.widgetWithText(Tag, 'Negocio'), findsNWidgets(2));
      expect(
        find.bySemanticsLabel(
          'Daviplata. Billetera terminada en 3320. Tienes 1.450.000 pesos. '
          'Negocio',
        ),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('con el negocio oculto no se ofrecen sus cuentas', (
      tester,
    ) async {
      await openAt(
        tester,
        Routes.moveMoney,
        // El destino que venía puesto era del negocio.
        extra: const MovePreset(toId: 'daviplata'),
        prefs: {
          'session_user': jsonEncode(
            testUser.copyWith(hasBusiness: false).toJson(),
          ),
        },
      );
      expect(find.text('Nequi'), findsOneWidget);
      expect(find.text('Daviplata'), findsNothing);
      for (final field in ['Hacia', 'Desde']) {
        await tapText(tester, field);
        expect(find.text('Davivienda'), findsNothing);
        expect(find.text('Daviplata'), findsNothing);
        await closeSheet(tester);
      }
    });

    testWidgets('una con el permiso vencido lo dice, y tocarla lo renueva', (
      tester,
    ) async {
      final container = await openAt(tester, Routes.moveMoney);
      await typeAmount(tester, '300000');
      await tapText(tester, 'Desde');
      expect(
        find.text('Venció el permiso. Saldo del 22 de octubre'),
        findsOneWidget,
      );
      await tapText(tester, 'Davivienda');
      expect(find.text('Es el mismo permiso de antes'), findsOneWidget);
      await tester.tap(find.text('Reconectar Davivienda').last);
      await tester.pumpAndSettle();
      await tapText(tester, 'Usar esta cuenta');
      // De vuelta en el mismo traslado, con ella y con lo escrito.
      expect(find.text('¿Cuánto vas a mover?'), findsOneWidget);
      expect(find.text(r'$300.000'), findsOneWidget);
      expect(
        find.textContaining('Aún no permites mover plata desde Davivienda'),
        findsOneWidget,
      );
      expect(
        accountOf(container, 'davivienda').status,
        ConnectionStatus.connected,
      );
    });

    testWidgets('como destino no pide reconectarla: solo dice qué tan viejo es '
        'el saldo', (tester) async {
      await openAt(tester, Routes.moveMoney);
      await tapText(tester, 'Hacia');
      await tapText(tester, 'Davivienda');
      expect(find.text('Es el mismo permiso de antes'), findsNothing);
      expect(find.text('Davivienda'), findsOneWidget);
    });

    testWidgets('agregar un banco a mitad del traslado vuelve a él', (
      tester,
    ) async {
      final container = await openAt(tester, Routes.moveMoney);
      await typeAmount(tester, '300000');
      await tapText(tester, 'Hacia');
      await tapText(tester, 'Agregar una cuenta');
      await tapText(tester, 'BBVA');
      await tester.ensureVisible(find.byType(CheckMark));
      await tester.tap(find.byType(CheckMark));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Conectar BBVA').last);
      await tester.pumpAndSettle();
      await tapText(tester, 'Usar esta cuenta');
      expect(find.text('BBVA'), findsOneWidget);
      expect(find.text(r'$300.000'), findsOneWidget);
      expect(_openRoutes(container), [Routes.home, Routes.moveMoney]);
      await tapText(tester, 'Revisar');
      expect(find.text('Vas a mover'), findsOneWidget);
    });
  });

  group('Pagar una tarjeta', () {
    const visa = MovePreset(toId: 'visa');

    testWidgets('con el mínimo cubierto no lo vuelve a pedir', (tester) async {
      final handle = tester.ensureSemantics();
      final container = await openAt(tester, Routes.account('visa'));
      await tapText(tester, 'Pagar tarjeta');
      await tapNamed(tester, RegExp('^Pago mínimo'));
      await tapText(tester, 'Revisar');
      await tapText(tester, r'Pagar $180.000');
      await typePin(tester, _pin);
      await tapText(tester, 'Listo');
      expect(accountOf(container, 'visa').minimumCovered, isTrue);
      // La tarjeta: qué falta y para qué, sin prisa ni mínimo.
      expect(find.text('Ya cubriste el mínimo'), findsOneWidget);
      expect(
        find.text(
          r'Paga los $1.140.000 que faltan hasta el 27 de octubre y no te '
          'cobran intereses.',
        ),
        findsOneWidget,
      );
      expect(find.text('Pago mínimo'), findsNothing);
      expect(find.text('Vence en 3 días'), findsNothing);
      // Al pagar otra vez, el mínimo ya no es una opción.
      await tapText(tester, 'Pagar tarjeta');
      expect(find.bySemanticsLabel(RegExp('^Pago mínimo')), findsNothing);
      expect(
        find.text(
          'Ya cubriste el mínimo. El resto, hasta el 27 de octubre sin '
          'intereses.',
        ),
        findsOneWidget,
      );
      expect(find.text(r'$1.140.000'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('si se paga menos que el total, lo que falta cobra intereses', (
      tester,
    ) async {
      await openAt(tester, Routes.moveMoney, extra: visa);
      expect(find.textContaining('sigue cobrando intereses'), findsNothing);
      await typeAmount(tester, '250000');
      expect(find.textContaining('sigue cobrando intereses'), findsOneWidget);
    });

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
      await typePin(tester, _pin);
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
        await openAt(tester, Routes.moveMoney, mode: mode, prefs: _withSensor);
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
        prefs: _withSensor,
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
